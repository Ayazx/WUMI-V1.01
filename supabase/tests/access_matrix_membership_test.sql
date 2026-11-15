-- P-01 / G-36 + G-38 + G-41 — the access matrix, membership as an RPC, and the audit trail that
-- membership never had.
--
-- Fixtures are self-contained: one clinic, a clinic_admin (holds staff.manage), a doctor (holds
-- staff.view but not staff.manage), a lab technician (holds neither) and two staff members to act on.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(16);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ba000000-0000-0000-0000-000000000001','authenticated','authenticated','am_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ba000000-0000-0000-0000-000000000002','authenticated','authenticated','am_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ba000000-0000-0000-0000-000000000003','authenticated','authenticated','am_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ba000000-0000-0000-0000-000000000004','authenticated','authenticated','am_target@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ba000000-0000-0000-0000-000000000005','authenticated','authenticated','am_target2@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('bb000000-0000-0000-0000-000000000001','Access Matrix Test — Clinic','clinic');

INSERT INTO public.facility_memberships (id, user_id, facility_id, role) VALUES
  ('bc000000-0000-0000-0000-000000000001','ba000000-0000-0000-0000-000000000001','bb000000-0000-0000-0000-000000000001','clinic_admin'),
  ('bc000000-0000-0000-0000-000000000002','ba000000-0000-0000-0000-000000000002','bb000000-0000-0000-0000-000000000001','doctor'),
  ('bc000000-0000-0000-0000-000000000003','ba000000-0000-0000-0000-000000000003','bb000000-0000-0000-0000-000000000001','lab_technician');

-- ── (1)-(3) The matrix ────────────────────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ba000000-0000-0000-0000-000000000001')::text, true);
SELECT ok(
  (SELECT count(*) > 0 FROM public.api_get_access_matrix('bb000000-0000-0000-0000-000000000001')),
  '(1) ALLOW: an administrator reads the role × permission grid for their facility');

SELECT ok(
  (SELECT count(*) = 1 FROM public.api_get_access_matrix('bb000000-0000-0000-0000-000000000001')
    WHERE role = 'doctor' AND permission = 'encounter.write'),
  '(2) the grid agrees with the catalog — a doctor holds encounter.write');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ba000000-0000-0000-0000-000000000003')::text, true);
SELECT throws_ok(
  $$SELECT * FROM public.api_get_access_matrix('bb000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(3) DENY: a lab technician holds no staff.view, so the grid is refused');

-- ── (4)-(8) api_add_membership ────────────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ba000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  public.api_add_membership('ba000000-0000-0000-0000-000000000004',
                            'bb000000-0000-0000-0000-000000000001', 'nurse') ->> 'role',
  'nurse',
  '(4) ALLOW: an administrator adds a nurse to their own facility');

SELECT ok(
  (SELECT count(*) = 1 FROM authz.audit_log
    WHERE table_name = 'facility_memberships' AND action = 'INSERT'
      AND new_data ->> 'user_id' = 'ba000000-0000-0000-0000-000000000004'),
  '(5) the membership insert is audited, with the user it granted');

SELECT throws_ok(
  $$SELECT public.api_add_membership('ba000000-0000-0000-0000-000000000004',
                                     'bb000000-0000-0000-0000-000000000001', 'nurse')$$,
  'P0001', 'membership_exists',
  '(6) DENY: the same person cannot hold two memberships at one facility');

SELECT throws_ok(
  $$SELECT public.api_add_membership('ba000000-0000-0000-0000-000000000004',
                                     'bb000000-0000-0000-0000-000000000001', 'nursee')$$,
  'P0001', 'unknown_role',
  '(7) DENY: an invented role is refused — the table had no CHECK, so this is the only gate');

SELECT throws_ok(
  $$SELECT public.api_add_membership('ba000000-0000-0000-0000-000000000005',
                                     'bb000000-0000-0000-0000-000000000001', 'super_admin')$$,
  'P0001', 'cannot_grant_super_admin',
  '(8) DENY: staff.manage is not a path to the role that holds staff.manage everywhere');

-- ── (9)-(12) Changing and ending a membership ────────────────────────────────────────────────────
SELECT throws_ok(
  $$SELECT public.api_change_membership_role('bc000000-0000-0000-0000-000000000001','super_admin')$$,
  'P0001', 'cannot_change_own_role',
  '(9) DENY: nobody changes their own role — that is either an escalation or a lockout');

SELECT is(
  public.api_change_membership_role('bc000000-0000-0000-0000-000000000002','nurse') ->> 'role',
  'nurse',
  '(10) ALLOW: an administrator changes a colleague''s role');

SELECT is(
  public.api_end_membership('bc000000-0000-0000-0000-000000000002','left the practice') ->> 'ended',
  'true',
  '(11) ALLOW: ending a membership is a recorded close, not a delete');

SELECT ok(
  (SELECT count(*) = 1 AND bool_and(ended_reason = 'left the practice')
     FROM public.membership_history
    WHERE membership_id = 'bc000000-0000-0000-0000-000000000002'),
  '(12) …and the history keeps who it was, why it ended, and who ended it');

-- ── (13)-(16) The write path is closed to clients ────────────────────────────────────────────────
SELECT throws_ok(
  $$SELECT public.api_end_membership('bc000000-0000-0000-0000-000000000001','me')$$,
  'P0001', 'cannot_end_own_membership',
  '(13) DENY: an administrator cannot end their own membership and leave the facility unstaffed');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ba000000-0000-0000-0000-000000000001')::text, true);

SELECT throws_ok(
  $$INSERT INTO public.facility_memberships (user_id, facility_id, role)
    VALUES ('ba000000-0000-0000-0000-000000000005','bb000000-0000-0000-0000-000000000001','doctor')$$,
  '42501', NULL,
  '(14) DENY: the insert policy is gone — a client cannot write a membership directly');

RESET ROLE;

-- (15) No write policy of any kind remains, so an UPDATE cannot silently affect nothing either.
SELECT is(
  (SELECT count(*)::int FROM pg_policy p JOIN pg_class c ON c.oid = p.polrelid
    WHERE c.relname = 'facility_memberships' AND p.polcmd <> 'r'),
  0,
  '(15) the table accepts no client INSERT/UPDATE/DELETE — the RPCs are the only writers');

-- (16) An override resolves the way has_permission resolves it: a deny removes the role grant.
-- The nurse added at (4) holds encounter.write by role; the deny override below takes it away.
INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id)
VALUES ('ba000000-0000-0000-0000-000000000004','encounter.write','deny','bb000000-0000-0000-0000-000000000001');

SELECT is(
  (SELECT granted || '/' || source FROM public.api_get_user_permissions(
     'ba000000-0000-0000-0000-000000000004','bb000000-0000-0000-0000-000000000001')
    WHERE permission = 'encounter.write'),
  'false/deny_override',
  '(16) a deny override removes a role grant, and the read says which one did it');

SELECT * FROM finish();
ROLLBACK;
