-- Matrix round 2: price list editing (migration 317) and the super admin dental switch (318).
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(11);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','e3100000-0000-0000-0000-000000000001','authenticated','authenticated','pl_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e3100000-0000-0000-0000-000000000002','authenticated','authenticated','pl_nurse@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e3100000-0000-0000-0000-000000000003','authenticated','authenticated','pl_super@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES ('e3200000-0000-0000-0000-000000000001','Price List Clinic','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('e3100000-0000-0000-0000-000000000001','e3200000-0000-0000-0000-000000000001','clinic_admin'),
  ('e3100000-0000-0000-0000-000000000002','e3200000-0000-0000-0000-000000000001','nurse'),
  ('e3100000-0000-0000-0000-000000000003', NULL, 'super_admin');
CREATE TEMP TABLE _pl (id uuid);
GRANT ALL ON _pl TO authenticated;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', json_build_object('sub','e3100000-0000-0000-0000-000000000001')::text, true);
INSERT INTO _pl SELECT public.api_save_service_price('e3200000-0000-0000-0000-000000000001', NULL, 'consult-opd', 'Outpatient consultation', 'consultation', 1500, true);
SELECT is((public.api_list_service_prices('e3200000-0000-0000-0000-000000000001') -> 0 ->> 'code'), 'CONSULT-OPD',
  '(1) a clinic admin adds a service; the code is stored in capitals');
SELECT throws_ok($$SELECT public.api_save_service_price('e3200000-0000-0000-0000-000000000001', NULL, 'CONSULT-OPD', 'Again', 'consultation', 100, true)$$,
  'P0001', 'service_code_taken', '(2) a code is unique within the facility');
SELECT throws_ok($$SELECT public.api_save_service_price('e3200000-0000-0000-0000-000000000001', NULL, 'NEG', 'Negative', 'other', -1, true)$$,
  'P0001', 'invalid_amount', '(3) a negative price is refused by name');
SELECT throws_ok($$SELECT public.api_save_service_price('e3200000-0000-0000-0000-000000000001', NULL, 'X', 'Short code', 'other', 1, true)$$,
  'P0001', 'invalid_service_code', '(4) a malformed code is refused by name');
SELECT lives_ok($$SELECT public.api_save_service_price('e3200000-0000-0000-0000-000000000001', (SELECT id FROM _pl), 'CONSULT-OPD', 'Outpatient consultation', 'consultation', 1800, false)$$,
  '(5) an edit can change the price and retire the service');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements(public.api_list_service_catalog('e3200000-0000-0000-0000-000000000001'))), 0,
  '(6) a retired service leaves the charge picker');

SELECT set_config('request.jwt.claims', json_build_object('sub','e3100000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok($$SELECT public.api_save_service_price('e3200000-0000-0000-0000-000000000001', NULL, 'NURSE-1', 'Nurse item', 'other', 1, true)$$,
  'P0001', 'not_authorized', '(7) a nurse cannot edit prices');

SELECT set_config('request.jwt.claims', json_build_object('sub','e3100000-0000-0000-0000-000000000001','aal','aal2')::text, true);
SELECT throws_ok($$SELECT public.api_set_dental_enabled('e3200000-0000-0000-0000-000000000001', true, 'clinic ready')$$,
  'P0001', 'not_authorized', '(8) a clinic admin cannot switch dental on');

SELECT set_config('request.jwt.claims', json_build_object('sub','e3100000-0000-0000-0000-000000000003','aal','aal2')::text, true);
SELECT throws_ok($$SELECT public.api_set_dental_enabled('e3200000-0000-0000-0000-000000000001', true, 'ok')$$,
  'P0001', 'reason_required', '(9) switching dental needs a reason');
SELECT public.api_set_dental_enabled('e3200000-0000-0000-0000-000000000001', true, 'Two chairs installed and staff trained');
RESET ROLE;
SELECT ok(authz.dental_enabled('e3200000-0000-0000-0000-000000000001'), '(10) a super admin switches dental on for a clinic');

-- PostgREST runs STABLE functions read-only, so an api_ function that rate-limits (an INSERT) must be VOLATILE.
SELECT is((SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname LIKE 'api\_%' AND p.provolatile <> 'v'
    AND pg_get_functiondef(p.oid) ILIKE '%authz.rate_limit(%'), 0,
  '(11) no rate-limited api_ function is STABLE, so its rate limit can write under PostgREST');

SELECT * FROM finish();
ROLLBACK;
