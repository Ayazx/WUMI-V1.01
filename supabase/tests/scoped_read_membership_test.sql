-- Authorization regression on synthetic fixture records. All changes roll back.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(6);
INSERT INTO public.facilities (id, name, type)
VALUES ('fa220000-0000-0000-0000-000000000001', 'Scope regression clinic', 'clinic');
SELECT set_config('wumi.scope_owned', (
  SELECT fm.facility_id::text FROM public.facility_memberships fm
  WHERE fm.user_id = 'd0000000-0000-0000-0000-000000000002' AND fm.facility_id IS NOT NULL
    AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ORDER BY fm.facility_id LIMIT 1
), true);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"d0000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT ok(public.api_get_clinician_summary('e0000000-0000-0000-0000-0000000000d1',
  p_organization_id => current_setting('wumi.scope_owned')::uuid) ? 'summary',
  'An active facility member can read the scoped clinical summary');
SELECT ok(public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1',
  current_setting('wumi.scope_owned')::uuid) ->> 'resourceType' = 'Bundle',
  'An active facility member can export the scoped FHIR record');
SELECT ok(public.api_validate_fhir_export('e0000000-0000-0000-0000-0000000000d1',
  current_setting('wumi.scope_owned')::uuid) ? 'ok', 'Scoped validation retains the public contract');
SELECT throws_ok($$SELECT public.api_get_clinician_summary('e0000000-0000-0000-0000-0000000000d1',
  p_organization_id => 'fa220000-0000-0000-0000-000000000001')$$, 'P0001', 'not_authorized',
  'An unavailable facility is refused before clinical summary disclosure');
SELECT throws_ok($$SELECT public.api_export_fhir_bundle('e0000000-0000-0000-0000-0000000000d1',
  'fa220000-0000-0000-0000-000000000001')$$, 'P0001', 'not_authorized',
  'An unavailable facility is refused before record export');
SELECT throws_ok($$SELECT public.api_validate_fhir_export('e0000000-0000-0000-0000-0000000000d1',
  'fa220000-0000-0000-0000-000000000001')$$, 'P0001', 'not_authorized',
  'An unavailable facility is refused before validation');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
