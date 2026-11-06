-- 20261106000132_rails_ledger.sql
--
-- Engine 2 — the rails take. The deck's second revenue line is 2.5% of what flows
-- through Wumi (lab orders, pharmacy fulfilment, payments, claims). Engine 1 now
-- moves money, so the take can be accrued rather than asserted.
--
-- Scope of this slice: accrue on COLLECTED money (every `payments` row), which is the
-- only flow the platform is currently the system of record for. Lab and pharmacy
-- volumes join the same ledger when those orders become chargeable — the entry shape
-- already carries `source` so no schema change is needed then.
--
-- Append-only by construction: no INSERT/UPDATE/DELETE policies, writes only from the
-- recording RPC, and once an entry exists it is never edited or deleted — a reversal
-- is a new negative entry (`kind = 'rail_fee_reversal'`), never an update.

-- ── rate configuration ──────────────────────────────────────────────────────
-- Wumi's take is a commercial term per facility, so it lives in data, not in code.
create table public.rail_rates (
  organization_id uuid primary key references public.facilities(id) on delete cascade,
  rate            numeric(6, 5) not null default 0.025
                  check (rate >= 0 and rate <= 0.25),
  note            text,
  updated_at      timestamptz not null default now()
);

-- ── the ledger ──────────────────────────────────────────────────────────────
create table public.rails_entries (
  id              uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.facilities(id) on delete restrict,
  payment_id      uuid references public.payments(id) on delete restrict,
  invoice_id      uuid references public.invoices(id) on delete restrict,
  kind            text not null
                  check (kind in ('rail_fee', 'lab_fee', 'pharmacy_fee', 'rail_fee_reversal')),
  source          text not null default 'payment'
                  check (source in ('payment', 'lab_order', 'dispense')),
  base_amount     numeric(12, 2) not null check (base_amount >= 0),
  rate            numeric(6, 5) not null check (rate >= 0),
  fee_amount      numeric(12, 2) not null,
  currency        char(3) not null default 'PKR',
  status          text not null default 'accrued'
                  check (status in ('accrued', 'invoiced', 'settled')),
  accrued_at      timestamptz not null default now(),
  -- one accrual per payment: a retried RPC must not double-charge the facility
  unique (payment_id, kind)
);

create index rails_entries_org_idx on public.rails_entries (organization_id, accrued_at desc);

alter table public.rail_rates enable row level security;
alter table public.rails_entries enable row level security;

create policy p_rail_rates_select on public.rail_rates
  for select to authenticated
  using (
    (select authz.is_active((select auth.uid())))
    and (
      (select authz.has_permission('billing.manage', rail_rates.organization_id))
      or (select authz.has_facility_access(rail_rates.organization_id))
    )
  );

create policy p_rails_entries_select on public.rails_entries
  for select to authenticated
  using (
    (select authz.is_active((select auth.uid())))
    and (
      (select authz.has_permission('billing.manage', rails_entries.organization_id))
      or (select authz.has_facility_access(rails_entries.organization_id))
    )
  );

-- ── accrual ─────────────────────────────────────────────────────────────────
-- Called from api_record_payment inside the same transaction, so a payment and its
-- take are written together or not at all.
create or replace function authz.accrue_rail_fee(p_payment_id uuid)
returns public.rails_entries
language plpgsql
security definer
set search_path to ''
as $fn$
declare
  v_payment public.payments;
  v_invoice public.invoices;
  v_rate    numeric(6, 5);
  v_entry   public.rails_entries;
begin
  select * into v_payment from public.payments where id = p_payment_id;
  if v_payment.id is null then
    raise exception 'payment_not_found' using errcode = 'P0001';
  end if;

  select * into v_invoice from public.invoices where id = v_payment.invoice_id;

  select rate into v_rate from public.rail_rates
  where organization_id = v_payment.organization_id;
  v_rate := coalesce(v_rate, 0.025);

  insert into public.rails_entries
    (organization_id, payment_id, invoice_id, kind, source, base_amount, rate, fee_amount, currency)
  values
    (v_payment.organization_id, v_payment.id, v_payment.invoice_id, 'rail_fee', 'payment',
     v_payment.amount, v_rate, round(v_payment.amount * v_rate, 2), v_invoice.currency)
  on conflict (payment_id, kind) do nothing
  returning * into v_entry;

  return v_entry;
end
$fn$;

-- ── reads ───────────────────────────────────────────────────────────────────
create or replace function public.api_get_rails_ledger(
  p_organization_id uuid,
  p_limit integer default 50
)
returns jsonb
language plpgsql
security definer
-- audited read: writes an audit row, so it cannot be STABLE
set search_path to ''
as $fn$
declare
  v_uid     uuid;
  v_entries jsonb;
  v_totals  jsonb;
  v_rate    numeric(6, 5);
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
           'id', e.id, 'kind', e.kind, 'source', e.source,
           'base_amount', e.base_amount, 'rate', e.rate, 'fee_amount', e.fee_amount,
           'currency', e.currency, 'status', e.status,
           'invoice_number', i.number, 'accrued_at', e.accrued_at
         ) order by e.accrued_at desc), '[]'::jsonb)
  into v_entries
  from (
    select * from public.rails_entries
    where organization_id = p_organization_id
    order by accrued_at desc
    limit least(coalesce(p_limit, 50), 500)
  ) e
  left join public.invoices i on i.id = e.invoice_id;

  select jsonb_build_object(
           'entries', count(*),
           'base', coalesce(sum(e.base_amount), 0),
           'fees', coalesce(sum(e.fee_amount), 0),
           'accrued', coalesce(sum(e.fee_amount) filter (where e.status = 'accrued'), 0),
           'settled', coalesce(sum(e.fee_amount) filter (where e.status = 'settled'), 0)
         )
  into v_totals
  from public.rails_entries e
  where e.organization_id = p_organization_id;

  select rate into v_rate from public.rail_rates where organization_id = p_organization_id;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(p_organization_id)), 'rails_entries', null,
          'READ', jsonb_build_object('op', 'get_rails_ledger',
                                     'organization_id', p_organization_id));

  return jsonb_build_object(
    'rate', coalesce(v_rate, 0.025),
    'totals', v_totals,
    'entries', v_entries);
end
$fn$;

-- ── wire the take into the one write path that moves money ──────────────────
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
  v_rail public.rails_entries;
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

  -- Engine 2: the take is accrued in the same transaction as the money.
  v_rail := authz.accrue_rail_fee(v_payment.id);

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(v_invoice.organization_id)), 'payments', v_payment.id,
          'INSERT', jsonb_build_object('op', 'record_payment', 'invoice_id', p_invoice_id,
                                       'amount', p_amount, 'method', p_method,
                                       'status', v_invoice.status,
                                       'rail_fee', v_rail.fee_amount));

  return jsonb_build_object('recorded', true, 'id', v_payment.id, 'invoice_id', p_invoice_id,
                            'amount', p_amount, 'amount_paid', v_invoice.amount_paid,
                            'outstanding', v_invoice.total - v_invoice.amount_paid,
                            'status', v_invoice.status,
                            'rail_fee', v_rail.fee_amount);
end
$fn$;

grant execute on function public.api_get_rails_ledger(uuid, integer) to authenticated;
