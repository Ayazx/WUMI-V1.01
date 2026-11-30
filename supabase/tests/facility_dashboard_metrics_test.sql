-- Facility dashboard metrics RPC: authn/authz boundary, tenant scoping,
-- response shape, window clamping, global super_admin access, and rate-limit gate.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(6);

-- (1) anon cannot execute the RPC
SET LOCAL ROLE anon;
SELECT throws_ok(
  $$ SELECT public.api_get_facility_dashboard_metrics('00000000-0000-0000-0000-0000000000c1'::uuid, 14) $$,
  '42501',
  NULL,
  '(1) anon caller is refused execute privilege'
);

-- (2) authenticated without a JWT sub is refused as not_authenticated
RESET ROLE;
SELECT set_config('request.jwt.claims', '{}', true);
SET LOCAL ROLE authenticated;
SELECT throws_ok(
  $$ SELECT public.api_get_facility_dashboard_metrics('00000000-0000-0000-0000-0000000000c1'::uuid, 14) $$,
  'P0001',
  'not_authenticated',
  '(2) unauthenticated caller raises not_authenticated'
);

-- (3) non-member of the requested organization is refused as not_authorized
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'hospital.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;
SELECT throws_ok(
  $$ SELECT public.api_get_facility_dashboard_metrics('00000000-0000-0000-0000-0000000000c1'::uuid, 14) $$,
  'P0001',
  'not_authorized',
  '(3) non-member of target organization raises not_authorized'
);

-- (4) clinic member succeeds and returns expected JSON keys and structure
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;
SELECT ok(
  (
    WITH res AS (
      SELECT public.api_get_facility_dashboard_metrics('00000000-0000-0000-0000-0000000000c1'::uuid, 14) AS j
    )
    SELECT
      (j ->> 'organization_id') = '00000000-0000-0000-0000-0000000000c1'
      AND (j ->> 'days')::int = 14
      AND jsonb_typeof(j -> 'daily_activity') = 'array'
      AND jsonb_array_length(j -> 'daily_activity') = 14
      AND (j -> 'daily_activity' -> 0) ?& ARRAY['day', 'appointments', 'arrived', 'encounters']
      AND (j -> 'finance') ?& ARRAY['total_billed', 'total_collected', 'total_outstanding', 'invoice_count', 'rails_volume', 'rails_take']
      AND (j -> 'diagnostics') ?& ARRAY['lab_total', 'lab_released', 'lab_pending', 'pharmacy_total', 'pharmacy_dispensed', 'pharmacy_pending']
      AND (j -> 'governance') ?& ARRAY['active_consents', 'audited_reads_window', 'open_incidents', 'write_frozen']
    FROM res
  ),
  '(4) clinic member succeeds with expected JSON keys and 14-day activity series'
);

-- (5) global super_admin succeeds and p_days is clamped to [1, 90]
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'superadmin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;
SELECT ok(
  (
    WITH res AS (
      SELECT public.api_get_facility_dashboard_metrics('00000000-0000-0000-0000-0000000000c1'::uuid, 120) AS j
    )
    SELECT
      (j ->> 'organization_id') = '00000000-0000-0000-0000-0000000000c1'
      AND (j ->> 'days')::int = 90
      AND jsonb_array_length(j -> 'daily_activity') = 90
    FROM res
  ),
  '(5) global super_admin succeeds and clamps p_days to 90'
);

-- (6) rate_limit_coverage_gate() passes with the new RPC wired
RESET ROLE;
SELECT lives_ok(
  $$ SELECT authz.rate_limit_coverage_gate() $$,
  '(6) authz.rate_limit_coverage_gate() passes'
);

SELECT * FROM finish();

ROLLBACK;
