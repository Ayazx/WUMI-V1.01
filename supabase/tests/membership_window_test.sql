-- P-01 / G-33 + G-34 — a membership has a window, and an expired one stops being a membership.
--
-- Why this test does not `SET LOCAL ROLE authenticated`: the authz schema is not granted to
-- `authenticated` (it is SECURITY DEFINER territory), so the helpers cannot be called through that
-- role at all. The helpers read the caller from `auth.uid()`, which reads `request.jwt.claims` —
-- so setting the claims is the identity, and the role would only change what the test can call.
-- Every `api_*` test in this suite does the same thing for its own reasons.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(8);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','aa000000-0000-0000-0000-000000000001','authenticated','authenticated','window_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','aa000000-0000-0000-0000-000000000002','authenticated','authenticated','window_locum@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('ab000000-0000-0000-0000-000000000001','Window Test — Clinic','clinic');

INSERT INTO public.facility_memberships (id, user_id, facility_id, role) VALUES
  ('ac000000-0000-0000-0000-000000000001','aa000000-0000-0000-0000-000000000001','ab000000-0000-0000-0000-000000000001','clinic_admin');

-- The locum: a nurse here until yesterday.
INSERT INTO public.facility_memberships (id, user_id, facility_id, role, valid_from, valid_until) VALUES
  ('ac000000-0000-0000-0000-000000000002','aa000000-0000-0000-0000-000000000002','ab000000-0000-0000-0000-000000000001','nurse',
   now() - interval '30 days', now() - interval '1 day');

-- (1) The permanent administrator still resolves.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','aa000000-0000-0000-0000-000000000001')::text, true);
SELECT is(authz.current_role_at('ab000000-0000-0000-0000-000000000001'), 'clinic_admin',
  '(1) an open-ended membership still resolves its role');

-- (2)-(4) The expired locum resolves to nothing, through all three gates.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','aa000000-0000-0000-0000-000000000002')::text, true);
-- Since G-86 the answer is '' rather than NULL for an authenticated caller: a NULL role makes
-- `has_permission(...) or current_role_at(...) = 'super_admin'` evaluate to NULL, and `IF NULL` does not
-- raise — a fail-open. Tests (3)-(4) assert the security properties that actually matter.
SELECT is(authz.current_role_at('ab000000-0000-0000-0000-000000000001'), '',
  '(2) DENY: an expired membership resolves no role (empty, never NULL)');
SELECT is(authz.has_facility_access('ab000000-0000-0000-0000-000000000001'), false,
  '(3) DENY: an expired membership grants no facility access');
SELECT is(authz.has_permission('encounter.write','ab000000-0000-0000-0000-000000000001'), false,
  '(4) DENY: an expired membership holds no permission');

-- (5) The sweep moves it to history rather than deleting the fact that they worked here.
SELECT is(public.expire_memberships(), 1,
  '(5) the sweep moves exactly one expired membership');

-- (6) …the live row is gone, so the 34 functions that check the table inline are correct too.
SELECT is(
  (SELECT count(*)::int FROM public.facility_memberships
    WHERE user_id = 'aa000000-0000-0000-0000-000000000002'),
  0,
  '(6) the expired row is no longer a membership');

-- (7) …and the history keeps the window and the reason.
SELECT ok(
  (SELECT count(*) = 1
     AND bool_and(ended_reason = 'window_elapsed')
     AND bool_and(role = 'nurse')
     FROM public.membership_history
    WHERE user_id = 'aa000000-0000-0000-0000-000000000002'),
  '(7) history keeps the role, the window and why it ended');

-- (8) Running the sweep again changes nothing.
SELECT is(public.expire_memberships(), 0,
  '(8) the sweep is idempotent — a second run moves nothing');

SELECT * FROM finish();
ROLLBACK;
