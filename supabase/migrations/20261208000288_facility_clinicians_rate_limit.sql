-- Matrix D67: api_list_facility_clinicians (…0271) had no rate limit, so the rate_limit_coverage_gate failed.
-- It now takes the clinical_read budget like the other directory reads (VOLATILE: the limiter writes).
CREATE OR REPLACE FUNCTION public.api_list_facility_clinicians(p_organization_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 VOLATILE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  perform authz.rate_limit('clinical_read', 600, 3600);
  if p_organization_id is null then
    raise exception 'invalid_arguments' using errcode = 'P0001';
  end if;
  if not (select authz.is_active(v_uid)) or not (select authz.has_facility_access(p_organization_id)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'user_id', c.user_id, 'label', c.label, 'role', c.role) order by c.label)
    from (
      select distinct on (pr.id)
             pr.id,
             pr.user_id,
             coalesce(nullif(btrim(coalesce(pr.given_name, '') || ' ' || coalesce(pr.family_name, '')), ''),
                      nullif(btrim(p.display_name), ''),
                      'Clinician') as label,
             fm.role
      from public.practitioners pr
      join public.facility_memberships fm on fm.user_id = pr.user_id
      left join public.profiles p on p.id = pr.user_id
      where pr.active
        and fm.facility_id = p_organization_id
        and fm.role in ('doctor', 'nurse')
        and fm.valid_from <= now()
        and (fm.valid_until is null or fm.valid_until > now())
      order by pr.id, (fm.role = 'doctor') desc
    ) c
  ), '[]'::jsonb);
end;
$function$

;
