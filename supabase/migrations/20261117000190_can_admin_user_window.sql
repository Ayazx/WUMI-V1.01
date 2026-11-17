-- MASTER-006 — adjacent real finding from the validity-window investigation.
-- authz.has_permission already honours membership windows (…0151). authz.can_admin_user, the
-- authz-on-authz gate for admin RPCs, did not: an expired or future-dated super_admin membership, or
-- an expired shared facility, still authorised admin actions. Fix in the same place — the membership
-- subqueries — with the identical predicate used by …0151. No policy or signature changes.
create or replace function authz.can_admin_user(p_target_user_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user_id uuid;
begin
  v_user_id := (select auth.uid());
  if v_user_id is null or p_target_user_id is null then
    return false;
  end if;

  if exists (
    select 1 from public.facility_memberships fm
     where fm.user_id = v_user_id
       and fm.role = 'super_admin'
       and fm.valid_from <= now()
       and (fm.valid_until is null or fm.valid_until > now())
  ) then
    return true;
  end if;

  return authz.has_permission('staff.manage', null)
     and exists (
       select 1
         from public.facility_memberships caller_fm
         join public.facility_memberships target_fm
           on caller_fm.facility_id = target_fm.facility_id
        where caller_fm.user_id = v_user_id
          and target_fm.user_id = p_target_user_id
          and caller_fm.facility_id is not null
          and caller_fm.valid_from <= now()
          and (caller_fm.valid_until is null or caller_fm.valid_until > now())
          and target_fm.valid_from <= now()
          and (target_fm.valid_until is null or target_fm.valid_until > now())
     );
end;
$$;

revoke all on function authz.can_admin_user(uuid) from public, anon;
grant execute on function authz.can_admin_user(uuid) to authenticated;
