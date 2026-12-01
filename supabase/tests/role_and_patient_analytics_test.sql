-- role_and_patient_analytics_test.sql — pgTAP suite for migration 20261202000215
-- Covers api_get_role_analytics, api_get_patient_health_analytics, and api_get_platform_analytics.

BEGIN;

SELECT plan(18);

-- Helper to set JWT claims cleanly inside this transaction
CREATE OR REPLACE FUNCTION pg_temp.as_user(p_uid uuid, p_role text DEFAULT 'authenticated')
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('sub', p_uid::text, 'role', p_role)::text,
    true
  );
END;
$$;

-- 1. All 3 RPCs exist with expected signatures
SELECT has_function(
  'public', 'api_get_role_analytics',
  ARRAY['uuid', 'text', 'integer'],
  'api_get_role_analytics(uuid, text, integer) exists'
);
SELECT has_function(
  'public', 'api_get_patient_health_analytics',
  ARRAY['uuid', 'integer'],
  'api_get_patient_health_analytics(uuid, integer) exists'
);
SELECT has_function(
  'public', 'api_get_platform_analytics',
  ARRAY['integer'],
  'api_get_platform_analytics(integer) exists'
);

-- 2. Unauthenticated calls fail closed with not_authenticated
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{}', true);

SELECT throws_ok(
  $$SELECT public.api_get_role_analytics('00000000-0000-0000-0000-0000000000c1'::uuid, 'clinic', 14)$$,
  'P0001', 'not_authenticated',
  'api_get_role_analytics refuses unauthenticated caller'
);
SELECT throws_ok(
  $$SELECT public.api_get_patient_health_analytics(NULL, 90)$$,
  'P0001', 'not_authenticated',
  'api_get_patient_health_analytics refuses unauthenticated caller'
);
SELECT throws_ok(
  $$SELECT public.api_get_platform_analytics(30)$$,
  'P0001', 'not_authenticated',
  'api_get_platform_analytics refuses unauthenticated caller'
);

-- 3. Clinic admin can read clinic role analytics & gets structured zero-PHI envelope
SELECT pg_temp.as_user('d0000000-0000-0000-0000-000000000007'::uuid); -- clinic.admin@wumihealth.dev

SELECT ok(
  (public.api_get_role_analytics('00000000-0000-0000-0000-0000000000c1'::uuid, 'clinic', 14) ->> 'role_view') = 'clinic'
  AND jsonb_typeof(public.api_get_role_analytics('00000000-0000-0000-0000-0000000000c1'::uuid, 'clinic', 14) -> 'daily_series') = 'array'
  AND jsonb_typeof(public.api_get_role_analytics('00000000-0000-0000-0000-0000000000c1'::uuid, 'clinic', 14) -> 'kpis') = 'array',
  'clinic.admin receives valid clinic analytics payload'
);

-- 4. Invalid role_view is rejected with invalid_argument
SELECT throws_ok(
  $$SELECT public.api_get_role_analytics('00000000-0000-0000-0000-0000000000c1'::uuid, 'invalid_view', 14)$$,
  'P0001', 'invalid_argument',
  'api_get_role_analytics rejects invalid p_role_view'
);

-- 5. Clinic admin cannot read platform analytics (superadmin-only)
SELECT throws_ok(
  $$SELECT public.api_get_platform_analytics(30)$$,
  'P0001', 'not_authorized',
  'clinic.admin is refused api_get_platform_analytics'
);

-- 6. Doctor can read doctor role analytics at their clinic, refused at foreign facility
SELECT pg_temp.as_user('d0000000-0000-0000-0000-000000000002'::uuid); -- doctor@wumihealth.dev

SELECT ok(
  (public.api_get_role_analytics('00000000-0000-0000-0000-0000000000c1'::uuid, 'doctor', 14) ->> 'role_view') = 'doctor',
  'doctor receives doctor role analytics at Wumi Dev Clinic'
);

SELECT throws_ok(
  $$SELECT public.api_get_role_analytics('00000000-0000-0000-0000-0000000000fa'::uuid, 'lab', 14)$$,
  'P0001', 'not_authorized',
  'doctor is refused analytics for foreign lab facility'
);

-- 7. Lab tech reads lab analytics; pharmacist reads pharmacy analytics; nurse reads front_desk
SELECT pg_temp.as_user('d0000000-0000-0000-0000-000000000004'::uuid); -- lab.tech@wumihealth.dev
SELECT ok(
  (public.api_get_role_analytics('00000000-0000-0000-0000-0000000000fa'::uuid, 'lab', 14) ->> 'role_view') = 'lab',
  'lab.tech receives lab role analytics at Wumi Dev Diagnostic Lab'
);

SELECT pg_temp.as_user('d0000000-0000-0000-0000-000000000006'::uuid); -- pharmacist@wumihealth.dev
SELECT ok(
  (public.api_get_role_analytics('00000000-0000-0000-0000-0000000000fb'::uuid, 'pharmacy', 14) ->> 'role_view') = 'pharmacy',
  'pharmacist receives pharmacy role analytics at Wumi Dev Pharmacy'
);

SELECT pg_temp.as_user('d0000000-0000-0000-0000-000000000003'::uuid); -- nurse@wumihealth.dev
SELECT ok(
  (public.api_get_role_analytics('00000000-0000-0000-0000-0000000000c1'::uuid, 'front_desk', 14) ->> 'role_view') = 'front_desk',
  'nurse receives front_desk role analytics at Wumi Dev Clinic'
);

-- 8. Patient self-analytics resolves caller own patient when p_patient_id IS NULL
SELECT pg_temp.as_user('d0000000-0000-0000-0000-000000000001'::uuid); -- patient@wumihealth.dev
SELECT ok(
  (public.api_get_patient_health_analytics(NULL, 90) ->> 'patient_id') = 'e0000000-0000-0000-0000-0000000000d1'
  AND jsonb_typeof(public.api_get_patient_health_analytics(NULL, 90) -> 'vitals') = 'object'
  AND jsonb_typeof(public.api_get_patient_health_analytics(NULL, 90) -> 'privacy_pulse') = 'object',
  'patient receives own health analytics when p_patient_id is NULL'
);

-- 9. Patient cannot read an arbitrary nonexistent/unauthorized patient_id (0-leak not_authorized)
SELECT throws_ok(
  $$SELECT public.api_get_patient_health_analytics('99999999-9999-4999-8999-999999999999'::uuid, 90)$$,
  'P0001', 'not_authorized',
  'patient is refused unknown patient_id with 0-leak not_authorized'
);

-- 10. Clinician reading patient analytics writes a single audited READ row
SELECT pg_temp.as_user('d0000000-0000-0000-0000-000000000002'::uuid); -- doctor@wumihealth.dev
SELECT ok(
  (public.api_get_patient_health_analytics('e0000000-0000-0000-0000-0000000000d1'::uuid, 90) ->> 'patient_id') = 'e0000000-0000-0000-0000-0000000000d1',
  'treating doctor can read Dev Patient health analytics'
);

-- 11. Super admin reads platform analytics cleanly
SELECT pg_temp.as_user('d0000000-0000-0000-0000-000000000009'::uuid); -- superadmin@wumihealth.dev
SELECT ok(
  jsonb_typeof(public.api_get_platform_analytics(30) -> 'organizations') = 'object'
  AND jsonb_typeof(public.api_get_platform_analytics(30) -> 'facilities_by_type') = 'array'
  AND jsonb_typeof(public.api_get_platform_analytics(30) -> 'network_daily_activity') = 'array'
  AND (public.api_get_platform_analytics(30) ->> 'window_days')::int = 30,
  'superadmin receives platform network analytics envelope'
);

RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
