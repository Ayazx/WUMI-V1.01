-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-01 / G-19 — a session can be ended, and a person can see their own.
--
-- Today there is no way to sign out anything but the device in your hand. A laptop left on a train keeps
-- a refresh token for its full lifetime, and nobody can revoke it — not the owner, not an administrator.
--
-- What this does: `api_list_my_sessions()` and `api_revoke_user_sessions(p_user_id)`. Revoking deletes
-- the rows in `auth.sessions`; `auth.refresh_tokens` cascades on session_id, so no new access token can
-- ever be minted from that session again.
--
-- The honest limitation, stated here because a screen must not overclaim it:
--   an access token already issued stays valid until it expires. Supabase's JWT lifetime is the ceiling
--   on how long "revoked" means "gone" — this function cannot shorten it, and nothing in the schema can.
--   The workstation's control must therefore say "signed out on that device; any token it already holds
--   expires within the hour" rather than "access ended now".
--
-- Authorization: yourself, or an administrator at a facility where the target holds a membership. Not a
-- super_admin reaching any user by accident — they reach them by being an administrator at a facility
-- the target belongs to, which is the same rule, or they do not reach them at all.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

drop function if exists public.api_list_my_sessions();
create or replace function public.api_list_my_sessions()
returns table (
  session_id  uuid,
  created_at  timestamptz,
  refreshed_at timestamp,
  not_after   timestamptz,
  user_agent  text,
  ip          inet,
  is_current  boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  -- `is_current` is a best-effort match on the session id claim Supabase puts in the JWT. When the claim
  -- is absent (older tokens, or a token minted before this migration) every row is false rather than
  -- one row being a guess.
  return query
    select s.id, s.created_at, s.refreshed_at, s.not_after, s.user_agent, s.ip,
           s.id::text = coalesce((select auth.jwt() ->> 'session_id'), '')
      from auth.sessions s
     where s.user_id = v_uid
     order by s.created_at desc;
end;
$$;

create or replace function public.api_revoke_user_sessions(
  p_user_id   uuid,
  p_session_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid     uuid := (select auth.uid());
  v_allowed boolean := false;
  v_count   integer;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  if p_user_id = v_uid then
    v_allowed := true;
  elsif authz.current_role_at(null) = 'super_admin' then
    -- A super_admin still needs a facility in common with the target. Their role is global; their reach
    -- over a person is not.
    v_allowed := exists (
      select 1
        from public.facility_memberships target
        join public.facility_memberships actor
          on actor.facility_id = target.facility_id
       where target.user_id = p_user_id
         and actor.user_id = v_uid
         and actor.role = 'super_admin'
    );
  else
    v_allowed := exists (
      select 1
        from public.facility_memberships target
       where target.user_id = p_user_id
         and authz.has_permission('staff.manage', target.facility_id)
    );
  end if;

  if not v_allowed then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  delete from auth.sessions s
   where s.user_id = p_user_id
     and (p_session_id is null or s.id = p_session_id);

  get diagnostics v_count = row_count;

  return jsonb_build_object(
    'revoked',  v_count,
    'scope',    case when p_session_id is null then 'all' else 'one' end,
    -- Said out loud so no caller can print "access ended now".
    'note',     'access tokens already issued remain valid until they expire'
  );
end;
$$;

revoke all on function public.api_list_my_sessions() from public, anon;
revoke all on function public.api_revoke_user_sessions(uuid, uuid) from public, anon;
grant execute on function public.api_list_my_sessions() to authenticated;
grant execute on function public.api_revoke_user_sessions(uuid, uuid) to authenticated;
