-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- G-86 — a guard written `has_permission(...) or current_role_at(null) = 'super_admin'` fails OPEN when
-- the role lookup returns NULL, because `false OR NULL` is NULL and `IF NULL` does not raise.
--
-- Found by measurement, not by review: processors_notice_test asserted that a patient account cannot read
-- the processor register, and it read all three rows. `authz.has_permission` returned false and
-- `authz.current_role_at` returned NULL, so the refusal never fired. The same shape sits in
-- api_log_incident, api_acknowledge_incident and api_resolve_incident (…161) — a user whose membership
-- row is gone (ended, expired-and-swept, or never created) could log and close incidents.
--
-- The NULL is reachable only for an *authenticated* caller with no current membership row. An
-- unauthenticated caller keeps returning NULL, so "no user" stays distinguishable from "no role", and
-- every existing `is distinct from` / `in (...)` / `= 'super_admin'` comparison becomes a plain false
-- instead of a NULL that a guard can swallow.
--
-- This is the narrow fix. The rule it establishes: never let a permission decision evaluate to NULL.
-- A new guard that compares a role must assume the role is text, never absent.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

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
    return null;   -- unauthenticated: no role, and no decision may be built on it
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

  -- Authenticated with no current membership: the empty string, never NULL. A guard comparing this to a
  -- role gets false and refuses; a guard comparing NULL gets NULL and lets the caller through.
  return coalesce(v_role, '');
end;
$$;

revoke all on function authz.current_role_at(uuid) from public, anon;
grant execute on function authz.current_role_at(uuid) to authenticated;
