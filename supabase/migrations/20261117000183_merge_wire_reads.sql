-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- Cross-lane merge fix (2026-11-17). P-06's coverage gate is two-directional: a new client-callable
-- read with no budget fails it. Three later lanes added reads, and the auth-boundary migration
-- re-created api_get_encounter_visit with a full body, replacing the wrapper …178 had placed there.
--
-- This wraps the FINAL body of each affected function. The wrappers are generated from pg_catalog —
-- argument names and return type are read, never retyped — because an earlier hand-written wrapper
-- guessed p_kinds instead of p_types and broke every named-argument caller (G-88).
--
-- No blanket exemption: every function below gets a real budget. The archive writes are wired too,
-- because their bodies delegate to authz.* helpers and the keyword detector therefore sees them as
-- reads; the underlying table writes remain covered by the …158 trigger.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

do $$
declare
  r      record;
  v_args text;
  v_call text;
  v_bucket text;
  v_limit integer;
  v_window integer;
begin
  for r in
    select p.oid, p.proname, p.proargnames, p.proretset,
           pg_get_function_identity_arguments(p.oid) as identargs,
           pg_get_function_arguments(p.oid) as argdefs,
           pg_get_function_result(p.oid) as result
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in (
         'api_list_terminology_artifacts','api_list_unmapped_units',
         'api_get_outbox_status',
         'api_list_archived_encounters','api_archive_encounter','api_restore_encounter',
         'api_get_encounter_visit'
       )
  loop
    select string_agg(quote_ident(a), ', ' order by ord) into v_call
      from unnest(r.proargnames) with ordinality as t(a, ord)
     where a <> '';

    v_bucket := case r.proname
      when 'api_get_encounter_visit' then 'clinical_read'
      when 'api_get_outbox_status' then 'outbox_read'
      when 'api_archive_encounter' then 'archive_write'
      when 'api_restore_encounter' then 'archive_write'
      when 'api_list_archived_encounters' then 'archive_read'
      else 'terminology_read'
    end;
    v_limit := case v_bucket
      when 'clinical_read' then 600
      when 'archive_write' then 60
      else 300
    end;
    v_window := case when v_bucket = 'archive_write' then 60 else 3600 end;

    -- …178 already left an _unbudgeted internal for the visit read; …181 replaced the wrapper but
    -- not that internal. Drop the orphan first so the rename below has a free name.
    execute format('drop function if exists public.%I(%s)', r.proname || '_unbudgeted', r.identargs);

    -- ALTER / GRANT / REVOKE need the IDENTITY arguments (no DEFAULT clauses).
    execute format('alter function public.%I(%s) rename to %I',
                   r.proname, r.identargs, r.proname || '_unbudgeted');
    -- A RETURNS TABLE function is a set: RETURN QUERY, not RETURN <expression>.
    execute format(
      'create or replace function public.%I(%s) returns %s '
      'language plpgsql volatile security definer set search_path = '''' as $wrapper$ '
      'begin perform authz.rate_limit(%L, %s, %s); %s end $wrapper$',
      r.proname, r.argdefs, r.result, v_bucket, v_limit, v_window,
      case when r.proretset then
        format('return query select * from public.%I(%s);', r.proname || '_unbudgeted', coalesce(v_call, ''))
      else
        format('return public.%I(%s);', r.proname || '_unbudgeted', coalesce(v_call, ''))
      end);
    execute format('revoke all on function public.%I(%s) from public, anon', r.proname, r.identargs);
    execute format('grant execute on function public.%I(%s) to authenticated', r.proname, r.identargs);
    execute format('revoke all on function public.%I(%s) from public, anon, authenticated',
                   r.proname || '_unbudgeted', r.identargs);
  end loop;
end;
$$;
