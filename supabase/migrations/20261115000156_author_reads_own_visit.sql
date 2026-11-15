-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-03 / G-84 — the clinician who signed a visit can read what they wrote.
--
-- The defect: `authz.has_patient_access` branch 2 grants the chart to any active member of the facility
-- *while an encounter is in progress*. Signing the visit ends that relationship, so the author of the
-- note loses access to their own note the moment they sign it — and `api_add_encounter_addendum`, which
-- they are still permitted to call, becomes unreachable from any screen because no screen can show the
-- visit it appends to.
--
-- The fix is deliberately NOT a new branch on has_patient_access. That would hand the author the whole
-- chart — other clinicians' notes, the lab's results, the pharmacy's dispensing — to solve a problem
-- about one document they wrote. Instead:
--
--   authz.authored_encounter(p_encounter_id) — true when this caller recorded THIS visit.
--   api_get_encounter_visit(p_encounter_id)  — that visit, its observations and its addenda. Nothing
--                                              else. No other visit, no other patient's row.
--
-- Two clinicians at the same facility, one of whom wrote the note, still see different things through
-- this door: the author sees their visit, the colleague sees nothing unless the chart is open to them.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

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
  );
$$;

revoke all on function authz.authored_encounter(uuid) from public;
grant execute on function authz.authored_encounter(uuid) to authenticated;

create or replace function public.api_get_encounter_visit(p_encounter_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_e   public.encounters;
  v_out jsonb;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_e from public.encounters where id = p_encounter_id;
  if not found then
    raise exception 'encounter_not_found' using errcode = 'P0001';
  end if;

  -- Two ways in, and neither is a whole-chart grant: the chart is open to the caller the ordinary way,
  -- or the caller wrote this visit.
  if not (authz.has_patient_access(v_e.patient_id) or authz.authored_encounter(p_encounter_id)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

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
    ),
    'addenda', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', a.id, 'note', authz.decrypt_phi(a.note_cipher),
               'recorded_by', a.recorded_by, 'created_at', a.created_at)
             order by a.created_at), '[]'::jsonb)
        from public.encounter_addenda a
       where a.encounter_id = p_encounter_id
    )
  ) into v_out;

  return v_out;
end;
$$;

revoke all on function public.api_get_encounter_visit(uuid) from public, anon;
grant execute on function public.api_get_encounter_visit(uuid) to authenticated;
