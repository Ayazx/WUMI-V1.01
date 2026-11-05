-- api_list_patient_encounters — clinician read path for encrypted narratives.
-- Direct select on public.encounters is patient-self only, so this RPC must
-- gate on auth + active provider + whole-record access and audit the read.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(3);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'api_list_patient_encounters'
  ),
  '(1) api_list_patient_encounters exists'
);

-- Anonymous caller is rejected before any row is touched.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":null}', true);

SELECT throws_ok(
  $$ SELECT * FROM public.api_list_patient_encounters('e0000000-0000-0000-0000-0000000000d1') $$,
  'P0001',
  'not_authenticated',
  '(2) an unauthenticated caller cannot list encounters'
);

-- A seeded clinician in the doctor role completes without raising.
RESET ROLE;
SELECT set_config(
  'request.jwt.claims',
  json_build_object(
    'sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev')
  )::text,
  true
);
SET LOCAL ROLE authenticated;

SELECT lives_ok(
  $$ SELECT * FROM public.api_list_patient_encounters('e0000000-0000-0000-0000-0000000000d1') $$,
  '(3) a seeded clinician can read the encounter list'
);

SELECT * FROM finish();

ROLLBACK;
