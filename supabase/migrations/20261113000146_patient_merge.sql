-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- G-06 (ADR-0012) — a merge records a relationship; it never moves or deletes a row.
--
-- Two records for one person happen for ordinary reasons: a B-form at one desk, a CNIC at another, a
-- walk-in with no identifier who returns with one. Nothing joined them, so a clinician could read half
-- a history and believe it was whole.
--
-- This migration is the schema half of ADR-0012: the pointer, the resolver, and the two RPCs. No child
-- row is re-parented and nothing is deleted — unmerge is one column going back to NULL.
--
-- Deliberately NOT here (see the ADR and the gap register): the resolver call in every api_* that takes
-- a patient id. That is the real cost of the ADR and it lands in a follow-up migration per read path,
-- because a half-resolved product is worse than a clearly-resolved one.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── The pointer ────────────────────────────────────────────────────────────────────────────────────
alter table public.patients
  add column if not exists merged_into  uuid references public.patients(id),
  add column if not exists merged_at    timestamptz,
  add column if not exists merged_by    uuid references auth.users(id),
  add column if not exists merge_reason text;

create index if not exists idx_patients_merged_into on public.patients (merged_into);

-- The reason is not optional: "why are these one person" is the only thing a reviewer can check later.
alter table public.patients
  drop constraint if exists patients_merge_shape_check;
alter table public.patients
  add constraint patients_merge_shape_check check (
    (merged_into is null and merged_at is null and merged_by is null)
    or (merged_into is not null and merged_at is not null and merged_by is not null)
  );

-- ── Permission ─────────────────────────────────────────────────────────────────────────────────────
insert into authz.permissions (permission, description) values
  ('patient.merge', 'Merge a duplicate patient record into the surviving one, and undo it')
on conflict (permission) do nothing;

-- Administrators only. A merge is a clerical correction of the identity layer, not a clinical act, and
-- it is reversible — which is why it is a permission rather than a role check inside the RPC.
insert into authz.role_permissions (role, permission) values
  ('clinic_admin',   'patient.merge'),
  ('hospital_admin', 'patient.merge')
on conflict (role, permission) do nothing;

-- ── The resolver ───────────────────────────────────────────────────────────────────────────────────
-- One hop, and a chain is an error rather than a silent walk: A→B→C means two merges happened without
-- anyone looking, and resolving it would hide a data-quality problem instead of raising it.
create or replace function public.patient_root(p_patient_id uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_target uuid;
  v_found  boolean;
begin
  if p_patient_id is null then
    raise exception 'invalid_argument' using errcode = 'P0001';
  end if;

  select p.merged_into into v_target from public.patients p where p.id = p_patient_id;
  v_found := found;

  if not v_found then
    raise exception 'not_found' using errcode = 'P0001';
  end if;
  if v_target is null then
    return p_patient_id;
  end if;
  if exists (select 1 from public.patients p where p.id = v_target and p.merged_into is not null) then
    raise exception 'merge_chain' using errcode = 'P0001';
  end if;

  return v_target;
end;
$$;

revoke all on function public.patient_root(uuid) from public, anon;
grant execute on function public.patient_root(uuid) to authenticated;

-- ── Merge ──────────────────────────────────────────────────────────────────────────────────────────
create or replace function public.api_merge_patient(
  p_duplicate_id uuid,
  p_survivor_id  uuid,
  p_reason       text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid        uuid;
  v_dup        public.patients;
  v_surv       public.patients;
  v_org        uuid;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  if p_duplicate_id is null or p_survivor_id is null then
    raise exception 'invalid_argument' using errcode = 'P0001';
  end if;
  if p_duplicate_id = p_survivor_id then
    raise exception 'merge_self' using errcode = 'P0001';
  end if;
  if coalesce(btrim(p_reason), '') = '' then
    raise exception 'reason_required' using errcode = 'P0001';
  end if;

  select * into v_dup from public.patients where id = p_duplicate_id;
  if not found then
    raise exception 'not_found' using errcode = 'P0001';
  end if;
  select * into v_surv from public.patients where id = p_survivor_id;
  if not found then
    raise exception 'not_found' using errcode = 'P0001';
  end if;

  -- A record that is already merged cannot be merged again: that is how a chain starts.
  if v_dup.merged_into is not null or v_surv.merged_into is not null then
    raise exception 'patient_merged' using errcode = 'P0001';
  end if;

  -- Two claimed accounts are two people with two logins. Joining them is not a clerical correction; it
  -- is an identity decision with a real person on each side, and it is refused rather than guessed.
  if v_dup.user_id is not null and v_surv.user_id is not null and v_dup.user_id <> v_surv.user_id then
    raise exception 'merge_two_claimed_records' using errcode = 'P0001';
  end if;

  -- The caller must be able to SEE the record they are keeping — that is what makes "these are one
  -- person" a judgement rather than a guess. Access to the DUPLICATE is deliberately NOT required:
  -- the common duplicate is a registration nobody has treated yet, so demanding chart access would
  -- make the one case that most needs fixing the one case that cannot be fixed.
  if not (select authz.has_patient_access(p_survivor_id, null)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  -- …and must hold the permission at a facility that manages one of them, so the duplicate is a record
  -- their own facility is responsible for.
  if v_dup.managing_organization is null and v_surv.managing_organization is null then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  v_org := null;
  if v_dup.managing_organization is not null
     and (select authz.has_permission('patient.merge', v_dup.managing_organization)) then
    v_org := v_dup.managing_organization;
  elsif v_surv.managing_organization is not null
     and (select authz.has_permission('patient.merge', v_surv.managing_organization)) then
    v_org := v_surv.managing_organization;
  end if;

  if v_org is null then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  update public.patients
     set merged_into  = p_survivor_id,
         merged_at    = now(),
         merged_by    = v_uid,
         merge_reason = btrim(p_reason),
         updated_at   = now()
   where id = p_duplicate_id;

  return jsonb_build_object(
    'merged',      true,
    'duplicate_id', p_duplicate_id,
    'survivor_id', p_survivor_id
  );
end;
$$;

revoke all on function public.api_merge_patient(uuid, uuid, text) from public, anon;
grant execute on function public.api_merge_patient(uuid, uuid, text) to authenticated;

-- ── Unmerge ────────────────────────────────────────────────────────────────────────────────────────
create or replace function public.api_unmerge_patient(
  p_patient_id uuid,
  p_reason     text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid  uuid;
  v_row  public.patients;
  v_org  uuid;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if coalesce(btrim(p_reason), '') = '' then
    raise exception 'reason_required' using errcode = 'P0001';
  end if;

  select * into v_row from public.patients where id = p_patient_id;
  if not found then
    raise exception 'not_found' using errcode = 'P0001';
  end if;
  if v_row.merged_into is null then
    raise exception 'not_merged' using errcode = 'P0001';
  end if;

  -- If the survivor has since been merged into a third record, undoing this one would create the very
  -- chain patient_root refuses. Refuse the undo instead.
  if exists (select 1 from public.patients p where p.id = v_row.merged_into and p.merged_into is not null) then
    raise exception 'merge_chain' using errcode = 'P0001';
  end if;

  -- Access to the SURVIVOR is what the undo needs: the merged row itself is a registration nobody may
  -- have treated, which is exactly why it was merged away in the first place.
  if not (select authz.has_patient_access(v_row.merged_into, null)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  v_org := coalesce(v_row.managing_organization,
                    (select p.managing_organization from public.patients p where p.id = v_row.merged_into));
  if v_org is null or not (select authz.has_permission('patient.merge', v_org)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  update public.patients
     set merged_into  = null,
         merged_at    = null,
         merged_by    = null,
         merge_reason = null,
         updated_at   = now()
   where id = p_patient_id;

  return jsonb_build_object('unmerged', true, 'patient_id', p_patient_id, 'reason', btrim(p_reason));
end;
$$;

revoke all on function public.api_unmerge_patient(uuid, text) from public, anon;
grant execute on function public.api_unmerge_patient(uuid, text) to authenticated;

-- ── Writes to a merged record are refused, not redirected ─────────────────────────────────────────
-- A stale tab must not silently append to a record it is no longer looking at: the clinician would
-- think they documented this patient while the note lands on another. Reads resolve; writes stop.
create or replace function authz.refuse_write_to_merged_patient()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1 from public.patients p
    where p.id = new.patient_id
      and p.merged_into is not null
  ) then
    raise exception 'patient_merged' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_encounters_refuse_merged_patient on public.encounters;
create trigger trg_encounters_refuse_merged_patient
  before insert on public.encounters
  for each row
  execute function authz.refuse_write_to_merged_patient();
