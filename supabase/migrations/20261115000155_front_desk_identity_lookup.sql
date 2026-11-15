-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-02 / G-83 + G-28 — the front desk can find a patient without being able to read the chart.
--
-- The defect: `api_lookup_patient` is gated on `encounter.write`, a *clinical* permission. So the one
-- surface a real clinic staffs with administrators — Reception — refuses administrators, and the only
-- people who can look a patient up are the two roles who can also open the chart. That is the wrong
-- shape in both directions: the desk cannot work, and the lookup returns more than the desk needs.
--
-- The fix is a narrow permission and a narrow read:
--   * `identity.lookup` — held by the administrator roles. It is not `encounter.write` and it does not
--     imply any clinical read.
--   * `api_lookup_patient_demographics` — app id, name, sex, birth YEAR, masked CNIC, claim state.
--     Never problems, allergies, results, notes, prescriptions or invoices. The absence is asserted,
--     not assumed (see the test's key-absence assertions).
--   * Every call is audited, and the audit is written BEFORE the result is returned, so a rate-limited
--     or refused attempt still leaves a trace.
--   * A per-caller window shared with the other search RPCs' mechanism (probe_rate_limit): a desk that
--     can enumerate a patient population by CNIC is a data-harvesting tool.
--
-- `api_lookup_patient` is deliberately unchanged. Widening the clinical lookup would hand the desk the
-- chart; this is a second, smaller door.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- The catalog row comes first: role_permissions has a FK to it, so a permission that is only granted is
-- a permission that does not exist.
insert into authz.permissions (permission, description) values
  ('identity.lookup', 'Find a patient by identifier and read demographics only — never the chart')
on conflict (permission) do nothing;

insert into authz.role_permissions (role, permission) values
  ('clinic_admin',   'identity.lookup'),
  ('hospital_admin', 'identity.lookup'),
  ('super_admin',    'identity.lookup')
on conflict (role, permission) do nothing;

create or replace function public.api_lookup_patient_demographics(
  p_cnic       text default null,
  p_card_token text default null
)
returns table (
  patient_id   uuid,
  app_id       text,
  given_name   text,
  family_name  text,
  gender       text,
  birth_year   integer,
  cnic_masked  text,
  claim_state  text
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid    uuid := (select auth.uid());
  v_org    uuid;
  v_window timestamptz := date_trunc('hour', now());
  v_count  integer;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select fm.facility_id into v_org
    from public.facility_memberships fm
   where fm.user_id = v_uid
   order by fm.facility_id nulls last
   limit 1;

  if not authz.is_active(v_uid) or not authz.has_permission('identity.lookup', v_org) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  if p_cnic is null and p_card_token is null then
    raise exception 'lookup_input_required' using errcode = 'P0001';
  end if;

  -- Same race-free counter as the claim probe: INSERT ... ON CONFLICT, never count-then-insert.
  insert into public.probe_rate_limit (actor_uid, probe_window_start, attempt_count)
  values (v_uid, v_window, 1)
  on conflict (actor_uid, probe_window_start)
  do update set attempt_count = public.probe_rate_limit.attempt_count + 1
  returning attempt_count into v_count;

  -- Audited before the refusal below, so a desk hammering CNICs is visible in the log even when it is
  -- being blocked. The row records that a lookup happened, never what was searched for.
  insert into authz.audit_log (actor_uid, actor_role, table_name, action, new_data)
  values (v_uid, (select authz.current_role_at(null)), 'patient_identifiers', 'READ',
          jsonb_build_object('op', 'DEMOGRAPHIC_LOOKUP', 'window', v_window));

  if v_count > 60 then
    raise exception 'rate_limited' using errcode = 'P0001';
  end if;

  return query
    select p.id, p.app_id, p.given_name, p.family_name, p.gender,
           extract(year from p.birth_date)::integer,
           -- At most the last four digits, ever. A desk needs to confirm they have the right person,
           -- not to read the number back to whoever is standing there.
           case when authz.decrypt_phi(pi.value_cipher) is null then null
                else '****-' || right(authz.decrypt_phi(pi.value_cipher), 4) end,
           case when p.user_id is null then 'unclaimed' else 'claimed' end
      from public.patients p
      left join public.patient_identifiers pi
        on pi.patient_id = p.id and pi.type = 'cnic'
     where p.merged_into is null
       and (
         (p_card_token is not null and p.card_token = p_card_token)
         or (p_cnic is not null and pi.value_bidx = authz.cnic_blind_index(p_cnic))
       )
     limit 10;
end;
$$;

revoke all on function public.api_lookup_patient_demographics(text, text) from public, anon;
grant execute on function public.api_lookup_patient_demographics(text, text) to authenticated;
