BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(11);

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;
SELECT set_config('wumi.mobile_doc', '{"version":1,"template":"acute-gp","fields":[{"key":"negativeSymptoms","label":"Symptoms explicitly denied","value":"Chest pain"},{"key":"examScope","label":"Examination scope","value":"Not examined"}]}', true);
SELECT set_config('wumi.mobile_dx', '[{"display":"Provisional diagnosis: Cough","note":"Provisional diagnosis: Cough"}]', true);
SELECT set_config('wumi.mobile_vitals', '[{"loinc_code":"8480-6","label":"Systolic blood pressure","value":117,"unit":"mm[Hg]"}]', true);

SELECT set_config('wumi.mobile_call', format(
  'SELECT public.api_commit_mobile_consultation(%L,%L,%L,NULL,NULL,%L,%L,%L,%L,NULL,NULL,%L,%L)',
  'f9990000000000000000000000000001','e0000000-0000-0000-0000-0000000000d1',
  '00000000-0000-0000-0000-0000000000c1','Cough','Under evaluation',
  current_setting('wumi.mobile_doc'),'AMB',current_setting('wumi.mobile_dx'),
  current_setting('wumi.mobile_vitals')
), true);
SELECT set_config('wumi.mobile_signed', public.api_commit_mobile_consultation(
  'f9990000000000000000000000000001','e0000000-0000-0000-0000-0000000000d1',
  '00000000-0000-0000-0000-0000000000c1', NULL, NULL, 'Cough', 'Under evaluation',
  current_setting('wumi.mobile_doc')::jsonb, 'AMB', NULL, NULL,
  current_setting('wumi.mobile_dx')::jsonb, current_setting('wumi.mobile_vitals')::jsonb
)::text, true);

SELECT is(public.api_get_encounter_visit(current_setting('wumi.mobile_signed')::uuid)->>'status',
  'finished', 'Mobile request signs the encounter');
SELECT is(public.api_get_encounter_visit(current_setting('wumi.mobile_signed')::uuid)->>'note',
  E'Symptoms explicitly denied: Chest pain\n\nExamination scope: Not examined\n\nAssessment: Under evaluation',
  'Existing clients read the signed narrative with its qualifiers');
SELECT is(public.api_read_consultation(current_setting('wumi.mobile_signed')::uuid,
  '00000000-0000-0000-0000-0000000000c1')->'document', current_setting('wumi.mobile_doc')::jsonb,
  'The structured document is available alongside the narrative');
SELECT results_eq(current_setting('wumi.mobile_call'),
  format('VALUES (%L::uuid)', current_setting('wumi.mobile_signed')),
  'An identical signing retry returns the original encounter');
SELECT throws_ok(replace(current_setting('wumi.mobile_call'), '''Under evaluation''', '''Replaced assessment'''),
  'P0001', 'encounter_conflict', 'The key cannot sign a different request');
SELECT throws_ok(replace(current_setting('wumi.mobile_call'),
    '00000000-0000-0000-0000-0000000000c1', 'ffffffff-ffff-ffff-ffff-ffffffffffff'),
  'P0001', 'not_authorized', 'The caller cannot sign or replay across facilities');

RESET ROLE;
SELECT is((SELECT count(*) FROM public.encounter_diagnoses
  WHERE encounter_id = current_setting('wumi.mobile_signed')::uuid
    AND code_system IS NULL), 1::bigint, 'Provisional diagnosis was recorded as narrative once');
SELECT is((SELECT count(*) FROM public.observations
  WHERE encounter_id = current_setting('wumi.mobile_signed')::uuid AND code_code='8480-6'),
  1::bigint, 'Observation was recorded once');
SELECT set_config('wumi.mobile_before', (SELECT count(*) FROM public.encounters
  WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1')::text, true);
SET LOCAL ROLE authenticated;
SELECT throws_ok(replace(replace(current_setting('wumi.mobile_call'), 'f9990000000000000000000000000001',
    'f9990000000000000000000000000002'), '"value":117', '"value":"invalid"'),
  'P0001', 'invalid_argument', 'An invalid child measurement rejects signing');

RESET ROLE;
SELECT is((SELECT count(*) FROM public.encounters
  WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1')::text,
 current_setting('wumi.mobile_before'), 'Child failure rolls back the draft and previous writes');
SELECT ok(NOT has_table_privilege('authenticated','authz.mobile_consultation_receipts','SELECT'),
  'Signing receipts are internal');
SELECT * FROM finish();
ROLLBACK;
