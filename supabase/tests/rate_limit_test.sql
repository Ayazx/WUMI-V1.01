-- P-06 / G-18 + G-30 — the limiter refuses the call after the budget, per user, and never throttles
-- infrastructure.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(8);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','9a000000-0000-0000-0000-000000000001','authenticated','authenticated','rl_one@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','9a000000-0000-0000-0000-000000000002','authenticated','authenticated','rl_two@test.wumi');

-- ── (1)-(3) The limiter itself ───────────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','9a000000-0000-0000-0000-000000000001')::text, true);

SELECT is(authz.rate_limit('probe', 3, 60), 1,
  '(1) the first call in a window is counted, not refused');

SELECT is(authz.rate_limit('probe', 3, 60), 2,
  '(2) the counter increments inside the same window');

SELECT is(authz.rate_limit('probe', 3, 60), 3,
  '(3) the last permitted call is still allowed');

SELECT throws_ok(
  $$SELECT authz.rate_limit('probe', 3, 60)$$,
  'P0001', 'rate_limited',
  '(4) the call after the budget is refused with a named code');

-- (5) A different user has their own budget: one person's burst does not lock out a colleague.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','9a000000-0000-0000-0000-000000000002')::text, true);
SELECT is(authz.rate_limit('probe', 3, 60), 1,
  '(5) a second user starts at one — the budget is per caller, not global');

-- ── (6)-(8) The write trigger ────────────────────────────────────────────────────────────────────
-- Pre-load the shared write bucket to its ceiling rather than performing 240 real writes.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','9a000000-0000-0000-0000-000000000001')::text, true);
INSERT INTO public.rate_limit_counters (actor_uid, bucket, window_start, attempt_count)
VALUES ('9a000000-0000-0000-0000-000000000001', 'db_write',
        to_timestamp(floor(extract(epoch from now()) / 60) * 60), 240)
ON CONFLICT (actor_uid, bucket, window_start) DO UPDATE SET attempt_count = 240;

SELECT throws_ok(
  $$INSERT INTO public.facilities (name, type) VALUES ('Rate Limited — Clinic','clinic')$$,
  'P0001', 'rate_limited',
  '(6) the 241st write in a minute is refused at the table, whichever RPC made it');

-- (7) Reads are untouched by the write ceiling: the same caller who cannot insert can still select.
SELECT lives_ok(
  $$SELECT * FROM public.facilities$$,
  '(7) a read still works while the caller is over their write budget');

-- (8) Infrastructure has no identity, so the trigger does not throttle it.
SELECT set_config('request.jwt.claims', null, true);
SELECT lives_ok(
  $$INSERT INTO public.facilities (name, type) VALUES ('Infra — Clinic','clinic')$$,
  '(8) a caller with no auth.uid() (seed, cron, pgTAP) is not throttled');

SELECT * FROM finish();
ROLLBACK;
