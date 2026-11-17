-- MILESTONE 003 — security finding H1. The replay guard recorded a pending row BEFORE the target RPC
-- ran, so a retry after a failed/timeout target got `already_recorded` and the client skipped the
-- target write: the write was reported done while the server row stayed pending.
--
-- The guard now tracks application explicitly. api_mark_outbox_applied(p_idempotency_key) is called
-- by the client only AFTER the target RPC has succeeded. `already_recorded` is returned only for a
-- row whose status is 'applied'. A pending row is replayable; a conflict row stays refused.
-- Shape: additive. No existing refusal code changes; no row is deleted.

alter table public.outbox_entries
  add column if not exists applied_at timestamptz;

create or replace function public.api_mark_outbox_applied(p_idempotency_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_row public.outbox_entries;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_row from public.outbox_entries
   where idempotency_key = p_idempotency_key for update;
  if not found then
    raise exception 'outbox_entry_not_found' using errcode = 'P0001';
  end if;
  if v_row.user_id is distinct from v_uid then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  update public.outbox_entries
     set status = 'applied', applied_at = now()
   where id = v_row.id;

  return jsonb_build_object('status', 'applied', 'idempotency_key', p_idempotency_key);
end;
$$;

revoke all on function public.api_mark_outbox_applied(text) from public, anon;
grant execute on function public.api_mark_outbox_applied(text) to authenticated;

-- Replace the idempotent-replay branch: a pending row is NOT proof of application.
create or replace function public.api_replay_outbox_write(
  p_idempotency_key text,
  p_operation       text,
  p_payload         jsonb,
  p_base_version    bigint,
  p_organization_id uuid default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid      uuid := (select auth.uid());
  v_existing public.outbox_entries;
  v_current  bigint;
  v_org      uuid := coalesce(p_organization_id,
                              nullif(p_payload ->> 'p_organization_id', '')::uuid);
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_existing
    from public.outbox_entries e
   where e.idempotency_key = p_idempotency_key
   for update;

  if found then
    if v_existing.status = 'applied' then
      return jsonb_build_object('status', 'already_recorded',
                                'idempotency_key', p_idempotency_key);
    end if;
    if v_existing.status = 'failed' then
      return jsonb_build_object('status', 'outbox_conflict',
                                'idempotency_key', p_idempotency_key);
    end if;
    -- status='pending' or 'replaying': the guard accepted but the target result is unknown.
    -- Return 'accepted' so the client calls the idempotent target RPC again, then marks applied.
    return jsonb_build_object('status', 'accepted',
                              'idempotency_key', p_idempotency_key,
                              'current_version', v_existing.base_version);
  end if;

  v_current := authz.outbox_current_version(p_payload);

  begin
    perform authz.assert_outbox_base_version(p_base_version, v_current);
  exception
    when sqlstate 'P0001' then
      if sqlerrm <> 'outbox_conflict' then
        raise;
      end if;
      insert into public.outbox_entries
        (idempotency_key, operation, payload, attempt_count, status, created_at,
         user_id, organization_id, base_version, failure_reason)
      values
        (p_idempotency_key, p_operation, p_payload::text, 0, 'failed', now(),
         v_uid, v_org, p_base_version, 'outbox_conflict');
      return jsonb_build_object('status', 'outbox_conflict',
                                'idempotency_key', p_idempotency_key,
                                'current_version', v_current);
  end;

  insert into public.outbox_entries
    (idempotency_key, operation, payload, attempt_count, status, created_at,
     user_id, organization_id, base_version)
  values
    (p_idempotency_key, p_operation, p_payload::text, 0, 'pending', now(),
     v_uid, v_org, p_base_version);

  return jsonb_build_object('status', 'accepted',
                            'idempotency_key', p_idempotency_key,
                            'current_version', v_current);
end;
$$;

revoke all on function public.api_replay_outbox_write(text, text, jsonb, bigint, uuid) from public, anon;
grant execute on function public.api_replay_outbox_write(text, text, jsonb, bigint, uuid) to authenticated;

-- M1/M2: the version token is patient-scoped data. A caller must own the patient (or hold live
-- chart access). The old fallback picked an arbitrary patient for accounts with dependents and
-- returned any UUID's token to any authenticated caller through the verdict.
create or replace function authz.outbox_current_version(p_payload jsonb)
returns bigint
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid        uuid := (select auth.uid());
  v_patient_id uuid;
  v_token      bigint;
begin
  if v_uid is null then
    return null;
  end if;

  v_patient_id := nullif(p_payload ->> 'p_patient_id', '')::uuid;
  if v_patient_id is null then
    -- Deterministic: exactly one self-owned patient, otherwise fail closed.
    select p.id into v_patient_id
      from public.patients p
     where p.user_id = v_uid;
    if not found then
      return null;
    end if;
    if exists (select 1 from public.patients p2 where p2.user_id = v_uid and p2.id <> v_patient_id) then
      return null;
    end if;
  end if;

  -- Explicit ownership or a live treatment relationship; never a bare UUID lookup.
  if not exists (
    select 1 from public.patients p
     where p.id = v_patient_id
       and (p.user_id = v_uid or authz.has_patient_access(v_patient_id))
  ) then
    return null;
  end if;

  select (extract(epoch from p.updated_at) * 1000000)::bigint
    into v_token
    from public.patients p
   where p.id = v_patient_id;
  return v_token;
end;
$$;

revoke all on function authz.outbox_current_version(jsonb) from public, anon;
grant execute on function authz.outbox_current_version(jsonb) to authenticated;
