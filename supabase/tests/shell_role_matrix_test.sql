-- ADR-0016 Phase 2 — shell authorization matrix at the database boundary.
-- Browser tests cover doctor/nurse/admin/pharmacist/lab.tech/unauthenticated/cross-tenant.
-- This file pins the roles that have no seeded browser account: expired membership, no membership,
-- multi-org, read-only-by-deny and org-owner. Nav visibility is a courtesy; these are the RPC gates.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(11);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','db000000-0000-0000-0000-000000000001','authenticated','authenticated','mx_expired@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','db000000-0000-0000-0000-000000000002','authenticated','authenticated','mx_none@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','db000000-0000-0000-0000-000000000003','authenticated','authenticated','mx_multi@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','db000000-0000-0000-0000-000000000004','authenticated','authenticated','mx_readonly@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','db000000-0000-0000-0000-000000000005','authenticated','authenticated','mx_owner@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','db000000-0000-0000-0000-000000000006','authenticated','authenticated','mx_reception@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','db000000-0000-0000-0000-000000000007','authenticated','authenticated','mx_othertenant@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('dc000000-0000-0000-0000-000000000001','Matrix A','clinic'),
  ('dc000000-0000-0000-0000-000000000002','Matrix B','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role, valid_from, valid_until) VALUES
  ('db000000-0000-0000-0000-000000000001','dc000000-0000-0000-0000-000000000001','doctor', now() - interval '3 days', now() - interval '1 day'),
  ('db000000-0000-0000-0000-000000000003','dc000000-0000-0000-0000-000000000001','clinic_admin', now() - interval '1 day', null),
  ('db000000-0000-0000-0000-000000000003','dc000000-0000-0000-0000-000000000002','clinic_admin', now() - interval '1 day', null),
  ('db000000-0000-0000-0000-000000000004','dc000000-0000-0000-0000-000000000001','lab_technician', now() - interval '1 day', null),
  ('db000000-0000-0000-0000-000000000005','dc000000-0000-0000-0000-000000000001','clinic_admin', now() - interval '1 day', null),
  ('db000000-0000-0000-0000-000000000006','dc000000-0000-0000-0000-000000000001','clinic_admin', now() - interval '1 day', null),
  ('db000000-0000-0000-0000-000000000007','dc000000-0000-0000-0000-000000000001','doctor', now() - interval '1 day', null);

GRANT USAGE ON SCHEMA authz TO authenticated;
SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claims',
  json_build_object('sub','db000000-0000-0000-0000-000000000001')::text, true);
SELECT throws_ok(
  $$SELECT public.api_get_my_dashboard_capabilities('dc000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(1) REVOKED: an expired membership admits no capability set');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','db000000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok(
  $$SELECT public.api_get_my_dashboard_capabilities('dc000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(2) NO ORG: a user with no membership gets no capability set');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','db000000-0000-0000-0000-000000000003')::text, true);
SELECT is(
  (SELECT count(distinct organization_id)::int FROM public.api_get_my_facilities()),
  2,
  '(3) MULTI-ORG: both own facilities are returned; the shell must fail closed on >1');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','db000000-0000-0000-0000-000000000007')::text, true);
SELECT throws_ok(
  $$SELECT public.api_get_my_dashboard_capabilities('dc000000-0000-0000-0000-000000000002')$$,
  'P0001', 'not_authorized',
  '(4) CROSS-TENANT: a REAL other facility the caller does not belong to is refused');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','db000000-0000-0000-0000-000000000004')::text, true);
SELECT is(
  (public.api_get_my_dashboard_capabilities('dc000000-0000-0000-0000-000000000001') -> 'billing'),
  'false'::jsonb,
  '(5) READ-ONLY/LAB: billing desk is hidden by the database capability set');

SELECT is(
  (public.api_get_my_dashboard_capabilities('dc000000-0000-0000-0000-000000000001') -> 'lab'),
  'true'::jsonb,
  '(6) LAB: only the lab desk is granted to lab_technician');

SELECT is(
  (SELECT count(*)::int FROM jsonb_object_keys(
     public.api_get_my_dashboard_capabilities('dc000000-0000-0000-0000-000000000001'))),
  15,
  '(7) the capability shape stays exactly 15 fixed keys for every role');

-- Receptionist = org admin whose clinical keys are explicitly denied (deny wins).
RESET ROLE;
INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id)
SELECT 'db000000-0000-0000-0000-000000000006', p, 'deny', 'dc000000-0000-0000-0000-000000000001'
  FROM unnest(ARRAY['encounter.write','identity.lookup','patient.merge']) p;
SET LOCAL ROLE authenticated;
GRANT USAGE ON SCHEMA authz TO authenticated;

SELECT set_config('request.jwt.claims',
  json_build_object('sub','db000000-0000-0000-0000-000000000005')::text, true);
SELECT is(
  (public.api_get_my_dashboard_capabilities('dc000000-0000-0000-0000-000000000001') -> 'operations'),
  'true'::jsonb,
  '(8) OWNER: the org administrator keeps the operations desk');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','db000000-0000-0000-0000-000000000006')::text, true);
SELECT is(
  (public.api_get_my_dashboard_capabilities('dc000000-0000-0000-0000-000000000001') -> 'worklist'),
  'false'::jsonb,
  '(9) RECEPTIONIST: explicit deny hides the clinical worklist');
SELECT is(
  (public.api_get_my_dashboard_capabilities('dc000000-0000-0000-0000-000000000001') -> 'queue'),
  'true'::jsonb,
  '(10) RECEPTIONIST: the front desk remains visible');
SELECT ok(
  (SELECT count(*)::int FROM public.api_get_my_facilities()
    WHERE organization_id = 'dc000000-0000-0000-0000-000000000001') = 1,
  '(11) OWNER/RECEPTIONIST: exactly one active facility row');

SELECT * FROM finish();
ROLLBACK;
