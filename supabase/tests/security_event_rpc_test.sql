-- security_event_rpc_test — regression guard for the ambiguous record_security_event overload
-- (migration 086 / sqlState 42725). The bug slipped through because NO test invoked the public
-- wrapper public.api_record_security_event, so the 3-arg ambiguity never fired in the suite. This
-- test invokes it end-to-end as an authenticated user and asserts it records the event.
--
-- W-17 (self-contained): every sibling test seeds its OWN actor. This one used to lean on the
-- seed-only user d0…0004, but `db push` runs migrations ONLY (not seed.sql), so on a fresh DB that
-- caller does not exist / is not active. We now seed our OWN actor inside the BEGIN block (a bare
-- auth.users insert fires the signup trigger → an ACTIVE user_coarse_roles row) and assert against it.
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(3);

-- (1) exactly ONE authz.record_security_event overload remains after the fix — the redundant 3-arg
--     version is gone, so a 3-arg call can no longer be ambiguous (the root of 42725).
SELECT is(
  (SELECT count(*)::int FROM pg_proc
     WHERE proname = 'record_security_event' AND pronamespace = 'authz'::regnamespace),
  1,
  '(1) exactly one authz.record_security_event overload remains (ambiguous 3-arg dropped)'
);

-- Seed our OWN actor (self-contained). The bare auth.users insert fires the signup trigger → an
-- ACTIVE user_coarse_roles row, so the caller is authenticated + active WITHOUT seed.sql.
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','9a000000-0000-0000-0000-0000000000e1','authenticated','authenticated','secevent_actor@test.wumi');

-- Authenticate as our OWN seeded user (NOT the seed-only d0…0004).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-0000000000e1","role":"authenticated"}', true);

-- (2) the public wrapper (3-arg internal call) no longer raises 42725 — it runs and returns.
--     Before migration 086 this LIVES check would FAIL with "function ... is not unique".
SELECT lives_ok(
  $$ SELECT public.api_record_security_event('step_up_granted', jsonb_build_object('probe', true)) $$,
  '(2) api_record_security_event runs without the 42725 ambiguity (regression guard)'
);

-- (3) the event was actually recorded for the caller (user_id via COALESCE(NULL target, auth.uid())).
RESET ROLE;  -- back to the test superuser to read the REVOKE-protected authz.security_events
SELECT is(
  (SELECT count(*)::int FROM authz.security_events
     WHERE user_id = '9a000000-0000-0000-0000-0000000000e1'
       AND event_type = 'step_up_granted'
       AND (metadata ->> 'probe') = 'true'),
  1,
  '(3) the security event was recorded (actor = caller, semantics unchanged after the drop)'
);

SELECT * FROM finish();
ROLLBACK;
