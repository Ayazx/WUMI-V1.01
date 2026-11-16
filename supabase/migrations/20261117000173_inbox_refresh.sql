-- ════════════════════════════════════════════════════════════════════════════════════════════
-- G-58 — the claimed lab / pharmacy inbox refreshes on a poll the server can afford.
--
-- WHY THIS EXISTS. A claimed item needs a manual reload to move on, which reads as a broken
-- desk. The refresh itself is a client `router.refresh()` on both inbox pages; this migration
-- owns the ONE thing that must not drift between them: the poll interval. The database is
-- the only place a rule is true (ADR-0008), including this one, so both desks read the same
-- number rather than two hand-copied constants.
--
-- [UNVERIFIED] THE INTERVAL IS A CONSERVATIVE DEFAULT, NOT A MEASUREMENT. P-07 was supposed
-- to leave a measured cost in docs/operations/PERFORMANCE.md; that file does not exist, and
-- no p95 for api_get_lab_inbox / api_get_pharmacy_inbox exists anywhere in the repo. Per the
-- program's non-negotiable "never invent a number", no target is claimed here. 30 seconds was
-- chosen because it is affordable by inspection: one inbox read per open desk per 30s is
-- 120 reads/hour/desk, below the 600/h chart budget and the 300/h slot-read budget (…0168).
-- A claim happens a handful of times a shift, so a 30s ceiling keeps a "claimed" row from
-- sitting stale for a noticeable stretch. Revisit only when a measured p95 exists.
--
-- WHAT IT DELIBERATELY DOES NOT DO. It does NOT add a new inbox read path — both pages keep
-- calling the existing scoped RPCs (api_get_lab_inbox / api_get_pharmacy_inbox, which already
-- enforce visibility). It does NOT use a websocket: the realtime push leg was measured
-- manually in G-55 and is deliberately not a CI dependency. It does NOT add a rate-limit
-- wrapper: the write trigger (…0158) still covers every claim, and a read budget here would
-- be another invented number. The function is not `api_*`-prefixed, so it does not pollute
-- authz.rate_limit_unwired()'s count of client capabilities.
--
-- THE FAILURE IT PREVENTS. Two desks with two hardcoded intervals, one of them tight enough
-- to hammer the database, and no measured number to defend either — the shape this program
-- has repeatedly had to walk back.
--
-- Portable standard SQL (D-02): CREATE OR REPLACE; no secrets; no local-only settings; no PHI.
-- ════════════════════════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.inbox_poll_interval_seconds()
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT 30;
$$;

COMMENT ON FUNCTION public.inbox_poll_interval_seconds() IS
  'G-58 — the shared claimed-inbox poll interval in seconds. [UNVERIFIED]: a conservative '
  'default (30s = at most 120 inbox reads/hour/desk), NOT a measured target. Replace this '
  'value only when docs/operations/PERFORMANCE.md carries a measured p95 for the inbox reads.';

REVOKE ALL ON FUNCTION public.inbox_poll_interval_seconds() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.inbox_poll_interval_seconds() TO authenticated;
