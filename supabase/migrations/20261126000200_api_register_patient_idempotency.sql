-- P-12 (3.1) request-idempotent patient registration. LOCAL-ONLY additive; NOT production; NOT committed.
-- Preserves canonical api_register_patient behavior + adds p_request_id. NOT a second identity system.
--
-- PKG: canonical 8-arg api_register_patient is renamed to api_register_patient_impl (internal, revoked).
-- New public api_register_patient(..., p_request_id DEFAULT NULL, p_organization_id DEFAULT NULL):
--   p_request_id NULL  -> exactly canonical behavior (back-compatible; no idempotency record).
--   p_request_id set   -> durable idempotency:
--     * stable key scoped to caller + facility + operation; UNIQUE(request_scope, request_key).
--     * request_fingerprint = sha256 of normalized payload; same key + same payload -> replay ORIGINAL outcome;
--     * same key + different payload -> idempotency_conflict (never silently re-execute);
--     * interrupted response + retry -> adopt original result (no duplicate patient);
--     * concurrent retries -> one registration outcome (row lock + unique + CNIC uniqueness);
--     * claim_code persisted ENCRYPTED (authz.encrypt_phi + bind_row_cipher); patient_claim_codes still hash-only; table revoked + RLS.
--   existing CNIC uniqueness authoritative; already_active adopts; cnic_matches_existing_record preserved;
--   not_authenticated / not_authorized / invalid_cnic preserved; no auto-merge; no cross-facility id leak;
--   authorization + invalid_cnic are checked BEFORE any idempotency record is written.

-- ---------- internal canonical implementation (unchanged logic, renamed; not directly callable) ----------
alter function public.api_register_patient(text, text, text, date, text, text, text, uuid)
  rename to api_register_patient_impl;
revoke all on function public.api_register_patient_impl(text, text, text, date, text, text, text, uuid)
  from public, anon, authenticated;

-- ---------- durable idempotency table ----------
create table if not exists public.patient_registration_requests (
  id                  uuid primary key default gen_random_uuid(),
  request_scope       text not null,            -- operation + caller uid + facility
  request_key         text not null,            -- client-stable p_request_id
  request_fingerprint text not null,            -- sha256 of normalized payload (no raw PHI)
  actor_uid           uuid not null,
  facility_id         uuid,
  status              text not null check (status in ('in_progress','succeeded')),
  patient_id          uuid,
  result              jsonb,                    -- original outcome WITHOUT claim_code
  claim_code_cipher   bytea,                    -- claim_code encrypted (bound via bind_row_cipher); patient_claim_codes hash-only
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  constraint patient_registration_requests_key_uniq unique (request_scope, request_key)
);
-- least privilege: no direct access; only SECURITY DEFINER api_register_patient writes/reads.
alter table public.patient_registration_requests enable row level security;
revoke all on table public.patient_registration_requests from public, anon, authenticated;
create index if not exists patient_registration_requests_patient on public.patient_registration_requests(patient_id);

drop trigger if exists patient_registration_requests_audit on public.patient_registration_requests;
create trigger patient_registration_requests_audit
  after insert or update or delete on public.patient_registration_requests
  for each row execute function authz.audit_row();

drop trigger if exists trg_patient_registration_requests_bind_claim_code on public.patient_registration_requests;
create trigger trg_patient_registration_requests_bind_claim_code
  before insert or update of claim_code_cipher on public.patient_registration_requests
  for each row execute function authz.bind_row_cipher('claim_code_cipher');

-- ---------- public idempotent wrapper ----------
drop function if exists public.api_register_patient(text, text, text, date, text, text, text, text);

create or replace function public.api_register_patient(
  p_cnic text, p_given_name text, p_family_name text, p_birth_date date, p_gender text, p_phone text,
  p_email text default null, p_request_id text default null, p_organization_id uuid default null
) returns jsonb language plpgsql security definer set search_path = '' as $s2$
declare
  v_uid         uuid;
  v_org         uuid;
  v_org_count   int;
  v_phone_norm  text;
  v_scope       text;
  v_key         text;
  v_fingerprint text;
  v_req         public.patient_registration_requests;
  v_result      jsonb;
  v_payload     text;
  v_claim_code  text;
  v_inserted    boolean;
begin
  v_uid := (select auth.uid());
  if v_uid is null then raise exception 'not_authenticated' using errcode = 'P0001'; end if;

  if p_organization_id is not null then
    v_org := p_organization_id;
  else
    select count(*)::int, (array_agg(fm.facility_id))[1]
      into v_org_count, v_org
      from public.facility_memberships fm
     where fm.user_id = v_uid
       and fm.valid_from <= now()
       and (fm.valid_until is null or fm.valid_until > now());
    if v_org_count <> 1 then
      raise exception 'not_authorized' using errcode = 'P0001';
    end if;
  end if;

  -- AUTHORIZATION FIRST — before any idempotency write (narrow patient.register OR encounter.write; active).
  if not (select authz.is_active(v_uid))
     or not ((select authz.has_permission('encounter.write', v_org)) or (select authz.has_permission('patient.register', v_org))) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  -- invalid_cnic FIRST — before any idempotency write.
  if p_cnic is null or not (p_cnic ~ '^\d{13}$') then raise exception 'invalid_cnic' using errcode = 'P0001'; end if;

  -- no idempotency requested -> exactly canonical behavior.
  if p_request_id is null or btrim(p_request_id) = '' then
    return public.api_register_patient_impl(p_cnic, p_given_name, p_family_name, p_birth_date, p_gender, p_phone, p_email, v_org);
  end if;
  if p_request_id <> btrim(p_request_id) then raise exception 'invalid_request_id' using errcode = 'P0001'; end if;
  v_key := btrim(p_request_id);
  if length(v_key) > 200 then raise exception 'invalid_request_id' using errcode = 'P0001'; end if;

  -- normalized fingerprint payload (no raw PHI stored; sha256).
  v_phone_norm := case when p_phone is not null then authz.normalize_pk_phone(p_phone) end;
  v_payload := concat_ws('|',
      p_cnic,                                       -- already ^\d{13}$
      btrim(regexp_replace(coalesce(p_given_name,''), '\s+', ' ', 'g')),
      btrim(regexp_replace(coalesce(p_family_name,''), '\s+', ' ', 'g')),
      coalesce(p_birth_date::text, ''),
      coalesce(btrim(p_gender), ''),
      coalesce(v_phone_norm, ''),
      lower(coalesce(btrim(p_email), '')));
  v_fingerprint := encode(extensions.digest(v_payload, 'sha256'), 'hex');
  v_scope := concat('api_register_patient:', v_uid::text, ':', coalesce(v_org::text, ''), ':', v_key);

  -- durable reserve (one winner under concurrency; retry loop handles concurrent-inserter rollback).
  loop
    insert into public.patient_registration_requests
      (request_scope, request_key, request_fingerprint, actor_uid, facility_id, status)
    values (v_scope, v_key, v_fingerprint, v_uid, v_org, 'in_progress')
    on conflict (request_scope, request_key) do nothing;
    v_inserted := found;

    if v_inserted then
      exit;
    end if;

    select * into v_req from public.patient_registration_requests
      where request_scope = v_scope and request_key = v_key for update;
    if found then
      if v_req.request_fingerprint <> v_fingerprint then
        raise exception 'idempotency_conflict' using errcode = 'P0001';
      end if;
      if v_req.status = 'succeeded' then
        v_result := coalesce(v_req.result, jsonb_build_object('status','registered'));
        if v_req.patient_id is not null then v_result := v_result || jsonb_build_object('patient_id', v_req.patient_id); end if;
        if v_req.claim_code_cipher is not null then
          v_result := v_result || jsonb_build_object('claim_code', authz.decrypt_phi(v_req.claim_code_cipher));
        end if;
        v_result := v_result || jsonb_build_object('idempotent_replay', true);
        return v_result;
      end if;
      exit;
    end if;
  end loop;

  -- inner savepoint: canonical work; on any error inner rolls back, then re-raise (request row also rolls back).
  begin
    v_result := public.api_register_patient_impl(p_cnic, p_given_name, p_family_name, p_birth_date, p_gender, p_phone, p_email, v_org);
  exception when others then
    raise;
  end;

  -- capture claim_code separately (encrypted); store original outcome WITHOUT claim_code.
  v_claim_code := v_result ->> 'claim_code';
  update public.patient_registration_requests
    set status = 'succeeded',
        patient_id = (v_result ->> 'patient_id')::uuid,
        result = (v_result - 'claim_code'),
        claim_code_cipher = case when v_claim_code is not null then authz.encrypt_phi(v_claim_code) end,
        updated_at = now()
    where request_scope = v_scope and request_key = v_key;

  return v_result || jsonb_build_object('idempotent_replay', false);
end $s2$;

revoke all on function public.api_register_patient(text,text,text,date,text,text,text,text,uuid) from public, anon;
grant execute on function public.api_register_patient(text,text,text,date,text,text,text,text,uuid) to authenticated;

comment on function public.api_register_patient(text,text,text,date,text,text,text,text,uuid)
  is 'P-12: canonical registration + optional p_request_id idempotency; reuse api_register_patient_impl; no auto-merge.';
comment on table public.patient_registration_requests
  is 'P-12 idempotency: scoped stable key + sha256 fingerprint + original outcome; claim_code encrypted; RLS; revoked.';
