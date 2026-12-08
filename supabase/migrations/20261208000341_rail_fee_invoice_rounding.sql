-- FB-D50: the 2.5% rail fee was rounded per payment, so split payments drifted from 2.5% of the invoice by
-- up to a paisa per payment. The fee of each payment is now the change in the invoice's rounded running fee.
CREATE OR REPLACE FUNCTION authz.accrue_rail_fee(p_payment_id uuid)
 RETURNS rails_entries
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_payment public.payments;
  v_invoice public.invoices;
  v_rate    numeric(6, 5);
  v_entry   public.rails_entries;
  v_prior_exact numeric := 0;
  v_prior_fee   numeric := 0;
begin
  select * into v_payment from public.payments where id = p_payment_id;
  if v_payment.id is null then
    raise exception 'payment_not_found' using errcode = 'P0001';
  end if;

  select * into v_invoice from public.invoices where id = v_payment.invoice_id;

  select rate into v_rate from public.rail_rates
  where organization_id = v_payment.organization_id;
  v_rate := coalesce(v_rate, 0.025);

  -- Round the invoice's running fee, not each payment's (FB-D50): 4,501 + 4,499 on a 9,000 invoice
  -- accrued 112.53 + 112.48 = 225.01 instead of 225.00. Each entry is the change in the rounded total.
  if v_payment.invoice_id is not null then
    perform 1 from public.invoices where id = v_payment.invoice_id for update;
    select coalesce(sum(e.base_amount * e.rate), 0), coalesce(sum(e.fee_amount), 0)
      into v_prior_exact, v_prior_fee
    from public.rails_entries e
    where e.invoice_id = v_payment.invoice_id and e.kind = 'rail_fee' and e.payment_id <> v_payment.id;
  end if;

  insert into public.rails_entries
    (organization_id, payment_id, invoice_id, kind, source, base_amount, rate, fee_amount, currency)
  values
    (v_payment.organization_id, v_payment.id, v_payment.invoice_id, 'rail_fee', 'payment',
     v_payment.amount, v_rate, round(v_prior_exact + v_payment.amount * v_rate, 2) - v_prior_fee, v_invoice.currency)
  on conflict (payment_id, kind) do nothing
  returning * into v_entry;

  return v_entry;
end
$function$;
