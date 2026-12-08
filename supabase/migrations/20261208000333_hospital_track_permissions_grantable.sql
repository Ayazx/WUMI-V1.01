-- FB-D35: the hospital track (migrations 250/251) needs ED triage, MAR administration, nursing handover and
-- external transfer to be granted explicitly to named staff, but no role holds those permissions and a
-- grantor must hold what they grant, so Al-Shifa's staff manager got cannot_grant_unheld_permission and
-- the ED board, MAR and handover were unusable without Wumi support. Same shape as migration 279
-- (rehabilitation): these permissions, at one named facility, by someone holding staff.manage there.
-- The track's own checks (verified hospital, doctor or nurse role, explicit grant) are unchanged.
-- FB-D37: inpatient.operate (admit, bed transfer, discharge med-rec, MAR scheduling; doctor role only, by
-- authz.inpatient_operate) is in no role either, so no doctor could ever admit a patient. Same treatment.
CREATE OR REPLACE FUNCTION authz.admin_set_override(p_target_user_id uuid, p_permission text, p_effect text, p_facility_id uuid DEFAULT NULL::uuid, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_is_super boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_effect NOT IN ('grant', 'deny') THEN
    RAISE EXCEPTION 'invalid_effect' USING ERRCODE = 'P0001';
  END IF;

  IF p_effect = 'deny' THEN
    v_is_super := p_facility_id IS NOT NULL
      AND authz.has_super_admin_access(v_uid, p_facility_id)
      AND EXISTS (
        SELECT 1 FROM public.facility_memberships fm
         WHERE fm.user_id = v_uid AND fm.role = 'super_admin'
           AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
      );
    IF NOT v_is_super OR NOT authz.can_admin_user(p_target_user_id) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    IF p_reason IS NULL OR length(btrim(p_reason)) < 10 THEN
      RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
    END IF;
    IF NOT authz.has_permission(p_permission, p_facility_id) THEN
      RAISE EXCEPTION 'cannot_deny_unheld_permission' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF NOT authz.can_admin_user(p_target_user_id) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    -- A removal set by Wumi support stands until support clears it; a grant must not overwrite it.
    IF EXISTS (
      SELECT 1 FROM authz.user_permission_overrides o
       WHERE o.user_id = p_target_user_id AND o.permission = p_permission AND o.effect = 'deny'
         AND o.facility_id IS NOT DISTINCT FROM p_facility_id
    ) AND NOT (
      p_facility_id IS NOT NULL AND authz.has_super_admin_access(v_uid, p_facility_id)
      AND EXISTS (SELECT 1 FROM public.facility_memberships fm
                   WHERE fm.user_id = v_uid AND fm.role = 'super_admin'
                     AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now()))
    ) THEN
      RAISE EXCEPTION 'permission_removed_by_support' USING ERRCODE = 'P0001';
    END IF;
    IF NOT authz.has_permission(p_permission, p_facility_id)
       AND NOT (p_permission IN ('rehabilitation.plan.write', 'ed.triage.write', 'inpatient.mar.administer',
                                 'inpatient.handover.sign', 'inpatient.transfer.external',
                                 'inpatient.operate')
                AND p_facility_id IS NOT NULL
                AND authz.has_permission('staff.manage', p_facility_id)) THEN
      RAISE EXCEPTION 'cannot_grant_unheld_permission' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id, granted_by, reason)
  VALUES (p_target_user_id, p_permission, p_effect, p_facility_id, v_uid, nullif(btrim(p_reason), ''))
  ON CONFLICT (user_id, permission, COALESCE(facility_id, '00000000-0000-0000-0000-000000000000'::uuid))
  DO UPDATE SET effect = EXCLUDED.effect, granted_by = EXCLUDED.granted_by, reason = EXCLUDED.reason, created_at = now();

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_facility_id), 'user_permission_overrides', p_target_user_id, 'INSERT',
          jsonb_build_object('permission', p_permission, 'effect', p_effect,
                             'facility_id', p_facility_id, 'reason', nullif(btrim(p_reason), '')));
END;
$function$;
