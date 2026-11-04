-- Migration 044 — WR-04 (02-REVIEW.md): close the TOCTOU race in
-- public.api_save_patient_identity's duplicate-CNIC pre-check.
--
-- ── The race ─────────────────────────────────────────────────────────────────
-- Migration 039's duplicate-CNIC check is a plain `SELECT ... LIMIT 1` with no
-- locking, followed later by the identifier `INSERT ... ON CONFLICT
-- (patient_id, type) DO UPDATE`. Two concurrent calls saving the SAME new CNIC
-- (a double-tap, or two devices submitting near-simultaneously) can BOTH pass
-- the pre-check (`v_owner_id IS NULL` for both) and both attempt the INSERT;
-- the second blocks on the first's index entry, then — once the first commits —
-- raises a raw Postgres 23505 `unique_violation` from the
-- `patient_identifiers_cnic_bidx_uq` partial unique index (migration 021)
-- instead of the intended `cnic_matches_existing_record` (P0001) signal.
-- `PatientRepository.saveIdentity` pattern-matches only on the P0001 message
-- text, so the race path surfaced the generic "save failed" error instead of
-- the "we found a record — is it yours?" claim-probe affordance. No data
-- corruption either way (the unique index remains the arbiter); this is purely
-- an error-signal correctness fix.
--
-- ── The fix ──────────────────────────────────────────────────────────────────
-- Wrap the CNIC identifier INSERT in a plpgsql EXCEPTION block that remaps
-- `unique_violation` to `cnic_matches_existing_record` explicitly (the
-- review's option 2 — deterministic, no advisory-lock serialization needed;
-- the DB constraint itself is the race arbiter). Any unique violation on that
-- statement can ONLY be the cnic-bidx index: the caller's own re-save is
-- already resolved by the `ON CONFLICT (patient_id, type) DO UPDATE` clause,
-- so a surviving 23505 always means a DIFFERENT patient row holds this CNIC —
-- exactly the pre-check's own semantic. The pre-check itself is KEPT (it
-- avoids burning the demographics UPDATE + subtransaction in the common,
-- uncontended duplicate case and raises before any write happens).
--
-- Everything else is byte-identical to migration 039's definition. New
-- migration file (not an 039 edit) so the fix deploys to cloud
-- wumi-health-dev via `db push` in order (D-02 cloud-portability; same
-- pattern as migration 043's CR-03 fix).
--
-- Depends on: migrations 017, 020, 021, 022, 039. Portable standard SQL:
-- idempotent CREATE OR REPLACE; no secrets.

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
    BEGIN
      INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
      VALUES (v_patient_id, 'cnic', v_cnic_system, authz.encrypt_phi(p_cnic), v_bidx)
      ON CONFLICT (patient_id, type) DO UPDATE
        SET value_cipher = EXCLUDED.value_cipher,
            value_bidx = EXCLUDED.value_bidx,
            system = EXCLUDED.system,
            updated_at = now();
    EXCEPTION WHEN unique_violation THEN
      -- WR-04 TOCTOU remap: a concurrent call committed the same CNIC between
      -- the pre-check above and this INSERT. The only unique constraint the
      -- ON CONFLICT clause does not already absorb is
      -- patient_identifiers_cnic_bidx_uq — i.e. a DIFFERENT patient row now
      -- owns this CNIC — so surface the SAME friendly claim-probe signal the
      -- pre-check would have raised, never a raw 23505.
      RAISE EXCEPTION 'cnic_matches_existing_record' USING ERRCODE = 'P0001';
    END;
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

-- Grants unchanged from migration 039 (CREATE OR REPLACE preserves existing
-- ACLs, but restate them so this file stands alone if 039's grants ever
-- change shape).
REVOKE ALL ON FUNCTION public.api_save_patient_identity(
  text, text, text, text, text, text, text, date
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_save_patient_identity(
  text, text, text, text, text, text, text, date
) TO authenticated;
