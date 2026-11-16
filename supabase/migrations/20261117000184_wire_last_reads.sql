-- Second merge pass: the coverage gate still named api_book_appointment (a write whose body delegates)
-- and P-09's api_search_codes_by_alias. Same catalog-driven wrapper shape as …183; no hand-copied names.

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
         'api_book_appointment', 'api_search_codes_by_alias'
       )
  loop
    select string_agg(quote_ident(a), ', ' order by ord) into v_call
      from unnest(r.proargnames) with ordinality as t(a, ord)
     where a <> '';

    v_bucket := case r.proname
      when 'api_book_appointment' then 'booking_write'
      else 'terminology_read'
    end;
    v_limit := case v_bucket
      when 'clinical_read' then 600
      when 'booking_write' then 60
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
