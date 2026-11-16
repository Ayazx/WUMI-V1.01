-- ════════════════════════════════════════════════════════════════════════════
-- P-09 / G-60..G-64 — terminology artefacts, version pins, alias search, review, unit queue.
-- ════════════════════════════════════════════════════════════════════════════
-- ALLOW + specific DENY + audit assertions. Every rule is enforced in the database:
-- the version pin is a trigger, the review is append-only by trigger, and the catalog-derivative
-- of the audit gate is asserted for the two NEW tables. Transaction-wrapped → cloud-safe.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(32);

-- ── Fixture: one facility, an authorised admin, an unauthorised doctor, an outsider ──────────────
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000001','authenticated','authenticated','term_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000002','authenticated','authenticated','term_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000003','authenticated','authenticated','term_outside@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES
  ('eb000000-0000-0000-0000-000000000001','Terminology Test Clinic','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ea000000-0000-0000-0000-000000000001','eb000000-0000-0000-0000-000000000001','clinic_admin'),
  ('ea000000-0000-0000-0000-000000000002','eb000000-0000-0000-0000-000000000001','doctor');
INSERT INTO public.patients (id, app_id, given_name, family_name)
VALUES ('ec000000-0000-0000-0000-000000000001','TERM-PAT','Term','PinTest');

-- ══════════════════════════════════════════════════════════════════════════════
-- G-60 — CodeSystem + ValueSet artefacts for every system that actually has codes
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  (SELECT count(*)::int FROM public.code_systems cs
    WHERE cs.code_system_resource IS NOT NULL
      AND cs.code_system_resource ->> 'resourceType' = 'CodeSystem'
      AND cs.value_set_resource ->> 'resourceType' = 'ValueSet'),
  (SELECT count(DISTINCT system)::int FROM public.codes),
  '(1) every system in codes has a CodeSystem + ValueSet artefact row');

SELECT ok(
  NOT EXISTS (SELECT 1 FROM public.code_systems cs
               WHERE cs.system = 'http://snomed.info/sct'
                 AND cs.code_system_resource IS NOT NULL),
  '(2) SNOMED (registered, unseeded) gets NO fabricated artefact');

SELECT ok(
  (SELECT jsonb_array_length(public.api_list_terminology_artifacts()) >= 7),
  '(3) the artefact read RPC returns the terminologies (no external dependency)');

-- ══════════════════════════════════════════════════════════════════════════════
-- G-61 — version pinned per coded use, by trigger, unforgeable, honest on uncoded rows
-- ══════════════════════════════════════════════════════════════════════════════
SELECT lives_ok(
  $$INSERT INTO public.observations
      (id, patient_id, status, code_system, code_code, value_type, value_quantity, value_unit)
    VALUES ('ed000000-0000-0000-0000-000000000001','ec000000-0000-0000-0000-000000000001',
            'final','http://loinc.org','8480-6','quantity',120,'mmHg')$$,
  '(4) a coded observation inserts with the pin trigger active');

SELECT is(
  (SELECT terminology_version FROM public.observations
    WHERE id = 'ed000000-0000-0000-0000-000000000001'),
  (SELECT version FROM public.code_systems WHERE system = 'http://loinc.org'),
  '(5) the observation carries the version of the code system it used');

SELECT lives_ok(
  $$INSERT INTO public.observations
      (id, patient_id, status, code_system, code_code, value_type, value_quantity, value_unit)
    VALUES ('ed000000-0000-0000-0000-000000000003','ec000000-0000-0000-0000-000000000001',
            'final','urn:wumi:formulary','METF-500','quantity',500,'mg')$$,
  '(6) a formulary-coded observation inserts');

SELECT is(
  (SELECT terminology_version FROM public.observations
    WHERE id = 'ed000000-0000-0000-0000-000000000003'),
  (SELECT version FROM public.code_systems WHERE system = 'urn:wumi:formulary'),
  '(7) the pin follows the SYSTEM, not a hardcoded LOINC value');

SELECT lives_ok(
  $$INSERT INTO public.observations
      (id, patient_id, status, code_system, code_code, value_type, value_quantity, value_unit, terminology_version)
    VALUES ('ed000000-0000-0000-0000-000000000004','ec000000-0000-0000-0000-000000000001',
            'final','http://loinc.org','8480-6','quantity',130,'mmHg','FAKE-VERSION')$$,
  '(8) a writer may attempt to supply a version');

SELECT is(
  (SELECT terminology_version FROM public.observations
    WHERE id = 'ed000000-0000-0000-0000-000000000004'),
  (SELECT version FROM public.code_systems WHERE system = 'http://loinc.org'),
  '(9) the trigger OVERWRITES a forged version - the database owns the pin');

SELECT lives_ok(
  $$INSERT INTO public.observations
      (id, patient_id, status, value_type, value_string)
    VALUES ('ed000000-0000-0000-0000-000000000005','ec000000-0000-0000-0000-000000000001',
            'final','string','free text, no code')$$,
  '(10) an uncoded observation is still allowed');

SELECT ok(
  (SELECT terminology_version IS NULL FROM public.observations
    WHERE id = 'ed000000-0000-0000-0000-000000000005'),
  '(11) an uncoded row honestly has no version (nothing was pinned)');

-- ══════════════════════════════════════════════════════════════════════════════
-- G-62 — alias search through the existing seeded-only ("blind") code path
-- ══════════════════════════════════════════════════════════════════════════════
SELECT ok(
  public.api_search_codes('http://hl7.org/fhir/sid/icd-10','high blood pressure') @>
    jsonb_build_array(jsonb_build_object('system','http://hl7.org/fhir/sid/icd-10',
                                          'code','I10','display','Essential (primary) hypertension')),
  '(12) a synonym find its seeded code inside the scoped api_search_codes path');

SELECT is(
  jsonb_array_length(public.api_search_codes_by_alias('metformin')),
  2,
  '(13) cross-system alias search finds BOTH RxNorm and the local formulary code');

SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(public.api_search_codes_by_alias('metformin')) a
           WHERE a ->> 'matched_alias' = 'metformin'),
  '(14) the result names the alias that matched (no guesswork for the caller)');

SELECT is(
  public.api_search_codes_by_alias('zzzz-not-a-real-synonym-999'),
  '[]'::jsonb,
  '(15) the blind path cannot manufacture a code - an unknown alias returns nothing');

-- ══════════════════════════════════════════════════════════════════════════════
-- G-64 — unmapped units reported, not silently un-interpretable
-- ══════════════════════════════════════════════════════════════════════════════
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.api_list_unmapped_units()) u
               WHERE u ->> 'unit' = 'mmHg'),
  '(16) a mapped unit is NOT reported');

SELECT lives_ok(
  $$INSERT INTO public.observations
      (id, patient_id, status, code_system, code_code, value_type, value_quantity, value_unit)
    VALUES ('ed000000-0000-0000-0000-000000000006','ec000000-0000-0000-0000-000000000001',
            'final','http://loinc.org','8480-6','quantity',1,'furlongs/fortnight')$$,
  '(17) an unmapped unit can still be recorded (the report, not a silent refusal)');

SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(public.api_list_unmapped_units()) u
           WHERE u ->> 'unit' = 'furlongs/fortnight'
             AND u ->> 'source_table' = 'observations'
             AND (u ->> 'occurrences')::int >= 1),
  '(18) the unmapped unit appears on the queue with its source and count');

-- ══════════════════════════════════════════════════════════════════════════════
-- G-63 — code-set change review: propose, decide, append-only, audited, gated
-- ══════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT public.api_propose_terminology_change(
            'eb000000-0000-0000-0000-000000000001','urn:wumi:formulary','TEST-9',
            'Test generic 9','pk formulary gap - clinical review requested') ->> 'status'),
  'proposed',
  '(19) ALLOW: an authorised admin proposes a code-set change');

SELECT ok(
  EXISTS (SELECT 1 FROM authz.audit_log
           WHERE table_name = 'terminology_reviews' AND action = 'INSERT'
             AND actor_uid = 'ea000000-0000-0000-0000-000000000001'),
  '(20) the proposal is audited with its actor');

SELECT is(
  (SELECT public.api_decide_terminology_review(
            'eb000000-0000-0000-0000-000000000001',
            (SELECT id FROM public.terminology_reviews
              WHERE code = 'TEST-9' AND action = 'proposed' ORDER BY created_at DESC LIMIT 1),
            'approved','reviewed: real clinical need, sourced from DRAP') ->> 'status'),
  'approved',
  '(21) ALLOW: an authorised admin records a decision');

-- The decision is a NEW row; the proposal is never edited (append-only history).
SELECT ok(
  (SELECT count(*) = 1 FROM public.terminology_reviews
    WHERE code = 'TEST-9' AND action = 'proposed')
  AND (SELECT count(*) = 1 FROM public.terminology_reviews
        WHERE code = 'TEST-9' AND action = 'approved'
          AND proposal_id = (SELECT id FROM public.terminology_reviews
                              WHERE code = 'TEST-9' AND action = 'proposed')
          AND decided_by = 'ea000000-0000-0000-0000-000000000001'),
  '(22) the decision is a new row pointing at an UNTOUCHED proposal');

SELECT ok(
  EXISTS (SELECT 1 FROM authz.audit_log
           WHERE table_name = 'terminology_reviews' AND action = 'INSERT'
             AND actor_uid = 'ea000000-0000-0000-0000-000000000001'
             AND new_data ->> 'action' = 'approved'),
  '(23) the decision is audited with its actor and outcome');

SELECT throws_ok(
  $$UPDATE public.terminology_reviews SET rationale = 'rewritten' WHERE code = 'TEST-9'$$,
  'P0001', 'terminology_review_immutable',
  '(24) append-only: a review row cannot be edited');

SELECT throws_ok(
  $$DELETE FROM public.terminology_reviews WHERE code = 'TEST-9'$$,
  'P0001', 'terminology_review_immutable',
  '(25) append-only: a review row cannot be deleted');

SELECT ok(
  (SELECT count(*) = 2 FROM pg_trigger trg
     JOIN pg_proc pr ON trg.tgfoid = pr.oid
     JOIN pg_namespace pn ON pr.pronamespace = pn.oid
    WHERE pn.nspname = 'authz' AND pr.proname = 'audit_row'
      AND trg.tgrelid IN ('public.unit_map'::regclass, 'public.terminology_reviews'::regclass)
      AND NOT trg.tgisinternal),
  '(26) both new public tables carry the audit trigger (catalog gate)');

-- DENY: a doctor holds no terminology.review permission.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea000000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok(
  $$SELECT public.api_propose_terminology_change(
      'eb000000-0000-0000-0000-000000000001','urn:wumi:formulary','NOPE-1','x','rationale')$$,
  'P0001', 'not_authorized',
  '(27) DENY: a clinician without terminology.review cannot propose');

-- DENY: an account with no membership at all (the NULL-guard shape from G-86).
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea000000-0000-0000-0000-000000000003')::text, true);
SELECT throws_ok(
  $$SELECT public.api_decide_terminology_review(
      'eb000000-0000-0000-0000-000000000001',
      '00000000-0000-0000-0000-000000000000','approved','rationale')$$,
  'P0001', 'not_authorized',
  '(28) DENY: no membership means no review permission - and no NULL pass-through');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea000000-0000-0000-0000-000000000001')::text, true);
SELECT throws_ok(
  $$SELECT public.api_decide_terminology_review(
      'eb000000-0000-0000-0000-000000000001',
      (SELECT id FROM public.terminology_reviews WHERE code = 'TEST-9' AND action = 'proposed'),
      'maybe','rationale')$$,
  'P0001', 'invalid_decision',
  '(29) DENY: only approved/rejected are decisions');

SELECT throws_ok(
  $$SELECT public.api_propose_terminology_change(
      'eb000000-0000-0000-0000-000000000001','urn:wumi:formulary','NOPE-2','x','   ')$$,
  'P0001', 'rationale_required',
  '(30) DENY: a change needs a rationale');

SELECT throws_ok(
  $$SELECT public.api_decide_terminology_review(
      'eb000000-0000-0000-0000-000000000001',
      (SELECT id FROM public.terminology_reviews WHERE code = 'TEST-9' AND action = 'proposed'),
      'approved','rationale')$$,
  'P0001', 'review_already_decided',
  '(31) a proposal cannot be decided twice');

SELECT throws_ok(
  $$SELECT public.api_propose_terminology_change(
      'eb000000-0000-0000-0000-000000000001','http://not-a-registered-system','X','x','rationale')$$,
  'P0001', 'unknown_code_system',
  '(32) DENY: an unregistered code system is refused');

SELECT * FROM finish();
ROLLBACK;
