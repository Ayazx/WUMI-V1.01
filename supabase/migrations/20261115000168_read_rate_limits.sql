-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- G-18 / G-30 / G-35, read half — the expensive read paths get a budget.
--
-- Writes are covered by one trigger on all 63 tables (…158). Reads cannot be, and the PostgREST
-- pre-request hook was tried and rejected on measurement (ADR-0013), so a read path has to ask for its
-- own budget. `authz.rate_limit_unwired()` counts what is left; this migration moves the six reads that
-- cost the most out of that list.
--
-- Shape: the existing function is renamed to `<name>_unbudgeted` and a thin wrapper takes its name,
-- charges the bucket, then calls the original. Nothing is retyped, so a large body cannot be changed by
-- accident — the only new logic is the call at the top. The internal keeps SECURITY DEFINER and stays
-- unreachable to `authenticated`.
--
-- The limits are judgement, not measurement: no real clinic has used this system, so there is no
-- traffic to fit a ceiling to. They are set high enough that a clinician refreshing a chart all day
-- never sees one, and low enough that a loop cannot walk the database. First numbers to revisit.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── the chart read ───────────────────────────────────────────────────────────────────────────────
alter function public.api_get_patient_record(uuid, text) rename to api_get_patient_record_unbudgeted;
revoke all on function public.api_get_patient_record_unbudgeted(uuid, text) from public, anon, authenticated;

create or replace function public.api_get_patient_record(
  p_patient_id uuid,
  p_category   text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600 an hour: a chart is opened repeatedly during one consultation, and a refusal here stops work.
  perform authz.rate_limit('chart_read', 600, 3600);
  return public.api_get_patient_record_unbudgeted(p_patient_id, p_category);
end;
$$;

revoke all on function public.api_get_patient_record(uuid, text) from public, anon;
grant execute on function public.api_get_patient_record(uuid, text) to authenticated;

-- ── the clinical lookup (CNIC / card) ────────────────────────────────────────────────────────────
alter function public.api_lookup_patient(text, text) rename to api_lookup_patient_unbudgeted;
revoke all on function public.api_lookup_patient_unbudgeted(text, text) from public, anon, authenticated;

create or replace function public.api_lookup_patient(p_cnic text default null, p_card_token text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 120 an hour: a desk looks a patient up a handful of times per arrival, not continuously.
  perform authz.rate_limit('patient_lookup', 120, 3600);
  return public.api_lookup_patient_unbudgeted(p_cnic, p_card_token);
end;
$$;

revoke all on function public.api_lookup_patient(text, text) from public, anon;
grant execute on function public.api_lookup_patient(text, text) to authenticated;

-- ── the patient's own record, timeline and trends ────────────────────────────────────────────────
alter function public.api_get_my_record() rename to api_get_my_record_unbudgeted;
revoke all on function public.api_get_my_record_unbudgeted() from public, anon, authenticated;

create or replace function public.api_get_my_record()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform authz.rate_limit('my_record', 300, 3600);
  return public.api_get_my_record_unbudgeted();
end;
$$;

revoke all on function public.api_get_my_record() from public, anon;
grant execute on function public.api_get_my_record() to authenticated;

alter function public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, integer, integer)
  rename to api_get_my_timeline_unbudgeted;
revoke all on function public.api_get_my_timeline_unbudgeted(text[], timestamptz, timestamptz, uuid, integer, integer)
  from public, anon, authenticated;

create or replace function public.api_get_my_timeline(
  p_types      text[]      default null,
  p_from       timestamptz default null,
  p_to         timestamptz default null,
  p_facility_id uuid       default null,
  p_limit      integer     default 50,
  p_offset     integer     default 0
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform authz.rate_limit('my_timeline', 300, 3600);
  return public.api_get_my_timeline_unbudgeted(p_types, p_from, p_to, p_facility_id, p_limit, p_offset);
end;
$$;

revoke all on function public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, integer, integer)
  from public, anon;
grant execute on function public.api_get_my_timeline(text[], timestamptz, timestamptz, uuid, integer, integer)
  to authenticated;

alter function public.api_get_my_trends() rename to api_get_my_trends_unbudgeted;
revoke all on function public.api_get_my_trends_unbudgeted() from public, anon, authenticated;

create or replace function public.api_get_my_trends()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform authz.rate_limit('my_trends', 300, 3600);
  return public.api_get_my_trends_unbudgeted();
end;
$$;

revoke all on function public.api_get_my_trends() from public, anon;
grant execute on function public.api_get_my_trends() to authenticated;

-- ── terminology search and the booking slot read ─────────────────────────────────────────────────
alter function public.api_search_codes(text, text, integer) rename to api_search_codes_unbudgeted;
revoke all on function public.api_search_codes_unbudgeted(text, text, integer) from public, anon, authenticated;

create or replace function public.api_search_codes(
  p_system   text,
  p_query    text,
  p_limit    integer default 20
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 600 an hour: type-ahead is chatty by nature, so this is a ceiling for a loop, not for a person.
  perform authz.rate_limit('code_search', 600, 3600);
  return public.api_search_codes_unbudgeted(p_system, p_query, p_limit);
end;
$$;

revoke all on function public.api_search_codes(text, text, integer) from public, anon;
grant execute on function public.api_search_codes(text, text, integer) to authenticated;

alter function public.api_get_available_slots(uuid, uuid, date) rename to api_get_available_slots_unbudgeted;
revoke all on function public.api_get_available_slots_unbudgeted(uuid, uuid, date) from public, anon, authenticated;

create or replace function public.api_get_available_slots(
  p_practitioner_id uuid,
  p_organization_id uuid,
  p_date            date
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- 300 an hour: the schedule desk pages through days for one provider; this covers a whole shift.
  perform authz.rate_limit('slot_read', 300, 3600);
  return public.api_get_available_slots_unbudgeted(p_practitioner_id, p_organization_id, p_date);
end;
$$;

revoke all on function public.api_get_available_slots(uuid, uuid, date) from public, anon;
grant execute on function public.api_get_available_slots(uuid, uuid, date) to authenticated;

-- ── the coverage counter, made honest ────────────────────────────────────────────────────────────
-- The old detector listed every `api_*` without a limiter, including the `_unbudgeted` internals this
-- migration created — functions no client can call, because their grant is revoked. Counting those
-- would have reported the coverage getting worse as it got better. The measure is the client surface:
-- a function `authenticated` may actually execute.
create or replace function authz.rate_limit_unwired()
returns table(fn text, writes boolean)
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
     and has_function_privilege('authenticated', p.oid, 'execute')
   order by 2 desc, 1;
$$;

revoke all on function authz.rate_limit_unwired() from public, anon;
grant execute on function authz.rate_limit_unwired() to authenticated;
