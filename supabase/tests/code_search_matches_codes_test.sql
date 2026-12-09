-- 20261209000348: api_search_codes finds codes, treats % and _ literally, and ranks prefix hits first.
BEGIN;
SELECT plan(6);

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users ORDER BY created_at LIMIT 1), 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;

SELECT ok(public.api_search_codes('http://hl7.org/fhir/sid/icd-10', 'I10') @> '[{"code":"I10"}]', 'an ICD-10 code finds its row');
SELECT ok(public.api_search_codes('http://hl7.org/fhir/sid/icd-10', 'e11') @> '[{"code":"E11.9"}]', 'a code prefix matches, case-insensitive');
SELECT ok(public.api_search_codes('http://loinc.org', '718-7') @> '[{"code":"718-7"}]', 'a LOINC code finds its row');
SELECT is(jsonb_array_length(public.api_search_codes('http://hl7.org/fhir/sid/icd-10', '%')), 0, '% is literal, not a wildcard');
SELECT is(jsonb_array_length(public.api_search_codes('http://hl7.org/fhir/sid/icd-10', '_')), 0, '_ is literal, not a wildcard');
SELECT ok(public.api_search_codes('http://hl7.org/fhir/sid/icd-10', 'high blood pressure') @> '[{"code":"I10"}]', 'aliases still match');

SELECT * FROM finish();
ROLLBACK;
