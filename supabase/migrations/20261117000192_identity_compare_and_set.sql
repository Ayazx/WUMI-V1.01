-- MASTER-006 / R1 — identity edits are offline-eligible and used the same unguarded bump.
-- Add the compare-and-set baseline to api_save_patient_identity; registration (no existing patient)
-- keeps the unversioned path. Completes the six eligible target RPCs.
CREATE OR REPLACE FUNCTION public.api_save_patient_identity(
  p_identifier_type text DEFAULT NULL,  -- 'cnic' | 'bform' | 'passport' | NULL ("None yet")
  p_cnic            text DEFAULT NULL,
  p_bform           text DEFAULT NULL,
  p_passport        text DEFAULT NULL,
  p_given_name      text DEFAULT NULL,
  p_family_name     text DEFAULT NULL,
  p_gender          text DEFAULT NULL,
  p_birth_date      date DEFAULT NULL,
  p_base_version    bigint DEFAULT 0
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_bumped int;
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
    IF p_base_version > 0 THEN
      UPDATE public.patients
      SET given_name = COALESCE(p_given_name, given_name),
          family_name = COALESCE(p_family_name, family_name),
          gender = COALESCE(p_gender, gender),
          birth_date = COALESCE(p_birth_date, birth_date),
          updated_at = now()
      WHERE id = v_patient_id
        AND (extract(epoch from updated_at) * 1000000)::bigint = p_base_version;
      GET DIAGNOSTICS v_bumped = ROW_COUNT;
      IF v_bumped <> 1 THEN
        RAISE EXCEPTION 'outbox_conflict' USING ERRCODE = 'P0001';
      END IF;
    ELSE
      UPDATE public.patients
      SET given_name = COALESCE(p_given_name, given_name),
          family_name = COALESCE(p_family_name, family_name),
          gender = COALESCE(p_gender, gender),
          birth_date = COALESCE(p_birth_date, birth_date),
          updated_at = now()
      WHERE id = v_patient_id;
    END IF;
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

revoke all on function public.api_save_patient_identity(text,text,text,text,text,text,text,date,bigint) from public, anon;
grant execute on function public.api_save_patient_identity(text,text,text,text,text,text,text,date,bigint) to authenticated;
