-- 20261111000134_payment_idempotency.sql
--
-- G-32. `api_record_payment` was safe against a concurrent over-payment (the
-- invoice row is locked and the outstanding is checked) but not against the same
-- payment being submitted twice: a retried request, a double-tapped button, or a
-- provider callback replaying would each insert a second row and each accrue a
-- second rails take. Money cannot be corrected by editing rows (they are
-- append-only), so the fix has to be at the door.
--
-- Shape:
--   payments.idempotency_key        client-supplied, unique per organization
--   api_record_payment(..., key)    replay returns the original result, no writes
--
-- Deliberate limits, stated rather than hidden:
--   * The key is optional. A caller that supplies none keeps today's behaviour
--     (at-most-once is the caller's problem), which is why the workstation and the
--     app must start sending one. Tracked as G-78.
--   * Idempotency is scoped per organization, not per invoice: the same key on a
--     different invoice is a different intent and is allowed. Reusing a key with
--     different arguments is a defect and is reported, not silently merged.
--   * This is not a settlement model. There is no payment provider in Wumi yet, so
--     no provider callback semantics are invented here (see G-11).

alter table public.payments
  add column if not exists idempotency_key text
    check (idempotency_key is null or length(idempotency_key) between 8 and 128);

create unique index if not exists payments_org_idempotency_uq
  on public.payments (organization_id, idempotency_key)
  where idempotency_key is not null;

create or replace function public.api_record_payment(
  p_invoice_id uuid,
  p_amount numeric,
  p_method text,
  p_reference text default null,
  p_idempotency_key text default null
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
  v_existing public.payments;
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

  -- Replay: same key, same organization. The original result is returned and
  -- nothing is written — no second payment, no second rail fee, no second audit row.
  if p_idempotency_key is not null then
    select * into v_existing
    from public.payments
    where organization_id = v_invoice.organization_id
      and idempotency_key = p_idempotency_key;

    if v_existing.id is not null then
      if v_existing.invoice_id <> p_invoice_id or v_existing.amount <> p_amount then
        raise exception 'idempotency_key_reused' using errcode = 'P0001';
      end if;
      return jsonb_build_object(
        'recorded', true, 'replayed', true,
        'id', v_existing.id, 'invoice_id', v_existing.invoice_id,
        'amount', v_existing.amount,
        'amount_paid', v_invoice.amount_paid,
        'outstanding', v_invoice.total - v_invoice.amount_paid,
        'status', v_invoice.status);
    end if;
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

  insert into public.payments (invoice_id, organization_id, amount, method, reference, received_by, idempotency_key)
  values (p_invoice_id, v_invoice.organization_id, p_amount, p_method, p_reference, v_uid, p_idempotency_key)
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
                                       'rail_fee', v_rail.fee_amount,
                                       'idempotency_key', p_idempotency_key));

  return jsonb_build_object('recorded', true, 'replayed', false,
                            'id', v_payment.id, 'invoice_id', p_invoice_id,
                            'amount', p_amount, 'amount_paid', v_invoice.amount_paid,
                            'outstanding', v_invoice.total - v_invoice.amount_paid,
                            'status', v_invoice.status,
                            'rail_fee', v_rail.fee_amount);
end
$fn$;

-- The 4-argument signature is replaced by the 5-argument one with a default; leaving
-- both would make every existing 4-argument call ambiguous.
drop function if exists public.api_record_payment(uuid, numeric, text, text);

revoke all on function public.api_record_payment(uuid, numeric, text, text, text) from public, anon;
grant execute on function public.api_record_payment(uuid, numeric, text, text, text) to authenticated;
