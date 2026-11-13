-- G-65 companion: the encounter list now carries the version it read.
-- Changing a TABLE return type needs a drop; the columns are additive, so every existing caller that
-- reads named fields is unaffected.
drop function if exists public.api_list_patient_encounters(uuid);

-- 20261105000130_api_list_patient_encounters.sql
-- Clinicians cannot select public.encounters directly (p_encounters_select is
-- patient-self only) and the narrative columns are encrypted. This is the
-- audited, consent-gated read side for clinician encounter timelines.

create or replace function public.api_list_patient_encounters(p_patient_id uuid)
returns table (
  id uuid, status text, class_display text, period_start timestamptz,
  practitioner_id uuid, reason text, assessment text, note text,
  -- G-65: the optimistic-lock token. A caller that renders a draft encounter needs the version it
  -- read, or it cannot tell a save from an overwrite.
  updated_at timestamptz
)
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_uid uuid;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (select authz.is_active(v_uid)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;
  if not (select authz.has_patient_access(p_patient_id, null)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(null)), 'patients', p_patient_id,
          'READ', jsonb_build_object('op', 'list_patient_encounters'));

  return query
  select e.id, e.status, e.class_display, e.period_start, e.practitioner_id,
         case when authz.is_vault_blocked('encounter', e.id, e.patient_id)
              then null else authz.decrypt_phi(e.reason_narrative_cipher) end,
         case when authz.is_vault_blocked('encounter', e.id, e.patient_id)
              then null else authz.decrypt_phi(e.assessment_cipher) end,
         case when authz.is_vault_blocked('encounter', e.id, e.patient_id)
              then null else authz.decrypt_phi(e.note_cipher) end,
         e.updated_at
  from public.encounters e
  where e.patient_id = p_patient_id
  order by e.period_start desc nulls last;
end
$fn$;

grant execute on function public.api_list_patient_encounters(uuid) to authenticated;
