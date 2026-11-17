-- C-7 / ADR-0016 §9 — the caller's active facilities, resolved from memberships.
--
-- The shell must not use facilities.limit(1): the active org is a membership fact, not whichever
-- row a query happened to return first. This read returns ONLY concrete organizations so the
-- caller can pass one to api_get_my_dashboard_capabilities(p_organization_id) (TI-01).
--
-- Caller identity is auth.uid() alone (AC-02 — never a JWT role claim). An inactive account sees
-- no rows rather than an error: an empty switcher is the honest fail-closed answer. The reserved
-- GLOBAL super_admin membership (TI-04) is expanded into explicit facility rows with role
-- 'super_admin'; no row with a NULL organization_id is ever returned.

create or replace function public.api_get_my_facilities()
returns table (organization_id uuid, name text, role text)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  perform authz.rate_limit('perm_catalog', 300, 3600);

  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (select authz.is_active(v_uid)) then
    return;
  end if;

  return query
    select f.id, f.name, fm.role
      from public.facility_memberships fm
      join public.facilities f on f.id = fm.facility_id
     where fm.user_id = v_uid
       and fm.valid_from <= now()
       and (fm.valid_until is null or fm.valid_until > now())
       -- A global super_admin is projected into every facility by the second branch. Keeping their
       -- concrete membership row too would return two roles for one org and break the switcher.
       and not exists (
             select 1 from public.facility_memberships gm
              where gm.user_id = v_uid and gm.facility_id is null and gm.role = 'super_admin'
                and gm.valid_from <= now()
                and (gm.valid_until is null or gm.valid_until > now())
           )
    union
    select f.id, f.name, 'super_admin'::text
      from public.facilities f
     where exists (
             select 1
               from public.facility_memberships gm
              where gm.user_id = v_uid
                and gm.facility_id is null
                and gm.role = 'super_admin'
                and gm.valid_from <= now()
                and (gm.valid_until is null or gm.valid_until > now())
           )
    order by 2, 1;
end;
$$;

revoke all on function public.api_get_my_facilities() from public, anon;
grant execute on function public.api_get_my_facilities() to authenticated;

comment on function public.api_get_my_facilities() is
  'ADR-0016 C-7: caller''s active concrete facilities from memberships; auth.uid()-resolved, no role claims, no NULL org rows.';
