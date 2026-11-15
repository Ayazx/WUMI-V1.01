-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-06 / G-18 + G-30 + G-35 — one rate limiter, and a measurement of where it is not yet wired.
--
-- Today three search RPCs and break-glass have a limit; the other ~130 `api_*` functions have none. A
-- stolen session can hammer the database, and an expensive export costs the same as a cheap list.
--
-- ── The mechanism, and the one that was rejected ─────────────────────────────────────────────────
-- PostgreSQL has no hook that fires when a function is called, so an enforcement point must either be
-- inside each function or in front of the whole HTTP surface. Both were tried.
--
--   Rejected: PostgREST's pre-request hook (`pgrst.db_pre_request` on the `authenticator` role). It
--   would have covered every request with one function and no edits. Measured 2026-11-15 on this stack
--   (PostgREST reporting itself as 16.5 behind Kong): the setting was accepted by the role, the config
--   reload was issued, the REST container was restarted, and the hook function was never called — a
--   probe table stayed empty across a real POST to /rest/v1/rpc/. An enforcement point that cannot be
--   shown to fire is not an enforcement point, so it is not used. [UNVERIFIED whether a newer PostgREST
--   would honour it; that is a reason to revisit, not a reason to claim it works.]
--
--   Chosen: `authz.rate_limit(bucket, limit, window_seconds)`, called as the first statement of an
--   RPC. It is explicit, testable in isolation, correct for direct SQL callers as well as PostgREST, and
--   its coverage can be counted — which is what makes the remaining work honest instead of open-ended.
--
-- ── What this migration does and does not do ────────────────────────────────────────────────────
-- It provides the limiter and its counters. It does NOT claim to have wired every RPC: that is ~130
-- function bodies, and a mass rewrite of bodies in one migration is exactly the change that breaks a
-- call path nobody tested. `authz.rate_limit_unwired()` reports the exact remaining list, and the
-- pgTAP gate asserts the list only ever shrinks.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create table if not exists public.rate_limit_counters (
  actor_uid     uuid        not null,
  bucket        text        not null,
  window_start  timestamptz not null,
  attempt_count integer     not null default 0,
  primary key (actor_uid, bucket, window_start)
);

alter table public.rate_limit_counters enable row level security;
revoke all on public.rate_limit_counters from anon, authenticated;

-- No audit trigger: the row is a counter keyed by a user id, holds no patient data, and is deleted by
-- the window passing. It is added to the audit gate's non-PHI allow-list in the same change.

create index if not exists idx_rate_limit_counters_window
  on public.rate_limit_counters (window_start);

create or replace function authz.rate_limit(
  p_bucket         text,
  p_limit          integer,
  p_window_seconds integer
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid    uuid := (select auth.uid());
  v_window timestamptz;
  v_count  integer;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  -- The window is anchored to the epoch so two concurrent callers always compute the same bucket start
  -- without a lock or a round trip.
  v_window := to_timestamp(floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds);

  -- INSERT ... ON CONFLICT, never count-then-insert: the race-free shape the claim probe already uses.
  insert into public.rate_limit_counters (actor_uid, bucket, window_start, attempt_count)
  values (v_uid, p_bucket, v_window, 1)
  on conflict (actor_uid, bucket, window_start)
  do update set attempt_count = public.rate_limit_counters.attempt_count + 1
  returning attempt_count into v_count;

  if v_count > p_limit then
    raise exception 'rate_limited' using errcode = 'P0001';
  end if;

  return v_count;
end;
$$;

revoke all on function authz.rate_limit(text, integer, integer) from public;
grant execute on function authz.rate_limit(text, integer, integer) to authenticated;

-- ── The measurement ───────────────────────────────────────────────────────────────────────────────
-- Every `api_*` whose body does not call authz.rate_limit, and whether it writes. This is the honest
-- remainder of G-18/G-30/G-35, and the gate test fails if it ever grows.
create or replace function authz.rate_limit_unwired()
returns table (fn text, writes boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select p.proname::text,
         (p.prosrc ~* '\m(insert\s+into|update\s+[a-z_.]+\s+set|delete\s+from)\M')
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname like 'api\_%'
     and p.prosrc not like '%authz.rate_limit(%'
   order by 2 desc, 1;
$$;

revoke all on function authz.rate_limit_unwired() from public;
grant execute on function authz.rate_limit_unwired() to authenticated;
