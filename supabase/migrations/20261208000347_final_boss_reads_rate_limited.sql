-- The rate-limit coverage gate (G-18) failed on three reads added during the Final Boss run (migrations 331,
-- 335, 342). Each gets its own budget so a busy chart or booking page does not spend a shared read budget,
-- and becomes VOLATILE because authz.rate_limit writes (a STABLE function runs read-only under PostgREST).

CREATE OR REPLACE FUNCTION public.api_catalog_product_ingredients(p_product_id uuid)
 RETURNS text[]
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_out text[];
BEGIN
  IF v_uid IS NULL OR NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('catalog_ingredients', 600, 3600);
  SELECT authz.resolve_ingredient_rxcuis(p.formulary_system, p.formulary_code, NULL)
    INTO v_out
  FROM authz.medication_catalog_products p
  WHERE p.id = p_product_id AND p.withdrawn_at IS NULL;
  RETURN COALESCE(v_out, ARRAY[]::text[]);
END;
$function$;

CREATE OR REPLACE FUNCTION public.api_list_online_dental_studios()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE THEN RETURN '[]'::jsonb; END IF;
  PERFORM authz.rate_limit('dental_studio_list', 600, 3600);
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name) ORDER BY f.name)
    FROM authz.dental_online_team t JOIN public.facilities f ON f.id = t.organization_id
    WHERE t.enabled AND f.status = 'active' AND authz.dental_enabled(f.id) IS TRUE
      AND authz.valid_dental_resources(f.id, t.chair_id, t.assistant_id) IS TRUE
      AND EXISTS (SELECT 1 FROM authz.dental_practitioners(f.id) d WHERE d.id = t.practitioner_id)
  ), '[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.api_patient_access_at(p_patient_id uuid, p_organization_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL OR p_patient_id IS NULL OR p_organization_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE THEN
    RETURN false;
  END IF;
  PERFORM authz.rate_limit('facility_access_check', 3000, 3600);

  RETURN authz.is_patient_self(p_patient_id)
    -- A consent to this clinician personally, or to the active facility.
    OR EXISTS (
      SELECT 1 FROM public.consents c
      WHERE c.patient_id = p_patient_id AND c.status = 'active'
        AND (c.expires_at IS NULL OR c.expires_at > now())
        AND ((c.grantee_type = 'provider' AND c.grantee_user_id = v_uid)
          OR (c.grantee_type = 'facility' AND c.grantee_facility_id = p_organization_id)))
    -- Treatment (and the Open posture, which needs the same treating encounter) at the active facility.
    OR EXISTS (
      SELECT 1 FROM public.encounters e
      WHERE e.patient_id = p_patient_id AND e.status = 'in-progress'
        AND e.organization_id = p_organization_id)
    -- The clinician's own live break-glass grant, taken at this facility.
    OR EXISTS (
      SELECT 1 FROM public.break_glass_grants b
      WHERE b.patient_id = p_patient_id AND b.actor_user_id = v_uid AND b.expires_at > now()
        AND (b.facility_id IS NULL OR b.facility_id = p_organization_id))
    OR EXISTS (
      SELECT 1 FROM public.patient_relationships r
      WHERE r.patient_id = p_patient_id AND r.proxy_user_id = v_uid AND r.status = 'active');
END;
$function$;
