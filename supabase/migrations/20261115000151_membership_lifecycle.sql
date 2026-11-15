-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-01 / G-33 + G-34 — a membership has a window, and an expired one stops being a membership.
--
-- Locum and agency staff are the case: someone is a nurse here for three weeks. Today the only way to
-- end that is to delete the row by hand, which loses the fact that they ever worked here, or to leave
-- it and hope someone remembers.
--
-- Two mechanisms, deliberately, because one is not enough:
--   1. valid_from / valid_until, enforced in the three authz helpers every permission decision goes
--      through (has_permission, has_facility_access, current_role_at).
--   2. a daily sweep that MOVES an expired row into membership_history. 34 functions check
--      facility_memberships inline inside SECURITY DEFINER bodies, where a policy cannot reach them;
--      moving the row makes those correct without editing 34 functions, and keeps the history.
--
-- If the sweep ever fails, (1) still denies. That is the point of doing both.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

alter table public.facility_memberships
  add column if not exists valid_from  timestamptz not null default now(),
  add column if not exists valid_until timestamptz;

alter table public.facility_memberships
  drop constraint if exists facility_memberships_window_check;
alter table public.facility_memberships
  add constraint facility_memberships_window_check
  check (valid_until is null or valid_until > valid_from);

create index if not exists idx_facility_memberships_valid_until
  on public.facility_memberships (valid_until) where valid_until is not null;

-- ── History: where an ended membership goes ───────────────────────────────────────────────────────
create table if not exists public.membership_history (
  id            uuid primary key default gen_random_uuid(),
  membership_id uuid not null,
  user_id       uuid not null references auth.users(id),
  facility_id   uuid references public.facilities(id),
  role          text not null,
  valid_from    timestamptz not null,
  valid_until   timestamptz,
  ended_at      timestamptz not null default now(),
  ended_reason  text not null,
  ended_by      uuid references auth.users(id)
);

create index if not exists idx_membership_history_user on public.membership_history (user_id);

alter table public.membership_history enable row level security;

drop policy if exists p_membership_history_select on public.membership_history;
create policy p_membership_history_select on public.membership_history
  for select to authenticated
  using (
    (select authz.is_active((select auth.uid())))
    and (
      user_id = (select auth.uid())
      or (select authz.has_permission('staff.manage', facility_id))
    )
  );

create trigger membership_history_audit
  after insert or update or delete on public.membership_history
  for each row execute function authz.audit_row();

-- ── The sweep ─────────────────────────────────────────────────────────────────────────────────────
-- Moves, never deletes: the row is the record of who worked here. Idempotent; safe to run twice.
create or replace function public.expire_memberships(p_reason text default 'window_elapsed')
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_moved integer := 0;
begin
  with expired as (
    delete from public.facility_memberships fm
     where fm.valid_until is not null
       and fm.valid_until <= now()
    returning fm.*
  )
  insert into public.membership_history
    (membership_id, user_id, facility_id, role, valid_from, valid_until, ended_at, ended_reason, ended_by)
  select e.id, e.user_id, e.facility_id, e.role, e.valid_from, e.valid_until,
         coalesce(e.valid_until, now()), p_reason, null
    from expired e;

  get diagnostics v_moved = row_count;
  return v_moved;
end;
$$;

revoke all on function public.expire_memberships(text) from public, anon, authenticated;

select cron.schedule('wumi-membership-expiry', '23 3 * * *', 'SELECT public.expire_memberships()');

-- ── The three gates ──────────────────────────────────────────────────────────────────────────────
create or replace function authz.has_facility_access(p_facility_id uuid)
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
  if v_user_id is null then
    return false;
  end if;

  return exists (
    select 1 from public.facility_memberships fm
    where fm.user_id = v_user_id
      and (p_facility_id is null
           or fm.facility_id is not distinct from p_facility_id
           or fm.facility_id is null)
      and fm.valid_from <= now()
      and (fm.valid_until is null or fm.valid_until > now())
  );
end;
$$;

create or replace function authz.current_role_at(p_facility_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user_id uuid;
  v_role    text;
begin
  v_user_id := (select auth.uid());
  if v_user_id is null then
    return null;
  end if;

  select fm.role
  into   v_role
  from   public.facility_memberships fm
  where  fm.user_id = v_user_id
    and  (p_facility_id is null
          or fm.facility_id is not distinct from p_facility_id
          or fm.facility_id is null)
    and  fm.valid_from <= now()
    and  (fm.valid_until is null or fm.valid_until > now())
  order by (fm.facility_id is not distinct from p_facility_id) desc,
           fm.facility_id nulls last
  limit 1;

  return v_role;
end;
$$;

revoke all on function authz.has_facility_access(uuid) from public;
grant execute on function authz.has_facility_access(uuid) to authenticated;
revoke all on function authz.current_role_at(uuid) from public;
grant execute on function authz.current_role_at(uuid) to authenticated;

-- has_permission resolves the role itself, so the window has to be enforced inside its own role lookup
-- rather than by a wrapper. That keeps the function OID — and therefore all 29 RLS policies that call
-- it — untouched, so an expired membership is denied at the policy layer as well as in the RPCs.
create or replace function authz.has_permission(p_permission text, p_facility_id uuid default null)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user_id       uuid;
  v_role          text;
  v_has_role_perm boolean;
  v_has_grant     boolean;
  v_has_deny      boolean;
begin
  v_user_id := (select auth.uid());
  if v_user_id is null then
    return false;
  end if;

  select fm.role
  into   v_role
  from   public.facility_memberships fm
  where  fm.user_id = v_user_id
    and  (p_facility_id is null
          or fm.facility_id is not distinct from p_facility_id
          or fm.facility_id is null)
    -- The window. A locum whose last day was yesterday holds nothing, at the policy layer too.
    and  fm.valid_from <= now()
    and  (fm.valid_until is null or fm.valid_until > now())
  order by (fm.facility_id is not distinct from p_facility_id) desc,
           fm.facility_id nulls last
  limit 1;

  if v_role is null then
    return false;
  end if;

  select exists (select 1 from authz.role_permissions rp
                  where rp.role = v_role and rp.permission = p_permission)
    into v_has_role_perm;

  select exists (select 1 from authz.user_permission_overrides o
                  where o.user_id = v_user_id
                    and o.permission = p_permission
                    and o.effect = 'grant'
                    and (o.facility_id is null or o.facility_id is not distinct from p_facility_id))
    into v_has_grant;

  select exists (select 1 from authz.user_permission_overrides o
                  where o.user_id = v_user_id
                    and o.permission = p_permission
                    and o.effect = 'deny'
                    and (o.facility_id is null or o.facility_id is not distinct from p_facility_id))
    into v_has_deny;

  return (v_has_role_perm or v_has_grant) and not v_has_deny;
end;
$$;

-- The function keeps its original grants: 29 RLS policies call it from the querying role's context, so
-- `authenticated` must hold EXECUTE or every policy that uses it fails closed with a permission error.
revoke all on function authz.has_permission(text, uuid) from public;
grant execute on function authz.has_permission(text, uuid) to authenticated;
