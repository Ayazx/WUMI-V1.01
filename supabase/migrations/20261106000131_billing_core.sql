-- 20261106000131_billing_core.sql
--
-- Engine 1 — a clinic can be charged. Until now a visit produced clinical facts
-- (encounters, orders, dispenses) but no money event anywhere in the system.
--
-- Shape:
--   service_catalog  price list, per facility
--   invoices         one per visit, draft → issued → paid/void (append-only after issue)
--   invoice_lines    priced lines; draft invoices only
--   payments         money received; never edited, only added
--
-- Writes go through SECURITY DEFINER RPCs only (no INSERT/UPDATE/DELETE policies),
-- every transition writes an audit row, and reads are facility-scoped or patient-self.
-- The 2.5% rails take (Engine 2) reads `payments` + `invoice_lines` later, so a
-- line's `category` has to survive into the ledger — it lives on service_catalog.

-- ── permission: the people who run the money ─────────────────────────────────
-- billing.manage existed but only super_admin held it, which means no clinic could
-- ever issue an invoice. Clinic and hospital admins own the front desk's cash.
insert into authz.role_permissions (role, permission)
select v.role, 'billing.manage'
from (values ('clinic_admin'), ('hospital_admin')) as v(role)
where not exists (
  select 1 from authz.role_permissions rp
  where rp.role = v.role and rp.permission = 'billing.manage'
);

create sequence if not exists public.invoice_number_seq;

-- ── price list ───────────────────────────────────────────────────────────────
create table public.service_catalog (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.facilities(id) on delete cascade,
  code            text not null,
  display         text not null,
  category        text not null
                  check (category in ('consultation', 'lab', 'pharmacy', 'procedure', 'other')),
  unit_price      numeric(12, 2) not null check (unit_price >= 0),
  currency        char(3) not null default 'PKR',
  active          boolean not null default true,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (organization_id, code)
);

create table public.invoices (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.facilities(id) on delete restrict,
  patient_id      uuid not null references public.patients(id) on delete restrict,
  encounter_id    uuid references public.encounters(id) on delete set null,
  appointment_id  uuid references public.appointments(id) on delete set null,
  number          text not null,
  status          text not null default 'draft'
                  check (status in ('draft', 'issued', 'partially_paid', 'paid', 'void')),
  currency        char(3) not null default 'PKR',
  subtotal        numeric(12, 2) not null default 0 check (subtotal >= 0),
  total           numeric(12, 2) not null default 0 check (total >= 0),
  amount_paid     numeric(12, 2) not null default 0 check (amount_paid >= 0),
  issued_at       timestamptz,
  voided_at       timestamptz,
  void_reason     text,
  created_by      uuid,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (organization_id, number),
  check (amount_paid <= total)
);

create table public.invoice_lines (
  id          uuid primary key default gen_random_uuid(),
  invoice_id  uuid not null references public.invoices(id) on delete cascade,
  service_id  uuid references public.service_catalog(id) on delete set null,
  description text not null,
  quantity    numeric(10, 2) not null check (quantity > 0),
  unit_price  numeric(12, 2) not null check (unit_price >= 0),
  amount      numeric(12, 2) not null check (amount >= 0),
  created_at  timestamptz not null default now()
);

create table public.payments (
  id              uuid primary key default gen_random_uuid(),
  invoice_id      uuid not null references public.invoices(id) on delete restrict,
  organization_id uuid not null references public.facilities(id) on delete restrict,
  amount          numeric(12, 2) not null check (amount > 0),
  method          text not null
                  check (method in ('cash', 'card', 'bank_transfer', 'wallet', 'other')),
  reference       text,
  received_by     uuid not null,
  received_at     timestamptz not null default now()
);

create index invoices_org_status_idx on public.invoices (organization_id, status, created_at desc);
create index invoices_patient_idx on public.invoices (patient_id, created_at desc);
create index invoice_lines_invoice_idx on public.invoice_lines (invoice_id);
create index payments_invoice_idx on public.payments (invoice_id);
create index service_catalog_org_idx on public.service_catalog (organization_id, active);

-- ── RLS: read-only by policy, writes only through the RPCs ──────────────────
alter table public.service_catalog enable row level security;
alter table public.invoices enable row level security;
alter table public.invoice_lines enable row level security;
alter table public.payments enable row level security;

create policy p_service_catalog_select on public.service_catalog
  for select to authenticated
  using (
    (select authz.is_active((select auth.uid())))
    and (
      (select authz.has_facility_access(service_catalog.organization_id))
      or (select authz.has_permission('billing.manage', service_catalog.organization_id))
    )
  );

create policy p_invoices_select on public.invoices
  for select to authenticated
  using (
    (select authz.is_active((select auth.uid())))
    and (
      (select authz.is_patient_self(invoices.patient_id))
      or (select authz.has_permission('billing.manage', invoices.organization_id))
      or (select authz.has_facility_access(invoices.organization_id))
    )
  );

create policy p_invoice_lines_select on public.invoice_lines
  for select to authenticated
  using (
    (select authz.is_active((select auth.uid())))
    and exists (
      select 1 from public.invoices i
      where i.id = invoice_lines.invoice_id
        and (
          (select authz.is_patient_self(i.patient_id))
          or (select authz.has_permission('billing.manage', i.organization_id))
          or (select authz.has_facility_access(i.organization_id))
        )
    )
  );

create policy p_payments_select on public.payments
  for select to authenticated
  using (
    (select authz.is_active((select auth.uid())))
    and (
      (select authz.has_permission('billing.manage', payments.organization_id))
      or (select authz.has_facility_access(payments.organization_id))
    )
  );

-- ── helpers ─────────────────────────────────────────────────────────────────
-- Totals are derived from the lines, never typed by a caller.
create or replace function authz.recompute_invoice_totals(p_invoice_id uuid)
returns public.invoices
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_invoice public.invoices;
  v_subtotal numeric(12, 2);
begin
  select coalesce(sum(amount), 0) into v_subtotal
  from public.invoice_lines where invoice_id = p_invoice_id;

  update public.invoices
  set subtotal = v_subtotal,
      total = v_subtotal,
      updated_at = now()
  where id = p_invoice_id
  returning * into v_invoice;

  return v_invoice;
end
$fn$;

create or replace function authz.invoice_status_for(p_invoice public.invoices)
returns text
language sql
immutable
as $fn$
  select case
    when p_invoice.status = 'void'        then 'void'
    when p_invoice.status = 'draft'       then 'draft'
    when p_invoice.amount_paid >= p_invoice.total and p_invoice.total > 0 then 'paid'
    when p_invoice.amount_paid > 0        then 'partially_paid'
    else 'issued'
  end
$fn$;

-- ── api_create_invoice ──────────────────────────────────────────────────────
create or replace function public.api_create_invoice(
  p_patient_id uuid,
  p_organization_id uuid,
  p_encounter_id uuid default null,
  p_appointment_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_uid uuid;
  v_invoice public.invoices;
  v_number text;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (select authz.is_active(v_uid)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;
  if p_patient_id is null or p_organization_id is null then
    raise exception 'invalid_arguments' using errcode = 'P0001';
  end if;
  if not (select authz.has_permission('billing.manage', p_organization_id)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  v_number := 'INV-' || to_char(now(), 'YYYYMMDD') || '-'
              || lpad(nextval('public.invoice_number_seq')::text, 5, '0');

  insert into public.invoices (organization_id, patient_id, encounter_id, appointment_id, number, created_by)
  values (p_organization_id, p_patient_id, p_encounter_id, p_appointment_id, v_number, v_uid)
  returning * into v_invoice;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(p_organization_id)), 'invoices', v_invoice.id,
          'INSERT', jsonb_build_object('op', 'create_invoice', 'number', v_number,
                                       'patient_id', p_patient_id, 'total', 0));

  return jsonb_build_object(
    'id', v_invoice.id, 'number', v_invoice.number, 'status', v_invoice.status,
    'patient_id', v_invoice.patient_id, 'organization_id', v_invoice.organization_id,
    'total', v_invoice.total, 'amount_paid', v_invoice.amount_paid,
    'currency', v_invoice.currency);
end
$fn$;

-- ── api_add_invoice_line ────────────────────────────────────────────────────
create or replace function public.api_add_invoice_line(
  p_invoice_id uuid,
  p_quantity numeric,
  p_service_id uuid default null,
  p_description text default null,
  p_unit_price numeric default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_uid uuid;
  v_invoice public.invoices;
  v_service public.service_catalog;
  v_description text;
  v_price numeric(12, 2);
  v_line public.invoice_lines;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_invoice from public.invoices where id = p_invoice_id;
  if v_invoice.id is null then
    raise exception 'invoice_not_found' using errcode = 'P0001';
  end if;
  if not (select authz.has_permission('billing.manage', v_invoice.organization_id)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;
  -- Issued invoices are append-only history: corrections go through void + reissue.
  if v_invoice.status <> 'draft' then
    return jsonb_build_object('added', false, 'reason', 'not_draft', 'status', v_invoice.status);
  end if;

  if p_service_id is not null then
    select * into v_service from public.service_catalog
    where id = p_service_id and organization_id = v_invoice.organization_id;
    if v_service.id is null then
      raise exception 'service_not_found' using errcode = 'P0001';
    end if;
  end if;

  v_description := coalesce(p_description, v_service.display);
  v_price := coalesce(p_unit_price, v_service.unit_price);
  if v_description is null or v_price is null then
    raise exception 'invalid_arguments' using errcode = 'P0001';
  end if;

  insert into public.invoice_lines (invoice_id, service_id, description, quantity, unit_price, amount)
  values (p_invoice_id, p_service_id, v_description, p_quantity, v_price,
          round(p_quantity * v_price, 2))
  returning * into v_line;

  v_invoice := authz.recompute_invoice_totals(p_invoice_id);

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(v_invoice.organization_id)), 'invoice_lines', v_line.id,
          'INSERT', jsonb_build_object('op', 'add_invoice_line', 'invoice_id', p_invoice_id,
                                       'description', v_description, 'amount', v_line.amount));

  return jsonb_build_object('added', true, 'id', v_line.id, 'amount', v_line.amount,
                            'subtotal', v_invoice.subtotal, 'total', v_invoice.total);
end
$fn$;

-- ── api_issue_invoice ───────────────────────────────────────────────────────
create or replace function public.api_issue_invoice(p_invoice_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_uid uuid;
  v_invoice public.invoices;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_invoice from public.invoices where id = p_invoice_id;
  if v_invoice.id is null then
    raise exception 'invoice_not_found' using errcode = 'P0001';
  end if;
  if not (select authz.has_permission('billing.manage', v_invoice.organization_id)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;
  if v_invoice.status <> 'draft' then
    return jsonb_build_object('issued', false, 'reason', 'not_draft', 'status', v_invoice.status);
  end if;
  if v_invoice.total <= 0 then
    return jsonb_build_object('issued', false, 'reason', 'empty_invoice');
  end if;

  update public.invoices
  set status = 'issued', issued_at = now(), updated_at = now()
  where id = p_invoice_id
  returning * into v_invoice;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(v_invoice.organization_id)), 'invoices', v_invoice.id,
          'UPDATE', jsonb_build_object('op', 'issue_invoice', 'number', v_invoice.number,
                                       'total', v_invoice.total));

  return jsonb_build_object('issued', true, 'id', v_invoice.id, 'status', v_invoice.status,
                            'total', v_invoice.total);
end
$fn$;

-- ── api_void_invoice ────────────────────────────────────────────────────────
create or replace function public.api_void_invoice(p_invoice_id uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_uid uuid;
  v_invoice public.invoices;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_invoice from public.invoices where id = p_invoice_id;
  if v_invoice.id is null then
    raise exception 'invoice_not_found' using errcode = 'P0001';
  end if;
  if not (select authz.has_permission('billing.manage', v_invoice.organization_id)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;
  if v_invoice.status = 'void' then
    return jsonb_build_object('voided', false, 'reason', 'already_void');
  end if;
  if v_invoice.amount_paid > 0 then
    return jsonb_build_object('voided', false, 'reason', 'has_payments');
  end if;
  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'reason_required' using errcode = 'P0001';
  end if;

  update public.invoices
  set status = 'void', voided_at = now(), void_reason = btrim(p_reason), updated_at = now()
  where id = p_invoice_id
  returning * into v_invoice;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(v_invoice.organization_id)), 'invoices', v_invoice.id,
          'UPDATE', jsonb_build_object('op', 'void_invoice', 'reason', v_invoice.void_reason));

  return jsonb_build_object('voided', true, 'id', v_invoice.id, 'status', v_invoice.status);
end
$fn$;

-- ── api_record_payment ──────────────────────────────────────────────────────
create or replace function public.api_record_payment(
  p_invoice_id uuid,
  p_amount numeric,
  p_method text,
  p_reference text default null
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_uid uuid;
  v_invoice public.invoices;
  v_payment public.payments;
  v_outstanding numeric(12, 2);
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_invoice from public.invoices where id = p_invoice_id for update;
  if v_invoice.id is null then
    raise exception 'invoice_not_found' using errcode = 'P0001';
  end if;
  if not (select authz.has_permission('billing.manage', v_invoice.organization_id)) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;
  if v_invoice.status in ('draft', 'void') then
    return jsonb_build_object('recorded', false, 'reason', 'invoice_not_payable', 'status', v_invoice.status);
  end if;
  if p_amount is null or p_amount <= 0 then
    raise exception 'invalid_amount' using errcode = 'P0001';
  end if;

  v_outstanding := v_invoice.total - v_invoice.amount_paid;
  if p_amount > v_outstanding then
    return jsonb_build_object('recorded', false, 'reason', 'exceeds_outstanding',
                              'outstanding', v_outstanding);
  end if;

  insert into public.payments (invoice_id, organization_id, amount, method, reference, received_by)
  values (p_invoice_id, v_invoice.organization_id, p_amount, p_method, p_reference, v_uid)
  returning * into v_payment;

  update public.invoices
  set amount_paid = amount_paid + p_amount, updated_at = now()
  where id = p_invoice_id
  returning * into v_invoice;

  update public.invoices
  set status = authz.invoice_status_for(v_invoice), updated_at = now()
  where id = p_invoice_id
  returning * into v_invoice;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(v_invoice.organization_id)), 'payments', v_payment.id,
          'INSERT', jsonb_build_object('op', 'record_payment', 'invoice_id', p_invoice_id,
                                       'amount', p_amount, 'method', p_method,
                                       'status', v_invoice.status));

  return jsonb_build_object('recorded', true, 'id', v_payment.id, 'invoice_id', p_invoice_id,
                            'amount', p_amount, 'amount_paid', v_invoice.amount_paid,
                            'outstanding', v_invoice.total - v_invoice.amount_paid,
                            'status', v_invoice.status);
end
$fn$;

-- ── reads ───────────────────────────────────────────────────────────────────
create or replace function public.api_list_invoices(
  p_organization_id uuid,
  p_status text default null,
  p_limit integer default 50
)
returns jsonb
language plpgsql
security definer
-- audited read: writes an audit row, so it cannot be STABLE
set search_path to ''
as $fn$
declare
  v_uid uuid;
  v_rows jsonb;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  -- Facility staff only: a patient may read their OWN invoice, but the org-wide
  -- list is a desk view and must not leak other patients' bills.
  if not (
    (select authz.has_permission('billing.manage', p_organization_id))
    or (select authz.has_facility_access(p_organization_id))
  ) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', i.id, 'number', i.number, 'status', i.status,
           'patient_id', i.patient_id, 'patient_label', p.given_name || ' ' || p.family_name,
           'total', i.total, 'amount_paid', i.amount_paid, 'currency', i.currency,
           'created_at', i.created_at, 'issued_at', i.issued_at
         ) order by i.created_at desc), '[]'::jsonb)
  into v_rows
  from (
    select * from public.invoices
    where organization_id = p_organization_id
      and (p_status is null or status = p_status)
    order by created_at desc
    limit least(coalesce(p_limit, 50), 200)
  ) i
  join public.patients p on p.id = i.patient_id;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(p_organization_id)), 'invoices', null,
          'READ', jsonb_build_object('op', 'list_invoices', 'organization_id', p_organization_id));

  return v_rows;
end
$fn$;

create or replace function public.api_get_invoice(p_invoice_id uuid)
returns jsonb
language plpgsql
security definer
-- audited read: writes an audit row, so it cannot be STABLE
set search_path to ''
as $fn$
declare
  v_uid uuid;
  v_invoice public.invoices;
  v_lines jsonb;
  v_payments jsonb;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;

  select * into v_invoice from public.invoices where id = p_invoice_id;
  if v_invoice.id is null then
    raise exception 'invoice_not_found' using errcode = 'P0001';
  end if;
  if not (
    (select authz.has_permission('billing.manage', v_invoice.organization_id))
    or (select authz.has_facility_access(v_invoice.organization_id))
    or (select authz.is_patient_self(v_invoice.patient_id))
  ) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', l.id, 'description', l.description, 'quantity', l.quantity,
           'unit_price', l.unit_price, 'amount', l.amount, 'service_id', l.service_id
         ) order by l.created_at), '[]'::jsonb)
  into v_lines
  from public.invoice_lines l where l.invoice_id = p_invoice_id;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', pay.id, 'amount', pay.amount, 'method', pay.method,
           'reference', pay.reference, 'received_at', pay.received_at
         ) order by pay.received_at), '[]'::jsonb)
  into v_payments
  from public.payments pay where pay.invoice_id = p_invoice_id;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(v_invoice.organization_id)), 'invoices', p_invoice_id,
          'READ', jsonb_build_object('op', 'get_invoice'));

  return jsonb_build_object(
    'id', v_invoice.id, 'number', v_invoice.number, 'status', v_invoice.status,
    'patient_id', v_invoice.patient_id, 'organization_id', v_invoice.organization_id,
    'encounter_id', v_invoice.encounter_id, 'appointment_id', v_invoice.appointment_id,
    'currency', v_invoice.currency, 'subtotal', v_invoice.subtotal, 'total', v_invoice.total,
    'amount_paid', v_invoice.amount_paid, 'outstanding', v_invoice.total - v_invoice.amount_paid,
    'issued_at', v_invoice.issued_at, 'voided_at', v_invoice.voided_at,
    'void_reason', v_invoice.void_reason,
    'lines', v_lines, 'payments', v_payments);
end
$fn$;

create or replace function public.api_list_service_catalog(p_organization_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path to ''
as $fn$
declare
  v_uid uuid;
  v_rows jsonb;
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (
    (select authz.has_permission('billing.manage', p_organization_id))
    or (select authz.has_facility_access(p_organization_id))
  ) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'code', c.code, 'display', c.display, 'category', c.category,
           'unit_price', c.unit_price, 'currency', c.currency
         ) order by c.category, c.display), '[]'::jsonb)
  into v_rows
  from public.service_catalog c
  where c.organization_id = p_organization_id and c.active;

  return v_rows;
end
$fn$;

-- ── grants ──────────────────────────────────────────────────────────────────
grant execute on function public.api_create_invoice(uuid, uuid, uuid, uuid) to authenticated;
grant execute on function public.api_add_invoice_line(uuid, numeric, uuid, text, numeric) to authenticated;
grant execute on function public.api_issue_invoice(uuid) to authenticated;
grant execute on function public.api_void_invoice(uuid, text) to authenticated;
grant execute on function public.api_record_payment(uuid, numeric, text, text) to authenticated;
grant execute on function public.api_list_invoices(uuid, text, integer) to authenticated;
grant execute on function public.api_get_invoice(uuid) to authenticated;
grant execute on function public.api_list_service_catalog(uuid) to authenticated;
