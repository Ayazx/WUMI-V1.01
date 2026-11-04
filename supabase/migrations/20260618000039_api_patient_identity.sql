-- Migration 039 — public.api_save_patient_identity (Plan 05, upsert-create + duplicate-CNIC
-- → claim signal, AUTH-05/AUTH-09/REC-04)
--
-- ── Upsert-create (review consensus #3 / Review M3 adjudication) ────────────────────────────
-- Because …0023's signup trigger provisions NOTHING in `public.patients` (the claim-safe
-- deadlock fix), THIS RPC is where a net-new patient's row is created. If the caller
-- (`(SELECT auth.uid())`) has no `patients` row yet, one is INSERTed here (App ID via
-- `authz.issue_app_id()`, `card_token` DEFAULT, `user_id = auth.uid()`); otherwise the
-- existing row is UPDATEd. This resolves the "silent zero-row UPDATE" failure mode Review M3
-- flagged (there is now ALWAYS a row to write demographics onto after this call) and IS the
-- net-new-patient creation path the …0020 header points forward to.
--
-- ── Duplicate-CNIC → claim signal (Review M adjudication) ────────────────────────────────────
-- A CNIC whose blind index already matches a DIFFERENT patient's `patient_identifiers` row is
-- NEVER silently unique-violated and never auto-merged (T-02-50). Instead this RPC RAISEs a
-- distinct `cnic_matches_existing_record` (ERRCODE P0001) BEFORE attempting the write — the
-- Flutter repository/provider maps this to "we found a record — is it yours?" and routes to
-- the Plan-09 A4c claim probe (`api_probe_unclaimed_record`), never a generic duplicate error.
--
-- ── Idempotency (outbox-safety, D2-25) ───────────────────────────────────────────────────────
-- Re-saving the SAME identity (same CNIC/demographics) is a no-op-equivalent UPDATE: the
-- `patients` UPDATE always applies (idempotent SET), and the `patient_identifiers` write uses
-- `INSERT ... ON CONFLICT (patient_id, type) DO UPDATE` (also idempotent). A replayed outbox
-- entry can never double-create a row or double-write an identifier.
--
-- Depends on: migration 017 (authz.encrypt_phi/cnic_blind_index), migration 020 (public.patients),
-- migration 021 (public.patient_identifiers), migration 022 (authz.issue_app_id). Portable
-- standard SQL (D-02): idempotent function definition; no secrets.

CREATE OR REPLACE FUNCTION public.api_save_patient_identity(
  p_identifier_type text DEFAULT NULL,  -- 'cnic' | 'bform' | 'passport' | NULL ("None yet")
  p_cnic            text DEFAULT NULL,
  p_bform           text DEFAULT NULL,
  p_passport        text DEFAULT NULL,
  p_given_name      text DEFAULT NULL,
  p_family_name     text DEFAULT NULL,
  p_gender          text DEFAULT NULL,
  p_birth_date      date DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_patient_id   uuid;
  v_bidx         bytea;
  v_owner_id     uuid;
  v_cnic_system  text := 'https://nadra.gov.pk/fhir/identifier/cnic';
  v_bform_system text := 'https://nadra.gov.pk/fhir/identifier/bform';
  v_passport_system text := 'https://www.dgip.gov.pk/fhir/identifier/passport';
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- ── Duplicate-CNIC pre-check (Review M) — BEFORE any write, so a match never merges ────────
  IF p_identifier_type = 'cnic' AND p_cnic IS NOT NULL THEN
    v_bidx := authz.cnic_blind_index(p_cnic);

    SELECT pi.patient_id INTO v_owner_id
    FROM public.patient_identifiers pi
    WHERE pi.type = 'cnic' AND pi.value_bidx = v_bidx
    LIMIT 1;

    IF v_owner_id IS NOT NULL THEN
      -- Does the matching identifier belong to the CALLER's own (already-linked) row?
      IF NOT EXISTS (
        SELECT 1 FROM public.patients p
        WHERE p.id = v_owner_id AND p.user_id = v_uid
      ) THEN
        RAISE EXCEPTION 'cnic_matches_existing_record' USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END IF;

  -- ── Upsert-create the caller's own patients row (consensus #3 / Review M3) ─────────────────
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;

  IF v_patient_id IS NULL THEN
    INSERT INTO public.patients (user_id, app_id, given_name, family_name, gender, birth_date)
    VALUES (
      v_uid,
      authz.issue_app_id(),
      p_given_name,
      p_family_name,
      p_gender,
      p_birth_date
    )
    RETURNING id INTO v_patient_id;
  ELSE
    UPDATE public.patients
    SET given_name = COALESCE(p_given_name, given_name),
        family_name = COALESCE(p_family_name, family_name),
        gender = COALESCE(p_gender, gender),
        birth_date = COALESCE(p_birth_date, birth_date),
        updated_at = now()
    WHERE id = v_patient_id;
  END IF;

  -- ── Identifier child-row upsert (H5 — a patient can hold a CNIC AND a passport) ────────────
  IF p_identifier_type = 'cnic' AND p_cnic IS NOT NULL THEN
    INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
    VALUES (v_patient_id, 'cnic', v_cnic_system, authz.encrypt_phi(p_cnic), v_bidx)
    ON CONFLICT (patient_id, type) DO UPDATE
      SET value_cipher = EXCLUDED.value_cipher,
          value_bidx = EXCLUDED.value_bidx,
          system = EXCLUDED.system,
          updated_at = now();
  ELSIF p_identifier_type = 'bform' AND p_bform IS NOT NULL THEN
    INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher)
    VALUES (v_patient_id, 'bform', v_bform_system, authz.encrypt_phi(p_bform))
    ON CONFLICT (patient_id, type) DO UPDATE
      SET value_cipher = EXCLUDED.value_cipher,
          system = EXCLUDED.system,
          updated_at = now();
  ELSIF p_identifier_type = 'passport' AND p_passport IS NOT NULL THEN
    INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher)
    VALUES (v_patient_id, 'passport', v_passport_system, authz.encrypt_phi(p_passport))
    ON CONFLICT (patient_id, type) DO UPDATE
      SET value_cipher = EXCLUDED.value_cipher,
          system = EXCLUDED.system,
          updated_at = now();
  END IF;
  -- p_identifier_type IS NULL ("None yet", D2-02) — no identifier row written; the demographic
  -- upsert above already happened, and identity capture is deliberately not blocked on this.

  RETURN v_patient_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_save_patient_identity(
  text, text, text, text, text, text, text, date
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_save_patient_identity(
  text, text, text, text, text, text, text, date
) TO authenticated;
