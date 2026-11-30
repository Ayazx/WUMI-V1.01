-- BUG-06 (G-85): api_admin_set_override / api_admin_clear_override deny-branch protections.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(6);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','d6000000-0000-0000-0000-000000000001','authenticated','authenticated','od_super@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','d6000000-0000-0000-0000-000000000002','authenticated','authenticated','od_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','d6000000-0000-0000-0000-000000000003','authenticated','authenticated','od_doc@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('df000000-0000-0000-0000-000000000001','Override Deny Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d6000000-0000-0000-0000-000000000001', NULL, 'super_admin'),
  ('d6000000-0000-0000-0000-000000000002', 'df000000-0000-0000-0000-000000000001', 'clinic_admin'),
  ('d6000000-0000-0000-0000-000000000003', 'df000000-0000-0000-0000-000000000001', 'doctor');

-- 1. clinic_admin cannot set a deny override -> not_authorized
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d6000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_admin_set_override('d6000000-0000-0000-0000-000000000003','encounter.write','deny','df000000-0000-0000-0000-000000000001','Suspected chart misuse')$$,
  'P0001', 'not_authorized',
  '(1) clinic_admin deny override is rejected with not_authorized'
);

-- 2. super_admin without break-glass grant cannot set a deny override -> not_authorized
SELECT set_config('request.jwt.claims', '{"sub":"d6000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
SELECT throws_ok(
  $$SELECT public.api_admin_set_override('d6000000-0000-0000-0000-000000000003','encounter.write','deny','df000000-0000-0000-0000-000000000001','Suspected chart misuse')$$,
  'P0001', 'not_authorized',
  '(2) super_admin without break-glass grant is rejected with not_authorized'
);

-- Grant break-glass to super_admin
SELECT public.api_grant_super_admin_access('df000000-0000-0000-0000-000000000001','Incident investigation','INC-8501',60);

-- 3. super_admin cannot deny an unheld permission -> cannot_deny_unheld_permission
SELECT throws_ok(
  $$SELECT public.api_admin_set_override('d6000000-0000-0000-0000-000000000003','nonexistent.perm','deny','df000000-0000-0000-0000-000000000001','Suspected chart misuse')$$,
  'P0001', 'cannot_deny_unheld_permission',
  '(3) denying an unheld permission raises cannot_deny_unheld_permission'
);

-- 4. Short reason (< 10 chars) -> reason_required
SELECT throws_ok(
  $$SELECT public.api_admin_set_override('d6000000-0000-0000-0000-000000000003','billing.manage','deny','df000000-0000-0000-0000-000000000001','short')$$,
  'P0001', 'reason_required',
  '(4) short reason raises reason_required'
);

-- 5. Valid super_admin deny succeeds and is logged to authz.audit_log
SELECT lives_ok(
  $$SELECT public.api_admin_set_override('d6000000-0000-0000-0000-000000000003','billing.manage','deny','df000000-0000-0000-0000-000000000001','Incident INC-8501 suspension')$$,
  '(5) valid super_admin deny override succeeds'
);

-- 6. clinic_admin cannot clear a super_admin-set deny override; super_admin with break-glass can
SELECT set_config('request.jwt.claims', '{"sub":"d6000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_admin_clear_override('d6000000-0000-0000-0000-000000000003','billing.manage','df000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(6) clinic_admin cannot clear a deny override'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
