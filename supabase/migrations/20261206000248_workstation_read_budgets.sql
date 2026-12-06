-- Keep account decisions available to authorized internal helpers. Rate-limit the client-facing RPCs independently.

CREATE FUNCTION authz.workstation_account_access()
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT CASE
    WHEN auth.uid() IS NULL OR NOT authz.is_active(auth.uid()) THEN 'denied'
    WHEN authz.current_role_at(NULL) = 'super_admin' THEN
      CASE WHEN auth.jwt()->>'aal' = 'aal2' THEN 'staff' ELSE 'staff_setup' END
    WHEN EXISTS (SELECT 1 FROM public.facility_memberships m WHERE m.user_id = auth.uid())
      OR EXISTS (SELECT 1 FROM authz.user_coarse_roles r WHERE r.user_id = auth.uid() AND r.role <> 'patient') THEN
      CASE WHEN EXISTS (
        SELECT 1 FROM public.facility_memberships m
        WHERE m.user_id = auth.uid() AND m.facility_id IS NOT NULL AND m.valid_from <= now()
          AND (m.valid_until IS NULL OR m.valid_until > now())
      ) THEN CASE WHEN auth.jwt()->>'aal' = 'aal2' THEN 'staff' ELSE 'staff_setup' END ELSE 'denied' END
    ELSE 'patient'
  END;
$$;

REVOKE ALL ON FUNCTION authz.workstation_account_access() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION authz.can_manage_workstation(p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT p_facility_id IS NOT NULL AND authz.workstation_account_access() = 'staff'
    AND (SELECT authz.has_permission('staff.manage',p_facility_id))
    AND (authz.current_role_at(NULL) = 'super_admin' OR EXISTS (
      SELECT 1 FROM public.facility_memberships m
      WHERE m.facility_id = p_facility_id AND m.user_id = auth.uid()
        AND m.role IN ('clinic_admin','hospital_admin')
        AND m.valid_from <= now() AND (m.valid_until IS NULL OR m.valid_until > now())
    ));
$$;

CREATE OR REPLACE FUNCTION public.api_workstation_account_access()
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF (SELECT auth.uid()) IS NOT NULL THEN
    PERFORM authz.rate_limit('workstation_access_check', 1200, 3600);
  END IF;
  RETURN authz.workstation_account_access();
END;
$$;

CREATE OR REPLACE FUNCTION public.api_get_facility_branding(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM authz.rate_limit('facility_brand_read', 600, 3600);
  IF p_facility_id IS NULL OR authz.workstation_account_access() <> 'staff'
     OR NOT authz.has_facility_access(p_facility_id) THEN
    RETURN NULL;
  END IF;
  RETURN (
    SELECT jsonb_build_object('theme',b.theme,'has_logo',b.logo_png IS NOT NULL,'revision',b.revision)
    FROM authz.facility_branding b WHERE b.facility_id = p_facility_id
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_get_facility_logo(p_facility_id uuid, p_revision bigint)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM authz.rate_limit('facility_logo_read', 600, 3600);
  RETURN (SELECT encode(b.logo_png,'base64') FROM authz.facility_branding b
  WHERE b.facility_id = p_facility_id AND b.revision = p_revision
    AND authz.workstation_account_access() = 'staff' AND authz.has_facility_access(p_facility_id));
END;
$$;

CREATE OR REPLACE FUNCTION public.api_read_workstation_security_report(
  p_facility_id uuid,p_before uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_cursor timestamptz;
BEGIN
  PERFORM authz.rate_limit('workstation_security_report', 180, 3600);
  IF NOT authz.can_manage_workstation(p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_before IS NOT NULL THEN
    SELECT occurred_at INTO v_cursor FROM authz.workstation_security_events
    WHERE id = p_before AND facility_id = p_facility_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001'; END IF;
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object('id',e.id,'occurred_at',e.occurred_at,'action',e.action,
      'name',p.display_name) ORDER BY e.occurred_at DESC,e.id DESC)
    FROM (
      SELECT id,occurred_at,action,subject_id FROM authz.workstation_security_events
      WHERE facility_id = p_facility_id AND (p_before IS NULL OR (occurred_at,id) < (v_cursor,p_before))
      ORDER BY occurred_at DESC,id DESC LIMIT 50
    ) e LEFT JOIN public.profiles p ON p.id = e.subject_id
  ),'[]'::jsonb);
END;
$$;
