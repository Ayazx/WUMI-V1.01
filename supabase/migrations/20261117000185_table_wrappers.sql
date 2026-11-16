-- Fix for the TABLE-returning wrappers in …183/…184: pg_get_function_arguments() includes OUT
-- parameters, so those wrappers were created with the result columns as INPUT arguments. Recreate
-- each original body verbatim with one budget call at the top; no signature is invented.

drop function if exists public.api_get_outbox_status_unbudgeted();
create or replace function public.api_get_outbox_status()
returns table (
  id              bigint,
  idempotency_key text,
  operation       text,
  status          text,
  attempt_count   integer,
  created_at      timestamptz,
  user_id         uuid,
  organization_id uuid
)
language plpgsql
-- VOLATILE by necessity: the budget call INSERTs a counter row (G-87).
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  perform authz.rate_limit('outbox_read', 300, 3600);
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  return query
    select e.id, e.idempotency_key, e.operation, e.status, e.attempt_count,
           e.created_at, e.user_id, e.organization_id
    from public.outbox_entries e
    where e.user_id = v_uid
      -- A row stamped with a facility is visible only while the caller still has
      -- a CURRENT membership there (authz.current_role_at answers '' — never NULL —
      -- for an authenticated caller with no active membership, G-86). A row with no
      -- facility is the caller's own patient-scoped queue row and stays visible.
      and (e.organization_id is null
           or coalesce(authz.current_role_at(e.organization_id), '') <> '')
    order by e.created_at desc;
end;
$$;
revoke all on function public.api_get_outbox_status() from public, anon;
grant execute on function public.api_get_outbox_status() to authenticated;

drop function if exists public.api_list_archived_encounters_unbudgeted();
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
-- VOLATILE by necessity: the budget call INSERTs a counter row (G-87).
security definer
set search_path = ''
as $$
begin
  perform authz.rate_limit('archive_read', 300, 3600);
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

drop function if exists public.api_list_terminology_artifacts_unbudgeted();
CREATE OR REPLACE FUNCTION public.api_list_terminology_artifacts()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  perform authz.rate_limit('terminology_read', 300, 3600);
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'system', cs.system, 'version', cs.version, 'code_count', cs.codes_count,
           'code_system', cs.code_system_resource, 'value_set', cs.value_set_resource)
           ORDER BY cs.system), '[]'::jsonb)
    INTO v_out
    FROM public.code_systems cs
   WHERE cs.code_system_resource IS NOT NULL;

  RETURN v_out;
END;
$$;
revoke all on function public.api_list_terminology_artifacts() from public, anon;
grant execute on function public.api_list_terminology_artifacts() to authenticated;

drop function if exists public.api_list_unmapped_units_unbudgeted();
CREATE OR REPLACE FUNCTION public.api_list_unmapped_units()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  perform authz.rate_limit('terminology_read', 300, 3600);
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  WITH used AS (
    SELECT o.value_unit AS unit, 'observations' AS source_table
      FROM public.observations o
     WHERE o.value_unit IS NOT NULL
    UNION ALL
    SELECT m.dose_unit, 'medication_requests.dose_unit'
      FROM public.medication_requests m WHERE m.dose_unit IS NOT NULL
    UNION ALL
    SELECT m.dispense_unit, 'medication_requests.dispense_unit'
      FROM public.medication_requests m WHERE m.dispense_unit IS NOT NULL
  ), grouped AS (
    SELECT u.unit, u.source_table, count(*) AS occurrences
      FROM used u
     WHERE NOT EXISTS (SELECT 1 FROM public.unit_map um WHERE um.unit = u.unit)
     GROUP BY u.unit, u.source_table
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'unit', g.unit, 'source_table', g.source_table, 'occurrences', g.occurrences)
           ORDER BY g.unit, g.source_table), '[]'::jsonb)
    INTO v_out
    FROM grouped g;

  RETURN v_out;
END;
$$;
revoke all on function public.api_list_unmapped_units() from public, anon;
grant execute on function public.api_list_unmapped_units() to authenticated;
