-- authz.admin_set_override (migration …0279): a facility's staff manager can grant
-- rehabilitation.plan.write, and still cannot grant any other permission they lack.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(3);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','d2790000-0000-0000-0000-000000000001','authenticated','authenticated','rh-admin@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2790000-0000-0000-0000-000000000002','authenticated','authenticated','rh-doc@example.test');
INSERT INTO public.facilities (id, name) VALUES ('d2790000-0000-0000-0000-0000000000f1','Rehab Grant Clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d2790000-0000-0000-0000-000000000001','d2790000-0000-0000-0000-0000000000f1','clinic_admin'),
  ('d2790000-0000-0000-0000-000000000002','d2790000-0000-0000-0000-0000000000f1','doctor');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d2790000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT lives_ok(
  $$SELECT public.api_admin_set_override('d2790000-0000-0000-0000-000000000002','rehabilitation.plan.write','grant','d2790000-0000-0000-0000-0000000000f1','Runs physiotherapy plans at this clinic')$$,
  'the clinic admin can grant the rehabilitation permission'
);
SELECT throws_ok(
  $$SELECT public.api_admin_set_override('d2790000-0000-0000-0000-000000000002','lab.policy.approve','grant','d2790000-0000-0000-0000-0000000000f1','Not something a clinic admin holds')$$,
  'P0001', 'cannot_grant_unheld_permission',
  'any other permission the admin lacks still cannot be granted'
);
RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM authz.user_permission_overrides o WHERE o.user_id = 'd2790000-0000-0000-0000-000000000002'
          AND o.permission = 'rehabilitation.plan.write' AND o.effect = 'grant' AND o.facility_id = 'd2790000-0000-0000-0000-0000000000f1'),
  'the doctor now holds the rehabilitation permission at that clinic'
);

SELECT * FROM finish();
ROLLBACK;
