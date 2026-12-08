-- The super admin's facility switcher listed every facility, including the inactive one left behind
-- by a rejected organization application. After a reject-and-resubmit the switcher showed two
-- identical "Al-Shifa Pilot General Hospital" rows, one of them the rejected, inactive facility.
-- Only the super-admin branch changes: inactive facilities are left out.
CREATE OR REPLACE FUNCTION public.api_get_my_facilities()
 RETURNS TABLE(organization_id uuid, name text, role text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  PERFORM authz.rate_limit('perm_catalog', 3000, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RETURN;
  END IF;

  RETURN QUERY
    SELECT f.id, f.name, fm.role
      FROM public.facility_memberships fm
      JOIN public.facilities f ON f.id = fm.facility_id
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now())
       AND NOT EXISTS (
             SELECT 1 FROM public.facility_memberships gm
              WHERE gm.user_id = v_uid AND gm.facility_id IS NULL AND gm.role = 'super_admin'
                AND gm.valid_from <= now()
                AND (gm.valid_until IS NULL OR gm.valid_until > now())
           )
    UNION
    SELECT f.id, f.name, 'super_admin'::text
      FROM public.facilities f
     WHERE f.status <> 'inactive'
       AND EXISTS (
             SELECT 1
               FROM public.facility_memberships gm
              WHERE gm.user_id = v_uid
                AND gm.facility_id IS NULL
                AND gm.role = 'super_admin'
                AND gm.valid_from <= now()
                AND (gm.valid_until IS NULL OR gm.valid_until > now())
           )
    ORDER BY 2, 1;
END;
$function$;

REVOKE ALL ON FUNCTION public.api_get_my_facilities() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_facilities() TO authenticated;
