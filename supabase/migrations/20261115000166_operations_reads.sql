-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-07 workstation half — the two read doors the operations screen needs.
--
-- `facility_freezes` and `incidents` carry no grant to `authenticated`, and `incidents`' policy is
-- therefore unreachable (the same shape as `processors`, G-46). Reads go through these RPCs, which own
-- the permission check, so there is exactly one place a reader can be refused.
--
-- `api_get_facility_state` answers the question a desk asks before it does anything: are writes at this
-- facility currently refused, and why. It reports the newest freeze row; `frozen = false` after an
-- unfreeze, with the reason it was unfrozen.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function public.api_get_facility_state(p_organization_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.facility_freezes;
  v_may boolean;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  v_may := (select authz.has_permission('staff.view', p_organization_id)
            or authz.current_role_at(null) = 'super_admin');
  if not coalesce(v_may, false) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  select f.* into v_row
  from public.facility_freezes f
  where f.organization_id = p_organization_id
  order by f.frozen_at desc
  limit 1;

  if not found then
    return jsonb_build_object('organization_id', p_organization_id, 'frozen', false);
  end if;

  return jsonb_build_object(
    'organization_id', p_organization_id,
    'frozen',         v_row.frozen,
    'reason',         v_row.reason,
    'since',          v_row.frozen_at,
    'by',             v_row.frozen_by,
    'unfrozen_at',    v_row.unfrozen_at,
    'unfrozen_by',    v_row.unfrozen_by
  );
end;
$$;

revoke all on function public.api_get_facility_state(uuid) from public, anon;
grant execute on function public.api_get_facility_state(uuid) to authenticated;

-- The incident list. `p_open_only` defaults to true: the screen's job is "what is still wrong", and a
-- resolved incident is history. The full list stays one argument away.
create or replace function public.api_list_incidents(
  p_organization_id uuid,
  p_open_only       boolean default true
)
returns table (
  id               uuid,
  severity         text,
  title            text,
  detected_at      timestamptz,
  acknowledged_at  timestamptz,
  resolved_at      timestamptz,
  resolved_by      uuid,
  summary          text
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  if not coalesce((select authz.has_permission('staff.view', p_organization_id)
                   or authz.current_role_at(null) = 'super_admin'), false) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  return query
    select i.id, i.severity, i.title, i.detected_at, i.acknowledged_at, i.resolved_at,
           i.resolved_by, i.summary
    from public.incidents i
    where i.organization_id = p_organization_id
      and (not p_open_only or i.resolved_at is null)
    order by
      -- sev1 first, then newest: a screen sorted by time alone buries the thing that matters.
      case i.severity when 'sev1' then 0 when 'sev2' then 1 else 2 end,
      i.detected_at desc;
end;
$$;

revoke all on function public.api_list_incidents(uuid, boolean) from public, anon;
grant execute on function public.api_list_incidents(uuid, boolean) to authenticated;
