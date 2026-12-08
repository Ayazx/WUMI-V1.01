-- C-6 / ADR-0016 — the nav capability read is a courtesy, database-owned and tenant-explicit.
--
-- The shell must show the same desks the RPCs would actually accept. This file pins the fixed
-- 15-key shape, per-archetype booleans, deny/grant override behaviour, the AC-02 no-JWT-role rule,
-- refusal codes for missing org / membership / identity, exact signature and read-limit coverage.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(16);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','da000000-0000-0000-0000-000000000001','authenticated','authenticated','dc_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','da000000-0000-0000-0000-000000000002','authenticated','authenticated','dc_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','da000000-0000-0000-0000-000000000003','authenticated','authenticated','dc_lab@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','da000000-0000-0000-0000-000000000004','authenticated','authenticated','dc_pharm@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','da000000-0000-0000-0000-000000000005','authenticated','authenticated','dc_hosp@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','da000000-0000-0000-0000-000000000006','authenticated','authenticated','dc_nurse@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','da000000-0000-0000-0000-000000000007','authenticated','authenticated','dc_super@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','da000000-0000-0000-0000-000000000008','authenticated','authenticated','dc_none@test.wumi');

-- The signup trigger seeds authz.user_coarse_roles (status='active') for every auth.users row.
INSERT INTO public.facilities (id, name, type) VALUES
  ('db000000-0000-0000-0000-000000000001','Dashboard Capabilities — Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('da000000-0000-0000-0000-000000000001','db000000-0000-0000-0000-000000000001','doctor'),
  ('da000000-0000-0000-0000-000000000002','db000000-0000-0000-0000-000000000001','clinic_admin'),
  ('da000000-0000-0000-0000-000000000003','db000000-0000-0000-0000-000000000001','lab_technician'),
  ('da000000-0000-0000-0000-000000000004','db000000-0000-0000-0000-000000000001','pharmacist'),
  ('da000000-0000-0000-0000-000000000005','db000000-0000-0000-0000-000000000001','hospital_admin'),
  ('da000000-0000-0000-0000-000000000006','db000000-0000-0000-0000-000000000001','nurse'),
  ('da000000-0000-0000-0000-000000000007', NULL, 'super_admin');

-- Test-local only: assertion (15) inspects an authz helper directly. Production callers
-- reach it through SECURITY DEFINER RPCs and hold no authz schema privileges.
GRANT USAGE ON SCHEMA authz TO authenticated;
SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  (SELECT count(*)::int FROM jsonb_object_keys(
     public.api_get_my_dashboard_capabilities('db000000-0000-0000-0000-000000000001'))),
  16,
  '(1) the contract is a FIXED 16 route-name key set — no receipt key, no extra keys');

SELECT is(
  (SELECT jsonb_build_object(
     'reception', c ->> 'reception', 'worklist', c ->> 'worklist',
     'merge', c ->> 'merge', 'lab', c ->> 'lab',
     'pharmacy', c ->> 'pharmacy', 'operations', c ->> 'operations')
   FROM public.api_get_my_dashboard_capabilities(
     'db000000-0000-0000-0000-000000000001') c),
  jsonb_build_object('reception','true','worklist','true','merge','false',
                     'lab','false','pharmacy','false','operations','false'),
  '(2) a doctor sees reception + clinical desks, not admin/lab/pharmacy desks');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000002')::text, true);
SELECT is(
  (SELECT jsonb_build_object(
     'reception', c ->> 'reception', 'merge', c ->> 'merge',
     'operations', c ->> 'operations', 'billing', c ->> 'billing')
   FROM public.api_get_my_dashboard_capabilities(
     'db000000-0000-0000-0000-000000000001') c),
  jsonb_build_object('reception','true','merge','true',
                     'operations','true','billing','true'),
  '(3) a clinic_admin sees reception (P-08b patient.register) + merge/ops/billing');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000003')::text, true);
SELECT is(
  (SELECT jsonb_build_object(
     'lab', c ->> 'lab', 'pharmacy', c ->> 'pharmacy',
     'overview', c ->> 'overview', 'sessions', c ->> 'sessions', 'outbox', c ->> 'outbox',
     'dental', c ->> 'dental')
   FROM public.api_get_my_dashboard_capabilities(
     'db000000-0000-0000-0000-000000000001') c),
  jsonb_build_object('lab','true','pharmacy','false','overview','true',
                     'sessions','true','outbox','true','dental','false'),
  '(4) a lab technician sees the lab desk + caller-scoped desks without staff.view');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000004')::text, true);
SELECT is(
  (SELECT jsonb_build_object('pharmacy', c ->> 'pharmacy', 'lab', c ->> 'lab')
   FROM public.api_get_my_dashboard_capabilities(
     'db000000-0000-0000-0000-000000000001') c),
  jsonb_build_object('pharmacy','true','lab','false'),
  '(5) a pharmacist sees the pharmacy desk, not the lab desk');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000005')::text, true);
SELECT is(
  (SELECT jsonb_build_object(
     'rails', c ->> 'rails', 'operations', c ->> 'operations', 'merge', c ->> 'merge')
   FROM public.api_get_my_dashboard_capabilities(
     'db000000-0000-0000-0000-000000000001') c),
  jsonb_build_object('rails','true','operations','true','merge','true'),
  '(6) a hospital_admin sees the org ledger, operations and merge');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000006')::text, true);
SELECT is(
  (SELECT jsonb_build_object(
     'reception', c ->> 'reception', 'queue', c ->> 'queue', 'schedule', c ->> 'schedule')
   FROM public.api_get_my_dashboard_capabilities(
     'db000000-0000-0000-0000-000000000001') c),
  jsonb_build_object('reception','true','queue','true','schedule','true'),
  '(7) a nurse sees the front-desk trio');

RESET ROLE;
INSERT INTO authz.super_admin_access (actor_uid, organization_id, reason, ticket_ref, expires_at)
VALUES ('da000000-0000-0000-0000-000000000007', 'db000000-0000-0000-0000-000000000001', 'pgTAP G-41 break-glass grant', 'TEST-08', now() + interval '1 hour');
SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000007')::text, true);
SELECT is(
  (SELECT jsonb_build_object(
     'overview', c ->> 'overview', 'operations', c ->> 'operations')
   FROM public.api_get_my_dashboard_capabilities(
     'db000000-0000-0000-0000-000000000001') c),
  jsonb_build_object('overview','true','operations','true'),
  '(8) the reserved global super_admin row works ONLY with an explicit org argument');

SELECT throws_ok(
  $$SELECT public.api_get_my_dashboard_capabilities(NULL)$$,
  'P0001', 'not_authorized',
  '(9) no implicit all-facilities widening: NULL org is refused');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000008')::text, true);
SELECT throws_ok(
  $$SELECT public.api_get_my_dashboard_capabilities('db000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(10) an active account with no membership at this org is refused');

SELECT set_config('request.jwt.claims', '{}'::text, true);
SELECT throws_ok(
  $$SELECT public.api_get_my_dashboard_capabilities('db000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authenticated',
  '(11) no caller identity is refused before any org decision');

RESET ROLE;
INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id) VALUES
  ('da000000-0000-0000-0000-000000000001','encounter.write','deny','db000000-0000-0000-0000-000000000001'),
  ('da000000-0000-0000-0000-000000000001','patient.register','deny','db000000-0000-0000-0000-000000000001'),
  ('da000000-0000-0000-0000-000000000003','billing.manage','grant','db000000-0000-0000-0000-000000000001');
SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000001')::text, true);
SELECT is(
  public.api_get_my_dashboard_capabilities('db000000-0000-0000-0000-000000000001') ->> 'reception',
  'false',
  '(12) a deny override removes the reception link the same way the RPC is refused');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000003')::text, true);
SELECT is(
  public.api_get_my_dashboard_capabilities('db000000-0000-0000-0000-000000000001') ->> 'billing',
  'true',
  '(13) a grant override adds the billing link at this org only');

-- AC-02: a forged client-writable role claim must not change one capability.
SELECT set_config('request.jwt.claims',
  json_build_object(
    'sub','da000000-0000-0000-0000-000000000001',
    'app_metadata', json_build_object('role','super_admin')
  )::text, true);
SELECT is(
  (SELECT jsonb_build_object(
     'reception', c ->> 'reception', 'operations', c ->> 'operations')
   FROM public.api_get_my_dashboard_capabilities(
     'db000000-0000-0000-0000-000000000001') c),
  jsonb_build_object('reception','false','operations','false'),
  '(14) AC-02: a forged app_metadata.role cannot promote the nav — DB membership decides');

SELECT ok(
  not exists (
    select 1 from authz.rate_limit_unwired()
     where fn = 'api_get_my_dashboard_capabilities'
  ),
  '(15) the new read is inside the per-user read-limit coverage gate');

SELECT is(
  pg_get_function_identity_arguments(
    'public.api_get_my_dashboard_capabilities(uuid)'::regprocedure),
  'p_organization_id uuid',
  '(16) the org argument is required and keeps its exact name for named-argument callers');

SELECT * FROM finish();
ROLLBACK;
