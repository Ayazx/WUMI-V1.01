-- authz.dental_practitioners: a dentist who joined by staff invite has no given or family
-- name on the practitioner row yet, so the dental schedule's Dentist list showed blank
-- options. Fall back to the name on their profile, as the general schedule already does.
CREATE OR REPLACE FUNCTION authz.dental_practitioners(p_organization_id uuid)
 RETURNS TABLE(id uuid, given_name text, family_name text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT p.id, COALESCE(NULLIF(btrim(p.given_name), ''), NULLIF(btrim(pr.display_name), '')), p.family_name
  FROM public.practitioners p LEFT JOIN public.profiles pr ON pr.id = p.user_id
  WHERE p.active AND (SELECT authz.is_active(p.user_id)) AND EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = p.user_id AND fm.facility_id = p_organization_id AND fm.role = 'doctor'
      AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
  )
$function$;

