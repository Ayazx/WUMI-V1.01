-- C-6 / ADR-0016 — one read-only capability set for the workstation nav.
--
-- api_get_user_permissions(p_user_id, p_facility_id) cannot drive the shell:
--   * it takes a facility id, not the concrete p_organization_id every tenant RPC requires;
--   * it is gated by staff.view, which lab_technician/lab_admin/pharmacist do not hold;
--   * lab/pharmacy desk eligibility is a role-at-facility check (not_a_lab_member /
--     not_a_pharmacy_member), not a row in authz.permissions.
-- This RPC answers the narrower question the shell actually asks: "which DESKS may I show at
-- THIS org?" It is a courtesy gate only (AC-01/S-6) — every route keeps its own RPC refusal, and
-- a hidden link never narrows the API. It never returns a patient id, a name, or a role string.
--
-- Caller identity comes only from auth.uid() (AC-02 — never from app_metadata/user_metadata).
-- The org is a REQUIRED argument: NULL means "all facilities", which is not a valid scope (TI-01).

create or replace function public.api_get_my_dashboard_capabilities(p_organization_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_clinical boolean;
begin
  perform authz.rate_limit('perm_catalog', 300, 3600);

  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if p_organization_id is null then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;
  if not (select authz.is_active(v_uid)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  -- An active membership at the requested org, or the reserved GLOBAL super_admin row
  -- (TI-04) still choosing that org explicitly. Never a silent all-facilities widening.
  if not exists (
    select 1
      from public.facility_memberships fm
     where fm.user_id = v_uid
       and (
             fm.facility_id = p_organization_id
             or (fm.facility_id is null and fm.role = 'super_admin')
           )
       and fm.valid_from <= now()
       and (fm.valid_until is null or fm.valid_until > now())
  ) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  v_clinical :=
       (select authz.has_permission('encounter.write', p_organization_id))
    or (select authz.has_permission('observation.write', p_organization_id));

  -- Fixed 15-key shape, one per nav route (ADR-0016 §5). No 'receipt' key: that is a
  -- nav-free print sub-route of billing. lab/pharmacy use the SAME role-at-org checks
  -- their inbox RPCs use, so the link and the RPC refusal cannot disagree.
  return jsonb_build_object(
    'overview',   true,
    'reception',  (select authz.has_permission('encounter.write', p_organization_id)),
    'queue',      (select authz.has_permission('appointment.write', p_organization_id)),
    'schedule',   (select authz.has_permission('availability.write', p_organization_id)
                      or authz.has_permission('appointment.write', p_organization_id)),
    'worklist',   v_clinical,
    'patients',   v_clinical,
    'visits',     v_clinical,
    'billing',    (select authz.has_permission('billing.manage', p_organization_id)),
    'rails',      (select authz.has_permission('billing.manage', p_organization_id)),
    'lab',        exists (
                    select 1 from public.facility_memberships fm
                     where fm.user_id = v_uid
                       and fm.facility_id = p_organization_id
                       and fm.role in ('lab_technician', 'lab_admin')
                       and fm.valid_from <= now()
                       and (fm.valid_until is null or fm.valid_until > now())
                  ),
    'pharmacy',   exists (
                    select 1 from public.facility_memberships fm
                     where fm.user_id = v_uid
                       and fm.facility_id = p_organization_id
                       and fm.role = 'pharmacist'
                       and fm.valid_from <= now()
                       and (fm.valid_until is null or fm.valid_until > now())
                  ),
    'merge',      (select authz.has_permission('patient.merge', p_organization_id)),
    'operations', (select authz.has_permission('staff.manage', p_organization_id)),
    'sessions',   true,
    'outbox',     true
  );
end;
$$;

revoke all on function public.api_get_my_dashboard_capabilities(uuid) from public, anon;
grant execute on function public.api_get_my_dashboard_capabilities(uuid) to authenticated;

comment on function public.api_get_my_dashboard_capabilities(uuid) is
  'ADR-0016 C-6: fixed 15-key nav capability set at one concrete organization; auth.uid()-resolved, courtesy gate only.';
