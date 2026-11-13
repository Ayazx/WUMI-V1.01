-- ADR-0012 correction — the merge is a clerical act, so chart access is the wrong gate.
--
-- …0146 required has_patient_access on the survivor. Measured: the only role that holds
-- patient.merge (a facility administrator) has no treatment relationship, so has_patient_access is
-- false and the RPC refused the exact person it was written for. The permission IS the
-- authorisation; the guard against cross-facility merging is that one of the two records must be
-- managed by the organisation where the caller holds it.

-- Replace only the authorization block of api_merge_patient: same signature, same behaviour after it.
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
  v_uid  uuid;
  v_dup  public.patients;
  v_surv public.patients;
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

  if v_dup.merged_into is not null or v_surv.merged_into is not null then
    raise exception 'patient_merged' using errcode = 'P0001';
  end if;
  if v_dup.user_id is not null and v_surv.user_id is not null and v_dup.user_id <> v_surv.user_id then
    raise exception 'merge_two_claimed_records' using errcode = 'P0001';
  end if;

  -- Permission at an organisation that manages one of the two records, and the other must not belong
  -- to a different organisation: a merge never crosses a facility boundary.
  if not (
    (v_dup.managing_organization is not null
       and (select authz.has_permission('patient.merge', v_dup.managing_organization))
       and (v_surv.managing_organization is null
            or v_surv.managing_organization = v_dup.managing_organization))
    or
    (v_surv.managing_organization is not null
       and (select authz.has_permission('patient.merge', v_surv.managing_organization))
       and (v_dup.managing_organization is null
            or v_dup.managing_organization = v_surv.managing_organization))
  ) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  update public.patients
     set merged_into  = p_survivor_id,
         merged_at    = now(),
         merged_by    = v_uid,
         merge_reason = btrim(p_reason),
         updated_at   = now()
   where id = p_duplicate_id;

  return jsonb_build_object('merged', true, 'duplicate_id', p_duplicate_id, 'survivor_id', p_survivor_id);
end;
$$;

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
  v_uid   uuid;
  v_row   public.patients;
  v_surv  public.patients;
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

  select * into v_surv from public.patients where id = v_row.merged_into;
  if v_surv.merged_into is not null then
    raise exception 'merge_chain' using errcode = 'P0001';
  end if;

  if not (
    (v_row.managing_organization is not null
       and (select authz.has_permission('patient.merge', v_row.managing_organization)))
    or
    (v_surv.managing_organization is not null
       and (select authz.has_permission('patient.merge', v_surv.managing_organization)))
  ) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  update public.patients
     set merged_into = null, merged_at = null, merged_by = null, merge_reason = null, updated_at = now()
   where id = p_patient_id;

  return jsonb_build_object('unmerged', true, 'patient_id', p_patient_id, 'reason', btrim(p_reason));
end;
$$;
