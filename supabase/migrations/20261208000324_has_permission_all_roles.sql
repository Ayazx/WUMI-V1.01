-- authz.has_permission read ONE membership role (LIMIT 1, no tie-break) although a person may
-- hold several roles at the same facility (unique key is user, facility, role). The CityCare
-- owner is clinic_admin (from her approval) and pharmacist (by her own invite) at one pharmacy;
-- the role read was arbitrary, so stock, dispensing and the Pharmacy menu stayed closed to her.
-- A role permission now counts if ANY active role that applies grants it. Overrides and the
-- deny-wins rule are unchanged.
CREATE OR REPLACE FUNCTION authz.has_permission(p_permission text, p_facility_id uuid DEFAULT NULL)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id       uuid;
  v_has_role_perm boolean;
  v_has_grant     boolean;
  v_has_deny      boolean;
BEGIN
  v_user_id := (SELECT auth.uid());
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  SELECT EXISTS (
    SELECT 1
      FROM public.facility_memberships fm
      JOIN authz.role_permissions rp ON rp.role = fm.role AND rp.permission = p_permission
     WHERE fm.user_id = v_user_id
       AND (
         (p_facility_id IS NULL AND fm.facility_id IS NOT NULL)
         OR fm.facility_id IS NOT DISTINCT FROM p_facility_id
         OR (
           fm.facility_id IS NULL
           AND fm.role = 'super_admin'
           AND p_facility_id IS NOT NULL
           AND authz.has_super_admin_access(v_user_id, p_facility_id)
         )
       )
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ) INTO v_has_role_perm;

  -- An override needs some active membership in scope, as before (a role row had to exist).
  IF NOT v_has_role_perm AND NOT EXISTS (
    SELECT 1 FROM public.facility_memberships fm
     WHERE fm.user_id = v_user_id
       AND ((p_facility_id IS NULL AND fm.facility_id IS NOT NULL)
            OR fm.facility_id IS NOT DISTINCT FROM p_facility_id
            OR (fm.facility_id IS NULL AND fm.role = 'super_admin' AND p_facility_id IS NOT NULL
                AND authz.has_super_admin_access(v_user_id, p_facility_id)))
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now())
  ) THEN
    RETURN false;
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM authz.user_permission_overrides o
     WHERE o.user_id = v_user_id
       AND o.permission = p_permission
       AND o.effect = 'grant'
       AND (o.facility_id IS NULL OR o.facility_id IS NOT DISTINCT FROM p_facility_id)
  ) INTO v_has_grant;

  SELECT EXISTS (
    SELECT 1 FROM authz.user_permission_overrides o
     WHERE o.user_id = v_user_id
       AND o.permission = p_permission
       AND o.effect = 'deny'
       AND (o.facility_id IS NULL OR o.facility_id IS NOT DISTINCT FROM p_facility_id)
  ) INTO v_has_deny;

  RETURN (v_has_role_perm OR v_has_grant) AND NOT v_has_deny;
END;
$$;
REVOKE ALL ON FUNCTION authz.has_permission(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.has_permission(text, uuid) TO authenticated;
