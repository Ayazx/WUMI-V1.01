-- Receipts and invoices name the patient. Billing staff already see that name in api_list_invoices, but
-- the receipt read it from api_get_patient_record, which a Private-posture patient's consent rules refuse
-- once the visit closes, so the printed receipt showed "—" under a not_authorized banner.
-- This adds the same patient_label (and the app ID) to api_get_invoice; nothing else changes.
create or replace function public.api_get_invoice(p_invoice_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid      uuid;
  v_invoice  public.invoices;
  v_lines    jsonb;
  v_payments jsonb;
  v_patient  public.patients;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  SELECT * INTO v_invoice FROM public.invoices WHERE id = p_invoice_id;
  IF v_invoice.id IS NULL OR NOT (
    (SELECT authz.has_permission('billing.manage', v_invoice.organization_id))
    OR (SELECT authz.has_facility_access(v_invoice.organization_id))
    OR (SELECT authz.is_patient_self(v_invoice.patient_id))
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', l.id, 'description', l.description, 'quantity', l.quantity,
           'unit_price', l.unit_price, 'amount', l.amount, 'service_id', l.service_id
         ) ORDER BY l.created_at), '[]'::jsonb)
    INTO v_lines
    FROM public.invoice_lines l WHERE l.invoice_id = p_invoice_id;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', pay.id, 'amount', pay.amount, 'method', pay.method,
           'reference', pay.reference, 'received_at', pay.received_at
         ) ORDER BY pay.received_at), '[]'::jsonb)
    INTO v_payments
    FROM public.payments pay WHERE pay.invoice_id = p_invoice_id;

  SELECT * INTO v_patient FROM public.patients WHERE id = v_invoice.patient_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(v_invoice.organization_id)), 'invoices', p_invoice_id,
          'READ', jsonb_build_object('op', 'get_invoice'));

  RETURN jsonb_build_object(
    'id', v_invoice.id, 'number', v_invoice.number, 'status', v_invoice.status,
    'patient_id', v_invoice.patient_id, 'organization_id', v_invoice.organization_id,
    'patient_label', nullif(trim(concat_ws(' ', v_patient.given_name, v_patient.family_name)), ''),
    'patient_app_id', v_patient.app_id,
    'encounter_id', v_invoice.encounter_id, 'appointment_id', v_invoice.appointment_id,
    'currency', v_invoice.currency, 'subtotal', v_invoice.subtotal, 'total', v_invoice.total,
    'amount_paid', v_invoice.amount_paid, 'outstanding', v_invoice.total - v_invoice.amount_paid,
    'issued_at', v_invoice.issued_at, 'voided_at', v_invoice.voided_at,
    'void_reason', v_invoice.void_reason,
    'lines', v_lines, 'payments', v_payments);
END;
$function$;


revoke all on function public.api_get_invoice(uuid) from public, anon;
grant execute on function public.api_get_invoice(uuid) to authenticated;
