-- The clinicians who work at one facility, with a readable name, for the schedule and the
-- availability editor. Those pages read every active practitioner on the platform, so reception at
-- one clinic saw (and defaulted to) another organization's doctors, and doctors who joined by
-- invite showed as blank options because only the practitioner name columns were read.
create or replace function public.api_list_facility_clinicians(p_organization_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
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
$$;

revoke all on function public.api_list_facility_clinicians(uuid) from public, anon;
grant execute on function public.api_list_facility_clinicians(uuid) to authenticated;
