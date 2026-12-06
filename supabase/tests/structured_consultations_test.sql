BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(14);

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT set_config('wumi.cdoc', '{"version":1,"template":"acute-gp","fields":[{"key":"negativeSymptoms","label":"Symptoms explicitly denied","value":"Chest pain"},{"key":"examScope","label":"Examination scope","value":"Not examined"}]}', true);
SELECT set_config('wumi.cvisit', public.api_save_consultation(
  'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
  NULL, NULL, 'Cough', 'Under evaluation', current_setting('wumi.cdoc')::jsonb,
  p_request_id => '745c051c-008c-45a9-b22f-63c5a19a6cd2'
)::text, true);
SELECT set_config('wumi.cversion', public.api_read_consultation(
  current_setting('wumi.cvisit')::uuid, '00000000-0000-0000-0000-0000000000c1'
)->>'updated_at', true);

SELECT is(public.api_read_consultation(current_setting('wumi.cvisit')::uuid,
  '00000000-0000-0000-0000-0000000000c1')->'document', current_setting('wumi.cdoc')::jsonb,
  'Structured content is recoverable and retains explicit denials and exam scope');
SELECT is(public.api_get_encounter_visit(current_setting('wumi.cvisit')::uuid)->>'note',
  E'Symptoms explicitly denied: Chest pain\n\nExamination scope: Not examined\n\nAssessment: Under evaluation',
  'Legacy visit reader sees a clinical narrative in the same order');
SELECT is(public.api_save_consultation('e0000000-0000-0000-0000-0000000000d1',
  '00000000-0000-0000-0000-0000000000c1', NULL, NULL, 'Cough', 'Under evaluation',
  current_setting('wumi.cdoc')::jsonb, p_request_id => '745c051c-008c-45a9-b22f-63c5a19a6cd2')::text,
  current_setting('wumi.cvisit'), 'A repeated create request reopens the same encounter');
SELECT throws_ok(format('SELECT public.api_save_consultation(%L,%L,null,null,%L,%L,%L,p_request_id=>%L)',
  'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
  'Different reason', 'Under evaluation', current_setting('wumi.cdoc'),
  '745c051c-008c-45a9-b22f-63c5a19a6cd2'), 'P0001', 'idempotency_conflict',
  'The same request key cannot silently accept changed clinical information');
SELECT throws_ok(format('SELECT public.api_read_consultation(%L,%L)', current_setting('wumi.cvisit'),
  'ffffffff-ffff-ffff-ffff-ffffffffffff'), 'P0001', 'not_authorized', 'Other facility scope is refused');
SELECT throws_ok(format('SELECT public.api_save_consultation(%L,%L,%L,null,null,null,%L)',
  'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
  current_setting('wumi.cvisit'), current_setting('wumi.cdoc')),
  'P0001', 'encounter_conflict', 'Existing drafts require a reviewed version');
SELECT throws_ok(format('SELECT public.api_finalize_consultation(%L,%L,%L)', current_setting('wumi.cvisit'),
  '00000000-0000-0000-0000-0000000000c1', (current_setting('wumi.cversion')::timestamptz - interval '1 second')::text),
  'P0001', 'encounter_conflict', 'An outdated draft cannot be signed from the consultation editor');
SELECT throws_ok(format('SELECT public.api_save_consultation(%L,%L,%L,%L,null,null,%L)',
  'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
  current_setting('wumi.cvisit'), current_setting('wumi.cversion'),
  '{"version":1,"template":"acute-gp","fields":[{"key":"exam","label":"Exam","value":"No exam"},{"key":"exam","label":"Exam","value":"Exam done"}]}'),
  'P0001', 'invalid_argument', 'A document cannot contain multiple conflicting values for the same field');

SELECT is(public.api_save_encounter('e0000000-0000-0000-0000-0000000000d1',
  '00000000-0000-0000-0000-0000000000c1', 'AMB', 'Cough', 'Legacy-edited note', NULL,
  current_setting('wumi.cvisit')::uuid)::text, current_setting('wumi.cvisit'),
  'An existing client can still edit a draft through its established API');
SELECT is(public.api_read_consultation(current_setting('wumi.cvisit')::uuid,
  '00000000-0000-0000-0000-0000000000c1')->>'stale', 'true',
  'Structured data superseded by a legacy editor is marked stale');
SELECT is(public.api_read_consultation(current_setting('wumi.cvisit')::uuid,
  '00000000-0000-0000-0000-0000000000c1')->'document', 'null'::jsonb,
  'Superseded fields are not returned as current');
SELECT is(public.api_finalize_consultation(current_setting('wumi.cvisit')::uuid,
  '00000000-0000-0000-0000-0000000000c1', current_setting('wumi.cversion')::timestamptz)::text,
  current_setting('wumi.cvisit'), 'A current version signs through the existing lifecycle');
SELECT is(public.api_get_encounter_visit(current_setting('wumi.cvisit')::uuid)->>'status', 'finished',
  'The signed status is visible to existing record consumers');

RESET ROLE;
SELECT ok(NOT has_table_privilege('authenticated','authz.consultation_documents','SELECT'),
  'Authenticated clients cannot read stored consultation rows directly');
SELECT * FROM finish();
ROLLBACK;
