-- 0218: Patient–clinic messages and immunization history.
CREATE TABLE IF NOT EXISTS public.care_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id uuid NOT NULL REFERENCES public.patients(id),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  sender_user_id uuid NOT NULL REFERENCES auth.users(id),
  sender_role text NOT NULL CHECK (sender_role IN ('patient','clinician','nurse','pharmacist','lab','admin')),
  category text NOT NULL DEFAULT 'general'
    CHECK (category IN ('general','follow_up','lab_question','medication','appointment')),
  body text NOT NULL CHECK (char_length(btrim(body)) BETWEEN 2 AND 2000),
  reply_to_id uuid REFERENCES public.care_messages(id),
  read_by_patient_at timestamptz,
  read_by_facility_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.patient_immunizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id uuid NOT NULL REFERENCES public.patients(id),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  recorded_by uuid NOT NULL REFERENCES auth.users(id),
  vaccine_code text NOT NULL CHECK (btrim(vaccine_code) <> ''),
  vaccine_name text NOT NULL CHECK (btrim(vaccine_name) <> ''),
  dose_number integer NOT NULL DEFAULT 1 CHECK (dose_number BETWEEN 1 AND 10),
  administered_on date NOT NULL,
  lot_number text,
  site text CHECK (site IS NULL OR site IN ('left_deltoid','right_deltoid','left_thigh','right_thigh','oral','other')),
  next_due_date date CHECK (next_due_date >= administered_on),
  notes text,
  status text NOT NULL DEFAULT 'completed' CHECK (status IN ('completed','entered-in-error')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Cover the patient inbox, individual facility threads, and vaccination history.
CREATE INDEX IF NOT EXISTS care_messages_patient_time_idx
  ON public.care_messages (patient_id, created_at DESC, id DESC) INCLUDE (facility_id);
CREATE INDEX IF NOT EXISTS care_messages_thread_time_idx
  ON public.care_messages (facility_id, patient_id, created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS patient_immunizations_history_idx
  ON public.patient_immunizations (patient_id, administered_on DESC, created_at DESC, id DESC)
  INCLUDE (facility_id, next_due_date) WHERE status = 'completed';
CREATE INDEX IF NOT EXISTS patient_immunizations_facility_idx
  ON public.patient_immunizations (facility_id, patient_id);

ALTER TABLE public.care_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.care_messages FORCE ROW LEVEL SECURITY;
ALTER TABLE public.patient_immunizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.patient_immunizations FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.care_messages, public.patient_immunizations FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.care_messages, public.patient_immunizations TO authenticated;

DROP POLICY IF EXISTS p_care_messages_select ON public.care_messages;
CREATE POLICY p_care_messages_select ON public.care_messages FOR SELECT TO authenticated
USING (
  (SELECT authz.is_active((SELECT auth.uid()))) AND (
    (SELECT authz.is_patient_self(care_messages.patient_id))
    OR (SELECT authz.has_facility_access(care_messages.facility_id))
  )
);
DROP POLICY IF EXISTS p_patient_immunizations_select ON public.patient_immunizations;
CREATE POLICY p_patient_immunizations_select ON public.patient_immunizations FOR SELECT TO authenticated
USING (
  (SELECT authz.is_active((SELECT auth.uid()))) AND (
    (SELECT authz.is_patient_self(patient_immunizations.patient_id))
    OR (SELECT authz.has_facility_access(patient_immunizations.facility_id))
  )
);

DROP TRIGGER IF EXISTS care_messages_audit ON public.care_messages;
CREATE TRIGGER care_messages_audit AFTER INSERT OR UPDATE OR DELETE ON public.care_messages
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
DROP TRIGGER IF EXISTS rate_limit_write ON public.care_messages;
CREATE TRIGGER rate_limit_write BEFORE INSERT OR UPDATE ON public.care_messages
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();
DROP TRIGGER IF EXISTS patient_immunizations_audit ON public.patient_immunizations;
CREATE TRIGGER patient_immunizations_audit AFTER INSERT OR UPDATE OR DELETE ON public.patient_immunizations
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
DROP TRIGGER IF EXISTS rate_limit_write ON public.patient_immunizations;
CREATE TRIGGER rate_limit_write BEFORE INSERT OR UPDATE ON public.patient_immunizations
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- With no explicit patient, resolve only the caller's linked, unmerged chart.
CREATE OR REPLACE FUNCTION authz.wave6_patient_root(p_patient_id uuid, p_uid uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY INVOKER SET search_path = ''
AS $$
  SELECT public.patient_root(p.id) FROM public.patients p
  WHERE p.id = p_patient_id
     OR (p_patient_id IS NULL AND p.user_id = p_uid AND p.merged_into IS NULL)
  ORDER BY p.id LIMIT 1;
$$;
REVOKE ALL ON FUNCTION authz.wave6_patient_root(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.wave6_is_self(p_root uuid, p_uid uuid)
RETURNS boolean LANGUAGE sql STABLE STRICT SECURITY INVOKER SET search_path = ''
AS $$
  SELECT authz.is_patient_self(p_root) IS TRUE AND EXISTS (
    SELECT 1 FROM public.patients p WHERE p.id = p_root AND p.user_id = p_uid
  );
$$;
REVOKE ALL ON FUNCTION authz.wave6_is_self(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Patient-side send gate. Only a relationship with this particular facility qualifies.
CREATE OR REPLACE FUNCTION authz.care_message_facility_link(p_root uuid, p_facility_id uuid)
RETURNS boolean
LANGUAGE sql STABLE STRICT SECURITY INVOKER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.encounters e
    WHERE e.organization_id = p_facility_id
      AND e.patient_id = ANY(public.patient_ids(p_root))
      AND e.status <> 'entered-in-error'
  ) OR EXISTS (
    SELECT 1 FROM public.consents c
    WHERE c.patient_id = p_root
      AND c.status = 'active'
      AND c.revoked_at IS NULL
      AND (c.expires_at IS NULL OR c.expires_at > now())
      AND (
        (c.grantee_type = 'facility' AND c.grantee_facility_id = p_facility_id)
        OR (c.grantee_type = 'provider' AND EXISTS (
          SELECT 1 FROM public.facility_memberships m
          WHERE m.user_id = c.grantee_user_id AND m.facility_id = p_facility_id
            AND m.valid_from <= now()
            AND (m.valid_until IS NULL OR m.valid_until > now())
        ))
      )
  );
$$;
REVOKE ALL ON FUNCTION authz.care_message_facility_link(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_send_care_message(
  p_patient_id uuid, p_facility_id uuid, p_body text,
  p_category text DEFAULT 'general', p_reply_to_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_role text;
  v_staff_role text;
  v_permissions text[];
  v_body text;
  v_sent_at timestamptz;
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_patient_id IS NULL OR p_facility_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_root := authz.wave6_patient_root(p_patient_id, v_uid);
  IF v_root IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF authz.wave6_is_self(v_root, v_uid) IS TRUE THEN
    IF authz.care_message_facility_link(v_root, p_facility_id) IS NOT TRUE THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    v_role := 'patient';
  ELSE
    IF authz.has_facility_access(p_facility_id) IS NOT TRUE
       OR authz.has_patient_access(v_root, 'encounters') IS NOT TRUE THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    v_permissions := ARRAY(
      SELECT permission FROM unnest(ARRAY[
        'encounter.write', 'appointment.manage', 'medication_dispense.write',
        'diagnostic_report.write', 'staff.manage'
      ]) AS permissions(permission)
      WHERE authz.has_permission(permission, p_facility_id) IS TRUE
    );
    IF cardinality(v_permissions) = 0 THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    v_staff_role := authz.current_role_at(p_facility_id);
    v_role := CASE
      WHEN v_staff_role IN ('doctor', 'clinician') THEN 'clinician'
      WHEN v_staff_role = 'nurse' THEN 'nurse'
      WHEN v_staff_role = 'pharmacist' THEN 'pharmacist'
      WHEN v_staff_role IN ('lab', 'lab_tech', 'lab_technician') THEN 'lab'
      WHEN v_staff_role IN ('admin', 'lab_admin', 'clinic_admin', 'hospital_admin', 'super_admin',
                            'facility_admin', 'front_desk', 'receptionist') THEN 'admin'
      WHEN 'medication_dispense.write' = ANY(v_permissions) THEN 'pharmacist'
      WHEN 'diagnostic_report.write' = ANY(v_permissions) THEN 'lab'
      WHEN 'encounter.write' = ANY(v_permissions) THEN 'clinician'
      ELSE 'admin'
    END;
  END IF;

  IF p_reply_to_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.care_messages parent
    WHERE parent.id = p_reply_to_id AND parent.facility_id = p_facility_id
      AND parent.patient_id = ANY(public.patient_ids(v_root))
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_body := btrim(p_body);
  IF v_body IS NULL OR char_length(v_body) NOT BETWEEN 2 AND 2000 OR v_body !~ '[^[:space:]]'
     OR p_category IS NULL OR p_category NOT IN (
       'general', 'follow_up', 'lab_question', 'medication', 'appointment'
     ) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  -- Each send gets its own time even when several replies are committed together.
  v_sent_at := clock_timestamp();
  INSERT INTO public.care_messages (
    patient_id, facility_id, sender_user_id, sender_role, category, body, reply_to_id,
    read_by_patient_at, read_by_facility_at, created_at
  ) VALUES (
    v_root, p_facility_id, v_uid, v_role, p_category, v_body, p_reply_to_id,
    CASE WHEN v_role = 'patient' THEN v_sent_at END,
    CASE WHEN v_role <> 'patient' THEN v_sent_at END, v_sent_at
  ) RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.api_send_care_message(uuid, uuid, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_send_care_message(uuid, uuid, text, text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_list_care_messages(
  p_patient_id uuid DEFAULT NULL, p_facility_id uuid DEFAULT NULL, p_limit integer DEFAULT 50
)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_self boolean;
  v_items jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_root := authz.wave6_patient_root(p_patient_id, v_uid);
  IF p_patient_id IS NULL AND v_root IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;
  v_self := authz.wave6_is_self(v_root, v_uid) IS TRUE;
  IF v_root IS NULL OR (NOT v_self AND (
    p_facility_id IS NULL OR authz.has_facility_access(p_facility_id) IS NOT TRUE
    OR authz.has_patient_access(v_root, 'encounters') IS NOT TRUE
  )) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Take the most recent page, then display it from oldest to newest.
  WITH recent AS (
    SELECT m.* FROM public.care_messages m
    WHERE m.patient_id = ANY(public.patient_ids(v_root))
      AND (p_facility_id IS NULL OR m.facility_id = p_facility_id)
    ORDER BY m.created_at DESC, m.id DESC
    LIMIT greatest(1, least(200, coalesce(p_limit, 50)))
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', m.id, 'patient_id', m.patient_id, 'facility_id', m.facility_id,
    'facility_name', f.name, 'sender_user_id', m.sender_user_id,
    'sender_name', CASE WHEN m.sender_role = 'patient' THEN
                     coalesce(nullif(btrim(concat_ws(' ', pat.given_name, pat.family_name)), ''),
                              nullif(btrim(prof.display_name), ''), 'Patient')
                   ELSE
                     coalesce(nullif(btrim(concat_ws(' ', pr.given_name, pr.family_name)), ''),
                              nullif(btrim(prof.display_name), ''), 'Clinic staff')
                   END,
    'sender_role', m.sender_role, 'category', m.category, 'body', m.body,
    'reply_to_id', m.reply_to_id, 'read_by_patient_at', m.read_by_patient_at,
    'read_by_facility_at', m.read_by_facility_at, 'is_mine', m.sender_user_id = v_uid,
    'created_at', m.created_at
  ) ORDER BY m.created_at, m.id), '[]'::jsonb)
  INTO v_items
  FROM recent m
  JOIN public.facilities f ON f.id = m.facility_id
  JOIN public.patients pat ON pat.id = m.patient_id
  LEFT JOIN public.practitioners pr ON pr.user_id = m.sender_user_id AND m.sender_role <> 'patient'
  LEFT JOIN public.profiles prof ON prof.id = m.sender_user_id;

  IF NOT v_self THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (v_uid, authz.current_role_at(p_facility_id), 'care_messages', NULL, 'READ',
            jsonb_build_object('op', 'list_care_messages', 'patient_id', v_root,
                               'facility_id', p_facility_id, 'returned', jsonb_array_length(v_items)));
  END IF;
  RETURN v_items;
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_care_messages(uuid, uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_care_messages(uuid, uuid, integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_mark_care_messages_read(p_patient_id uuid, p_facility_id uuid)
RETURNS integer
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_self boolean;
  v_count integer;
  v_read_at timestamptz;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_patient_id IS NULL OR p_facility_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_root := authz.wave6_patient_root(p_patient_id, v_uid);
  v_self := authz.wave6_is_self(v_root, v_uid) IS TRUE;
  IF v_root IS NULL OR (NOT v_self AND (
    authz.has_facility_access(p_facility_id) IS NOT TRUE
    OR authz.has_patient_access(v_root, 'encounters') IS NOT TRUE
  )) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_read_at := clock_timestamp();
  IF v_self THEN
    UPDATE public.care_messages SET read_by_patient_at = greatest(v_read_at, created_at)
    WHERE patient_id = ANY(public.patient_ids(v_root)) AND facility_id = p_facility_id
      AND sender_role <> 'patient' AND read_by_patient_at IS NULL;
  ELSE
    UPDATE public.care_messages SET read_by_facility_at = greatest(v_read_at, created_at)
    WHERE patient_id = ANY(public.patient_ids(v_root)) AND facility_id = p_facility_id
      AND sender_role = 'patient' AND read_by_facility_at IS NULL;
  END IF;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;
REVOKE ALL ON FUNCTION public.api_mark_care_messages_read(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_mark_care_messages_read(uuid, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_record_immunization(
  p_patient_id uuid, p_facility_id uuid, p_vaccine_code text, p_vaccine_name text,
  p_dose_number integer, p_administered_on date, p_lot_number text DEFAULT NULL,
  p_site text DEFAULT NULL, p_next_due_date date DEFAULT NULL, p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_patient_id IS NULL OR p_facility_id IS NULL
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR (authz.has_permission('encounter.write', p_facility_id) IS NOT TRUE
         AND authz.has_permission('staff.manage', p_facility_id) IS NOT TRUE) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_root := authz.wave6_patient_root(p_patient_id, v_uid);
  IF v_root IS NULL OR authz.has_patient_access(v_root, 'encounters') IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF nullif(btrim(p_vaccine_code), '') IS NULL OR nullif(btrim(p_vaccine_name), '') IS NULL
     OR p_dose_number IS NULL OR p_dose_number NOT BETWEEN 1 AND 10
     OR p_administered_on IS NULL OR NOT isfinite(p_administered_on)
     OR p_administered_on > CURRENT_DATE + 1
     OR (p_next_due_date IS NOT NULL AND (NOT isfinite(p_next_due_date) OR p_next_due_date < p_administered_on))
     OR (p_site IS NOT NULL AND p_site NOT IN ('left_deltoid','right_deltoid','left_thigh','right_thigh','oral','other')) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO public.patient_immunizations (
    patient_id, facility_id, recorded_by, vaccine_code, vaccine_name, dose_number,
    administered_on, lot_number, site, next_due_date, notes
  ) VALUES (
    v_root, p_facility_id, v_uid, btrim(p_vaccine_code), btrim(p_vaccine_name), p_dose_number,
    p_administered_on, nullif(btrim(p_lot_number), ''), p_site, p_next_due_date, nullif(btrim(p_notes), '')
  ) RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.api_record_immunization(uuid, uuid, text, text, integer, date, text, text, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_record_immunization(uuid, uuid, text, text, integer, date, text, text, date, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_list_patient_immunizations(p_patient_id uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_self boolean;
  v_proxy boolean;
  v_items jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_root := authz.wave6_patient_root(p_patient_id, v_uid);
  IF p_patient_id IS NULL AND v_root IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;
  v_self := authz.wave6_is_self(v_root, v_uid) IS TRUE;
  v_proxy := v_root IS NOT NULL AND authz.is_patient_proxy(v_root) IS TRUE;
  IF v_root IS NULL OR (NOT v_self AND NOT v_proxy AND authz.has_patient_access(v_root, 'encounters') IS NOT TRUE) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', i.id, 'patient_id', i.patient_id, 'facility_id', i.facility_id, 'facility_name', f.name,
    'recorded_by_name', coalesce(nullif(btrim(concat_ws(' ', pr.given_name, pr.family_name)), ''),
                                 nullif(btrim(prof.display_name), ''), 'Clinic staff'),
    'vaccine_code', i.vaccine_code, 'vaccine_name', i.vaccine_name, 'dose_number', i.dose_number,
    'administered_on', i.administered_on, 'lot_number', i.lot_number, 'site', i.site,
    'next_due_date', i.next_due_date, 'notes', i.notes, 'status', i.status,
    'is_due_soon', i.next_due_date IS NOT NULL AND i.next_due_date BETWEEN CURRENT_DATE AND CURRENT_DATE + 30,
    'is_overdue', i.next_due_date IS NOT NULL AND i.next_due_date < CURRENT_DATE,
    'created_at', i.created_at
  ) ORDER BY i.administered_on DESC, i.created_at DESC, i.id DESC), '[]'::jsonb)
  INTO v_items
  FROM public.patient_immunizations i
  JOIN public.facilities f ON f.id = i.facility_id
  LEFT JOIN public.practitioners pr ON pr.user_id = i.recorded_by
  LEFT JOIN public.profiles prof ON prof.id = i.recorded_by
  WHERE i.patient_id = ANY(public.patient_ids(v_root)) AND i.status = 'completed';

  IF NOT v_self THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (v_uid, authz.current_role_at(NULL::uuid), 'patient_immunizations', NULL, 'READ',
            jsonb_build_object('op', 'list_patient_immunizations', 'patient_id', v_root,
                               'proxy', v_proxy, 'returned', jsonb_array_length(v_items)));
  END IF;
  RETURN v_items;
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_patient_immunizations(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_patient_immunizations(uuid) TO authenticated;
