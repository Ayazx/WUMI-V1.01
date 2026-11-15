-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-01 / G-19 correction — the super-admin branch of session revocation could never match.
--
-- Found by the access-review measurement, not by the test: `api_revoke_user_sessions` joined actor and
-- target on a shared `facility_id`, but a super_admin's own membership row has `facility_id IS NULL` by
-- definition (that is what makes it global). `NULL = NULL` is not true, so the join never matched and a
-- super_admin could revoke only their own sessions — narrower than intended, and narrower by accident,
-- which is the kind of rule nobody can rely on because nobody wrote it down.
--
-- The replacement states the actual rule: a super_admin may end the sessions of any member of staff —
-- anyone holding a facility membership — and may not touch a patient account, which holds no staff
-- membership. Every revocation is now audited with the actor, because ending someone's session is an
-- administrative act against a person, not a housekeeping task.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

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
    -- Staff only. A patient account holds no facility membership, so it is not reachable here even by
    -- the standing global role.
    v_allowed := exists (
      select 1 from public.facility_memberships fm where fm.user_id = p_user_id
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

  -- An administrator ending someone else's session is an act against a person. Recorded with both.
  if p_user_id <> v_uid then
    insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    values (v_uid, authz.current_role_at(null), 'auth_sessions', p_user_id, 'DELETE',
            jsonb_build_object('revoked', v_count,
                               'scope', case when p_session_id is null then 'all' else 'one' end));
  end if;

  return jsonb_build_object(
    'revoked',  v_count,
    'scope',    case when p_session_id is null then 'all' else 'one' end,
    -- Said out loud so no caller can print "access ended now".
    'note',     'access tokens already issued remain valid until they expire'
  );
end;
$$;

revoke all on function public.api_revoke_user_sessions(uuid, uuid) from public, anon;
grant execute on function public.api_revoke_user_sessions(uuid, uuid) to authenticated;
