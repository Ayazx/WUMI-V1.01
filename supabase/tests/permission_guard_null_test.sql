-- G-86 — a permission decision may never evaluate to NULL. An authenticated caller with no membership
-- row (an ended membership, or an account created but not yet placed) must be refused, not waved through
-- by `IF NULL`.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(6);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','fd000000-0000-0000-0000-000000000001','authenticated','authenticated','gd_nobody@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','fd000000-0000-0000-0000-000000000002','authenticated','authenticated','gd_admin@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('fe000000-0000-0000-0000-000000000001','Guard — Clinic','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('fd000000-0000-0000-0000-000000000002','fe000000-0000-0000-0000-000000000001','clinic_admin');

-- The membership-less caller.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','fd000000-0000-0000-0000-000000000001')::text, true);

-- (1) The role lookup answers with text, not NULL, so no guard can swallow it.
SELECT is(
  authz.current_role_at(null),
  '',
  '(1) an authenticated user with no membership gets an empty role, never NULL');

-- (2) A comparison against a role is false, not NULL.
SELECT is(
  authz.current_role_at(null) = 'super_admin',
  false,
  '(2) the super_admin comparison evaluates to false');

-- (3)-(5) The three incident RPCs refuse.
SELECT throws_ok(
  $$SELECT public.api_log_incident('fe000000-0000-0000-0000-000000000001','sev3','x')$$,
  'P0001', 'not_authorized',
  '(3) DENY: no membership cannot log an incident');

SELECT throws_ok(
  $$SELECT public.api_acknowledge_incident('fd100000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(4) DENY: no membership cannot acknowledge an incident');

SELECT throws_ok(
  $$SELECT public.api_resolve_incident('fd100000-0000-0000-0000-000000000001','x')$$,
  'P0001', 'not_authorized',
  '(5) DENY: no membership cannot resolve an incident');

-- (6) An unauthenticated caller still reads as no role at all — the distinction is preserved.
SELECT set_config('request.jwt.claims', '', true);
SELECT is(
  authz.current_role_at(null),
  null::text,
  '(6) no session means no role at all — NULL, not the empty string');

SELECT * FROM finish();
ROLLBACK;
