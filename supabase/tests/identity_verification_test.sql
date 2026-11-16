-- Identity verification substrate — the seam a national provider plugs into.
--
-- Covers the parts that must be true *before* any provider is licensed: an attempt
-- is an event, replay is free, a closed event cannot be re-settled, an outage is
-- not a verdict, biometrics need recorded consent, and only the adapter may write
-- an outcome. Nothing here needs NADRA.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(20);

-- ── substrate ───────────────────────────────────────────────────────────────
SELECT has_table('public', 'identity_providers', '(1) provider registry exists');
SELECT has_table('public', 'identity_services', '(2) service registry exists');
SELECT has_table('public', 'identity_verifications', '(3) verification event log exists');
SELECT has_column('public', 'patient_identifiers', 'verification_status',
                  '(4) the identifier carries verification state');
SELECT has_column('public', 'consents', 'purpose',
                  '(5) one consent engine, two purposes');

-- ── anonymous ───────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":null}', true);

SELECT throws_ok(
  $$ SELECT public.api_start_identity_verification(
       '00000000-0000-0000-0000-0000000000c1',
       'e0000000-0000-0000-0000-0000000000d1', 'mock.cnic', 'req-anon-0001') $$,
  'P0001', 'not_authenticated',
  '(6) an unauthenticated caller cannot start a verification'
);

-- ── a nurse may treat, not verify identity ──────────────────────────────────
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'nurse@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$ SELECT public.api_start_identity_verification(
       '00000000-0000-0000-0000-0000000000c1',
       'e0000000-0000-0000-0000-0000000000d1', 'mock.cnic', 'req-nurse-001') $$,
  'P0001', 'not_authorized',
  '(7) a nurse without identity.verify cannot start a verification'
);

-- ── clinic admin: start, replay, state ──────────────────────────────────────
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT is(
  (public.api_start_identity_verification(
     '00000000-0000-0000-0000-0000000000c1',
     'e0000000-0000-0000-0000-0000000000d1', 'mock.cnic', 'req-admin-0001') ->> 'status'),
  'pending',
  '(8) a clinic admin starts a pending verification'
);

SELECT set_config('test.verif',
  public.api_start_identity_verification(
    '00000000-0000-0000-0000-0000000000c1',
    'e0000000-0000-0000-0000-0000000000d1', 'mock.cnic', 'req-admin-0001') ->> 'id',
  true);

SELECT is(
  (public.api_start_identity_verification(
     '00000000-0000-0000-0000-0000000000c1',
     'e0000000-0000-0000-0000-0000000000d1', 'mock.cnic', 'req-admin-0001') ->> 'replayed'),
  'true',
  '(9) replaying the same request id returns the same event, marked replayed'
);

RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.identity_verifications
   WHERE organization_id = '00000000-0000-0000-0000-0000000000c1'
     AND request_id = 'req-admin-0001'),
  1,
  '(10) a replay creates no second row'
);

SELECT is(
  (SELECT verification_status FROM public.patient_identifiers
   WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1' AND type = 'cnic'),
  'pending',
  '(11) the identifier is pending while the check is open'
);

-- ── refusals that protect consent and honesty ───────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$ SELECT public.api_start_identity_verification(
       '00000000-0000-0000-0000-0000000000c1',
       'e0000000-0000-0000-0000-0000000000d1', 'nadra.bioverisys', 'req-bio-0001') $$,
  'P0001', 'verification_unavailable',
  '(12) a disabled provider cannot be called, licensed or not'
);

RESET ROLE;
INSERT INTO public.identity_services (code, provider_code, method, display, status)
VALUES ('mock.bio', 'mock', 'biometric_desktop', 'Mock biometric', 'enabled')
ON CONFLICT (code) DO NOTHING;

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$ SELECT public.api_start_identity_verification(
       '00000000-0000-0000-0000-0000000000c1',
       'e0000000-0000-0000-0000-0000000000d1', 'mock.bio', 'req-bio-0002') $$,
  'P0001', 'consent_required',
  '(13) biometric verification without recorded consent is refused'
);

RESET ROLE;
INSERT INTO public.consents (id, patient_id, grantee_type, grantee_facility_id, scope, status, purpose)
VALUES ('a5000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-0000000000d1',
        'facility', '00000000-0000-0000-0000-0000000000c1', 'whole', 'active', 'records.share')
ON CONFLICT (id) DO NOTHING;

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$ SELECT public.api_start_identity_verification(
       '00000000-0000-0000-0000-0000000000c1',
       'e0000000-0000-0000-0000-0000000000d1', 'mock.bio', 'req-bio-0003',
       'a5000000-0000-0000-0000-000000000001') $$,
  'P0001', 'consent_invalid',
  '(14) a records-sharing consent does not authorise an identity check'
);

-- ── only the adapter may write an outcome ───────────────────────────────────
SELECT throws_ok(
  $$ SELECT public.api_record_identity_verification(
       current_setting('test.verif')::uuid, 'verified') $$,
  'P0001', 'not_authorized',
  '(15) an authenticated clinician cannot record an outcome'
);

RESET ROLE;
SELECT set_config('request.jwt.claims', '{"role":"service_role"}', true);
SET LOCAL ROLE authenticated;

SELECT is(
  (public.api_record_identity_verification(
     current_setting('test.verif')::uuid, 'verified', 'NADRA-TXN-1', null, null, 700) ->> 'identifier_status'),
  'verified',
  '(16) the adapter records a verified outcome and the identifier follows'
);

SELECT is(
  (public.api_record_identity_verification(
     current_setting('test.verif')::uuid, 'verified', 'NADRA-TXN-1') ->> 'replayed'),
  'true',
  '(17) a replayed identical outcome is a no-op, not a second settlement'
);

SELECT throws_ok(
  $$ SELECT public.api_record_identity_verification(
       current_setting('test.verif')::uuid, 'failed') $$,
  'P0001', 'verification_already_closed',
  '(18) a closed event cannot be re-settled with a different outcome'
);

-- ── an outage is not a verdict ──────────────────────────────────────────────
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT set_config('test.verif2',
  public.api_start_identity_verification(
    '00000000-0000-0000-0000-0000000000c1',
    'e0000000-0000-0000-0000-0000000000d1', 'mock.cnic', 'req-admin-0002') ->> 'id',
  true);

RESET ROLE;
SELECT set_config('request.jwt.claims', '{"role":"service_role"}', true);
SET LOCAL ROLE authenticated;

SELECT public.api_record_identity_verification(
  current_setting('test.verif2')::uuid, 'unavailable', null, '113', 'retryable');

RESET ROLE;
SELECT is(
  (SELECT verification_status FROM public.patient_identifiers
   WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1' AND type = 'cnic'),
  'verified',
  '(19) an outage never downgrades an already-verified identifier'
);

-- ── reads are scoped, and a patient sees their own ──────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'patient@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

-- (20) The property is scoping, not a row count. A fixed count asserts the seed and breaks the moment
-- the feature is genuinely used (the E2E on /reception starts real events). What must hold is that the
-- patient sees their own events and no one else's.
SELECT ok(
  (SELECT count(*) > 0 FROM public.identity_verifications
    WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1')
  AND NOT EXISTS (
    SELECT 1 FROM public.identity_verifications
    WHERE patient_id <> 'e0000000-0000-0000-0000-0000000000d1'),
  '(20) the patient sees their own verification events, and nothing else'
);

SELECT * FROM finish();
ROLLBACK;
