-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-06 / G-18 + G-30 + G-35 — the coverage gate, and the three exceptions it tolerates.
--
-- …178 wrapped 46 of the 49 client-callable reads the counter reported. This migration pins the three
-- that cannot be wrapped, with a reason each, and makes the gate fail in BOTH directions: a new unwired
-- client call is a failure, and an exception that has since become wired (a dead exemption) is also a
-- failure. That second half matters because a stale allowlist entry is how an exemption quietly turns
-- into a permanent blind spot.
--
-- There is no role exemption here. A super_admin has an auth.uid() exactly like a doctor and is charged
-- by every wrapper in …168 and …178. The three exceptions are about the ABSENCE of an identity before
-- sign-in, not about who the caller is. No blanket "skip when anon" branch was added to the wrappers:
-- that would have left the pre-auth surface unbounded, which is the surface an attacker reaches first.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function authz.rate_limit_exemptions()
returns table (fn text, reason text)
language sql
stable
security definer
set search_path = ''
as $$
  select * from (values
    ('api_record_login_attempt'::text,
     'pre-auth: anon may call it, and authz.rate_limit keys its counter on auth.uid(), which is NULL before sign-in — wrapping would turn every login into not_authenticated. This RPC already carries the correct control: authz.record_login_attempt keeps a per-email row in authz.auth_attempts with backoff at 4 and 6 attempts and a 15-minute lockout at 10 (30-minute decay). A per-user session budget is not a substitute for a per-email credential-stuffing defence.'::text),
    ('api_record_reset_attempt'::text,
     'pre-auth: same identity problem as the login attempt. Its existing control is per email in authz.auth_attempts: 3 attempts in an hour, then a 1-hour lockout (60-second backoff before that). Wrapping it with a user budget would both break anon callers and add a weaker second limiter.'::text),
    ('api_list_specialties'::text,
     'pre-auth reference catalogue: anon may call it; it reads a small fixed set of rows from public.specialties, holds no patient or user data, and has no auth.uid() to key a per-user budget on. A shared anon bucket would let one caller lock every pre-login screen out. Revisit only if the catalogue grows beyond a bounded reference set or becomes user-scoped.'::text)
  ) as x(fn, reason);
$$;

revoke all on function authz.rate_limit_exemptions() from public, anon;
grant execute on function authz.rate_limit_exemptions() to authenticated;

-- The gate. Raises P0001 with a stable snake_case code, so a failure names the offending functions and
-- can be rendered by the workstation's refusal-code map like any other refusal.
create or replace function authz.rate_limit_coverage_gate()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_gap   text;
  v_stale text;
begin
  -- Only the reading half is this package's queue: a writes=true function is already charged by the
  -- table trigger of …158, and charging it twice would punish a clinician for one write.
  select string_agg(u.fn, ', ' order by u.fn)
    into v_gap
    from authz.rate_limit_unwired() u
   where not u.writes
     and not exists (
       select 1 from authz.rate_limit_exemptions() e where e.fn = u.fn
     );
  if v_gap is not null then
    raise exception 'rate_limit_coverage_gap: %', v_gap using errcode = 'P0001';
  end if;

  select string_agg(e.fn, ', ' order by e.fn)
    into v_stale
    from authz.rate_limit_exemptions() e
   where not exists (
     select 1 from authz.rate_limit_unwired() u where u.fn = e.fn and not u.writes
   );
  if v_stale is not null then
    raise exception 'rate_limit_exemption_stale: %', v_stale using errcode = 'P0001';
  end if;
end;
$$;

revoke all on function authz.rate_limit_coverage_gate() from public, anon;
grant execute on function authz.rate_limit_coverage_gate() to authenticated;

-- How to see it working: as any authenticated user,
--   select authz.rate_limit_coverage_gate();   -- no error = every client-callable api_* is budgeted
--   select * from authz.rate_limit_exemptions(); -- the only three allowed through, each with a reason
