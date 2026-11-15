-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-06 / G-18 + G-30 — rate limiting every write, at the one place every write must pass.
--
-- Migration …157 gave the limiter and measured the remainder: 94 of 144 `api_*` functions write and none
-- of them call it. Editing 94 function bodies in one migration is the kind of change that breaks a call
-- path nobody tested, and it would still miss a direct SQL writer.
--
-- A trigger is the right place, and for the same reason the audit trigger is: a rule that must hold for
-- every writer cannot live in one writer. This attaches one shared trigger function to every public base
-- table, and the bucket is per-user across all tables — a session that writes 240 rows in a minute is
-- not a clinician doing their job.
--
-- Three deliberate properties:
--   1. A caller with no `auth.uid()` is skipped. Migrations, the seed, `pg_cron` and pgTAP fixtures run
--      as the migration role, and throttling them would make the database unusable rather than safer.
--   2. Reads are untouched. This is the write ceiling; expensive reads are the remaining half of G-18
--      and `authz.rate_limit_unwired()` keeps counting them.
--   3. The two counter tables are excluded, or the counter's own insert would count itself.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function authz.rate_limit_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- No caller identity → infrastructure, not a person. Skipped on purpose.
  if (select auth.uid()) is null then
    return coalesce(new, old);
  end if;

  perform authz.rate_limit('db_write', 240, 60);
  return coalesce(new, old);
end;
$$;

revoke all on function authz.rate_limit_write() from public;

-- One loop, so a table added tomorrow is covered by re-running this, not by remembering.
do $$
declare
  t record;
begin
  for t in
    select c.relname
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relkind = 'r'
       and c.relname not in ('rate_limit_counters', 'probe_rate_limit')
  loop
    execute format(
      'drop trigger if exists rate_limit_write on public.%I', t.relname);
    execute format(
      'create trigger rate_limit_write before insert or update on public.%I
         for each row execute function authz.rate_limit_write()', t.relname);
  end loop;
end;
$$;

-- The counter table is on the audit gate's non-PHI allow-list: a counter keyed by user id holds no
-- patient data, and an audit row per throttled write would be the denial-of-service it prevents.
