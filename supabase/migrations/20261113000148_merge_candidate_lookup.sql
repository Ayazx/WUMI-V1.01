-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- ADR-0012 — finding the duplicate, without widening the clinical lookup.
--
-- api_lookup_patient is gated on encounter.write (G-83), so a facility administrator — the one role
-- that may merge — cannot use it. Widening it would put a clinical search in an administrator's hands.
-- This is the narrow alternative: resolve ONE app id, and only for a caller who holds patient.merge.
-- It answers with the identifiers needed to confirm the pair, never with clinical content.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function public.api_find_patient_for_merge(p_app_id text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid;
  v_row public.patients;
  v_org uuid;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if coalesce(btrim(p_app_id), '') = '' then
    raise exception 'invalid_argument' using errcode = 'P0001';
  end if;

  select * into v_row from public.patients where app_id = btrim(p_app_id);
  if not found then
    raise exception 'not_found' using errcode = 'P0001';
  end if;

  -- The permission is checked at the organisation that manages the record; a record no facility
  -- manages yet (a walk-in registered before any clinic claimed it) falls back to the role-level
  -- check, because there is no organisation to scope to. The facility boundary itself is enforced by
  -- api_merge_patient, which refuses to join records from two different organisations.
  v_org := v_row.managing_organization;
  if not (select authz.has_permission('patient.merge', v_org)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  return jsonb_build_object(
    'id',           v_row.id,
    'app_id',       v_row.app_id,
    'given_name',   v_row.given_name,
    'family_name',  v_row.family_name,
    'gender',       v_row.gender,
    'birth_date',   v_row.birth_date,
    'merged_into',  v_row.merged_into,
    'claimed',      v_row.user_id is not null
  );
end;
$$;

revoke all on function public.api_find_patient_for_merge(text) from public, anon;
grant execute on function public.api_find_patient_for_merge(text) to authenticated;
