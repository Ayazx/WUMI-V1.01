-- Medical certificate registry. Issued attestations can be revoked through the RPC.
CREATE TABLE IF NOT EXISTS public.medical_certificates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  verification_code text NOT NULL UNIQUE CHECK (verification_code COLLATE "C" ~ '^WMC-[0-9A-HJKMNP-TV-Z]{8}$'),
  patient_id uuid NOT NULL REFERENCES public.patients(id),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  encounter_id uuid REFERENCES public.encounters(id),
  issued_by uuid NOT NULL REFERENCES auth.users(id),
  certificate_type text NOT NULL CHECK (certificate_type IN
    ('sick_leave','medical_fitness','discharge_summary','vaccination_certificate','referral_letter')),
  title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 4 AND 160),
  summary_text text NOT NULL CHECK (char_length(btrim(summary_text)) BETWEEN 10 AND 2000),
  clinical_notes text,
  valid_from date NOT NULL,
  valid_until date CHECK (valid_until IS NULL OR valid_until >= valid_from),
  status text NOT NULL DEFAULT 'issued' CHECK (status IN ('issued','revoked')),
  issued_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz,
  revoked_by uuid REFERENCES auth.users(id),
  revocation_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT medical_certificates_revocation_shape CHECK (
    (status = 'issued' AND revoked_at IS NULL AND revoked_by IS NULL AND revocation_reason IS NULL)
    OR (status = 'revoked' AND revoked_at IS NOT NULL AND revoked_by IS NOT NULL
        AND revocation_reason IS NOT NULL AND char_length(btrim(revocation_reason)) >= 10)
  )
);
CREATE INDEX IF NOT EXISTS medical_certificates_patient_issued_idx
  ON public.medical_certificates (patient_id, issued_at DESC, id DESC) INCLUDE (facility_id);
CREATE INDEX IF NOT EXISTS medical_certificates_facility_status_issued_idx
  ON public.medical_certificates (facility_id, status, issued_at DESC) INCLUDE (patient_id);

ALTER TABLE public.medical_certificates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.medical_certificates FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.medical_certificates FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.medical_certificates TO authenticated;
DROP POLICY IF EXISTS p_medical_certificates_select ON public.medical_certificates;
CREATE POLICY p_medical_certificates_select ON public.medical_certificates FOR SELECT TO authenticated
USING (
  (SELECT authz.is_active((SELECT auth.uid()))) AND (
    (SELECT authz.is_patient_self(medical_certificates.patient_id))
    OR (SELECT authz.has_facility_access(medical_certificates.facility_id))
  )
);
DROP TRIGGER IF EXISTS medical_certificates_audit ON public.medical_certificates;
CREATE TRIGGER medical_certificates_audit AFTER INSERT OR UPDATE OR DELETE ON public.medical_certificates
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
DROP TRIGGER IF EXISTS rate_limit_write ON public.medical_certificates;
CREATE TRIGGER rate_limit_write BEFORE INSERT OR UPDATE ON public.medical_certificates
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- The chart and revoke RPCs share this projection. The verifier builds its own allowlist.
CREATE OR REPLACE FUNCTION authz.medical_certificate_json(c public.medical_certificates)
RETURNS jsonb LANGUAGE sql STABLE STRICT SECURITY INVOKER SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'id', c.id, 'verification_code', c.verification_code, 'patient_id', c.patient_id,
    'facility_id', c.facility_id, 'facility_name', f.name, 'encounter_id', c.encounter_id,
    'issued_by_name', coalesce(nullif(btrim(concat_ws(' ', p.given_name, p.family_name)), ''),
                               nullif(btrim(u.display_name), ''), 'Clinician'),
    'certificate_type', c.certificate_type, 'title', c.title, 'summary_text', c.summary_text,
    'clinical_notes', c.clinical_notes, 'valid_from', c.valid_from, 'valid_until', c.valid_until,
    'status', c.status, 'issued_at', c.issued_at, 'revoked_at', c.revoked_at,
    'revocation_reason', c.revocation_reason,
    'is_expired', c.valid_until IS NOT NULL AND c.valid_until < CURRENT_DATE
  )
  FROM public.facilities f
  LEFT JOIN public.practitioners p ON p.user_id = c.issued_by
  LEFT JOIN public.profiles u ON u.id = c.issued_by
  WHERE f.id = c.facility_id;
$$;
REVOKE ALL ON FUNCTION authz.medical_certificate_json(public.medical_certificates) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_issue_medical_certificate(
  p_patient_id uuid, p_facility_id uuid, p_certificate_type text, p_title text,
  p_summary_text text, p_valid_from date, p_valid_until date DEFAULT NULL,
  p_encounter_id uuid DEFAULT NULL, p_clinical_notes text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_random bytea;
  v_code text;
  v_issued_at timestamptz;
  v_result jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_facility_id IS NULL
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR authz.has_permission('encounter.write', p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;
  SELECT public.patient_root(p.id) INTO v_root FROM public.patients p WHERE p.id = p_patient_id;
  IF v_root IS NULL OR authz.has_patient_access(v_root, 'encounters') IS NOT TRUE
     OR NOT EXISTS (SELECT 1 FROM public.facilities f WHERE f.id = p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;
  IF p_encounter_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.encounters e
    WHERE e.id = p_encounter_id AND e.organization_id = p_facility_id
      AND e.patient_id = ANY(public.patient_ids(v_root)) AND e.status <> 'entered-in-error'
  ) THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;
  IF p_certificate_type IS NULL OR p_certificate_type NOT IN
       ('sick_leave','medical_fitness','discharge_summary','vaccination_certificate','referral_letter')
     OR p_title IS NULL OR char_length(btrim(p_title)) NOT BETWEEN 4 AND 160
     OR p_summary_text IS NULL OR char_length(btrim(p_summary_text)) NOT BETWEEN 10 AND 2000
     OR p_valid_from IS NULL OR NOT isfinite(p_valid_from)
     OR (p_valid_until IS NOT NULL AND (NOT isfinite(p_valid_until) OR p_valid_until < p_valid_from)) THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;

  -- Eight unbiased Crockford digits carry 40 random bits. The unique index arbitrates concurrent inserts.
  FOR attempt IN 1..8 LOOP
    v_random := extensions.gen_random_bytes(8);
    SELECT 'WMC-' || string_agg(substr('0123456789ABCDEFGHJKMNPQRSTVWXYZ',
      1 + get_byte(v_random, i) % 32, 1), '' ORDER BY i)
      INTO v_code FROM generate_series(0, 7) AS bytes(i);
    v_issued_at := clock_timestamp();
    INSERT INTO public.medical_certificates (
      verification_code, patient_id, facility_id, encounter_id, issued_by, certificate_type,
      title, summary_text, clinical_notes, valid_from, valid_until, issued_at, created_at, updated_at
    ) VALUES (
      v_code, v_root, p_facility_id, p_encounter_id, v_uid, p_certificate_type,
      btrim(p_title), btrim(p_summary_text), nullif(btrim(p_clinical_notes), ''), p_valid_from, p_valid_until,
      v_issued_at, v_issued_at, v_issued_at
    ) ON CONFLICT (verification_code) DO NOTHING
    RETURNING jsonb_build_object('id', id, 'verification_code', verification_code,
                                 'status', status, 'issued_at', issued_at) INTO v_result;
    IF FOUND THEN RETURN v_result; END IF;
  END LOOP;
  RAISE EXCEPTION 'verification_code_unavailable';
END;
$$;
REVOKE ALL ON FUNCTION public.api_issue_medical_certificate(uuid,uuid,text,text,text,date,date,uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_issue_medical_certificate(uuid,uuid,text,text,text,date,date,uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_list_patient_certificates(
  p_patient_id uuid DEFAULT NULL, p_facility_id uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_self boolean;
  v_items jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF p_patient_id IS NULL THEN
    SELECT public.patient_root(p.id) INTO v_root FROM public.patients p
    WHERE p.user_id = v_uid AND p.merged_into IS NULL ORDER BY p.id LIMIT 1;
    IF v_root IS NULL THEN RETURN '[]'::jsonb; END IF;
  ELSE
    SELECT public.patient_root(p.id) INTO v_root FROM public.patients p WHERE p.id = p_patient_id;
  END IF;
  v_self := v_root IS NOT NULL AND authz.is_patient_self(v_root) IS TRUE;
  IF v_root IS NULL OR (NOT v_self AND (
    authz.has_patient_access(v_root, 'encounters') IS NOT TRUE
    OR (p_facility_id IS NOT NULL AND authz.has_facility_access(p_facility_id) IS NOT TRUE)
  )) THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;
  SELECT coalesce(jsonb_agg(authz.medical_certificate_json(c) ORDER BY c.issued_at DESC, c.id DESC), '[]'::jsonb)
    INTO v_items FROM public.medical_certificates c
   WHERE c.patient_id = ANY(public.patient_ids(v_root))
     AND (p_facility_id IS NULL OR c.facility_id = p_facility_id)
     AND (v_self OR authz.has_facility_access(c.facility_id));
  IF NOT v_self THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (v_uid, authz.current_role_at(p_facility_id), 'medical_certificates', NULL, 'READ',
            jsonb_build_object('op','list_patient_certificates','patient_id',v_root,
                               'facility_id',p_facility_id,'returned',jsonb_array_length(v_items)));
  END IF;
  RETURN v_items;
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_patient_certificates(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_patient_certificates(uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_revoke_medical_certificate(
  p_certificate_id uuid, p_facility_id uuid, p_revocation_reason text
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_cert public.medical_certificates;
  v_time timestamptz;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_facility_id IS NULL
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR (authz.has_permission('encounter.write', p_facility_id) IS NOT TRUE
         AND authz.has_permission('staff.manage', p_facility_id) IS NOT TRUE) THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;
  SELECT c.* INTO v_cert FROM public.medical_certificates c
   WHERE c.id = p_certificate_id AND c.facility_id = p_facility_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF v_cert.status = 'revoked' THEN RAISE EXCEPTION 'invalid_state'; END IF;
  IF p_revocation_reason IS NULL OR char_length(btrim(p_revocation_reason)) < 10 THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;
  v_time := clock_timestamp();
  UPDATE public.medical_certificates SET status = 'revoked', revoked_at = v_time,
         revoked_by = v_uid, revocation_reason = btrim(p_revocation_reason), updated_at = v_time
   WHERE id = v_cert.id RETURNING * INTO v_cert;
  RETURN authz.medical_certificate_json(v_cert);
END;
$$;
REVOKE ALL ON FUNCTION public.api_revoke_medical_certificate(uuid,uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_revoke_medical_certificate(uuid,uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_verify_medical_certificate(p_verification_code text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_result jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_read', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;
  SELECT jsonb_build_object(
    'found', true, 'valid', c.status = 'issued' AND (c.valid_until IS NULL OR c.valid_until >= CURRENT_DATE),
    'verification_code', c.verification_code, 'status', c.status, 'certificate_type', c.certificate_type,
    'facility_name', f.name, 'issued_at', c.issued_at, 'valid_from', c.valid_from, 'valid_until', c.valid_until,
    'is_expired', c.valid_until IS NOT NULL AND c.valid_until < CURRENT_DATE
  ) INTO v_result
  FROM public.medical_certificates c JOIN public.facilities f ON f.id = c.facility_id
  WHERE c.verification_code = upper(btrim(p_verification_code, E' \t\r\n\f\013'));
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(NULL::uuid), 'medical_certificates', NULL, 'READ',
          jsonb_build_object('op','verify_medical_certificate'));
  RETURN coalesce(v_result, '{"found":false,"valid":false}'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.api_verify_medical_certificate(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_verify_medical_certificate(text) TO authenticated;
