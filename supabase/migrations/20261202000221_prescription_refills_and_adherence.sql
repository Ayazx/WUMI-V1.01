BEGIN;

CREATE TABLE IF NOT EXISTS public.prescription_refill_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  medication_request_id uuid NOT NULL REFERENCES public.medication_requests(id) ON DELETE CASCADE,
  patient_id uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE RESTRICT,
  requested_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  status text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested','approved','declined','cancelled')),
  patient_note_cipher bytea,
  reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  decision_note_cipher bytea,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_prescription_refill_open_uq
  ON public.prescription_refill_requests(medication_request_id) WHERE status = 'requested';
CREATE INDEX IF NOT EXISTS idx_refill_patient_created ON public.prescription_refill_requests(patient_id,created_at DESC);
CREATE INDEX IF NOT EXISTS idx_refill_facility_status ON public.prescription_refill_requests(facility_id,status,created_at DESC);

CREATE TABLE IF NOT EXISTS public.medication_adherence_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  medication_request_id uuid NOT NULL REFERENCES public.medication_requests(id) ON DELETE CASCADE,
  patient_id uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  logged_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  status text NOT NULL CHECK (status IN ('taken','skipped','delayed')),
  taken_at timestamptz NOT NULL DEFAULT now(),
  note_cipher bytea,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_adherence_patient_taken ON public.medication_adherence_logs(patient_id,taken_at DESC);
CREATE INDEX IF NOT EXISTS idx_adherence_rx_taken ON public.medication_adherence_logs(medication_request_id,taken_at DESC);

ALTER TABLE public.prescription_refill_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.prescription_refill_requests FORCE ROW LEVEL SECURITY;
ALTER TABLE public.medication_adherence_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.medication_adherence_logs FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.prescription_refill_requests, public.medication_adherence_logs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.prescription_refill_requests, public.medication_adherence_logs TO authenticated;

CREATE OR REPLACE TRIGGER prescription_refill_requests_audit AFTER INSERT OR UPDATE OR DELETE
  ON public.prescription_refill_requests FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
CREATE OR REPLACE TRIGGER rate_limit_write BEFORE INSERT OR UPDATE OR DELETE
  ON public.prescription_refill_requests FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();
CREATE OR REPLACE TRIGGER medication_adherence_logs_audit AFTER INSERT OR UPDATE OR DELETE
  ON public.medication_adherence_logs FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
CREATE OR REPLACE TRIGGER rate_limit_write BEFORE INSERT OR UPDATE OR DELETE
  ON public.medication_adherence_logs FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- Bind encrypted notes to this row and column using the installed Wumi crypto trigger.
CREATE OR REPLACE TRIGGER bind_patient_note BEFORE INSERT OR UPDATE
  ON public.prescription_refill_requests FOR EACH ROW EXECUTE FUNCTION authz.bind_row_cipher('patient_note_cipher');
CREATE OR REPLACE TRIGGER bind_decision_note BEFORE INSERT OR UPDATE
  ON public.prescription_refill_requests FOR EACH ROW EXECUTE FUNCTION authz.bind_row_cipher('decision_note_cipher');
CREATE OR REPLACE TRIGGER bind_adherence_note BEFORE INSERT OR UPDATE
  ON public.medication_adherence_logs FOR EACH ROW EXECUTE FUNCTION authz.bind_row_cipher('note_cipher');

CREATE OR REPLACE FUNCTION authz.wave9_facility_role(p_facility uuid, p_review boolean)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.facility_memberships m
    WHERE m.facility_id = p_facility AND m.user_id = (SELECT auth.uid())
      AND m.valid_from <= now() AND (m.valid_until IS NULL OR m.valid_until > now())
      AND (m.role IN ('doctor','pharmacist')
           OR (NOT p_review AND m.role IN ('nurse','clinic_admin','hospital_admin')))
  );
$$;
REVOKE ALL ON FUNCTION authz.wave9_facility_role(uuid,boolean) FROM PUBLIC, anon, authenticated;

-- Policies bind this predicate at creation. It can inspect membership and
-- prescription ownership without granting clients access to those tables.
CREATE OR REPLACE FUNCTION authz.wave9_row_readable(p_patient uuid, p_facility uuid, p_rx uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_root uuid;
  v_facility uuid := p_facility;
BEGIN
  IF authz.is_active((SELECT auth.uid())) IS NOT TRUE THEN RETURN false; END IF;
  v_root := public.patient_root(p_patient);
  IF v_root IS NULL THEN RETURN false; END IF;
  IF authz.is_patient_self(v_root) OR authz.is_patient_proxy(v_root) THEN RETURN true; END IF;
  IF v_facility IS NULL THEN
    SELECT m.organization_id INTO v_facility FROM public.medication_requests m
    WHERE m.id = p_rx AND public.patient_root(m.patient_id) = v_root;
  END IF;
  RETURN authz.wave9_facility_role(v_facility,false);
END;
$$;
REVOKE ALL ON FUNCTION authz.wave9_row_readable(uuid,uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.wave9_row_readable(uuid,uuid,uuid) TO authenticated;

DROP POLICY IF EXISTS refill_read ON public.prescription_refill_requests;
CREATE POLICY refill_read ON public.prescription_refill_requests FOR SELECT TO authenticated
  USING (authz.wave9_row_readable(patient_id,facility_id,NULL));
DROP POLICY IF EXISTS adherence_read ON public.medication_adherence_logs;
CREATE POLICY adherence_read ON public.medication_adherence_logs FOR SELECT TO authenticated
  USING (authz.wave9_row_readable(patient_id,NULL,medication_request_id));

-- Only an authorized RPC can call this formatter and decrypt notes.
CREATE OR REPLACE FUNCTION authz.wave9_refill_json(p_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT jsonb_build_object(
    'id', r.id, 'medication_request_id', r.medication_request_id, 'patient_id', p.id,
    'patient_name', btrim(concat_ws(' ',p.given_name,p.family_name)),
    'facility_id', r.facility_id, 'facility_name', f.name, 'medication_name', m.medication_code_display,
    'dose_summary', nullif(concat_ws(' · ',
      nullif(concat_ws(' ',trim_scale(m.dose_quantity::numeric),nullif(btrim(m.dose_unit),'')),''),
      nullif(btrim(m.frequency),'')),''),
    'refills_allowed', CASE WHEN m.id IS NOT NULL THEN coalesce(m.refills_allowed,0) END,
    'status', r.status,
    'patient_note', CASE WHEN r.patient_note_cipher IS NOT NULL THEN authz.decrypt_phi(r.patient_note_cipher) END,
    'decision_note', CASE WHEN r.decision_note_cipher IS NOT NULL THEN authz.decrypt_phi(r.decision_note_cipher) END,
    'requested_by', r.requested_by,
    'requested_by_name', coalesce(nullif(btrim(requester.display_name),''),
      CASE WHEN r.requested_by = p.user_id THEN btrim(concat_ws(' ',p.given_name,p.family_name)) ELSE 'Caregiver' END),
    'reviewed_by', r.reviewed_by,
    'reviewed_by_name', CASE WHEN r.reviewed_by IS NOT NULL THEN coalesce(nullif(btrim(reviewer.display_name),''),'Clinician') END,
    'reviewed_at', r.reviewed_at, 'created_at', r.created_at, 'updated_at', r.updated_at
  )
  FROM public.prescription_refill_requests r
  JOIN public.patients p ON p.id = public.patient_root(r.patient_id)
  JOIN public.facilities f ON f.id = r.facility_id
  LEFT JOIN public.medication_requests m ON m.id = r.medication_request_id
    AND m.organization_id = r.facility_id AND public.patient_root(m.patient_id) = p.id
  LEFT JOIN public.profiles requester ON requester.id = r.requested_by
  LEFT JOIN public.profiles reviewer ON reviewer.id = r.reviewed_by
  WHERE r.id = p_id;
$$;
REVOKE ALL ON FUNCTION authz.wave9_refill_json(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_list_prescription_refills(
  p_patient_id uuid DEFAULT NULL, p_facility_id uuid DEFAULT NULL, p_status text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_family uuid[];
  v_items jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_read',600,3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF p_facility_id IS NOT NULL AND NOT authz.wave9_facility_role(p_facility_id,false) THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;

  IF p_patient_id IS NOT NULL OR p_facility_id IS NULL THEN
    IF p_patient_id IS NULL THEN
      SELECT public.patient_root(p.id) INTO v_root FROM public.patients p
      WHERE p.user_id = v_uid AND p.merged_into IS NULL ORDER BY p.created_at,p.id LIMIT 1;
    ELSE
      SELECT public.patient_root(p.id) INTO v_root FROM public.patients p WHERE p.id = p_patient_id;
    END IF;
    IF v_root IS NULL THEN RAISE EXCEPTION 'not_authorized'; END IF;
    v_family := public.patient_ids(v_root);
    IF p_facility_id IS NULL THEN
      IF authz.is_patient_self(v_root) IS NOT TRUE AND authz.is_patient_proxy(v_root) IS NOT TRUE THEN
        RAISE EXCEPTION 'not_authorized';
      END IF;
    ELSIF NOT EXISTS (SELECT 1 FROM public.prescription_refill_requests r
                      WHERE r.facility_id = p_facility_id AND r.patient_id = ANY(v_family))
      AND NOT EXISTS (SELECT 1 FROM public.medication_requests m
                      WHERE m.organization_id = p_facility_id AND m.patient_id = ANY(v_family))
      AND NOT EXISTS (SELECT 1 FROM public.encounters e WHERE e.organization_id = p_facility_id
                      AND e.patient_id = ANY(v_family) AND e.status <> 'entered-in-error') THEN
      RAISE EXCEPTION 'not_authorized';
    END IF;
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('requested','approved','declined','cancelled') THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;
  SELECT coalesce(jsonb_agg(authz.wave9_refill_json(r.id)
    ORDER BY (r.status = 'requested') DESC,r.created_at DESC,r.id), '[]'::jsonb)
  INTO v_items FROM public.prescription_refill_requests r
  WHERE (p_facility_id IS NULL OR r.facility_id = p_facility_id)
    AND (v_root IS NULL OR r.patient_id = ANY(v_family))
    AND (p_status IS NULL OR r.status = p_status);

  -- One READ per external chart. A specific authorized chart is audited even
  -- when its status filter matches no requests.
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  SELECT v_uid,authz.current_role_at(p_facility_id),'patients',read_chart.id,'READ',
         jsonb_build_object('op','list_prescription_refills','facility_id',p_facility_id)
  FROM (
    SELECT v_root AS id WHERE v_root IS NOT NULL
    UNION
    SELECT d.patient_id FROM jsonb_to_recordset(v_items) AS d(patient_id uuid) WHERE v_root IS NULL
  ) read_chart
  WHERE authz.is_patient_self(read_chart.id) IS NOT TRUE;
  RETURN v_items;
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_prescription_refills(uuid,uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_prescription_refills(uuid,uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_request_prescription_refill(
  p_medication_request_id uuid, p_patient_note text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_facility uuid;
  v_status text;
  v_note text;
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;

  SELECT public.patient_root(m.patient_id), m.organization_id, m.status
    INTO v_root, v_facility, v_status
    FROM public.medication_requests AS m
   WHERE m.id = p_medication_request_id
     AND (authz.is_patient_self(public.patient_root(m.patient_id))
          OR authz.is_patient_proxy(public.patient_root(m.patient_id)))
   FOR SHARE OF m;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF v_status IS DISTINCT FROM 'active' OR v_facility IS NULL THEN RAISE EXCEPTION 'invalid_state'; END IF;
  v_note := NULLIF(regexp_replace(p_patient_note, '^[[:space:]]+|[[:space:]]+$', '', 'g'), '');
  IF char_length(v_note) > 500 THEN RAISE EXCEPTION 'invalid_argument'; END IF;

  INSERT INTO public.prescription_refill_requests
    (medication_request_id, patient_id, facility_id, requested_by, patient_note_cipher)
  VALUES (p_medication_request_id, v_root, v_facility, v_uid,
          CASE WHEN v_note IS NOT NULL THEN authz.encrypt_phi(v_note) END)
  ON CONFLICT (medication_request_id) WHERE status = 'requested' DO NOTHING
  RETURNING id INTO v_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'already_requested'; END IF;
  RETURN authz.wave9_refill_json(v_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_review_prescription_refill(
  p_refill_request_id uuid, p_facility_id uuid, p_decision text, p_decision_note text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_rx uuid;
  v_root uuid;
  v_status text;
  v_note text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_facility_id IS NULL
     OR authz.wave9_facility_role(p_facility_id, true) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;

  SELECT r.medication_request_id INTO v_rx
    FROM public.prescription_refill_requests AS r
   WHERE r.id = p_refill_request_id AND r.facility_id = p_facility_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  -- Match the filing order (prescription before refill) when updating both rows.
  IF p_decision = 'approved' THEN
    PERFORM 1 FROM public.medication_requests WHERE id = v_rx FOR NO KEY UPDATE;
  END IF;
  SELECT public.patient_root(r.patient_id), r.status INTO v_root, v_status
    FROM public.prescription_refill_requests AS r
   WHERE r.id = p_refill_request_id AND r.facility_id = p_facility_id AND r.medication_request_id = v_rx
   FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF v_status <> 'requested' THEN RAISE EXCEPTION 'invalid_state'; END IF;
  v_note := NULLIF(regexp_replace(p_decision_note, '^[[:space:]]+|[[:space:]]+$', '', 'g'), '');
  IF p_decision IS NULL OR p_decision NOT IN ('approved','declined')
     OR char_length(v_note) > 500 OR (p_decision = 'declined' AND coalesce(char_length(v_note), 0) < 5) THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;

  IF p_decision = 'approved' THEN
    UPDATE public.medication_requests AS m
       SET refills_allowed = coalesce(m.refills_allowed, 0) + 1
     WHERE m.id = v_rx AND m.status = 'active' AND m.organization_id = p_facility_id
       AND public.patient_root(m.patient_id) = v_root;
    IF NOT FOUND THEN RAISE EXCEPTION 'invalid_state'; END IF;
  END IF;
  UPDATE public.prescription_refill_requests
     SET status = p_decision, reviewed_by = v_uid, reviewed_at = now(), updated_at = now(),
         decision_note_cipher = CASE WHEN v_note IS NOT NULL THEN authz.encrypt_phi(v_note) END
   WHERE id = p_refill_request_id;
  RETURN authz.wave9_refill_json(p_refill_request_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_cancel_prescription_refill(p_refill_request_id uuid)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_request public.prescription_refill_requests%ROWTYPE;
  v_root uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;
  SELECT r.* INTO v_request
    FROM public.prescription_refill_requests AS r
   WHERE r.id = p_refill_request_id
     AND (r.requested_by = v_uid OR authz.is_patient_self(public.patient_root(r.patient_id))
          OR authz.is_patient_proxy(public.patient_root(r.patient_id)))
   FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF v_request.status <> 'requested' THEN RAISE EXCEPTION 'invalid_state'; END IF;
  UPDATE public.prescription_refill_requests
     SET status = 'cancelled', updated_at = now()
   WHERE id = v_request.id RETURNING * INTO v_request;

  v_root := public.patient_root(v_request.patient_id);
  IF authz.is_patient_self(v_root) OR authz.is_patient_proxy(v_root) THEN
    RETURN authz.wave9_refill_json(v_request.id);
  END IF;
  -- A former proxy may withdraw their own request. Show the receipt without reopening the chart.
  RETURN jsonb_build_object(
    'id', v_request.id, 'medication_request_id', v_request.medication_request_id,
    'patient_id', v_request.patient_id, 'patient_name', NULL,
    'facility_id', v_request.facility_id, 'facility_name', NULL, 'medication_name', NULL, 'dose_summary', NULL,
    'refills_allowed', NULL, 'status', v_request.status, 'patient_note', NULL, 'decision_note', NULL,
    'requested_by', v_uid, 'requested_by_name', NULL, 'reviewed_by', NULL, 'reviewed_by_name', NULL,
    'reviewed_at', NULL, 'created_at', v_request.created_at, 'updated_at', v_request.updated_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_request_prescription_refill(uuid,text),
  public.api_review_prescription_refill(uuid,uuid,text,text), public.api_cancel_prescription_refill(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_request_prescription_refill(uuid,text),
  public.api_review_prescription_refill(uuid,uuid,text,text), public.api_cancel_prescription_refill(uuid)
  TO authenticated;

CREATE OR REPLACE FUNCTION public.api_log_medication_adherence(
  p_medication_request_id uuid,
  p_status text,
  p_taken_at timestamptz DEFAULT now(),
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_rx_status text;
  v_note text;
  v_log public.medication_adherence_logs;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;

  -- Lock an authorized prescription so its status cannot change during this write.
  SELECT chart.root_id, mr.status INTO v_root, v_rx_status
  FROM public.medication_requests mr
  CROSS JOIN LATERAL (SELECT public.patient_root(mr.patient_id) AS root_id) chart
  WHERE mr.id = p_medication_request_id AND chart.root_id IS NOT NULL
    AND (authz.is_patient_self(chart.root_id) OR authz.is_patient_proxy(chart.root_id))
  FOR SHARE OF mr;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF v_rx_status IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'invalid_state'; END IF;

  v_note := nullif(btrim(p_note, E' \t\r\n\f\013'), '');
  IF p_status IS NULL OR p_status NOT IN ('taken', 'skipped', 'delayed')
     OR p_taken_at IS NULL OR p_taken_at NOT BETWEEN now() - interval '90 days' AND now() + interval '1 day'
     OR char_length(v_note) > 300 THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;

  INSERT INTO public.medication_adherence_logs
    (medication_request_id, patient_id, logged_by, status, taken_at, note_cipher)
  VALUES
    (p_medication_request_id, v_root, v_uid, p_status, p_taken_at,
     CASE WHEN v_note IS NOT NULL THEN authz.encrypt_phi(v_note) END)
  RETURNING * INTO v_log;

  RETURN jsonb_build_object(
    'id', v_log.id, 'medication_request_id', v_log.medication_request_id,
    'patient_id', v_log.patient_id, 'status', v_log.status, 'taken_at', v_log.taken_at,
    'note', v_note, 'created_at', v_log.created_at
  );
END;
$$;
REVOKE ALL ON FUNCTION public.api_log_medication_adherence(uuid, text, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_log_medication_adherence(uuid, text, timestamptz, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_get_medication_adherence_summary(
  p_patient_id uuid DEFAULT NULL, p_days integer DEFAULT 30
)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_chart_ids uuid[];
  v_is_self boolean;
  v_days integer := least(greatest(coalesce(p_days, 30), 7), 90);
  v_now timestamptz := now();
  v_today date := (v_now AT TIME ZONE 'UTC')::date;
  v_result jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;

  IF p_patient_id IS NULL THEN
    SELECT public.patient_root(p.id) INTO v_root FROM public.patients p
    WHERE p.user_id = v_uid AND p.merged_into IS NULL ORDER BY p.created_at,p.id LIMIT 1;
  ELSE
    SELECT public.patient_root(p.id) INTO v_root FROM public.patients p WHERE p.id = p_patient_id;
  END IF;
  IF v_root IS NULL THEN RAISE EXCEPTION 'not_authorized'; END IF;
  v_is_self := authz.is_patient_self(v_root) IS TRUE;
  IF NOT v_is_self AND authz.is_patient_proxy(v_root) IS NOT TRUE
     AND authz.has_patient_access(v_root, NULL) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;
  v_chart_ids := public.patient_ids(v_root);

  WITH medications AS (
    SELECT mr.id, mr.status, mr.medication_code_display AS medication_name
    FROM public.medication_requests mr WHERE mr.patient_id = ANY(v_chart_ids)
  ), window_logs AS (
    SELECT l.id, l.medication_request_id, m.medication_name, l.status, l.taken_at,
           l.created_at, l.note_cipher, (l.taken_at AT TIME ZONE 'UTC')::date AS log_day
    FROM public.medication_adherence_logs l JOIN medications m ON m.id = l.medication_request_id
    WHERE l.patient_id = ANY(v_chart_ids)
      AND l.taken_at >= ((v_today - (v_days - 1))::timestamp AT TIME ZONE 'UTC')
      AND l.taken_at <= v_now
  ), totals AS (
    SELECT count(*) AS total_logs, count(*) FILTER (WHERE status = 'taken') AS taken_count,
           count(*) FILTER (WHERE status = 'skipped') AS skipped_count,
           count(*) FILTER (WHERE status = 'delayed') AS delayed_count
    FROM window_logs
  ), daily AS (
    SELECT log_day, bool_or(status = 'taken') AND NOT bool_or(status = 'skipped') AS adherent
    FROM window_logs GROUP BY log_day
  ), anchor AS (
    SELECT CASE WHEN EXISTS (SELECT 1 FROM daily WHERE log_day = v_today)
                THEN v_today ELSE v_today - 1 END AS last_day
  ), streak AS (
    -- The first missing or non-adherent UTC day ends the streak.
    SELECT coalesce(min(days.ago) FILTER (WHERE daily.adherent IS NOT TRUE), v_days) AS length
    FROM anchor CROSS JOIN generate_series(0, v_days - 1) AS days(ago)
    LEFT JOIN daily ON daily.log_day = anchor.last_day - days.ago
  ), by_medication AS (
    SELECT m.id AS medication_request_id, m.medication_name, count(l.id) AS total_logs,
           count(*) FILTER (WHERE l.status = 'taken') AS taken_count,
           count(*) FILTER (WHERE l.status = 'skipped') AS skipped_count,
           count(*) FILTER (WHERE l.status = 'delayed') AS delayed_count,
           max(l.taken_at) AS last_logged_at,
           (array_agg(l.status ORDER BY l.taken_at DESC, l.created_at DESC, l.id DESC))[1] AS last_status
    FROM medications m LEFT JOIN window_logs l ON l.medication_request_id = m.id
    WHERE m.status = 'active' OR l.id IS NOT NULL
    GROUP BY m.id, m.medication_name
  )
  SELECT jsonb_build_object(
    'patient_id', v_root, 'window_days', v_days, 'total_logs', t.total_logs,
    'taken_count', t.taken_count, 'skipped_count', t.skipped_count, 'delayed_count', t.delayed_count,
    'adherence_rate_pct', coalesce(round(100::numeric * t.taken_count / nullif(t.total_logs, 0))::int, 0),
    'current_streak_days', streak.length,
    'per_medication', coalesce((
      SELECT jsonb_agg(to_jsonb(b) || jsonb_build_object(
        'adherence_rate_pct', coalesce(round(100::numeric * b.taken_count / nullif(b.total_logs, 0))::int, 0)
      ) ORDER BY b.medication_name, b.medication_request_id) FROM by_medication b
    ), '[]'::jsonb),
    'recent_logs', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', l.id, 'medication_request_id', l.medication_request_id, 'medication_name', l.medication_name,
        'status', l.status, 'taken_at', l.taken_at,
        'note', CASE WHEN l.note_cipher IS NOT NULL THEN authz.decrypt_phi(l.note_cipher) END
      ) ORDER BY l.taken_at DESC, l.created_at DESC, l.id DESC) FROM window_logs l
    ), '[]'::jsonb)
  ) INTO v_result
  FROM totals t CROSS JOIN streak;

  IF NOT v_is_self THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (v_uid, authz.current_role_at(NULL::uuid), 'patients', v_root, 'READ',
            jsonb_build_object('op', 'get_medication_adherence_summary', 'window_days', v_days));
  END IF;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.api_get_medication_adherence_summary(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_medication_adherence_summary(uuid, integer) TO authenticated;

COMMIT;
