-- Migration 186 — P-05 / G-27 (blocker A): eligible outbox writes change the shared patient version.
--
-- authz.outbox_current_version() (…0175) derives the conflict token from
-- public.patients.updated_at for EVERY eligible op. api_save_patient_identity and
-- api_set_record_sharing_posture already touch that column; the four consent/fact
-- operations did not, so two devices editing consents or self-asserted facts
-- offline saw the same token and the guard could not detect the conflict.
--
-- This migration re-defines the five eligible target RPCs with one addition each:
-- after a successful write, bump patients.updated_at to now(). The token
-- definition is UNCHANGED (microseconds since epoch of patients.updated_at), so
-- baselines already queued on devices remain valid and no Dart code changes.
--
-- now() is transaction-start time: two writes to the same patient inside ONE
-- transaction still share a token. Each of these RPCs performs one write, so
-- that is acceptable here; it is recorded as a caveat in ADR-0017.
--
-- Re-runnable: CREATE OR REPLACE only; signatures, grants and refusals unchanged.
-- Depends on: …0024/0026 (consents), …0051 (facts), …0175 (token). No secrets.

-- ── api_grant_consent: the patient grants access (idempotent) ───────────────────────────────
CREATE OR REPLACE FUNCTION public.api_grant_consent(
  p_patient_id          uuid,
  p_grantee_type        text,
  p_grantee_user_id     uuid    DEFAULT NULL,
  p_grantee_facility_id uuid    DEFAULT NULL,
  p_scope               text    DEFAULT 'whole',
  p_category            text    DEFAULT NULL,
  p_expires_at          timestamptz DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_id  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.patients
    WHERE id = p_patient_id AND user_id = v_uid
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_grantee_type NOT IN ('provider', 'facility') THEN
    RAISE EXCEPTION 'invalid_grantee_type' USING ERRCODE = 'P0001';
  END IF;
  IF p_scope NOT IN ('whole', 'category') THEN
    RAISE EXCEPTION 'invalid_scope' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.consents (
    patient_id, grantee_type, grantee_user_id, grantee_facility_id,
    scope, category, status, expires_at, granted_by
  )
  VALUES (
    p_patient_id, p_grantee_type, p_grantee_user_id, p_grantee_facility_id,
    p_scope, p_category, 'active', p_expires_at, v_uid
  )
  ON CONFLICT (
    patient_id,
    COALESCE(grantee_user_id, '00000000-0000-0000-0000-000000000000'::uuid),
    COALESCE(grantee_facility_id, '00000000-0000-0000-0000-000000000000'::uuid),
    scope,
    COALESCE(category, '')
  ) WHERE status = 'active'
  DO UPDATE SET expires_at = EXCLUDED.expires_at, granted_by = EXCLUDED.granted_by
  RETURNING id INTO v_id;

  -- The token is patient-scoped; a consent write is a change to that patient's
  -- record. An idempotent re-grant still re-touches the row (matching the
  -- existing created_at/expires_at touch above).
  UPDATE public.patients
     SET updated_at = now()
   WHERE id = p_patient_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_grant_consent(uuid, text, uuid, uuid, text, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_grant_consent(uuid, text, uuid, uuid, text, text, timestamptz) TO authenticated;

-- ── api_revoke_consent: immediate revoke (CONSENT-02) ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_revoke_consent(p_consent_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Security review: …0178 wrapped this function with the staff_state_change budget. CREATE OR
  -- REPLACE overwrote that wrapper, so restore the charge inside this body.
  PERFORM authz.rate_limit('staff_state_change', 300, 3600);

  UPDATE public.consents c
  SET status = 'inactive'
  WHERE c.id = p_consent_id
    AND EXISTS (
      SELECT 1 FROM public.patients p
      WHERE p.id = c.patient_id AND p.user_id = v_uid
    )
  RETURNING c.patient_id INTO v_patient_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.patients
     SET updated_at = now()
   WHERE id = v_patient_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_revoke_consent(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_revoke_consent(uuid) TO authenticated;

-- ── api_add_my_asserted_fact ────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_add_my_asserted_fact(
  p_kind                text,                 -- 'allergy' | 'condition'
  p_code_system         text    DEFAULT NULL,
  p_code_code           text    DEFAULT NULL,
  p_code_display        text    DEFAULT NULL,
  p_clinical_status     text    DEFAULT NULL,
  p_note                text    DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_new_id     uuid;
  v_cipher     bytea;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;
  IF p_kind NOT IN ('allergy', 'condition') THEN
    RAISE EXCEPTION 'invalid_fact_kind' USING ERRCODE = 'P0001';
  END IF;

  IF (p_code_system IS NULL) <> (p_code_code IS NULL) THEN
    RAISE EXCEPTION 'incomplete_code' USING ERRCODE = 'P0001';
  END IF;
  IF p_code_code IS NULL AND btrim(COALESCE(p_note, '')) = '' THEN
    RAISE EXCEPTION 'empty_fact' USING ERRCODE = 'P0001';
  END IF;

  v_cipher := CASE WHEN btrim(COALESCE(p_note, '')) = ''
                   THEN NULL ELSE authz.encrypt_phi(p_note) END;

  IF p_kind = 'allergy' THEN
    INSERT INTO public.allergy_intolerances
      (patient_id, code_system, code_code, code_display, clinical_status,
       verification_status, asserter, recorder_user_id, note_cipher)
    VALUES (
      v_patient_id, p_code_system, p_code_code, p_code_display, p_clinical_status,
      'unconfirmed', 'patient', v_uid, v_cipher)
    RETURNING id INTO v_new_id;
  ELSE
    INSERT INTO public.conditions
      (patient_id, code_system, code_code, code_display, clinical_status,
       verification_status, asserter, recorder_user_id, note_cipher)
    VALUES (
      v_patient_id, p_code_system, p_code_code, p_code_display, p_clinical_status,
      'unconfirmed', 'patient', v_uid, v_cipher)
    RETURNING id INTO v_new_id;
  END IF;

  UPDATE public.patients
     SET updated_at = now()
   WHERE id = v_patient_id;

  RETURN v_new_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_add_my_asserted_fact(text, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_add_my_asserted_fact(text, text, text, text, text, text) TO authenticated;

-- ── api_update_my_asserted_fact ─────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_update_my_asserted_fact(
  p_kind            text,   -- 'allergy' | 'condition'
  p_id              uuid,
  p_clinical_status text DEFAULT NULL,
  p_note            text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_cipher     bytea;
  v_found      boolean;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;
  IF p_kind NOT IN ('allergy', 'condition') THEN
    RAISE EXCEPTION 'invalid_fact_kind' USING ERRCODE = 'P0001';
  END IF;

  v_cipher := CASE WHEN btrim(COALESCE(p_note, '')) = ''
                   THEN NULL ELSE authz.encrypt_phi(p_note) END;

  IF p_kind = 'allergy' THEN
    UPDATE public.allergy_intolerances
      SET clinical_status = COALESCE(p_clinical_status, clinical_status),
          note_cipher     = v_cipher,
          updated_at      = now()
      WHERE id = p_id AND patient_id = v_patient_id AND asserter = 'patient';
  ELSE
    UPDATE public.conditions
      SET clinical_status = COALESCE(p_clinical_status, clinical_status),
          note_cipher     = v_cipher,
          updated_at      = now()
      WHERE id = p_id AND patient_id = v_patient_id AND asserter = 'patient';
  END IF;

  GET DIAGNOSTICS v_found = ROW_COUNT;
  IF NOT v_found THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.patients
     SET updated_at = now()
   WHERE id = v_patient_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_update_my_asserted_fact(text, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_update_my_asserted_fact(text, uuid, text, text) TO authenticated;

-- ── api_delete_my_asserted_fact ─────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_delete_my_asserted_fact(
  p_kind text,   -- 'allergy' | 'condition'
  p_id   uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_found      boolean;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;
  IF p_kind NOT IN ('allergy', 'condition') THEN
    RAISE EXCEPTION 'invalid_fact_kind' USING ERRCODE = 'P0001';
  END IF;

  IF p_kind = 'allergy' THEN
    DELETE FROM public.allergy_intolerances
      WHERE id = p_id AND patient_id = v_patient_id AND asserter = 'patient';
  ELSE
    DELETE FROM public.conditions
      WHERE id = p_id AND patient_id = v_patient_id AND asserter = 'patient';
  END IF;

  GET DIAGNOSTICS v_found = ROW_COUNT;
  IF NOT v_found THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.patients
     SET updated_at = now()
   WHERE id = v_patient_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_delete_my_asserted_fact(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_delete_my_asserted_fact(text, uuid) TO authenticated;
