-- Code search (mobile pickers, patient health history): typing a code found nothing, so a clinician
-- who typed "I10", "J06" or "718-7" saw an empty list. The web ICD-10 picker already matches codes.
-- Also: % and _ were LIKE wildcards ("%" listed the whole catalog), and prefix hits could be cut
-- by the alphabetical LIMIT. Same signature, same grants; only the matching changes.
create or replace function public.api_search_codes_unbudgeted(
  p_system text,
  p_query  text,
  p_limit  integer default 20
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_q    text := btrim(coalesce(p_query, ''));
  v_like text;
  v_out  jsonb;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  if p_system is null or v_q = '' then
    return '[]'::jsonb;
  end if;

  v_like := replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_');

  select coalesce(jsonb_agg(
           jsonb_build_object('system', c.system, 'code', c.code, 'display', c.display)
           order by c.rank, c.display), '[]'::jsonb)
    into v_out
    from (
      select c.system, c.code, c.display,
             -- code or name starting with the query first, then anything containing it
             case when c.code ilike v_like || '%' escape '\'
                    or c.display ilike v_like || '%' escape '\' then 0 else 1 end as rank
        from public.codes c
       where c.system = p_system
         and (c.code ilike v_like || '%' escape '\'
              or c.display ilike '%' || v_like || '%' escape '\'
              or exists (select 1 from unnest(c.aliases) al
                          where al ilike '%' || v_like || '%' escape '\'))
       order by 4, c.display
       limit greatest(coalesce(p_limit, 20), 0)
    ) c;

  return v_out;
end;
$$;

revoke all on function public.api_search_codes_unbudgeted(text, text, integer) from public, anon, authenticated;
