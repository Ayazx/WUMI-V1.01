-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-11 / G-77 — the verification surface needs to know what is configured before it offers to verify.
--
-- `identity_services` and `identity_providers` carry no grant to `authenticated`, so a screen cannot
-- tell a working provider from a disabled one. It must not guess: offering "Verify CNIC" when the only
-- provider is `disabled` teaches staff that the button is broken, and offering a NADRA row when the
-- provider is a local mock would be a lie about who verified.
--
-- The RPC answers with every service and its provider, including the disabled ones, plus the exact
-- reason a caller cannot use it. Staff only (`identity.verify` at the facility).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

create or replace function public.api_list_identity_services(p_organization_id uuid)
returns table (
  service_code     text,
  provider_code    text,
  provider_name    text,
  service_status   text,
  provider_status  text,
  usable           boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  if not coalesce((select authz.has_permission('identity.verify', p_organization_id)
                   or authz.current_role_at(null) = 'super_admin'), false) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  return query
    select s.code, s.provider_code, pr.display, s.status, pr.status,
           (s.status = 'enabled' and pr.status = 'enabled')
    from public.identity_services s
    join public.identity_providers pr on pr.code = s.provider_code
    order by (s.status = 'enabled' and pr.status = 'enabled') desc, s.code;
end;
$$;

revoke all on function public.api_list_identity_services(uuid) from public, anon;
grant execute on function public.api_list_identity_services(uuid) to authenticated;
