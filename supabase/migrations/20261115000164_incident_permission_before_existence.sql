-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- G-86 (second half) — acknowledging or resolving an incident checked existence BEFORE permission, so a
-- caller with no rights at all could tell a real incident id from a made-up one by the error code it got
-- back. The permission is now part of the lookup: the row is only fetched if the caller may act on its
-- facility, and everything else is `not_authorized`.
--
-- The cost, stated: an administrator holding a stale or mistyped id also gets `not_authorized` rather
-- than `incident_not_found`. That is the right trade — an id's existence is not something a refusal
-- should disclose.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function public.api_acknowledge_incident(p_incident_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inc public.incidents;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select i.* into v_inc
  from public.incidents i
  where i.id = p_incident_id
    and (authz.has_permission('staff.view', i.organization_id)
         or authz.current_role_at(null) = 'super_admin');

  if not found then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  update public.incidents
     set acknowledged_at = now()
   where id = p_incident_id and acknowledged_at is null;

  return jsonb_build_object('incident_id', p_incident_id, 'acknowledged', true);
end;
$$;

create or replace function public.api_resolve_incident(p_incident_id uuid, p_summary text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_inc public.incidents;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select i.* into v_inc
  from public.incidents i
  where i.id = p_incident_id
    and (authz.has_permission('staff.view', i.organization_id)
         or authz.current_role_at(null) = 'super_admin');

  if not found then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  update public.incidents
     set resolved_at = now(), resolved_by = (select auth.uid()),
         summary = coalesce(p_summary, summary)
   where id = p_incident_id;

  return jsonb_build_object('incident_id', p_incident_id, 'resolved', true);
end;
$$;

revoke all on function public.api_acknowledge_incident(uuid) from public, anon;
revoke all on function public.api_resolve_incident(uuid, text) from public, anon;
grant execute on function public.api_acknowledge_incident(uuid) to authenticated;
grant execute on function public.api_resolve_incident(uuid, text) to authenticated;
