-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 129 (Phase 7 - plan 07-16 close) - the read RPC never told the client WHO
-- asserted a fact, so every fact the PATIENT added was labelled as their provider's.
--
-- -- WHAT WAS WRONG ────────────────────────────────────────────────────────────
-- `api_get_my_medical_info` selects `f.asserter` as a sibling column and uses it twice --
-- to split the two layers (`WHERE i.asserter = 'patient'`) and to gate the provenance
-- CASE. It never put it INSIDE the per-fact `jsonb_build_object`. Proven by EXECUTING the
-- shipped function as the seeded patient, with a positive control so the absence is real:
--   added_by_you COUNT = 2
--   item keys     = clinical_status, code_code, code_display, code_system, id, kind,
--                   note, provenance, recorded_date, source_encounter_id,
--                   verification_status      <- no 'asserter'
--   asserter      = <<ABSENT>>
--   control       = code_display = Peanut    <- so the probe itself works
--
-- The client reads `json['asserter']` in `AssertedFact.fromJson` and its wire mapping
-- degrades a MISSING value to `AsserterKind.practitioner`. A silently-defaulted
-- discriminator is what turned one absent key into two patient-facing defects:
--   1. Every self-added fact rendered the "Recorded by your provider" badge -- a false
--      clinical provenance statement, the DF-135 family.
--   2. `isEditable` is `asserter == patient`, so it was false for every fact. Tapping a
--      fact the patient added themselves opened the READ-ONLY provider sheet, which told
--      them "This was recorded by A provider at their facility ... Only they can change
--      it." `api_update_my_asserted_fact` and `api_delete_my_asserted_fact` are granted,
--      tested and were unreachable from any tap path -- the M-045 shape.
-- Both were SEEN on the emulator as patient@ on 2026-09-07, against a row the DB confirms
-- is `asserter='patient'`.
--
-- -- WHY THE SERVER SIDE ────────────────────────────────────────────────────────────
-- The client already expects the key; the contract is the server's to honour, and one key
-- fixes both layers and both fact kinds at once. Inferring the value client-side from
-- which layer a row arrived in would re-derive on the client something the server already
-- knows, and would leave `fromJson` still silently defaulting for any future producer.
--
-- -- WHY THE WHOLE BODY IS RESTATED ────────────────────────────────────────────────────────────
-- Two migrations define this function (...0051 created it, ...0059 replaced it). Re-applying
-- "the owning migration" would revert the later one, so this body was taken from the LIVE
-- catalog (`pg_get_functiondef`) and differs from it by exactly the one inserted line
-- (M-038: a function's owning migration is not its last definition).
-- ════════════════════════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.api_get_my_medical_info()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_out        jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the caller's OWN patient row (never a parameter — the owner can only read self).
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- Transaction-local bypass so the self-or-bypass RLS policies admit the projection SELECT.
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  -- One CTE UNION-ALLs allergies + conditions into a common fact shape, tagged with `kind`
  -- (the table discriminator the client edits/deletes against) and enriched with the provenance
  -- label for provider rows (name/role/facility/visit-date ONLY — never contact/PHI, T-03-15).
  WITH facts AS (
    -- ── Allergies ─────────────────────────────────────────────────────────────────────────
    SELECT
      'allergy'::text            AS kind,
      a.id                        AS id,
      a.code_system               AS code_system,
      a.code_code                 AS code_code,
      a.code_display              AS code_display,
      a.clinical_status           AS clinical_status,
      a.verification_status       AS verification_status,
      authz.decrypt_phi(a.note_cipher) AS note,   -- server-side decrypt; key stays in Vault
      a.recorded_date             AS recorded_date,
      a.source_encounter_id       AS source_encounter_id,
      a.asserter                  AS asserter,
      a.recorder_user_id          AS recorder_user_id
    FROM public.allergy_intolerances a
    WHERE a.patient_id = v_patient_id

    UNION ALL
    -- ── Conditions (incl. the blood-group fact under urn:wumi:clinical-fact) ───────────────
    SELECT
      'condition'::text,
      c.id,
      c.code_system,
      c.code_code,
      c.code_display,
      c.clinical_status,
      c.verification_status,
      authz.decrypt_phi(c.note_cipher),
      c.recorded_date,
      c.source_encounter_id,
      c.asserter,
      c.recorder_user_id
    FROM public.conditions c
    WHERE c.patient_id = v_patient_id
  ),
  -- Build the client-facing JSON item per fact, folding in the provenance label ONLY for
  -- provider-recorded rows (patient rows carry no provenance label — they ARE the owner's).
  items AS (
    SELECT
      f.asserter,
      jsonb_build_object(
        'asserter',            f.asserter,
        'kind',                f.kind,
        'id',                  f.id,
        'code_system',         f.code_system,
        'code_code',           f.code_code,
        'code_display',        f.code_display,
        'clinical_status',     f.clinical_status,
        'verification_status', f.verification_status,
        'note',                f.note,
        'recorded_date',       f.recorded_date,
        'source_encounter_id', f.source_encounter_id,
        -- Minimal provenance label (provider rows only). NULL fields degrade gracefully in the UI
        -- (the seed's clinician allergy has a recorder but no source_encounter_id → NULL facility).
        'provenance',          CASE WHEN f.asserter = 'practitioner' THEN jsonb_build_object(
                                 'recorder_name', (SELECT pr.display_name FROM public.profiles pr
                                                    WHERE pr.id = f.recorder_user_id),
                                 'recorder_role', (SELECT ucr.role FROM authz.user_coarse_roles ucr
                                                    WHERE ucr.user_id = f.recorder_user_id),
                                 'facility_name', (SELECT fa.name
                                                     FROM public.encounters e
                                                     JOIN public.facilities fa
                                                       ON fa.id = e.organization_id
                                                    WHERE e.id = f.source_encounter_id),
                                 'visit_date',    (SELECT e.period_start FROM public.encounters e
                                                    WHERE e.id = f.source_encounter_id)
                               ) ELSE NULL END
      ) AS item,
      f.recorded_date
    FROM facts f
  )
  SELECT jsonb_build_object(
    'provider_recorded', (
      SELECT COALESCE(jsonb_agg(i.item ORDER BY i.recorded_date DESC), '[]'::jsonb)
      FROM items i WHERE i.asserter = 'practitioner'
    ),
    'added_by_you', (
      SELECT COALESCE(jsonb_agg(i.item ORDER BY i.recorded_date DESC), '[]'::jsonb)
      FROM items i WHERE i.asserter = 'patient'
    )
  )
  INTO v_out;

  -- Re-close the bypass immediately (defense-in-depth) — scope the window to just the SELECT above.
  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_out;
END;
$function$;
