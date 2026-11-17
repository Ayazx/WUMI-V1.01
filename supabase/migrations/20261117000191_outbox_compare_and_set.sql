-- MASTER-006 / R1 — compare-and-set on apply. The guard transaction (T1) and target transaction
-- (T2) are separate; two devices can both read T0. A plain bump then lets the last writer win.
-- Each eligible RPC now accepts p_base_version and bumps ONLY if the patient token still equals
-- the baseline the device captured. The UPDATE and the business write share one transaction, so a
-- losing device raises outbox_conflict and its whole write rolls back. p_base_version=0 keeps the
-- legacy unversioned path for a device that has never synced (a documented limitation, not a claim
-- that every client always has a token).

CREATE OR REPLACE FUNCTION public.api_grant_consent(
  p_patient_id          uuid,
  p_grantee_type        text,
  p_grantee_user_id     uuid    DEFAULT NULL,
  p_grantee_facility_id uuid    DEFAULT NULL,
  p_scope               text    DEFAULT 'whole',
  p_category            text    DEFAULT NULL,
  p_expires_at          timestamptz DEFAULT NULL,
  p_base_version        bigint DEFAULT 0
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_bumped int;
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
    IF p_base_version > 0 THEN
    UPDATE public.patients
       SET updated_at = now()
     WHERE id = p_patient_id
       AND (extract(epoch from updated_at) * 1000000)::bigint = p_base_version;
    GET DIAGNOSTICS v_bumped = ROW_COUNT;
    IF v_bumped <> 1 THEN
      RAISE EXCEPTION 'outbox_conflict' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    UPDATE public.patients SET updated_at = now() WHERE id = p_patient_id;
  END IF;

  RETURN v_id;
END;
$$;
CREATE OR REPLACE FUNCTION public.api_revoke_consent(p_consent_id uuid, p_base_version bigint DEFAULT 0)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_bumped int;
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

    IF p_base_version > 0 THEN
    UPDATE public.patients
       SET updated_at = now()
     WHERE id = v_patient_id
       AND (extract(epoch from updated_at) * 1000000)::bigint = p_base_version;
    GET DIAGNOSTICS v_bumped = ROW_COUNT;
    IF v_bumped <> 1 THEN
      RAISE EXCEPTION 'outbox_conflict' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    UPDATE public.patients SET updated_at = now() WHERE id = v_patient_id;
  END IF;
END;
$$;
CREATE OR REPLACE FUNCTION public.api_add_my_asserted_fact(
  p_kind                text,                 -- 'allergy' | 'condition'
  p_code_system         text    DEFAULT NULL,
  p_code_code           text    DEFAULT NULL,
  p_code_display        text    DEFAULT NULL,
  p_clinical_status     text    DEFAULT NULL,
  p_note                text    DEFAULT NULL,
  p_base_version        bigint  DEFAULT 0
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_bumped int;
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

    IF p_base_version > 0 THEN
    UPDATE public.patients
       SET updated_at = now()
     WHERE id = v_patient_id
       AND (extract(epoch from updated_at) * 1000000)::bigint = p_base_version;
    GET DIAGNOSTICS v_bumped = ROW_COUNT;
    IF v_bumped <> 1 THEN
      RAISE EXCEPTION 'outbox_conflict' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    UPDATE public.patients SET updated_at = now() WHERE id = v_patient_id;
  END IF;

  RETURN v_new_id;
END;
$$;
CREATE OR REPLACE FUNCTION public.api_update_my_asserted_fact(
  p_kind            text,   -- 'allergy' | 'condition'
  p_id              uuid,
  p_clinical_status text DEFAULT NULL,
  p_note            text DEFAULT NULL,
  p_base_version bigint DEFAULT 0
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_bumped int;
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

    IF p_base_version > 0 THEN
    UPDATE public.patients
       SET updated_at = now()
     WHERE id = v_patient_id
       AND (extract(epoch from updated_at) * 1000000)::bigint = p_base_version;
    GET DIAGNOSTICS v_bumped = ROW_COUNT;
    IF v_bumped <> 1 THEN
      RAISE EXCEPTION 'outbox_conflict' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    UPDATE public.patients SET updated_at = now() WHERE id = v_patient_id;
  END IF;
END;
$$;
CREATE OR REPLACE FUNCTION public.api_delete_my_asserted_fact(
  p_kind text,   -- 'allergy' | 'condition'
  p_id   uuid,
  p_base_version bigint default 0
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_bumped int;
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

    IF p_base_version > 0 THEN
    UPDATE public.patients
       SET updated_at = now()
     WHERE id = v_patient_id
       AND (extract(epoch from updated_at) * 1000000)::bigint = p_base_version;
    GET DIAGNOSTICS v_bumped = ROW_COUNT;
    IF v_bumped <> 1 THEN
      RAISE EXCEPTION 'outbox_conflict' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    UPDATE public.patients SET updated_at = now() WHERE id = v_patient_id;
  END IF;
END;
$$;
-- CREATE OR REPLACE with an added argument creates a new function OID: previous EXECUTE grants do not
-- carry over. Re-grant explicitly to authenticated and revoke from anon/public.
revoke all on function public.api_grant_consent(uuid,text,uuid,uuid,text,text,timestamptz,bigint) from public, anon;
grant execute on function public.api_grant_consent(uuid,text,uuid,uuid,text,text,timestamptz,bigint) to authenticated;
revoke all on function public.api_revoke_consent(uuid,bigint) from public, anon;
grant execute on function public.api_revoke_consent(uuid,bigint) to authenticated;
revoke all on function public.api_add_my_asserted_fact(text,text,text,text,text,text,bigint) from public, anon;
grant execute on function public.api_add_my_asserted_fact(text,text,text,text,text,text,bigint) to authenticated;
revoke all on function public.api_update_my_asserted_fact(text,uuid,text,text,bigint) from public, anon;
grant execute on function public.api_update_my_asserted_fact(text,uuid,text,text,bigint) to authenticated;
revoke all on function public.api_delete_my_asserted_fact(text,uuid,bigint) from public, anon;
grant execute on function public.api_delete_my_asserted_fact(text,uuid,bigint) to authenticated;
