-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-01 / G-36 + G-38 + G-41 — who can do what here, and membership is no longer a table anyone writes.
--
-- Two defects, one cause. Access control was *readable only by reading the code*: no screen, no RPC and
-- no report could answer "which roles hold which permissions at this facility". And a membership could
-- be written straight into the table by any client holding staff.manage — the policy was the rule, so
-- a role string was whatever the client sent. There is no CHECK on `role`; `nursee` was a legal role.
--
-- What this migration does:
--   1. An access matrix (role × permission) and an effective-permission read for one person, both
--      resolving the way authz.has_permission resolves — a deny override removes a role grant.
--   2. Membership writes become RPCs. The INSERT/UPDATE/DELETE policies are dropped, so the only way
--      to write the table is api_add_membership / api_change_membership_role / api_end_membership.
--      Ending a membership moves it to membership_history — the fact that someone worked here is not
--      deleted, it is closed.
--   3. The role string is validated against the permission catalog, so an invented role cannot exist.
--   4. The membership table gets the audit trigger. Who held which role, when, and who granted it is an
--      access-control record a regulator asks for; it was on the non-PHI allowlist and therefore
--      unaudited. The allowlist entry is removed in the same change (audit_trigger_gate_test.sql).
--
-- Deliberately NOT here: api_revoke_user_sessions and api_export_patient_record live in …153 and …154,
-- because they answer a different question and a reviewer should be able to reject one without the other.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── (1) The audit trigger facility_memberships never had ──────────────────────────────────────────
drop trigger if exists facility_memberships_audit on public.facility_memberships;
create trigger facility_memberships_audit
  after insert or update or delete on public.facility_memberships
  for each row execute function authz.audit_row();

-- ── (2) A role must be a role that exists ─────────────────────────────────────────────────────────
-- Derived from the catalog rather than hard-coded: a new role added to role_permissions becomes valid
-- automatically, and a role with no permissions at all is not a role.
--
-- 'patient' is the exception and it is not an oversight: a patient holds a membership row at their
-- facility so that RLS can find them, and holds no staff permission at all — which is exactly why they
-- never appear in role_permissions.
create or replace function authz.is_known_role(p_role text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_role = 'patient'
      or exists (select 1 from authz.role_permissions rp where rp.role = p_role);
$$;

revoke all on function authz.is_known_role(text) from public;
grant execute on function authz.is_known_role(text) to authenticated;

alter table public.facility_memberships
  drop constraint if exists facility_memberships_role_known;
alter table public.facility_memberships
  add constraint facility_memberships_role_known
  check (authz.is_known_role(role)) not valid;

-- NOT VALID, then validated: the seed predates the constraint, and a constraint that silently rejects
-- the seed on the next `db reset` would be discovered by the demo, not by the migration.
alter table public.facility_memberships validate constraint facility_memberships_role_known;

-- ── (3) The access matrix ─────────────────────────────────────────────────────────────────────────
-- Role × permission, for the caller's facility. `staff.view` is the gate: a clinician needs to know
-- whether a colleague may sign, and a reviewer needs the whole grid.
create or replace function public.api_get_access_matrix(p_facility_id uuid)
returns table (role text, permission text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not authz.has_permission('staff.view', p_facility_id) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  return query
    select rp.role, rp.permission
      from authz.role_permissions rp
     order by rp.role, rp.permission;
end;
$$;

revoke all on function public.api_get_access_matrix(uuid) from public, anon;
grant execute on function public.api_get_access_matrix(uuid) to authenticated;

-- What one person can actually do, resolving the way authz.has_permission does: a role grant, plus a
-- facility grant override, minus a facility deny override. `source` says which, so an administrator
-- looking at "denied by override" knows to look at the override rather than the role.
create or replace function public.api_get_user_permissions(p_user_id uuid, p_facility_id uuid)
returns table (permission text, granted boolean, source text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_role text;
begin
  if not authz.has_permission('staff.view', p_facility_id) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  select fm.role into v_role
    from public.facility_memberships fm
   where fm.user_id = p_user_id
     and (fm.facility_id is not distinct from p_facility_id or fm.facility_id is null)
   order by (fm.facility_id is not distinct from p_facility_id) desc
   limit 1;

  if v_role is null then
    return;  -- no membership here: nothing to report, which is the honest answer
  end if;

  return query
    with catalog as (
      select distinct rp.permission from authz.role_permissions rp
    ),
    resolved as (
      select c.permission,
             exists (select 1 from authz.role_permissions rp
                      where rp.role = v_role and rp.permission = c.permission) as by_role,
             exists (select 1 from authz.user_permission_overrides o
                      where o.user_id = p_user_id and o.permission = c.permission
                        and o.effect = 'grant'
                        and (o.facility_id is null or o.facility_id = p_facility_id)) as by_grant,
             exists (select 1 from authz.user_permission_overrides o
                      where o.user_id = p_user_id and o.permission = c.permission
                        and o.effect = 'deny'
                        and (o.facility_id is null or o.facility_id = p_facility_id)) as by_deny
        from catalog c
    )
    select r.permission,
           ((r.by_role or r.by_grant) and not r.by_deny),
           case when r.by_deny then 'deny_override'
                when r.by_grant and not r.by_role then 'grant_override'
                when r.by_role then 'role'
                else 'not_granted' end
      from resolved r
     order by 1;
end;
$$;

revoke all on function public.api_get_user_permissions(uuid, uuid) from public, anon;
grant execute on function public.api_get_user_permissions(uuid, uuid) to authenticated;

-- ── (4) Membership writes are RPCs, and the table stops accepting client writes ───────────────────
drop policy if exists facility_memberships_insert on public.facility_memberships;
drop policy if exists facility_memberships_update on public.facility_memberships;
drop policy if exists facility_memberships_delete on public.facility_memberships;

-- The select policy keeps the caller's own row readable and everyone else's behind staff.manage. It
-- moves to the *guarded* has_permission so an expired membership cannot read the grid (the unchecked
-- variant would have let a locum whose window closed still enumerate colleagues).
drop policy if exists facility_memberships_select on public.facility_memberships;
create policy facility_memberships_select on public.facility_memberships
  for select to authenticated
  using (
    (select authz.is_active((select auth.uid())))
    and (
      user_id = (select auth.uid())
      or (select authz.has_permission('staff.manage', facility_id))
    )
  );

create or replace function public.api_add_membership(
  p_user_id      uuid,
  p_facility_id  uuid,
  p_role         text,
  p_valid_until  timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not authz.has_permission('staff.manage', p_facility_id) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  if not authz.is_known_role(p_role) then
    raise exception 'unknown_role' using errcode = 'P0001';
  end if;

  -- Only a super_admin may create one. Otherwise staff.manage would be a path to the role that holds
  -- staff.manage everywhere.
  if p_role = 'super_admin' and authz.current_role_at(null) is distinct from 'super_admin' then
    raise exception 'cannot_grant_super_admin' using errcode = 'P0001';
  end if;

  if p_valid_until is not null and p_valid_until <= now() then
    raise exception 'membership_window_in_past' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.facility_memberships fm
     where fm.user_id = p_user_id
       and fm.facility_id is not distinct from p_facility_id
  ) then
    raise exception 'membership_exists' using errcode = 'P0001';
  end if;

  insert into public.facility_memberships (user_id, facility_id, role, valid_until)
  values (p_user_id, p_facility_id, p_role, p_valid_until)
  returning id into v_id;

  return jsonb_build_object('membership_id', v_id, 'role', p_role);
end;
$$;

create or replace function public.api_change_membership_role(
  p_membership_id uuid,
  p_role          text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_fm public.facility_memberships;
begin
  select * into v_fm from public.facility_memberships where id = p_membership_id;
  if not found then
    raise exception 'membership_not_found' using errcode = 'P0001';
  end if;

  if not authz.has_permission('staff.manage', v_fm.facility_id) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  if not authz.is_known_role(p_role) then
    raise exception 'unknown_role' using errcode = 'P0001';
  end if;

  -- Changing your own role is either an escalation or a way to lock yourself out mid-shift. Another
  -- administrator does it, and the audit row then names them. Checked before the super_admin rule so
  -- the refusal names the actual reason.
  if v_fm.user_id = (select auth.uid()) then
    raise exception 'cannot_change_own_role' using errcode = 'P0001';
  end if;

  if p_role = 'super_admin' and authz.current_role_at(null) is distinct from 'super_admin' then
    raise exception 'cannot_grant_super_admin' using errcode = 'P0001';
  end if;

  update public.facility_memberships set role = p_role where id = p_membership_id;

  return jsonb_build_object('membership_id', p_membership_id, 'role', p_role);
end;
$$;

create or replace function public.api_end_membership(
  p_membership_id uuid,
  p_reason        text default 'ended_by_administrator'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_fm public.facility_memberships;
begin
  select * into v_fm from public.facility_memberships where id = p_membership_id;
  if not found then
    raise exception 'membership_not_found' using errcode = 'P0001';
  end if;

  if not authz.has_permission('staff.manage', v_fm.facility_id) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  if v_fm.user_id = (select auth.uid()) then
    raise exception 'cannot_end_own_membership' using errcode = 'P0001';
  end if;

  delete from public.facility_memberships where id = p_membership_id;

  insert into public.membership_history
    (membership_id, user_id, facility_id, role, valid_from, valid_until, ended_at, ended_reason, ended_by)
  values
    (v_fm.id, v_fm.user_id, v_fm.facility_id, v_fm.role, v_fm.valid_from, v_fm.valid_until,
     now(), p_reason, (select auth.uid()));

  return jsonb_build_object('membership_id', p_membership_id, 'ended', true);
end;
$$;

revoke all on function public.api_add_membership(uuid, uuid, text, timestamptz) from public, anon;
revoke all on function public.api_change_membership_role(uuid, text) from public, anon;
revoke all on function public.api_end_membership(uuid, text) from public, anon;
grant execute on function public.api_add_membership(uuid, uuid, text, timestamptz) to authenticated;
grant execute on function public.api_change_membership_role(uuid, text) to authenticated;
grant execute on function public.api_end_membership(uuid, text) to authenticated;
