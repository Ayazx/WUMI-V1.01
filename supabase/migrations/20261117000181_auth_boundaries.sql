-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- Security-critic findings on P-01/P-03 (2026-11-17). Four real holes, all found by reading the diff,
-- not by a test. Each fix is at the rule, never in a screen.
--
-- 1. api_add_membership accepted p_facility_id = NULL. has_permission('staff.manage', NULL) is a
--    GLOBAL check, so any facility admin could mint a NULL-facility membership — which every resolver
--    treats as membership at every facility — for themselves. A cross-tenant admin in one call.
-- 2. authz.authored_encounter checked only recorded_by. A suspended clinician, or one whose membership
--    was ended and swept to history, still read signed-visit PHI after their access should have ended.
-- 3. api_add_encounter_addendum was gated on encounter.write alone, so any doctor at the facility could
--    append to another clinician's signed note while the UI hid the form — a screen was the rule.
-- 4. The narrow visit read rode other-lab observations and other-clinician addenda along on encounter_id.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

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
  -- NULL is not "everywhere". Only a serving super_admin may create the one global super_admin row.
  if p_facility_id is null
     and not (p_role = 'super_admin'
              and authz.current_role_at(null) = 'super_admin') then
    raise exception 'facility_required' using errcode = 'P0001';
  end if;

  if not authz.has_permission('staff.manage', p_facility_id) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  if not authz.is_known_role(p_role) then
    raise exception 'unknown_role' using errcode = 'P0001';
  end if;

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

revoke all on function public.api_add_membership(uuid, uuid, text, timestamptz) from public, anon;
grant execute on function public.api_add_membership(uuid, uuid, text, timestamptz) to authenticated;

-- Authorship is a current fact, not a historical one: the caller must still be active AND hold a live
-- membership at the facility where the encounter was recorded.
create or replace function authz.authored_encounter(p_encounter_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.encounters e
     where e.id = p_encounter_id
       and e.recorded_by = (select auth.uid())
       and (select auth.uid()) is not null
       and (select authz.is_active((select auth.uid())))
       and exists (
         select 1 from public.facility_memberships fm
          where fm.user_id = (select auth.uid())
            and fm.facility_id is not distinct from e.organization_id
            and fm.valid_from <= now()
            and (fm.valid_until is null or fm.valid_until > now())
       )
  );
$$;

revoke all on function authz.authored_encounter(uuid) from public;
grant execute on function authz.authored_encounter(uuid) to authenticated;

-- The narrow author door must not carry other people's work along on encounter_id. When the chart is
-- open the ordinary way, a clinician sees the whole visit; through the author-only door they see only
-- what they themselves recorded.
create or replace function public.api_get_encounter_visit(p_encounter_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_e           public.encounters;
  v_out         jsonb;
  v_author_only boolean;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_e from public.encounters where id = p_encounter_id;
  if not found then
    raise exception 'encounter_not_found' using errcode = 'P0001';
  end if;

  if not (authz.has_patient_access(v_e.patient_id) or authz.authored_encounter(p_encounter_id)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  v_author_only := authz.authored_encounter(p_encounter_id)
                   and not authz.has_patient_access(v_e.patient_id);

  select jsonb_build_object(
    'id',           v_e.id,
    'patient_id',   v_e.patient_id,
    'status',       v_e.status,
    'class',        v_e.class_code,
    'period_start', v_e.period_start,
    'period_end',   v_e.period_end,
    'diagnosis',    v_e.diagnosis_display,
    'note',         authz.decrypt_phi(v_e.note_cipher),
    'reason',       authz.decrypt_phi(v_e.reason_narrative_cipher),
    'recorded_by',  v_e.recorded_by,
    'is_author',    v_e.recorded_by = (select auth.uid()),
    'observations', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'code_system', o.code_system, 'code', o.code_code, 'display', o.code_display,
               'value_quantity', o.value_quantity, 'value_unit', o.value_unit,
               'value_string', o.value_string, 'interpretation', o.interpretation,
               'effective_time', o.effective_time) order by o.effective_time), '[]'::jsonb)
        from public.observations o
       where o.encounter_id = p_encounter_id
         and (not v_author_only or o.organization_id = v_e.organization_id)
    ),
    'addenda', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', a.id, 'note', authz.decrypt_phi(a.note_cipher),
               'recorded_by', a.recorded_by, 'created_at', a.created_at)
             order by a.created_at), '[]'::jsonb)
        from public.encounter_addenda a
       where a.encounter_id = p_encounter_id
         and (not v_author_only or a.recorded_by = v_e.recorded_by)
    )
  ) into v_out;

  return v_out;
end;
$$;

revoke all on function public.api_get_encounter_visit(uuid) from public, anon;
grant execute on function public.api_get_encounter_visit(uuid) to authenticated;

-- An addendum is an amendment to a note you wrote. encounter.write alone let any doctor at the
-- facility append to a colleague's signed note while the UI hid the form — the screen was the rule.
create or replace function public.api_add_encounter_addendum(
  p_encounter_id uuid,
  p_text         text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid    uuid;
  v_pid    uuid;
  v_org    uuid;
  v_status text;
  v_id     uuid;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  if p_text is null or length(trim(p_text)) = 0 then
    raise exception 'addendum_text_required' using errcode = 'P0001';
  end if;

  select e.patient_id, e.organization_id, e.status
    into v_pid, v_org, v_status
  from public.encounters e
  where e.id = p_encounter_id;
  if v_pid is null then
    raise exception 'encounter_not_found' using errcode = 'P0001';
  end if;

  -- The rule lives here, not in the visibility of a button.
  if not authz.authored_encounter(p_encounter_id) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  if not (select authz.is_active(v_uid))
     or not (select authz.has_permission('encounter.write', v_org)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  if v_status = 'in-progress' then
    raise exception 'encounter_not_finalized' using errcode = 'P0001';
  end if;

  insert into public.encounter_addenda (encounter_id, patient_id, recorded_by, note_cipher)
  values (p_encounter_id, v_pid, v_uid, authz.encrypt_phi(p_text))
  returning id into v_id;

  insert into public.provenance (patient_id, target_table, target_row_id, agent_user_id, activity)
  values (v_pid, 'encounters', p_encounter_id, v_uid, 'AMEND');

  update public.encounters
     set status = 'amended', updated_at = now()
   where id = p_encounter_id;

  return v_id;
end;
$$;

revoke all on function public.api_add_encounter_addendum(uuid, text) from public, anon;
grant execute on function public.api_add_encounter_addendum(uuid, text) to authenticated;
