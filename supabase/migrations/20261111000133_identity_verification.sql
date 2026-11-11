-- 20261111000133_identity_verification.sql
--
-- The identity substrate the NADRA review said must exist *before* any provider
-- is licensed. Until now Wumi stored an identifier and had no way to say whether
-- anyone had ever checked it: `patient_identifiers` had no verification state and
-- there was no event log, so "verified" could only ever be a claim.
--
-- Shape:
--   identity_providers      who may verify (mock today, nadra_nishan when licensed)
--   identity_services       which operation, per provider, enabled by configuration
--   identity_verifications  one row per attempt, idempotent, org-attributed, costed
--   patient_identifiers     + verification_status, verified_at (was absent)
--   consents                + purpose, so identity verification is one consent
--                             engine with two purposes, not two consent stores
--
-- Rules enforced here, not in a client:
--   * the provider adapter is the only writer of an outcome (JWT role service_role)
--   * a closed event cannot be reopened with a different outcome
--   * a verification is never counted twice: (organization_id, request_id) is unique
--   * a provider transaction id can settle only one event
--   * unavailable <> failed: an outage leaves the identifier unverified, not failed
--   * biometric methods require a recorded identity.verify consent; a citizen's own
--     OTP (cnic_otp) or a human decision (manual) is its own evidence
--   * no outcome can write a name, date of birth or any clinical field (ADR-0010)
--
-- Depends on: 003 (authz catalogs), 018 (audit_log), 021 (patient_identifiers),
-- 024 (consents), 020 (patients), 131 (permission-granting pattern).

-- ── permission ──────────────────────────────────────────────────────────────
insert into authz.permissions (permission, description)
values ('identity.verify', 'Start and read patient identity verification events')
on conflict (permission) do nothing;

insert into authz.role_permissions (role, permission)
select v.role, 'identity.verify'
from (values ('doctor'), ('clinic_admin'), ('hospital_admin')) as v(role)
where not exists (
  select 1 from authz.role_permissions rp
  where rp.role = v.role and rp.permission = 'identity.verify'
);

-- ── one consent engine, two purposes ────────────────────────────────────────
alter table public.consents
  add column if not exists purpose text not null default 'records.share'
    check (purpose in ('records.share', 'identity.verify'));

-- ── verification state on the identifier ────────────────────────────────────
alter table public.patient_identifiers
  add column if not exists verification_status text not null default 'unverified'
    check (verification_status in ('unverified', 'pending', 'verified', 'failed', 'expired')),
  add column if not exists verified_at timestamptz;

-- ── provider registry ───────────────────────────────────────────────────────
create table if not exists public.identity_providers (
  code       text primary key,
  display    text not null,
  kind       text not null check (kind in ('mock', 'national', 'other')),
  status     text not null default 'disabled' check (status in ('enabled', 'disabled')),
  notes      text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.identity_services (
  code          text primary key,
  provider_code text not null references public.identity_providers(code) on delete restrict,
  method        text not null
                check (method in ('cnic_otp', 'biometric_desktop', 'biometric_contactless', 'qr_credential', 'manual')),
  display       text not null,
  status        text not null default 'disabled' check (status in ('enabled', 'disabled')),
  created_at    timestamptz not null default now()
);

-- The mock provider is enabled so the whole path is exercisable with no contract.
-- Every real provider ships disabled: an unlicensed integration must be impossible,
-- not merely discouraged.
insert into public.identity_providers (code, display, kind, status, notes) values
  ('mock', 'Mock verifier (development)', 'mock', 'enabled',
   'Deterministic outcomes for tests. Never enable in production.'),
  ('nadra_nishan', 'NADRA Nishan', 'national', 'disabled',
   'Blocked: licence, sandbox and service eligibility unconfirmed (G-07).')
on conflict (code) do nothing;

insert into public.identity_services (code, provider_code, method, display, status) values
  ('mock.cnic', 'mock', 'cnic_otp', 'Mock CNIC verification', 'enabled'),
  ('mock.manual', 'mock', 'manual', 'Recorded manual verification', 'enabled'),
  ('nadra.verisys', 'nadra_nishan', 'cnic_otp', 'Verisys (OTP consent)', 'disabled'),
  ('nadra.bioverisys', 'nadra_nishan', 'biometric_desktop', 'Desktop biometric verification', 'disabled')
on conflict (code) do nothing;

-- ── verification events ─────────────────────────────────────────────────────
create table if not exists public.identity_verifications (
  id                      uuid primary key default gen_random_uuid(),
  organization_id         uuid not null references public.facilities(id) on delete restrict,
  patient_id              uuid not null references public.patients(id) on delete restrict,
  identifier_id           uuid references public.patient_identifiers(id) on delete set null,
  provider_code           text not null references public.identity_providers(code) on delete restrict,
  service_code            text not null references public.identity_services(code) on delete restrict,
  status                  text not null default 'pending'
                          check (status in ('pending', 'verified', 'failed', 'unavailable', 'expired', 'cancelled')),
  request_id              text not null check (length(request_id) between 8 and 128),
  provider_transaction_id text,
  failure_code            text,
  failure_class           text check (failure_class in ('retryable', 'permanent', 'unknown')),
  consent_id              uuid references public.consents(id) on delete set null,
  cost_minor              bigint check (cost_minor >= 0),
  requested_by            uuid references auth.users(id) on delete set null,
  verified_at             timestamptz,
  expires_at              timestamptz,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now(),
  unique (organization_id, request_id)
);

create unique index if not exists identity_verifications_txn_uq
  on public.identity_verifications (provider_code, provider_transaction_id)
  where provider_transaction_id is not null;

create index if not exists idx_identity_verifications_patient
  on public.identity_verifications (patient_id, created_at desc);

-- PHI-adjacent (patient + identity outcome): audited by the same row trigger as
-- every other clinical table, so an outcome cannot be written without a record.
drop trigger if exists trg_identity_verifications_audit on public.identity_verifications;
create trigger trg_identity_verifications_audit
  after insert or update or delete on public.identity_verifications
  for each row execute function authz.audit_row();

alter table public.identity_verifications enable row level security;

-- Staff with identity.verify in that facility, and the patient themselves.
drop policy if exists p_identity_verifications_select on public.identity_verifications;
create policy p_identity_verifications_select on public.identity_verifications
  for select to authenticated
  using (
    (select authz.is_active((select auth.uid())))
    and (
      (select authz.has_permission('identity.verify', identity_verifications.organization_id))
      or exists (
        select 1 from public.patients p
        where p.id = identity_verifications.patient_id
          and p.user_id = (select auth.uid())
      )
    )
  );

-- No INSERT/UPDATE/DELETE policy: writes are RPC-only (ADR-0008).
revoke all on public.identity_providers from anon, authenticated;
revoke all on public.identity_services from anon, authenticated;
revoke all on public.identity_verifications from anon, authenticated;
grant select on public.identity_verifications to authenticated;

-- ── api_start_identity_verification ─────────────────────────────────────────
create or replace function public.api_start_identity_verification(
  p_organization_id uuid,
  p_patient_id      uuid,
  p_service_code    text,
  p_request_id      text,
  p_consent_id      uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_uid        uuid;
  v_service    public.identity_services;
  v_provider   public.identity_providers;
  v_identifier public.patient_identifiers;
  v_existing   public.identity_verifications;
  v_event      public.identity_verifications;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (select authz.is_active(v_uid)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;
  if p_organization_id is null or p_patient_id is null or p_service_code is null or p_request_id is null then
    raise exception 'invalid_arguments' using errcode = 'P0001';
  end if;
  if not (select authz.has_permission('identity.verify', p_organization_id)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  -- Idempotent replay: the same request returns the same event, whatever its state.
  select * into v_existing
  from public.identity_verifications
  where organization_id = p_organization_id and request_id = p_request_id;
  if v_existing.id is not null then
    return jsonb_build_object(
      'id', v_existing.id, 'status', v_existing.status,
      'patient_id', v_existing.patient_id, 'service_code', v_existing.service_code,
      'verified_at', v_existing.verified_at, 'replayed', true);
  end if;

  if not exists (select 1 from public.patients p where p.id = p_patient_id) then
    raise exception 'patient_not_found' using errcode = 'P0001';
  end if;

  select * into v_service from public.identity_services where code = p_service_code;
  if v_service.code is null then
    raise exception 'unknown_service' using errcode = 'P0001';
  end if;

  select * into v_provider from public.identity_providers where code = v_service.provider_code;
  if v_service.status <> 'enabled' or v_provider.status <> 'enabled' then
    raise exception 'verification_unavailable' using errcode = 'P0001';
  end if;

  select * into v_identifier
  from public.patient_identifiers
  where patient_id = p_patient_id and type = 'cnic';
  if v_identifier.id is null then
    raise exception 'no_identifier_on_record' using errcode = 'P0001';
  end if;

  -- A biometric check without recorded consent is refused. The citizen's own OTP
  -- (cnic_otp) and a human decision (manual) carry their own evidence.
  if p_consent_id is not null then
    if not exists (
      select 1 from public.consents c
      where c.id = p_consent_id
        and c.patient_id = p_patient_id
        and c.status = 'active'
        and c.purpose = 'identity.verify'
        and (c.expires_at is null or c.expires_at > now())
    ) then
      raise exception 'consent_invalid' using errcode = 'P0001';
    end if;
  elsif v_service.method in ('biometric_desktop', 'biometric_contactless') then
    raise exception 'consent_required' using errcode = 'P0001';
  end if;

  insert into public.identity_verifications (
    organization_id, patient_id, identifier_id, provider_code, service_code,
    status, request_id, consent_id, requested_by
  ) values (
    p_organization_id, p_patient_id, v_identifier.id, v_provider.code, v_service.code,
    'pending', p_request_id, p_consent_id, v_uid
  )
  returning * into v_event;

  -- Never downgrade a verified identifier to pending.
  if v_identifier.verification_status <> 'verified' then
    update public.patient_identifiers
    set verification_status = 'pending', updated_at = now()
    where id = v_identifier.id;
  end if;

  return jsonb_build_object(
    'id', v_event.id, 'status', v_event.status,
    'patient_id', v_event.patient_id, 'service_code', v_event.service_code,
    'verified_at', v_event.verified_at, 'replayed', false);
end
$fn$;

-- ── api_record_identity_verification (adapter only) ─────────────────────────
create or replace function public.api_record_identity_verification(
  p_verification_id         uuid,
  p_status                  text,
  p_provider_transaction_id text default null,
  p_failure_code            text default null,
  p_failure_class           text default null,
  p_cost_minor              bigint default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_role       text;
  v_event      public.identity_verifications;
  v_identifier_status text;
begin
  -- PostgREST sets request.jwt.claims from a signed JWT; a client cannot forge it.
  v_role := coalesce(
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role',
    current_setting('request.jwt.claim.role', true),
    '');
  if v_role <> 'service_role' then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  if p_status not in ('verified', 'failed', 'unavailable', 'expired', 'cancelled') then
    raise exception 'invalid_status' using errcode = 'P0001';
  end if;

  select * into v_event from public.identity_verifications where id = p_verification_id for update;
  if v_event.id is null then
    raise exception 'verification_not_found' using errcode = 'P0001';
  end if;

  -- Terminal is terminal: a replayed identical result is a no-op, a conflicting
  -- one is a defect (double settlement) and must be visible, not merged.
  if v_event.status <> 'pending' then
    if v_event.status = p_status then
      return jsonb_build_object('id', v_event.id, 'status', v_event.status, 'replayed', true);
    end if;
    raise exception 'verification_already_closed' using errcode = 'P0001';
  end if;

  update public.identity_verifications
  set status = p_status,
      provider_transaction_id = coalesce(p_provider_transaction_id, provider_transaction_id),
      failure_code = p_failure_code,
      failure_class = case when p_status = 'pending' then null else p_failure_class end,
      cost_minor = coalesce(p_cost_minor, cost_minor),
      verified_at = case when p_status = 'verified' then now() else null end,
      updated_at = now()
  where id = p_verification_id
  returning * into v_event;

  -- unavailable is an outage, not a verdict: the identifier's state is untouched,
  -- so a previously verified identity is never downgraded by a network failure.
  if v_event.identifier_id is not null then
    select verification_status into v_identifier_status
    from public.patient_identifiers where id = v_event.identifier_id;

    if p_status <> 'unavailable' then
      v_identifier_status := case p_status
        when 'verified' then 'verified'
        when 'failed' then 'failed'
        when 'expired' then 'expired'
        else 'unverified'
      end;

      update public.patient_identifiers
      set verification_status = v_identifier_status,
          verified_at = case when p_status = 'verified' then now() else verified_at end,
          updated_at = now()
      where id = v_event.identifier_id;
    end if;
  end if;

  return jsonb_build_object(
    'id', v_event.id, 'status', v_event.status,
    'identifier_status', v_identifier_status,
    'verified_at', v_event.verified_at, 'replayed', false);
end
$fn$;

-- ── api_list_identity_verifications ─────────────────────────────────────────
create or replace function public.api_list_identity_verifications(
  p_organization_id uuid,
  p_patient_id      uuid
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_uid   uuid;
  v_rows  jsonb;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (select authz.has_permission('identity.verify', p_organization_id)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', v.id, 'status', v.status, 'service_code', v.service_code,
           'provider_code', v.provider_code, 'failure_code', v.failure_code,
           'failure_class', v.failure_class, 'verified_at', v.verified_at,
           'created_at', v.created_at, 'cost_minor', v.cost_minor)
         order by v.created_at desc), '[]'::jsonb)
  into v_rows
  from public.identity_verifications v
  where v.organization_id = p_organization_id and v.patient_id = p_patient_id;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(p_organization_id)), 'identity_verifications',
          p_patient_id, 'READ',
          jsonb_build_object('op', 'list_identity_verifications', 'patient_id', p_patient_id));

  return v_rows;
end
$fn$;

revoke all on function public.api_start_identity_verification(uuid, uuid, text, text, uuid) from public, anon;
revoke all on function public.api_record_identity_verification(uuid, text, text, text, text, bigint) from public, anon;
revoke all on function public.api_list_identity_verifications(uuid, uuid) from public, anon;

grant execute on function public.api_start_identity_verification(uuid, uuid, text, text, uuid) to authenticated, service_role;
grant execute on function public.api_record_identity_verification(uuid, text, text, text, text, bigint) to authenticated, service_role;
grant execute on function public.api_list_identity_verifications(uuid, uuid) to authenticated, service_role;
