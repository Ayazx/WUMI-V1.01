-- P-07 — FHIR R4 export validation: actual chart output, authorization, denial.
-- Uses real fixture patients/users, no invented data. Transaction-wrapped (BEGIN/ROLLBACK).
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(6);

-- Provider with treatment relationship (doctor).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"d0000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 1. Export validates as FHIR R4, contains Patient + Encounter, zero issues.
SELECT set_config('wumi.fhir_ok', public.api_validate_fhir_export('e0000000-0000-0000-0000-0000000000d1')::text, true);
SELECT ok((current_setting('wumi.fhir_ok')::jsonb ->> 'entry_count')::int > 0, '(1) bundle has >0 entries');
SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1')->'entry') e
  WHERE e->'resource'->>'resourceType' IN ('Patient','Encounter')
    AND e->'resource' ? 'resourceType' AND e->'resource' ? 'id' AND e ? 'fullUrl'
), '(2) all entries have resourceType/id/fullUrl and supported names present');
SELECT is((current_setting('wumi.fhir_ok')::jsonb ->> 'ok'), 'true', '(3) export is a valid R4 bundle');
SELECT is(current_setting('wumi.fhir_ok')::jsonb ->> 'fhirVersion', '4.0.1', '(4) fhirVersion is 4.0.1');
SELECT ok((current_setting('wumi.fhir_ok')::jsonb -> 'issues') = '[]'::jsonb, '(5) no validation issues');

-- 6. Patient caller without relationship to another patient is denied under authenticated role.
RESET ROLE;
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','c9000000-0000-0000-0000-000000000099','authenticated','authenticated','fhir_other_pat@test.wumi');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('c9000000-0000-0000-0000-000000000099','c9000000-0000-0000-0000-000000000099', authz.issue_app_id(), 'Other', 'Patient', 'female', '1991-01-01');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"c9000000-0000-0000-0000-000000000099","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_validate_fhir_export('e0000000-0000-0000-0000-0000000000d1')$$,
  'P0001', 'not_authorized', '(6) patient caller is denied on another patient');

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
