-- Matrix D124: a negative unit price or a zero quantity on a draft invoice line hit the table CHECK
-- constraints and the desk saw request_failed. Name the refusal before the insert.
CREATE OR REPLACE FUNCTION public.api_add_invoice_line(p_invoice_id uuid, p_quantity numeric, p_service_id uuid DEFAULT NULL::uuid, p_description text DEFAULT NULL::text, p_unit_price numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  -- Verify status again once concurrent posting/voiding has finished.
  select * into v_invoice from public.invoices where id = p_invoice_id for update;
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
  -- Matrix D124: these reached the table CHECKs and came back as a bare request_failed.
  if p_quantity is null or p_quantity <= 0 or p_quantity = 'Infinity'::numeric or p_quantity = 'NaN'::numeric then
    raise exception 'invalid_quantity' using errcode = 'P0001';
  end if;
  if v_price < 0 or v_price = 'Infinity'::numeric or v_price = 'NaN'::numeric then
    raise exception 'invalid_amount' using errcode = 'P0001';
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
$function$;
