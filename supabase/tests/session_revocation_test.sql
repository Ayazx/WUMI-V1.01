-- P-01 / G-19 — a session can be ended, and a person can see their own.
--
-- The refusals matter more than the allows here: "revoke anyone" is the shape of an account-takeover
-- tool, so the DENY cases are the ones that must never regress.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(10);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ca000000-0000-0000-0000-000000000001','authenticated','authenticated','ss_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ca000000-0000-0000-0000-000000000002','authenticated','authenticated','ss_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ca000000-0000-0000-0000-000000000003','authenticated','authenticated','ss_stranger@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('cb000000-0000-0000-0000-000000000001','Session Test — Clinic','clinic'),
  ('cb000000-0000-0000-0000-000000000002','Session Test — Other','clinic');

-- The administrator and the doctor share a facility; the stranger is at another one.
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ca000000-0000-0000-0000-000000000001','cb000000-0000-0000-0000-000000000001','clinic_admin'),
  ('ca000000-0000-0000-0000-000000000002','cb000000-0000-0000-0000-000000000001','doctor'),
  ('ca000000-0000-0000-0000-000000000003','cb000000-0000-0000-0000-000000000002','doctor');

-- Two live sessions for the doctor: the laptop and the phone.
INSERT INTO auth.sessions (id, user_id, created_at, updated_at, aal, not_after, user_agent) VALUES
  ('cc000000-0000-0000-0000-000000000001','ca000000-0000-0000-0000-000000000002', now() - interval '2 days', now(), 'aal2', now() + interval '30 days', 'MacBook / Chrome'),
  ('cc000000-0000-0000-0000-000000000002','ca000000-0000-0000-0000-000000000002', now() - interval '1 hour', now(), 'aal2', now() + interval '30 days', 'iPhone / Safari');

-- (1) A person sees only their own sessions.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ca000000-0000-0000-0000-000000000002')::text, true);
SELECT is(
  (SELECT count(*)::int FROM public.api_list_my_sessions()),
  2,
  '(1) a person lists exactly their own two sessions');

-- (2) An unknown session id is not "current" — no guess is printed as fact.
SELECT is(
  (SELECT count(*)::int FROM public.api_list_my_sessions() WHERE is_current),
  0,
  '(2) with no session_id claim, nothing is marked as the current session');

-- (3) A doctor cannot revoke a colleague's sessions.
SELECT throws_ok(
  $$SELECT public.api_revoke_user_sessions('ca000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(3) DENY: a clinician without staff.manage cannot revoke anyone else');

-- (4) …nor a stranger's, at a facility they do not share.
SELECT throws_ok(
  $$SELECT public.api_revoke_user_sessions('ca000000-0000-0000-0000-000000000003')$$,
  'P0001', 'not_authorized',
  '(4) DENY: no shared facility, no reach');

-- (5) An administrator at the same facility can.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ca000000-0000-0000-0000-000000000001')::text, true);
SELECT is(
  public.api_revoke_user_sessions('ca000000-0000-0000-0000-000000000002') ->> 'revoked',
  '2',
  '(5) ALLOW: an administrator at the same facility ends both of a colleague''s sessions');

-- (6) The sessions are gone, and so are the refresh tokens that hung off them.
SELECT is(
  (SELECT count(*)::int FROM auth.sessions WHERE user_id = 'ca000000-0000-0000-0000-000000000002'),
  0,
  '(6) the revoked sessions no longer exist');

-- (7) The response says what is still true, so no screen can claim access ended instantly.
SELECT is(
  public.api_revoke_user_sessions('ca000000-0000-0000-0000-000000000002') ->> 'note',
  'access tokens already issued remain valid until they expire',
  '(7) the response states the limitation instead of overclaiming');

-- (8) A person can always end their own.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ca000000-0000-0000-0000-000000000001')::text, true);
INSERT INTO auth.sessions (id, user_id, created_at, updated_at, aal, not_after) VALUES
  ('cc000000-0000-0000-0000-000000000003','ca000000-0000-0000-0000-000000000001', now(), now(), 'aal2', now() + interval '30 days');
SELECT is(
  public.api_revoke_user_sessions('ca000000-0000-0000-0000-000000000001',
                                  'cc000000-0000-0000-0000-000000000003') ->> 'scope',
  'one',
  '(8) ALLOW: anyone can end one of their own sessions');


-- ── (9)-(10) The super-admin rule, which was an accident before it was a rule ─────────────────────
-- A super_admin's own membership row has facility_id IS NULL. The old branch joined actor and target on
-- a shared facility, which NULL = NULL never satisfies — so it never matched and the global role could
-- revoke only itself. These two assertions pin the rule that replaced the accident.
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ca000000-0000-0000-0000-000000000003', NULL, 'super_admin');
INSERT INTO authz.super_admin_access (actor_uid, organization_id, reason, ticket_ref, expires_at)
VALUES ('ca000000-0000-0000-0000-000000000003', 'cb000000-0000-0000-0000-000000000001', 'pgTAP G-41 break-glass grant', 'TEST-09', now() + interval '1 hour');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ca000000-0000-0000-0000-000000000003')::text, true);
SELECT is(
  public.api_revoke_user_sessions('ca000000-0000-0000-0000-000000000002') ->> 'revoked',
  '0',
  '(9) ALLOW: a super_admin reaches a member of staff with no shared facility — the branch matches');

-- A user with no facility membership at all — a patient account, in effect. The global role does not
-- reach it.
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ca000000-0000-0000-0000-000000000004','authenticated','authenticated','ss_patient@test.wumi');

SELECT throws_ok(
  $$SELECT public.api_revoke_user_sessions('ca000000-0000-0000-0000-000000000004')$$,
  'P0001', 'not_authorized',
  '(10) DENY: a super_admin cannot revoke a session of a user with no staff membership at all');

SELECT * FROM finish();
ROLLBACK;
