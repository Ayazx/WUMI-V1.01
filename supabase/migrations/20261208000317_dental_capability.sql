-- Matrix round 2 (D25): dental-enabled practices get a Dental link; others no longer see one.
CREATE OR REPLACE FUNCTION public.api_get_my_dashboard_capabilities(p_organization_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_clinical boolean;
BEGIN
  PERFORM authz.rate_limit('perm_catalog', 3000, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_organization_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND (
             fm.facility_id = p_organization_id
             OR (
               fm.facility_id IS NULL
               AND fm.role = 'super_admin'
               AND authz.has_super_admin_access(v_uid, p_organization_id)
             )
           )
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_clinical :=
       (SELECT authz.has_permission('encounter.write', p_organization_id))
    OR (SELECT authz.has_permission('observation.write', p_organization_id));

  RETURN jsonb_build_object(
    'overview',   true,
    'reception',  (SELECT authz.has_permission('encounter.write', p_organization_id))
                    OR (SELECT authz.has_permission('patient.register', p_organization_id)),
    'queue',      (SELECT authz.has_permission('appointment.write', p_organization_id)),
    'schedule',   (SELECT authz.has_permission('availability.write', p_organization_id)
                      OR authz.has_permission('appointment.write', p_organization_id)),
    'worklist',   v_clinical,
    'patients',   v_clinical,
    'visits',     v_clinical,
    'billing',    (SELECT authz.has_permission('billing.manage', p_organization_id)),
    'rails',      (SELECT authz.has_permission('billing.manage', p_organization_id)),
    'lab',        EXISTS (
                    SELECT 1 FROM public.facility_memberships fm
                     WHERE fm.user_id = v_uid
                       AND fm.facility_id = p_organization_id
                       AND fm.role IN ('lab_technician', 'lab_admin')
                       AND fm.valid_from <= now()
                       AND (fm.valid_until IS NULL OR fm.valid_until > now())
                  ),
    'pharmacy',   EXISTS (
                    SELECT 1 FROM public.facility_memberships fm
                     WHERE fm.user_id = v_uid
                       AND fm.facility_id = p_organization_id
                       AND fm.role = 'pharmacist'
                       AND fm.valid_from <= now()
                       AND (fm.valid_until IS NULL OR fm.valid_until > now())
                  ),
    'merge',      (SELECT authz.has_permission('patient.merge', p_organization_id)),
    'operations', (SELECT authz.has_permission('staff.manage', p_organization_id)),
    -- Dental chairs live under the schedule, so the link follows the same permissions plus the facility switch.
    'dental',     (SELECT authz.dental_enabled(p_organization_id)
                    AND (authz.has_permission('availability.write', p_organization_id)
                      OR authz.has_permission('appointment.write', p_organization_id))),
    'sessions',   true,
    'outbox',     true
  );
END;
$function$;
