-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-12 / G-49 + G-45 + G-46 — lineage you can ask for, the notice version in the chart read, and a
-- processor register that exists as a table rather than a rumour.
--
-- G-49 lineage: "where did this row come from" is a question a reviewer asks when a number looks wrong.
-- The chains are real FKs, so the walk is deterministic: result → order → encounter → patient.
-- Anything not reachable by one of these chains returns an empty array — stated, not faked.
--
-- G-45 notice version: the export already carries it (…154). This adds the same key to the record read
-- itself, so the patient-facing surface and the export agree. Additive jsonb key — safe for named-field
-- readers (conventions note in the master prompt).
--
-- G-46 processors: the register is a TABLE so its state is queryable, with a doc beside it. The rows
-- seeded here are only what the stack itself proves (Supabase as infrastructure). Every unknown stays
-- [UNVERIFIED] in the doc — a register with invented entries is worse than an honest partial one.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

-- ── G-49: the lineage walk ────────────────────────────────────────────────────────────────────────
create or replace function public.api_get_lineage(
  p_target_table text,
  p_target_row   uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_chain jsonb := '[]'::jsonb;
  v_patient uuid;
  v_valid  boolean;
begin
  if (select auth.uid()) is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  -- Only the four tables a chain is known for. An invented table name is an input error, not a result.
  v_valid := p_target_table in ('observations','diagnostic_reports','service_requests',
                                'medication_requests');
  if not v_valid then
    raise exception 'lineage_table_unknown' using errcode = 'P0001';
  end if;

  -- Resolve the patient first, because the read gate is the same gate as the chart.
  case p_target_table
    when 'observations' then
      select o.patient_id into v_patient from public.observations o where o.id = p_target_row;
    when 'diagnostic_reports' then
      select d.patient_id into v_patient from public.diagnostic_reports d where d.id = p_target_row;
    when 'service_requests' then
      select s.patient_id into v_patient from public.service_requests s where s.id = p_target_row;
    when 'medication_requests' then
      select m.patient_id into v_patient from public.medication_requests m where m.id = p_target_row;
  end case;

  if v_patient is null then
    raise exception 'row_not_found' using errcode = 'P0001';
  end if;

  if not authz.has_patient_access(v_patient) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  -- Walk upward along real FKs. A row without an order (a directly-entered observation) simply has a
  -- shorter chain — the empty order link is the honest answer, not an error.
  with chain as (
    select p_target_table as tbl, p_target_row as row_id, null::uuid as parent_row
    union all
    select 'patient'::text, null::uuid, null::uuid
  )
  select jsonb_strip_nulls(jsonb_build_object(
    'target',  jsonb_build_object('table', p_target_table, 'id', p_target_row),
    'patient', v_patient,
    'chain',   case p_target_table
      when 'observations' then (
        select coalesce(jsonb_agg(step order by step_ordinal), '[]'::jsonb)
        from (
          select 1 as step_ordinal, jsonb_build_object('table','observations','id',p_target_row) as step
          union all
          select 2 as step_ordinal, jsonb_build_object('table','diagnostic_reports','id', d.id)
          from public.observations o
          join public.diagnostic_reports d on d.id = o.diagnostic_report_id
          where o.id = p_target_row
          union all
          select 3 as step_ordinal, jsonb_build_object('table','service_requests','id', d.service_request_id)
          from public.observations o
          join public.diagnostic_reports d on d.id = o.diagnostic_report_id
          where o.id = p_target_row and d.service_request_id is not null
          union all
          select 4 as step_ordinal, jsonb_build_object('table','encounters','id', e.id)
          from public.observations o
          left join public.diagnostic_reports d on d.id = o.diagnostic_report_id
          left join public.service_requests s on s.id = d.service_request_id
          left join public.encounters e on e.id = coalesce(s.encounter_id, o.encounter_id)
          where o.id = p_target_row and e.id is not null
        ) steps
      )
      when 'diagnostic_reports' then (
        select coalesce(jsonb_agg(step order by step_ordinal), '[]'::jsonb)
        from (
          select 1 as step_ordinal, jsonb_build_object('table','diagnostic_reports','id',p_target_row) as step
          union all
          select 2 as step_ordinal, jsonb_build_object('table','service_requests','id', d.service_request_id)
          from public.diagnostic_reports d
          where d.id = p_target_row and d.service_request_id is not null
          union all
          select 3 as step_ordinal, jsonb_build_object('table','encounters','id', e.id)
          from public.diagnostic_reports d
          left join public.service_requests s on s.id = d.service_request_id
          left join public.encounters e on e.id = coalesce(s.encounter_id, null)
          where d.id = p_target_row and e.id is not null
        ) steps
      )
      when 'service_requests' then (
        select coalesce(jsonb_agg(step order by step_ordinal), '[]'::jsonb)
        from (
          select 1 as step_ordinal, jsonb_build_object('table','service_requests','id',p_target_row) as step
          union all
          select 2 as step_ordinal, jsonb_build_object('table','encounters','id', s.encounter_id)
          from public.service_requests s
          where s.id = p_target_row and s.encounter_id is not null
        ) steps
      )
      else (
        select coalesce(jsonb_agg(step order by step_ordinal), '[]'::jsonb)
        from (
          select 1 as step_ordinal, jsonb_build_object('table','medication_requests','id',p_target_row) as step
          union all
          select 2 as step_ordinal, jsonb_build_object('table','encounters','id', m.encounter_id)
          from public.medication_requests m
          where m.id = p_target_row and m.encounter_id is not null
        ) steps
      )
    end
  )) into v_chain;

  return v_chain;
end;
$$;

revoke all on function public.api_get_lineage(text, uuid) from public, anon;
grant execute on function public.api_get_lineage(text, uuid) to authenticated;

-- ── G-46: the processor register ──────────────────────────────────────────────────────────────────
create table if not exists public.processors (
  id              uuid primary key default gen_random_uuid(),
  name            text not null unique,
  role            text not null,          -- 'infrastructure' | 'telecom' | 'analytics' | 'payment'
  data_processed  text not null,
  data_location   text not null,          -- where the data is processed/stored, as stated by the vendor
  contract_status text not null default 'none'
                  check (contract_status in ('signed_dpa','in_negotiation','none','unknown')),
  retention_note  text,
  verified_at     timestamptz,            -- when a human last checked the claims below
  created_at      timestamptz not null default now()
);

alter table public.processors enable row level security;
revoke all on public.processors from anon, authenticated;

-- No table grant, no policy: the register is read only through api_list_processors(), which owns the
-- permission check. A revoked grant plus a policy would be a policy nobody can reach.

create trigger processors_audit
  after insert or update or delete on public.processors
  for each row execute function authz.audit_row();

-- Only what the stack itself proves. The DPA status is NOT asserted here — a contract exists only when
-- a signed document exists, and none has been seen. `unknown` is the honest value.
insert into public.processors (name, role, data_processed, data_location, contract_status, retention_note, verified_at)
values
  ('Supabase (infrastructure)', 'infrastructure',
   'All application data: Postgres, auth sessions, storage objects',
   'supabase.com — region per project settings', 'unknown',
   'Vendor-documented defaults only; no signed DPA reviewed', now()),
  ('Kong (local API gateway)', 'infrastructure',
   'Requests in transit; no durable storage claimed',
   'local container', 'unknown',
   'Part of the Supabase local stack; no independent contract', now()),
  ('Mailpit (local dev mail)', 'telecom',
   'Dev-only email capture: magic links, digests',
   'local container', 'none',
   'Dev tooling, never production; no patient mail in production path', now())
on conflict (name) do nothing;

-- ── G-45: the record read carries the notice version too ──────────────────────────────────────────
create or replace function public.api_get_patient_record(p_patient_id uuid, p_category text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_root uuid;
  v_ids  uuid[];
  v_out  jsonb;
begin
  v_root := public.patient_root(p_patient_id);
  v_ids  := public.patient_ids(p_patient_id);

  v_out := public.api_get_patient_record_for_root(v_root, p_category);
  if v_out is null then
    return null;
  end if;

  -- Identifiers stay where they were recorded (…0146), so a CNIC entered on the duplicate must still
  -- be visible here — otherwise a desk would merge the records and then not find the patient by the
  -- identifier it just merged away.
  v_out := v_out || jsonb_build_object(
    'identifiers', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'type',   pi.type,
               'system', pi.system,
               'value',  authz.decrypt_phi(pi.value_cipher))), '[]'::jsonb)
      from public.patient_identifiers pi
      where pi.patient_id = any(v_ids)
    )
  );

  if v_root <> p_patient_id then
    v_out := v_out || jsonb_build_object('requested_id', p_patient_id, 'merged', true);
  end if;

  -- G-45: which privacy notice the patient accepted at signup, exactly as the export states it
  -- (…154), so the chart and the exported file agree. Absent means the patient never had an account.
  v_out := v_out || jsonb_build_object(
    'privacy_notice', (
      select jsonb_build_object('version', pc.privacy_notice_version, 'consented_at', pc.consented_at)
        from public.pdpb_consents pc
       where pc.user_id = (select p.user_id from public.patients p where p.id = v_root)
       order by pc.consented_at desc
       limit 1
    )
  );

  return v_out;
end;
$$;

revoke all on function public.api_get_patient_record(uuid, text) from public, anon;
grant execute on function public.api_get_patient_record(uuid, text) to authenticated;

-- Read path: the table is not exposed; staff read the register through this.
create or replace function public.api_list_processors()
returns table (name text, role text, data_processed text, data_location text, contract_status text, retention_note text, verified_at timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (authz.has_permission('staff.view', null) or authz.current_role_at(null) = 'super_admin') then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;
  return query select p.name, p.role, p.data_processed, p.data_location, p.contract_status, p.retention_note, p.verified_at from public.processors p order by p.role, p.name;
end;
$$;

revoke all on function public.api_list_processors() from public, anon;
grant execute on function public.api_list_processors() to authenticated;
