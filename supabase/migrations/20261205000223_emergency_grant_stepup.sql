-- Keep password re-entry and the emergency grant in one transaction for scoped
-- clients. The prior verifier/grant pair retains a single-use, one-minute proof
-- tied to its authenticated session and remains usable at a single facility.
CREATE TABLE authz.break_glass_stepup_receipts (
  actor_uid uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  session_key text NOT NULL,
  expires_at timestamptz NOT NULL,
  PRIMARY KEY (actor_uid, session_key)
);
CREATE INDEX break_glass_stepup_expiry ON authz.break_glass_stepup_receipts(expires_at);
ALTER TABLE authz.break_glass_stepup_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE authz.break_glass_stepup_receipts FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.api_verify_password(p_password text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_session text := NULLIF(auth.jwt() ->> 'session_id', '');
  v_allowed boolean;
BEGIN
  PERFORM authz.rate_limit('auth_stepup', 60, 3600);
  v_allowed := public.api_verify_password_unbudgeted(p_password);
  -- Internal verification for another clinical action does not mint emergency proof.
  IF v_uid IS NULL OR v_session IS NULL
      OR current_setting('request.path', true) IS DISTINCT FROM '/rpc/api_verify_password' THEN
    RETURN v_allowed;
  END IF;
  DELETE FROM authz.break_glass_stepup_receipts
   WHERE expires_at <= clock_timestamp() OR (actor_uid = v_uid AND session_key = v_session);
  IF v_allowed THEN
    INSERT INTO authz.break_glass_stepup_receipts (actor_uid, session_key, expires_at)
    VALUES (v_uid, v_session, clock_timestamp() + interval '1 minute')
    ON CONFLICT (actor_uid, session_key) DO UPDATE SET expires_at = EXCLUDED.expires_at;
  END IF;
  RETURN v_allowed;
END;
$$;

CREATE OR REPLACE FUNCTION public.api_break_glass_access(
  p_patient_id  uuid,
  p_reason      text,
  p_reason_code text,
  p_organization_id uuid,
  p_stepup_password text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid             uuid;
  v_facility_id     uuid;
  v_recent_count    int;
  v_grant_id        uuid;
  v_expires_at      timestamptz;
  v_patient_user_id uuid;
  v_basis_before    boolean;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NULL THEN
    -- Legacy callers carry no facility. Only one distinct live membership can resolve.
    SELECT (array_agg(DISTINCT fm.facility_id))[1] INTO v_facility_id
    FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid AND fm.facility_id IS NOT NULL
      AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
    HAVING count(DISTINCT fm.facility_id) = 1;
  ELSE
    v_facility_id := p_organization_id;
  END IF;
  IF v_facility_id IS NULL OR authz.has_facility_access(v_facility_id) IS NOT TRUE
     OR authz.has_permission('break_glass.access', v_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The clinical justification is mandatory and must say something.
  IF p_reason IS NULL OR length(btrim(p_reason)) < 10 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;
  IF p_reason_code IS NULL OR p_reason_code NOT IN (
       'emergency_treatment', 'patient_incapacitated', 'imminent_harm', 'care_continuity', 'other') THEN
    RAISE EXCEPTION 'invalid_reason_code' USING ERRCODE = 'P0001';
  END IF;

  -- 0-leak: an id that names no patient answers exactly like a refusal. Checked AFTER the
  -- permission gate so only a caller entitled to break glass can even ask.
  SELECT p.user_id INTO v_patient_user_id FROM public.patients p WHERE p.id = p_patient_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('wumi.break_glass.' || v_uid::text, 0));

  -- Rate limit: at most 3 break-glass grants per actor per rolling hour.
  SELECT count(*) INTO v_recent_count
  FROM public.break_glass_grants
  WHERE actor_user_id = v_uid
    AND started_at > now() - interval '1 hour';

  IF v_recent_count >= 3 THEN
    RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NULL AND p_stepup_password IS NULL THEN
    DELETE FROM authz.break_glass_stepup_receipts
    WHERE actor_uid = v_uid AND session_key = auth.jwt() ->> 'session_id'
      AND expires_at > clock_timestamp();
    IF NOT FOUND THEN
      RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    -- A normal false return commits the rate-limit charge for a rejected password.
    -- Success proceeds directly to the grant, immutable audit row and patient notice.
    PERFORM authz.rate_limit('auth_stepup', 60, 3600);
    IF p_organization_id IS NULL OR public.api_verify_password_unbudgeted(p_stepup_password) IS NOT TRUE THEN
      RETURN NULL;
    END IF;
  END IF;

  -- Recorded for the reviewer: did the actor already have a way in before breaking the glass?
  v_basis_before := (SELECT authz.has_patient_access(p_patient_id, NULL));
  v_expires_at   := now() + interval '1 hour';

  INSERT INTO public.break_glass_grants (patient_id, actor_user_id, facility_id, reason, reason_code, expires_at)
  VALUES (p_patient_id, v_uid, v_facility_id, btrim(p_reason), p_reason_code, v_expires_at)
  RETURNING id INTO v_grant_id;

  -- The high-priority audit event. authz.audit_log refuses UPDATE, DELETE and TRUNCATE (…0018), so
  -- this row — and the grant it describes — cannot be amended afterwards by anyone.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(v_facility_id)),
    'break_glass_grants',
    v_grant_id,
    'INSERT',
    jsonb_build_object(
      'severity',             'HIGH',
      'event',                'break_glass_access',
      'patient_id',           p_patient_id,
      'facility_id',          v_facility_id,
      'reason',               btrim(p_reason),
      'reason_code',          p_reason_code,
      'expires_at',           v_expires_at,
      'had_access_before',    v_basis_before,
      'review_required',      true)
  );

  -- The patient is told (security event since …0027; the in-app notification is new). An unclaimed
  -- record has nobody to tell yet — the audit row above stands regardless.
  IF v_patient_user_id IS NOT NULL THEN
    PERFORM authz.record_security_event(
      'break_glass_access',
      jsonb_build_object('patient_id', p_patient_id, 'grant_id', v_grant_id, 'reason', btrim(p_reason)),
      NULL,
      v_patient_user_id
    );
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_patient_user_id, 'break_glass_access', 'break_glass_grant', v_grant_id,
            'Emergency access to your record was used');
  END IF;

  -- The facility's managers are told there is an emergency access to review. No patient name and
  -- no reason in the title: it lands on a lock screen.
  IF v_facility_id IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    SELECT m, 'break_glass_review_required', 'break_glass_grant', v_grant_id,
           'An emergency record access needs review'
    FROM authz.facility_manager_uids(v_facility_id) AS m
    WHERE m <> v_uid;
  END IF;

  RETURN v_grant_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_break_glass_access(uuid, text, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_break_glass_access(uuid, text, text, uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_break_glass_access(
  p_patient_id uuid, p_reason text, p_reason_code text DEFAULT 'emergency_treatment'
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM authz.rate_limit('emergency_legacy_request', 60, 3600);
  RETURN public.api_break_glass_access(p_patient_id, p_reason, p_reason_code, NULL::uuid, NULL::text);
END;
$$;
