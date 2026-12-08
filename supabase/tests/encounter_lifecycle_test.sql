-- ════════════════════════════════════════════════════════════════════════════
-- Phase-4 · ENCOUNTER LIFECYCLE + child-write immutability (ENC-02 / D4-14..19) —
-- GREENED BY PLAN 04-04 (…0060). The Wave-0 skip-gates are now real proofs.
-- ════════════════════════════════════════════════════════════════════════════
-- Proves (RESEARCH §Pattern 2/3, plan <acceptance_criteria>):
--   • api_save_encounter (NULL id) → status 'in-progress' (draft); finalize → 'finished';
--     a save-UPDATE on a finalized id RAISEs encounter_not_editable; on a non-existent id
--     RAISEs encounter_not_found (Review LOW).
--   • Multiple ICD-10 dx via encounter_diagnoses + a free-text fallback (NULL code + note);
--     a bad/unseeded code is rejected by the composite-code FK; a half-coded row by the CHECK;
--     a fully-coded confirmed dx also creates/links an active conditions problem (D4-16).
--   • Child-write immutability (consensus HIGH #1): api_add_encounter_diagnosis AND
--     api_record_observation on a FINALIZED encounter RAISE linked_encounter_locked_or_invalid.
--   • Ownership derivation (consensus HIGH #2): a child write by a provider at a DIFFERENT
--     facility (derived-org mismatch) is rejected.
--   • Addendum → status 'amended' + a NEW encounter_addenda cipher row + a provenance AMEND row,
--     with the ORIGINAL note/assessment ciphers byte-identical (append-only, Review HIGH).
--   • Vitals stored PLAIN typed (value_quantity, NOT bytea); the narratives ARE bytea (encrypted).
--   • encounter_diagnoses + encounter_addenda carry the authz.audit_row() AFTER trigger.
--
-- JWT context per test user (mirrors clinical_write_rpc_test.sql):
--   SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims','{"sub":"<uuid>"}',true);
-- The generated encounter id is threaded via a role-independent custom GUC (wumi.test_enc) set
-- from api_save_encounter's return, so a subquery under RLS is never needed.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(28);

-- ── Real seam anchors (flipped GREEN by Plan 04-04) ─────────────────────────
SELECT ok(
  to_regclass('public.encounters') IS NOT NULL,
  '(1) public.encounters exists — Plan 04-04 documents into it via api_save_encounter');
SELECT ok(
  to_regclass('public.encounter_diagnoses') IS NOT NULL,
  '(2) public.encounter_diagnoses exists — the multi-dx link table (…0060)');
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'public' AND p.proname = 'api_save_encounter'),
  '(3) public.api_save_encounter exists — the encounter write RPC (…0060)');

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures — self-contained (never depends on seed.sql → cloud-portable). Prefixes
-- a6… (providers) / f6… (facilities) / b6… (patient), distinct from every other cohort.
--   a6…01  doctor @ f6…01 (holds encounter.write + observation.write via role='doctor')
--   a6…02  doctor @ f6…02 (a DIFFERENT facility — the derived-org-mismatch deny path)
--   b6…01  an unclaimed patient (user_id NULL)
-- The on_auth_user_created trigger makes each inserted auth user coarse-active (Path 3).
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a6000000-0000-0000-0000-000000000001','authenticated','authenticated','enc_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a6000000-0000-0000-0000-000000000002','authenticated','authenticated','enc_otherfac@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a6000000-0000-0000-0000-000000000003','authenticated','authenticated','enc_nurse@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f6000000-0000-0000-0000-000000000001','Encounter Test Facility A'),
  ('f6000000-0000-0000-0000-000000000002','Encounter Test Facility B');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a6000000-0000-0000-0000-000000000001','f6000000-0000-0000-0000-000000000001','doctor'),
  ('a6000000-0000-0000-0000-000000000002','f6000000-0000-0000-0000-000000000002','doctor'),
  ('a6000000-0000-0000-0000-000000000003','f6000000-0000-0000-0000-000000000001','nurse');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b6000000-0000-0000-0000-000000000001', NULL, authz.issue_app_id(),
        'Bilal', 'Ahmed', 'male', '1980-05-06');

-- A superuser-owned temp store for the pre-addendum cipher bytes (read/written under RESET ROLE).
CREATE TEMP TABLE _cip (k text PRIMARY KEY, v bytea);

-- ════════════════════════════════════════════════════════════════════════════
-- (A) As the treating doctor (a6…01) — document an in-progress encounter.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a6000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- Create the draft (NULL id) — mints the …0038 branch-2 grant; thread the id via a GUC.
SELECT set_config('wumi.test_enc',
  public.api_save_encounter(
    'b6000000-0000-0000-0000-000000000001',
    'f6000000-0000-0000-0000-000000000001',
    'AMB',
    'Follow-up — poor glycaemic control',
    'Uptitrate metformin; review in 2 weeks',
    'Assessment: T2DM with suboptimal control; HTN stable',
    NULL, NULL, NULL)::text, true);

-- Two coded ICD-10 diagnoses (I10 + E11.9 are seeded …0028) + a free-text fallback (NULL code + note).
SELECT public.api_add_encounter_diagnosis(
  current_setting('wumi.test_enc')::uuid, 'http://hl7.org/fhir/sid/icd-10', 'I10', 'Essential hypertension', 1, NULL);
SELECT public.api_add_encounter_diagnosis(
  current_setting('wumi.test_enc')::uuid, 'http://hl7.org/fhir/sid/icd-10', 'E11.9', 'Type 2 diabetes mellitus', 2, NULL);
SELECT public.api_add_encounter_diagnosis(
  current_setting('wumi.test_enc')::uuid, NULL, NULL, NULL, 3, 'Uncatalogued rare syndrome (free-text fallback)');

-- Record a vital while in-progress (HR 82) — plain typed value[x]; auto-flows to trends.
SELECT public.api_record_observation(
  current_setting('wumi.test_enc')::uuid, 'http://loinc.org', '8867-4', 'Heart rate', 82, 'beats/min', NULL, NULL);

-- A bad/unseeded ICD-10 code is rejected by the composite-code FK (while still in-progress).
SELECT throws_ok(
  $$SELECT public.api_add_encounter_diagnosis(current_setting('wumi.test_enc')::uuid,
      'http://hl7.org/fhir/sid/icd-10', 'ZZZ99', 'Bogus', 9, NULL)$$,
  '23503',
  NULL,
  '(8) an unseeded ICD-10 code is rejected by the composite-code FK (foreign_key_violation)');

-- A half-coded row (system set, code NULL) is rejected by the fully-coded-XOR-free-text CHECK.
SELECT throws_ok(
  $$SELECT public.api_add_encounter_diagnosis(current_setting('wumi.test_enc')::uuid,
      'http://hl7.org/fhir/sid/icd-10', NULL, 'Half-coded', 9, NULL)$$,
  '23514',
  NULL,
  '(9) a half-coded dx (system set, code NULL) is rejected by the CHECK (check_violation)');

-- ── Ownership derivation (consensus HIGH #2): a provider at a DIFFERENT facility is rejected ──
SELECT set_config('request.jwt.claims',
  '{"sub":"a6000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_add_encounter_diagnosis(current_setting('wumi.test_enc')::uuid,
      'http://hl7.org/fhir/sid/icd-10', 'I10', 'Essential hypertension', 1, NULL)$$,
  'P0001', 'not_authorized',
  '(13) a diagnosis by a provider at a DIFFERENT facility (derived-org mismatch) is rejected');

RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- (B) Superuser side-effect checks on the in-progress encounter (RLS-bypassed).
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT status FROM public.encounters WHERE id = current_setting('wumi.test_enc')::uuid),
  'in-progress',
  '(4) api_save_encounter (NULL id) created a status=in-progress draft');

SELECT is(
  (SELECT count(*)::int FROM public.encounter_diagnoses
     WHERE encounter_id = current_setting('wumi.test_enc')::uuid AND code_code IS NOT NULL),
  2,
  '(5) two coded ICD-10 diagnoses were inserted (multi-dx)');

SELECT is(
  (SELECT count(*)::int FROM public.encounter_diagnoses
     WHERE encounter_id = current_setting('wumi.test_enc')::uuid AND code_code IS NULL),
  1,
  '(6) the free-text fallback dx (NULL code + note) was inserted');

SELECT ok(
  EXISTS (SELECT 1 FROM public.conditions
          WHERE patient_id = 'b6000000-0000-0000-0000-000000000001'
            AND code_system = 'http://hl7.org/fhir/sid/icd-10' AND code_code = 'I10'
            AND asserter = 'practitioner' AND clinical_status = 'active'
            AND source_encounter_id = current_setting('wumi.test_enc')::uuid),
  '(7) a fully-coded CONFIRMED dx also created/linked an active conditions problem (D4-16)');

SELECT ok(
  EXISTS (SELECT 1 FROM public.observations
          WHERE encounter_id = current_setting('wumi.test_enc')::uuid
            AND value_type = 'quantity' AND value_quantity = 82 AND value_unit = 'beats/min'),
  '(10) the vital is stored PLAIN typed (value_quantity, NOT bytea)');

SELECT ok(
  (SELECT reason_narrative_cipher IS NOT NULL AND note_cipher IS NOT NULL AND assessment_cipher IS NOT NULL
     FROM public.encounters WHERE id = current_setting('wumi.test_enc')::uuid),
  '(11) the reason/note/assessment narratives are encrypted (bytea, non-null)');

SELECT is(
  (SELECT authz.decrypt_phi(note_cipher) FROM public.encounters WHERE id = current_setting('wumi.test_enc')::uuid),
  'Uptitrate metformin; review in 2 weeks',
  '(12) the note cipher round-trips through authz.encrypt_phi/decrypt_phi (genuinely encrypted)');

-- Capture the ORIGINAL note + assessment ciphers BEFORE the addendum (append-only proof).
INSERT INTO _cip
  SELECT 'note', note_cipher FROM public.encounters WHERE id = current_setting('wumi.test_enc')::uuid;
INSERT INTO _cip
  SELECT 'assess', assessment_cipher FROM public.encounters WHERE id = current_setting('wumi.test_enc')::uuid;

-- ════════════════════════════════════════════════════════════════════════════
-- (C) Finalize, then prove read-only + child immutability, then the addendum.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
-- Matrix D86: a colleague at the same facility cannot sign the doctor's visit.
SELECT set_config('request.jwt.claims',
  '{"sub":"a6000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT throws_ok(format('SELECT public.api_finalize_encounter(%L)', current_setting('wumi.test_enc')),
  'P0001', 'encounter_sign_author_only', '(D86) a nurse cannot sign another clinician''s visit');
SELECT set_config('request.jwt.claims',
  '{"sub":"a6000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT public.api_finalize_encounter(current_setting('wumi.test_enc')::uuid);
RESET ROLE;

SELECT is(
  (SELECT status FROM public.encounters WHERE id = current_setting('wumi.test_enc')::uuid),
  'finished',
  '(14) api_finalize_encounter flipped status → finished');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a6000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- A save-UPDATE on the FINALIZED encounter → encounter_not_editable (read-only, T-04-11).
SELECT throws_ok(
  $$SELECT public.api_save_encounter('b6000000-0000-0000-0000-000000000001',
      'f6000000-0000-0000-0000-000000000001','AMB','x','y','z',
      current_setting('wumi.test_enc')::uuid, NULL, NULL)$$,
  'P0001', 'encounter_not_editable',
  '(15) a save-UPDATE on a FINALIZED encounter raises encounter_not_editable');

-- A save-UPDATE on a NON-EXISTENT id -> not_authorized (DB-11).
SELECT throws_ok(
  $$SELECT public.api_save_encounter('b6000000-0000-0000-0000-000000000001',
      'f6000000-0000-0000-0000-000000000001','AMB','x','y','z',
      '00000000-0000-0000-0000-0000000000ff', NULL, NULL)$$,
  'P0001', 'not_authorized',
  '(16) a save-UPDATE on a non-existent encounter id raises not_authorized');

-- Child-write immutability (consensus HIGH #1): a dx / an observation on the finalized encounter.
SELECT throws_ok(
  $$SELECT public.api_add_encounter_diagnosis(current_setting('wumi.test_enc')::uuid,
      'http://hl7.org/fhir/sid/icd-10', 'I10', 'Essential hypertension', 1, NULL)$$,
  'P0001', 'linked_encounter_locked_or_invalid',
  '(17) a diagnosis on a FINALIZED encounter raises linked_encounter_locked_or_invalid');

SELECT throws_ok(
  $$SELECT public.api_record_observation(current_setting('wumi.test_enc')::uuid,
      'http://loinc.org', '8867-4', 'Heart rate', 90, 'beats/min', NULL, NULL)$$,
  'P0001', 'linked_encounter_locked_or_invalid',
  '(18) an observation on a FINALIZED encounter raises linked_encounter_locked_or_invalid');

-- The sanctioned append: an addendum flips the encounter to 'amended'.
SELECT public.api_add_encounter_addendum(
  current_setting('wumi.test_enc')::uuid, 'Addendum: BP re-checked at discharge, stable.');
RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- (D) Addendum side-effects + the append-only guarantee (original ciphers unchanged).
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT status FROM public.encounters WHERE id = current_setting('wumi.test_enc')::uuid),
  'amended',
  '(19) the addendum flipped the encounter status → amended');

SELECT is(
  (SELECT count(*)::int FROM public.encounter_addenda
     WHERE encounter_id = current_setting('wumi.test_enc')::uuid),
  1,
  '(20) a NEW encounter_addenda cipher row was created');

SELECT ok(
  (SELECT note_cipher IS NOT NULL FROM public.encounter_addenda
     WHERE encounter_id = current_setting('wumi.test_enc')::uuid),
  '(21) the addendum note is encrypted (bytea) in its dedicated cipher table');

SELECT ok(
  EXISTS (SELECT 1 FROM public.provenance
          WHERE target_table = 'encounters' AND target_row_id = current_setting('wumi.test_enc')::uuid
            AND activity = 'AMEND'),
  '(22) a provenance AMEND (who/when) row was written for the addendum');

SELECT is(
  (SELECT note_cipher FROM public.encounters WHERE id = current_setting('wumi.test_enc')::uuid),
  (SELECT v FROM _cip WHERE k = 'note'),
  '(23) the ORIGINAL note cipher is byte-identical after the addendum (append-only, never rewritten)');

SELECT is(
  (SELECT assessment_cipher FROM public.encounters WHERE id = current_setting('wumi.test_enc')::uuid),
  (SELECT v FROM _cip WHERE k = 'assess'),
  '(24) the ORIGINAL assessment cipher is byte-identical after the addendum (append-only)');

-- ── The D2-18 audit-trigger coverage for the two new PHI tables ─────────────
SELECT ok(
  EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_proc p ON t.tgfoid = p.oid JOIN pg_namespace n ON p.pronamespace = n.oid
          WHERE t.tgrelid = 'public.encounter_diagnoses'::regclass
            AND n.nspname = 'authz' AND p.proname = 'audit_row' AND NOT t.tgisinternal),
  '(25) encounter_diagnoses carries the authz.audit_row() AFTER trigger');

SELECT ok(
  EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_proc p ON t.tgfoid = p.oid JOIN pg_namespace n ON p.pronamespace = n.oid
          WHERE t.tgrelid = 'public.encounter_addenda'::regclass
            AND n.nspname = 'authz' AND p.proname = 'audit_row' AND NOT t.tgisinternal),
  '(26) encounter_addenda carries the authz.audit_row() AFTER trigger');

-- (27) G-25 — creating a draft leaves a Provenance row naming the clinician who wrote it.
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.provenance
    WHERE target_table = 'encounters'
      AND target_row_id = current_setting('wumi.test_enc')::uuid
      AND activity = 'CREATE'
      AND agent_user_id = 'a6000000-0000-0000-0000-000000000001'),
  '(27) G-25: creating an encounter writes a Provenance row naming its author');

SELECT * FROM finish();

ROLLBACK;
