-- ════════════════════════════════════════════════════════════════════════════
-- Phase-3 asserter integrity gate — PAT-05 (Plan 03-02 …0049 turns the WRITE side
-- GREEN; Plan 03-04 …0051 turns the READ-projection side GREEN at the app boundary)
-- ════════════════════════════════════════════════════════════════════════════
-- Asserts the patient-vs-clinician write boundary on public.allergy_intolerances
-- (built by Plan 03-02 …0049): a patient may INSERT/UPDATE/DELETE ONLY their own
-- asserter='patient' rows; a clinician-recorded fact (asserter='practitioner') is
-- READ-ONLY to the patient — an UPDATE/DELETE affects 0 rows (RLS silently denies).
-- This is the "patient can't forge or erase a clinician fact" invariant (PAT-05).
--
-- Also asserts the structural PAT-05 contract: the audit trigger is present, the
-- composite (code_system, code_code) FK rejects an unknown code, and NO RLS policy
-- admits a client write to an asserter='practitioner' row.
--
-- Plan 03-04 …0051 additions (the READ-projection side): api_get_my_medical_info()
-- returns the owner's own facts split into provider_recorded (asserter=practitioner)
-- and added_by_you (asserter=patient) layers with PLAINTEXT notes, while a direct
-- SELECT note_cipher returns bytea (the decrypt path is server-only); api_search_codes
-- returns a scoped allergen hit, 0 for an unknown term, and never leaks another
-- system's codes / a SNOMED code; and both new functions are plpgsql SECURITY DEFINER
-- + REVOKE'd from PUBLIC/anon (the app write paths route only through asserter='patient').
--
-- pgTAP RLS rule (RESEARCH.md Pitfall 5): a denied UPDATE/DELETE affects 0 ROWS
-- SILENTLY — assert the affected-row count is 0 (results_eq … ARRAY[0]), NOT a raise.
--
-- Fixed UUID cohort (readable prefix e2…, distinct per file):
--   e2…01  patientOwner (owns patient ba…01) — asserts their own facts
--   e2…02  the clinician who recorded the practitioner allergy (provenance name)
--   ba…01  the owner's patient row
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(25);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures — an owner patient + one clinician-asserted allergy they must NOT edit.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES
  ('00000000-0000-0000-0000-000000000000','e2000000-0000-0000-0000-000000000001','authenticated','authenticated','asserterowner@test.wumi'),
  -- The clinician who recorded the practitioner allergy (the provenance-label source).
  -- authz.on_signup fires per insert → a public.profiles row (display_name from metadata).
  ('00000000-0000-0000-0000-000000000000','e2000000-0000-0000-0000-000000000002','authenticated','authenticated','asserterdoc@test.wumi');

-- Give the clinician a readable display_name so api_get_my_medical_info's provenance
-- label (recorder_name) has a concrete value to assert on.
UPDATE public.profiles SET display_name = 'Dr Provenance'
  WHERE id = 'e2000000-0000-0000-0000-000000000002';

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name)
VALUES (
  'ba000000-0000-0000-0000-000000000001',
  'e2000000-0000-0000-0000-000000000001',
  authz.issue_app_id(),
  'Asserter', 'Owner'
);

-- A CLINICIAN-asserted allergy fact (asserter='practitioner') — seeded directly
-- (bypassing RLS as the test superuser) so the patient's edit attempt has a real
-- provider fact to be denied against. Carries an ENCRYPTED note + a recorder_user_id
-- so the …0051 read-projection assertions can verify plaintext decryption + the
-- provider-layer provenance label (recorder_name).
INSERT INTO public.allergy_intolerances
  (id, patient_id, code_system, code_code, code_display, clinical_status,
   verification_status, asserter, recorder_user_id, recorded_date, note_cipher)
VALUES (
  'a1000000-0000-0000-0000-000000000001',
  'ba000000-0000-0000-0000-000000000001',
  'urn:wumi:allergen', 'penicillin', 'Penicillin', 'active',
  'confirmed', 'practitioner', 'e2000000-0000-0000-0000-000000000002',
  now() - interval '10 days',
  authz.encrypt_phi('Documented rash on penicillin during a prior admission.')
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) The table + asserter column + audit trigger + composite code FK exist
--     (the Plan 03-02 …0049 structural contract).
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. public.allergy_intolerances table exists.
SELECT has_table(
  'public', 'allergy_intolerances',
  '(1) PAT-05 public.allergy_intolerances table exists'
);

-- 2. The asserter discriminator column exists.
SELECT has_column(
  'public', 'allergy_intolerances', 'asserter',
  '(2) PAT-05 allergy_intolerances.asserter column exists (patient|practitioner discriminator)'
);

-- 3. An AFTER INSERT/UPDATE/DELETE audit trigger is present (every PHI write is audited).
SELECT has_trigger(
  'public', 'allergy_intolerances', 'allergy_intolerances_audit',
  '(3) PAT-05 allergy_intolerances has the authz.audit_row() AFTER trigger (every write audited)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) The patient CAN write their own asserter='patient' fact.
-- ══════════════════════════════════════════════════════════════════════════════

-- 4. As the owner, INSERT an asserter='patient' allergy — succeeds (self + patient-asserted).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e2000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$INSERT INTO public.allergy_intolerances
      (patient_id, code_system, code_code, code_display, clinical_status,
       verification_status, asserter, recorded_date)
    VALUES (
      'ba000000-0000-0000-0000-000000000001',
      'urn:wumi:allergen', 'peanut', 'Peanut', 'active',
      'unconfirmed', 'patient', now())$$,
  '(4) PAT-05 the patient CAN INSERT an asserter=patient allergy for their own record'
);

-- 5. The patient CAN UPDATE their own asserter='patient' row (affects ≥1 row).
SELECT results_eq(
  $$WITH upd AS (
      UPDATE public.allergy_intolerances SET clinical_status = 'inactive'
      WHERE patient_id = 'ba000000-0000-0000-0000-000000000001' AND asserter = 'patient'
      RETURNING 1)
    SELECT count(*)::int FROM upd$$,
  ARRAY[1],
  '(5) PAT-05 the patient CAN UPDATE their own asserter=patient row (1 row affected)'
);

-- 6. A coded item must reference an existing (system, code) in public.codes (composite FK) —
--    an unknown allergen code is REJECTED (search-not-free-type). foreign_key_violation = 23503.
SELECT throws_ok(
  $$INSERT INTO public.allergy_intolerances
      (patient_id, code_system, code_code, code_display, asserter)
    VALUES (
      'ba000000-0000-0000-0000-000000000001',
      'urn:wumi:allergen', 'not-a-real-allergen-code', 'Bogus', 'patient')$$,
  '23503',
  NULL,
  '(6) PAT-05 an unknown (system, code) is rejected by the composite FK to public.codes (search, not free-type)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) The patient CANNOT edit or delete a clinician-asserted fact (0 rows).
-- ══════════════════════════════════════════════════════════════════════════════

-- 7. An UPDATE of the asserter='practitioner' row by the patient affects 0 rows
--    (RLS WITH CHECK / USING denies it silently — the fact cannot be forged).
SELECT results_eq(
  $$WITH upd AS (
      UPDATE public.allergy_intolerances SET clinical_status = 'inactive'
      WHERE id = 'a1000000-0000-0000-0000-000000000001'
      RETURNING 1)
    SELECT count(*)::int FROM upd$$,
  ARRAY[0],
  '(7) PAT-05 the patient CANNOT UPDATE a clinician (asserter=practitioner) fact — 0 rows affected'
);

-- 8. A DELETE of the asserter='practitioner' row by the patient affects 0 rows
--    (the clinician fact cannot be erased by the patient).
SELECT results_eq(
  $$WITH del AS (
      DELETE FROM public.allergy_intolerances
      WHERE id = 'a1000000-0000-0000-0000-000000000001'
      RETURNING 1)
    SELECT count(*)::int FROM del$$,
  ARRAY[0],
  '(8) PAT-05 the patient CANNOT DELETE a clinician (asserter=practitioner) fact — 0 rows affected'
);

-- 9. The patient CANNOT re-assert a clinician fact by INSERTing an asserter='practitioner' row
--    (WITH CHECK denies it — only asserter='patient' is a valid patient write). 42501 / P0001.
SELECT throws_ok(
  $$INSERT INTO public.allergy_intolerances
      (patient_id, code_system, code_code, code_display, asserter)
    VALUES (
      'ba000000-0000-0000-0000-000000000001',
      'urn:wumi:allergen', 'sulfa', 'Sulfonamides (sulfa drugs)', 'practitioner')$$,
  '42501',
  'new row violates row-level security policy for table "allergy_intolerances"',
  '(9) PAT-05 the patient CANNOT INSERT an asserter=practitioner row (RLS WITH CHECK denies the forgery)'
);

-- 10. The clinician-asserted row still EXISTS after the patient's failed edit/delete
--     (the patient can still READ it — read-only provenance — it was never mutated).
SELECT results_eq(
  $$SELECT clinical_status FROM public.allergy_intolerances
      WHERE id = 'a1000000-0000-0000-0000-000000000001'$$,
  ARRAY['active'],
  '(10) PAT-05 the clinician fact is intact + still patient-readable after the denied edit/delete'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) Structural proof: NO RLS policy admits a client write to a practitioner row.
--     Every patient write policy's qual/with-check names asserter (= 'patient'); there is
--     no INSERT/UPDATE/DELETE policy whose expression admits asserter='practitioner'.
-- ══════════════════════════════════════════════════════════════════════════════
RESET ROLE;

-- 11. Every write (INSERT/UPDATE/DELETE) policy on allergy_intolerances constrains asserter
--     (i.e. mentions 'patient' in its USING/WITH CHECK) — so none admits a practitioner write.
--     (SELECT policies are read-side and excluded.) Count of write policies NOT mentioning the
--     asserter='patient' gate = 0.
SELECT is(
  (SELECT count(*)::int
     FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename  = 'allergy_intolerances'
      AND cmd IN ('INSERT', 'UPDATE', 'DELETE')
      AND COALESCE(qual, '') || COALESCE(with_check, '') NOT LIKE '%asserter%'),
  0,
  '(11) PAT-05 every write policy gates on asserter (none admits an asserter=practitioner client write)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) READ-projection side — Plan 03-04 …0051: api_get_my_medical_info() + api_search_codes.
--     Proves the app-boundary read spine: the owner sees BOTH layers with PLAINTEXT notes,
--     a direct cipher read is bytea, and the coded catalog search is scoped + honest.
-- ══════════════════════════════════════════════════════════════════════════════

-- Seed a patient-asserted CONDITION with a known encrypted note (as the superuser here — RESET
-- ROLE above) so the added_by_you plaintext-decrypt assertion has concrete content. Blood group
-- is a conditions row under urn:wumi:clinical-fact (…0049) — assert a patient-asserted one too.
INSERT INTO public.conditions
  (id, patient_id, code_system, code_code, code_display, clinical_status,
   verification_status, asserter, recorded_date, note_cipher)
VALUES (
  'c1000000-0000-0000-0000-000000000001',
  'ba000000-0000-0000-0000-000000000001',
  'urn:wumi:clinical-fact', 'blood-group', 'Blood group (ABO/Rh)', 'active',
  'unconfirmed', 'patient', now() - interval '5 days',
  authz.encrypt_phi('O positive (self-reported).')
);

-- Re-establish the OWNER's authenticated session for the DEFINER-RPC read assertions.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e2000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 12. The provider layer contains the clinician penicillin allergy (asserter=practitioner),
--     read-only to the patient — its code_display surfaces in provider_recorded.
SELECT is(
  (SELECT jsonb_path_query_array(
            public.api_get_my_medical_info(),
            '$.provider_recorded[*].code_display'
          ) @> '["Penicillin"]'::jsonb),
  true,
  '(12) …0051 api_get_my_medical_info: the clinician allergy appears in the provider_recorded layer'
);

-- 13. The clinician allergy's ENCRYPTED note is returned as PLAINTEXT in the provider layer
--     (proves the server-side authz.decrypt_phi path runs inside the DEFINER RPC).
SELECT is(
  (SELECT jsonb_path_query_array(
            public.api_get_my_medical_info(),
            '$.provider_recorded[*].note'
          ) @> '["Documented rash on penicillin during a prior admission."]'::jsonb),
  true,
  '(13) …0051 the provider note is DECRYPTED to plaintext by the DEFINER RPC (never ciphertext to the client)'
);

-- 14. The provider layer carries a MINIMAL provenance label (recorder_name only — never PHI):
--     the recorder's display_name resolves to "Dr Provenance".
SELECT is(
  (SELECT jsonb_path_query_array(
            public.api_get_my_medical_info(),
            '$.provider_recorded[*].provenance.recorder_name'
          ) @> '["Dr Provenance"]'::jsonb),
  true,
  '(14) …0051 the provider layer enriches a minimal provenance label (recorder_name) — never contact/PHI'
);

-- 15. The patient's OWN facts surface in the added_by_you layer with a plaintext note
--     (the blood-group condition seeded above, decrypted).
SELECT is(
  (SELECT jsonb_path_query_array(
            public.api_get_my_medical_info(),
            '$.added_by_you[*].note'
          ) @> '["O positive (self-reported)."]'::jsonb),
  true,
  '(15) …0051 the added_by_you layer returns the patient own facts with a decrypted plaintext note'
);

-- 16. A direct SELECT of note_cipher (as the patient) returns bytea — the decrypt path is
--     server-ONLY; the client can never read plaintext by selecting the cipher column directly.
SELECT is(
  (SELECT pg_typeof(note_cipher)::text
     FROM public.allergy_intolerances
    WHERE id = 'a1000000-0000-0000-0000-000000000001'),
  'bytea',
  '(16) …0051 a direct SELECT note_cipher returns bytea (plaintext read is server-only, T-03-13)'
);

-- 17. api_search_codes scopes to the requested system and returns the seeded allergen hit —
--     a "peni" query against urn:wumi:allergen returns Penicillin (≥1 row).
SELECT is(
  (SELECT jsonb_array_length(
            public.api_search_codes('urn:wumi:allergen', 'peni', 20)) >= 1),
  true,
  '(17) …0051 api_search_codes returns a scoped allergen hit (search, not free-type)'
);

-- 18. An unknown query term returns 0 rows (no fabricated matches).
SELECT is(
  (SELECT jsonb_array_length(
            public.api_search_codes('urn:wumi:allergen', 'zzz-no-such-allergen', 20))),
  0,
  '(18) …0051 api_search_codes returns 0 for an unknown term (no invented codes)'
);

-- 19. api_search_codes NEVER leaks another system's codes / a SNOMED code: a search of the
--     (registered-but-UNSEEDED) SNOMED system returns 0 rows, and an allergen search returns
--     ONLY urn:wumi:allergen-system rows (no cross-system bleed).
SELECT is(
  (SELECT jsonb_array_length(
            public.api_search_codes('http://snomed.info/sct', 'a', 50)) = 0
      AND NOT (SELECT bool_or((elem->>'system') <> 'urn:wumi:allergen')
                 FROM jsonb_array_elements(
                        public.api_search_codes('urn:wumi:allergen', 'a', 50)) elem)),
  true,
  '(19) …0051 api_search_codes never returns a SNOMED / cross-system code (scoped to p_system, DF-43)'
);

RESET ROLE;

-- 20. Both new functions are LANGUAGE plpgsql, SECURITY DEFINER, and REVOKE'd from PUBLIC/anon
--     (the DEFINER-read contract every api_* follows — never LANGUAGE sql, T-03-06).
SELECT is(
  (SELECT count(*)::int
     FROM pg_proc p
     JOIN pg_language l ON l.oid = p.prolang
    WHERE p.pronamespace = 'public'::regnamespace
      AND p.proname IN ('api_get_my_medical_info', 'api_search_codes')
      AND l.lanname = 'plpgsql'
      AND p.prosecdef                                    -- SECURITY DEFINER
      AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')),  -- REVOKE'd from anon
  2,
  '(20) …0051 api_get_my_medical_info + api_search_codes are plpgsql SECURITY DEFINER, REVOKE''d from anon'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) WRITE-path side — Plan 03-04 …0051 api_add/update/delete_my_asserted_fact.
--     Proves the genuine asserter='patient' write path (note encrypted server-side)
--     AND that a provider fact can never be forged/edited through the RPC (PAT-05).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e2000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 21. The owner CAN add a coded asserter='patient' condition with an encrypted note via the RPC —
--     it returns a new id AND the note round-trips as plaintext through api_get_my_medical_info.
SELECT lives_ok(
  $$SELECT public.api_add_my_asserted_fact(
      'condition', 'http://hl7.org/fhir/sid/icd-10', 'I10',
      'Essential (primary) hypertension', 'active', 'Runs in the family.')$$,
  '(21) …0051 the owner CAN add an asserter=patient coded fact (note encrypted server-side) via the RPC'
);

-- 22. That added note is DECRYPTED to plaintext in the added_by_you layer (the server-side
--     encrypt→decrypt round-trip works; the client never touches the key).
SELECT is(
  (SELECT public.api_get_my_medical_info()->'added_by_you' @> '[{"note":"Runs in the family."}]'::jsonb),
  true,
  '(22) …0051 the RPC-added note round-trips to plaintext (server-side authz.encrypt_phi/decrypt_phi)'
);

-- 23. The owner CANNOT edit a clinician (asserter=practitioner) fact via api_update_my_asserted_fact
--     — the RPC RAISEs not_authorized (WHERE asserter='patient' matches 0 rows). PAT-05 / T-03-12.
SELECT throws_ok(
  $$SELECT public.api_update_my_asserted_fact(
      'allergy', 'a1000000-0000-0000-0000-000000000001', 'inactive', 'forged')$$,
  'P0001',
  'not_authorized',
  '(23) …0051 the owner CANNOT edit a clinician fact through the write RPC (PAT-05 — not_authorized)'
);

-- 24. THE KEY THE CLIENT ACTUALLY READS. Rows 12-15 above assert the layer SPLIT, which
--     the function computes from a SIBLING column (`WHERE i.asserter = 'patient'`) that is
--     never projected into the item. So the split was green for a year while every item
--     reached the client WITHOUT an `asserter` key, and `AssertedFact.fromJson` degraded
--     the missing value to `practitioner` -- badging the patient's own facts as their
--     provider's and making `isEditable` false, so edit/delete had no tap path (M-045).
--     Asserting the DISTINCT set (not a count) keeps this fixture-independent, and it goes
--     RED both ways: a missing key yields [null], an empty layer yields NULL.
SELECT is(
  (SELECT jsonb_agg(DISTINCT e->>'asserter')
     FROM jsonb_array_elements(public.api_get_my_medical_info()->'added_by_you') e),
  '["patient"]'::jsonb,
  '(24) …0129 every added_by_you item CARRIES asserter=patient (the client reads the key, not the split)'
);

-- 25. The same contract on the other layer -- the discriminating half. If 24 passed merely
--     because something defaulted every item to 'patient', this row would fail.
SELECT is(
  (SELECT jsonb_agg(DISTINCT e->>'asserter')
     FROM jsonb_array_elements(public.api_get_my_medical_info()->'provider_recorded') e),
  '["practitioner"]'::jsonb,
  '(25) …0129 every provider_recorded item CARRIES asserter=practitioner (the inverse control)'
);


RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
