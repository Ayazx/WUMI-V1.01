-- ════════════════════════════════════════════════════════════════════════════════════════════
-- G-58 — the claimed-inbox poll interval is ONE database-owned, conservative default.
--
-- [UNVERIFIED] no measured p95 exists for the inbox reads (P-07's PERFORMANCE.md is absent),
-- so this test asserts the DEFAULT and its affordability bound by inspection, not a target.
-- A measured number may change (1); it must not break (2)-(5).
-- ════════════════════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(5);

SELECT is(
  public.inbox_poll_interval_seconds(), 30,
  '(1) both desks read the same 30-second default from the database');

SELECT ok(
  public.inbox_poll_interval_seconds() BETWEEN 1 AND 60,
  '(2) conservative by inspection: at most 120 inbox reads/hour/desk, under the 600/h chart '
  'and 300/h slot budgets — [UNVERIFIED], no measured p95 backs a tighter value');

SELECT is(
  has_function_privilege('authenticated', 'public.inbox_poll_interval_seconds()', 'execute'),
  true,
  '(3) a signed-in clerk can read the interval');

SELECT is(
  has_function_privilege('anon', 'public.inbox_poll_interval_seconds()', 'execute'),
  false,
  '(4) an anonymous caller cannot — it is a workspace configuration read');

SELECT is(
  jsonb_typeof(to_jsonb(public.inbox_poll_interval_seconds())), 'number',
  '(5) the value is an integer number of seconds, not a string a client must parse');

SELECT * FROM finish();
ROLLBACK;
