-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-12 / G-48 — the three client surfaces of the archive tier: list, archive, restore.
--
-- Every one takes p_organization_id explicitly. That is not ceremony: the G-37 tenant gate requires
-- it for any api_* that writes a table carrying organization_id, and — more importantly — it makes the
-- tenant a named argument a reviewer can see. The RPC checks BOTH that the caller holds the permission
-- at that org AND that the target row actually belongs to that org, so a caller at facility A cannot
-- borrow their permission to move or read facility B's row.
--
-- Refusals are stable P0001 codes (API-03): not_authenticated, not_authorized, encounter_not_found
-- / not_archived, already_archived / already_active, encounter_has_dependents. The UI must render a
-- sentence plus the code — see the reporting note for the copy that belongs in errors.ts.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── list ───────────────────────────────────────────────────────────────────────────────────────────
create or replace function public.api_list_archived_encounters(
  p_organization_id uuid,
  p_patient_id uuid default null
)
returns table (
  id uuid,
  patient_id uuid,
  status text,
  period_start timestamptz,
  period_end timestamptz,
  archived_at timestamptz,
  archived_by uuid,
  archived_reason text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (
    authz.has_permission('encounter.write', p_organization_id)
    or authz.current_role_at(null) = 'super_admin'
  ) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  return query
    select a.id, a.patient_id, a.status, a.period_start, a.period_end,
           a.archived_at, a.archived_by, a.archived_reason
      from public.encounters_archive a
     where a.organization_id = p_organization_id
       and (p_patient_id is null or a.patient_id = p_patient_id)
     order by a.archived_at desc;
end;
$$;

revoke all on function public.api_list_archived_encounters(uuid, uuid) from public, anon;
grant execute on function public.api_list_archived_encounters(uuid, uuid) to authenticated;

-- ── archive one ────────────────────────────────────────────────────────────────────────────────────
create or replace function public.api_archive_encounter(
  p_organization_id uuid,
  p_encounter_id uuid,
  p_reason text default 'age_threshold'
)
returns boolean
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_org uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (
    authz.has_permission('encounter.write', p_organization_id)
    or authz.current_role_at(null) = 'super_admin'
  ) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  select e.organization_id into v_org
    from public.encounters e where e.id = p_encounter_id;
  if v_org is null then
    raise exception 'encounter_not_found' using errcode = 'P0001';
  end if;
  if v_org is distinct from p_organization_id then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  return authz.move_encounter_to_archive(p_encounter_id, (select auth.uid()), p_reason);
end;
$$;

revoke all on function public.api_archive_encounter(uuid, uuid, text) from public, anon;
grant execute on function public.api_archive_encounter(uuid, uuid, text) to authenticated;

-- ── restore one ────────────────────────────────────────────────────────────────────────────────────
create or replace function public.api_restore_encounter(
  p_organization_id uuid,
  p_encounter_id uuid
)
returns boolean
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_org uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (
    authz.has_permission('encounter.write', p_organization_id)
    or authz.current_role_at(null) = 'super_admin'
  ) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  select a.organization_id into v_org
    from public.encounters_archive a where a.id = p_encounter_id;
  if v_org is null then
    raise exception 'not_archived' using errcode = 'P0001';
  end if;
  if v_org is distinct from p_organization_id then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  return authz.restore_encounter_from_archive(p_encounter_id);
end;
$$;

revoke all on function public.api_restore_encounter(uuid, uuid) from public, anon;
grant execute on function public.api_restore_encounter(uuid, uuid) to authenticated;
