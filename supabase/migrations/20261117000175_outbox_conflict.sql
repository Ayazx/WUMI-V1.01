-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-05 / G-26 + G-27 — a replay onto a row that changed while the device was offline
-- is REFUSED with `outbox_conflict`, never applied last-write-wins.
--
-- Every eligible outbox write is patient-scoped. The baseline the device saw is
-- `base_version`: the patient row's `updated_at`, encoded as microseconds since
-- epoch. On replay the server recomputes that token and compares. Two devices that
-- edited the same patient offline therefore cannot silently overwrite each other —
-- the second one is refused and kept for a human.
--
-- Deliberately NOT done here:
--   * No clinical/identity/money rule moves into Dart. The comparison and the
--     refusal code live in `authz.assert_outbox_base_version`; the client only
--     renders the verdict.
--   * The four eligible target RPCs are NOT rewritten to take a version. The
--     guard is the single choke point every replay passes through first; the
--     client calls the target RPC only after the guard says 'accepted'.
--   * `base_version <= 0` means "no baseline supplied" (progressive rollout:
--     current call sites pass 0 until they learn to capture the version). Such a
--     write is recorded but NOT conflict-checked. This is stated openly in
--     OFFLINE-CONFLICTS.md and reported as UNPROVEN end-to-end.
--
-- Failure this prevents: device B replays an identity edit made against an older
-- patient row and erases the change a clinician made on device A.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

alter table public.outbox_entries
  add column if not exists base_version   bigint,
  add column if not exists failure_reason text;

-- ── The version token ──────────────────────────────────────────────────────────────────────────────
-- One uniform source for all four eligible ops: the patient row. A queued write
-- that names p_patient_id uses it; a self-identity edit falls back to the caller's
-- own patient row. NULL when there is no such row (nothing to compare against).
create or replace function authz.outbox_current_version(p_payload jsonb)
returns bigint
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_patient_id uuid;
  v_token      bigint;
begin
  v_patient_id := coalesce(
    nullif(p_payload ->> 'p_patient_id', '')::uuid,
    (select p.id from public.patients p where p.user_id = (select auth.uid()) limit 1)
  );
  if v_patient_id is null then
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

-- ── The rule (the ONLY place the refusal is decided) ───────────────────────────────────────────────
create or replace function authz.assert_outbox_base_version(
  p_base_version    bigint,
  p_current_version bigint
)
returns void
language plpgsql
immutable
as $$
begin
  -- No baseline yet from this client: record the write but do not pretend to
  -- conflict-check it. Once callers capture the real version, this branch goes
  -- away and every queued write is checked.
  if p_base_version is null or p_base_version <= 0 then
    return;
  end if;

  if p_current_version is null or p_base_version <> p_current_version then
    raise exception 'outbox_conflict' using errcode = 'P0001';
  end if;
end;
$$;

revoke all on function authz.assert_outbox_base_version(bigint, bigint) from public, anon;
grant execute on function authz.assert_outbox_base_version(bigint, bigint) to authenticated;

-- ── The replay entry point ─────────────────────────────────────────────────────────────────────────
-- Returns a jsonb verdict; it does NOT raise for a conflict, because a RAISE would
-- roll back the very 'failed' row that preserves the write for the human. The
-- separate assert function above is the hard-stop version and raises P0001.
-- `p_organization_id` is declared for the tenant RPC gate (G-37): outbox_entries
-- becomes tenant-scoped when  …0174 adds organization_id, so a write to it must
-- carry the tenant argument even though the value is carried in the payload too.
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

  -- Idempotent replay (OFF-08): the same idempotency key at the same baseline is
  -- the SAME operation, so return the original verdict without a second row.
  select * into v_existing
    from public.outbox_entries e
   where e.idempotency_key = p_idempotency_key
   for update;

  if found then
    if v_existing.base_version is not distinct from p_base_version then
      return jsonb_build_object('status', 'already_recorded',
                                'idempotency_key', p_idempotency_key);
    end if;
    -- Same key, different baseline: the row changed under the replay. Preserve it
    -- as a dead letter; do not raise (a raise would roll this UPDATE back).
    update public.outbox_entries e
       set status = 'failed', failure_reason = 'outbox_conflict'
     where e.id = v_existing.id;
    return jsonb_build_object('status', 'outbox_conflict',
                              'idempotency_key', p_idempotency_key);
  end if;

  v_current := authz.outbox_current_version(p_payload);

  begin
    perform authz.assert_outbox_base_version(p_base_version, v_current);
  exception
    when sqlstate 'P0001' then
      if sqlerrm <> 'outbox_conflict' then
        raise;
      end if;
      -- The refused write is KEPT, not dropped: a human can see it through
      -- api_get_outbox_status() and decide what to do with it.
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
