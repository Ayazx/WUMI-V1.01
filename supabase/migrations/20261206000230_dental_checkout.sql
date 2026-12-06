-- Retain one stage line per linked treatment and allow many stages per invoice.
ALTER TABLE public.dental_stages DROP CONSTRAINT dental_stages_invoice_id_key;
CREATE INDEX dental_stages_invoice_idx ON public.dental_stages(invoice_id) WHERE invoice_id IS NOT NULL;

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
  v_appointment_id uuid := p_appointment_id;
  v_dental boolean;
  v_candidates uuid[];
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

  -- A dental visit reuses the same non-void invoice whether the cashier starts
  -- from the waiting room or from the treatment-stage queue.
  IF p_encounter_id IS NOT NULL THEN
    SELECT COALESCE(v_appointment_id, e.appointment_id) INTO v_appointment_id
    FROM public.encounters e WHERE e.id = p_encounter_id
      AND e.organization_id = p_organization_id AND e.patient_id = p_patient_id
      AND (p_appointment_id IS NULL OR e.appointment_id IS NULL OR e.appointment_id = p_appointment_id);
    IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  END IF;
  IF v_appointment_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.appointments a WHERE a.id = v_appointment_id
      AND a.organization_id = p_organization_id AND a.patient_id = p_patient_id
  ) THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.dental_reservations r WHERE r.id = v_appointment_id
  ) OR EXISTS (
    SELECT 1 FROM public.dental_stages s
    JOIN public.encounters e ON e.id = s.completion_encounter_id
    WHERE s.organization_id = p_organization_id AND s.patient_id = p_patient_id
      AND (e.id = p_encounter_id OR e.appointment_id = v_appointment_id)
  ) INTO v_dental;

  IF v_dental THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(
      'dental-checkout:' || p_organization_id || ':' || COALESCE(v_appointment_id,p_encounter_id), 0));
    SELECT array_agg(i.id ORDER BY i.created_at,i.id) INTO v_candidates
    FROM public.invoices i
    LEFT JOIN public.encounters e ON e.id = i.encounter_id
    WHERE i.organization_id = p_organization_id AND i.patient_id = p_patient_id AND i.status <> 'void'
      AND (i.appointment_id = v_appointment_id OR e.appointment_id = v_appointment_id
           OR i.encounter_id = p_encounter_id);
    IF cardinality(v_candidates) > 1 THEN
      RAISE EXCEPTION 'dental_checkout_reconciliation_required' USING ERRCODE = 'P0001';
    ELSIF cardinality(v_candidates) = 1 THEN
      SELECT * INTO v_invoice FROM public.invoices WHERE id = v_candidates[1] FOR UPDATE;
      -- A concurrent void may have committed while the invoice was being locked.
      IF v_invoice.status <> 'void' THEN
        RETURN jsonb_build_object(
          'id', v_invoice.id, 'number', v_invoice.number, 'status', v_invoice.status,
          'patient_id', v_invoice.patient_id, 'organization_id', v_invoice.organization_id,
          'total', v_invoice.total, 'amount_paid', v_invoice.amount_paid, 'currency', v_invoice.currency);
      END IF;
    END IF;
  END IF;

  v_number := 'INV-' || to_char(now(), 'YYYYMMDD') || '-'
              || lpad(nextval('public.invoice_number_seq')::text, 5, '0');

  insert into public.invoices (organization_id, patient_id, encounter_id, appointment_id, number, created_by)
  values (p_organization_id, p_patient_id, p_encounter_id, CASE WHEN v_dental THEN v_appointment_id ELSE p_appointment_id END, v_number, v_uid)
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


CREATE OR REPLACE FUNCTION public.api_bill_dental_stage(p_organization_id uuid, p_stage_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_stage public.dental_stages;
  v_invoice_id uuid;
  v_line_id uuid;
  v_invoice_status text;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('billing.manage',p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_stage FROM public.dental_stages
    WHERE id = p_stage_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_stage.completed_at IS NULL THEN
    RAISE EXCEPTION 'stage_not_completed' USING ERRCODE = 'P0001';
  END IF;
  IF v_stage.invoice_id IS NOT NULL THEN
    SELECT status INTO v_invoice_status FROM public.invoices WHERE id = v_stage.invoice_id;
    IF v_invoice_status <> 'void' THEN
      RETURN jsonb_build_object('ok',true,'invoice_id',v_stage.invoice_id,'invoice_line_id',v_stage.invoice_line_id);
    END IF;
  END IF;
  v_invoice_id := (public.api_create_invoice(
    v_stage.patient_id, p_organization_id, v_stage.completion_encounter_id, NULL
  ) ->> 'id')::uuid;
  SELECT status INTO v_invoice_status FROM public.invoices WHERE id = v_invoice_id FOR UPDATE;
  IF v_invoice_status IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'dental_checkout_requires_draft' USING ERRCODE = 'P0001';
  END IF;

  v_line_id := (public.api_add_invoice_line(
    v_invoice_id, 1, v_stage.service_id, v_stage.service_label, v_stage.price
  ) ->> 'id')::uuid;
  IF v_line_id IS NULL THEN
    RAISE EXCEPTION 'charge_failed' USING ERRCODE = 'P0001';
  END IF;
  UPDATE public.dental_stages SET invoice_id = v_invoice_id, invoice_line_id = v_line_id WHERE id = p_stage_id;
  IF v_stage.invoice_id IS NOT NULL THEN
    INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
    VALUES (auth.uid(),authz.current_role_at(p_organization_id),'dental_stages',p_stage_id,'UPDATE',
      jsonb_build_object('op','reissue_dental_stage_charge','organization_id',p_organization_id,
        'previous_invoice_id',v_stage.invoice_id,'replacement_invoice_id',v_invoice_id));
  END IF;
  RETURN jsonb_build_object('ok',true,'invoice_id',v_invoice_id,'invoice_line_id',v_line_id);
END;
$$;


CREATE OR REPLACE FUNCTION public.api_void_invoice(
  p_invoice_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $fn$
DECLARE
  v_uid     uuid;
  v_invoice public.invoices;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_invoice FROM public.invoices WHERE id = p_invoice_id;
  IF v_invoice.id IS NOT NULL AND (SELECT authz.has_permission('billing.manage', v_invoice.organization_id)) THEN
    SELECT * INTO v_invoice FROM public.invoices WHERE id = p_invoice_id FOR UPDATE;
  END IF;
  IF v_invoice.id IS NULL
     OR NOT (SELECT authz.has_permission('billing.manage', v_invoice.organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_invoice.status = 'void' THEN
    RETURN jsonb_build_object('voided', false, 'reason', 'already_void');
  END IF;
  IF v_invoice.amount_paid > 0 THEN
    RETURN jsonb_build_object('voided', false, 'reason', 'has_payments');
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.invoices
     SET status = 'void', voided_at = now(), void_reason = btrim(p_reason), updated_at = now()
   WHERE id = p_invoice_id
  RETURNING * INTO v_invoice;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(v_invoice.organization_id)), 'invoices', v_invoice.id,
          'UPDATE', jsonb_build_object('op', 'void_invoice', 'reason', v_invoice.void_reason));

  RETURN jsonb_build_object('voided', true, 'id', v_invoice.id, 'status', v_invoice.status);
END;
$fn$;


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
  -- Verify status again once concurrent posting/voiding has finished.
  select * into v_invoice from public.invoices where id = p_invoice_id for update;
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

-- Keep voided invoices in the ledger while making the stage eligible for an
-- explicit reissue through the same audited checkout operation.
CREATE OR REPLACE FUNCTION public.api_list_dental_billable_stages(p_organization_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_rows jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE OR p_organization_id IS NULL
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('billing.manage',p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_inbox', 600, 3600);
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', s.id, 'patient_id', s.patient_id, 'patient_name', btrim(concat_ws(' ',p.given_name,p.family_name)),
    'service_label', s.service_label, 'price', s.price, 'currency', s.currency,
    'completed_at', s.completed_at, 'invoice_id', s.current_invoice_id, 'invoice_voided', s.invoice_voided
  ) ORDER BY s.current_invoice_id IS NOT NULL,s.completed_at DESC,s.id), '[]'::jsonb)
  INTO v_rows FROM (
    SELECT ds.*, CASE WHEN i.status <> 'void' THEN i.id END AS current_invoice_id,
      COALESCE(i.status = 'void', false) AS invoice_voided
    FROM public.dental_stages ds LEFT JOIN public.invoices i ON i.id = ds.invoice_id
    WHERE ds.organization_id = p_organization_id AND ds.completed_at IS NOT NULL
    ORDER BY (i.id IS NOT NULL AND i.status <> 'void'), ds.completed_at DESC,ds.id LIMIT 100
  ) s JOIN public.patients p ON p.id = s.patient_id;
  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, action, new_data)
  VALUES(auth.uid(),authz.current_role_at(p_organization_id),'dental_stages','READ',
    jsonb_build_object('op','list_dental_billable_stages','organization_id',p_organization_id));
  RETURN jsonb_build_object('ok',true,'stages',v_rows);
END;
$$;

CREATE FUNCTION public.api_dental_daily_billing(p_organization_id uuid, p_day date)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_zone text;
  v_start timestamptz;
  v_end timestamptz;
  v_procedures jsonb;
  v_collections jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('billing.manage',p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_inbox', 600, 3600);
  IF p_day IS NULL OR NOT isfinite(p_day) OR p_day < DATE '2000-01-01' OR p_day > DATE '2200-01-01' THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  v_zone := authz.facility_zone(p_organization_id);
  v_start := p_day::timestamp AT TIME ZONE v_zone;
  v_end := (p_day + 1)::timestamp AT TIME ZONE v_zone;

  SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q.dentist,q.procedure), '[]'::jsonb)
    INTO v_procedures FROM (
    SELECT COALESCE(NULLIF(btrim(concat_ws(' ',pr.given_name,pr.family_name)),''),'Unlabelled practitioner') AS dentist,
      ds.completed_by AS practitioner_key, ds.service_label AS procedure, COUNT(*) AS treatments, SUM(il.amount) AS issued_amount
    FROM public.dental_stages ds JOIN public.invoices i ON i.id = ds.invoice_id
    JOIN public.invoice_lines il ON il.id = ds.invoice_line_id AND il.invoice_id = i.id
    LEFT JOIN public.practitioners pr ON pr.user_id = ds.completed_by
    WHERE ds.organization_id = p_organization_id AND i.organization_id = p_organization_id
      AND i.status IN ('issued','partially_paid','paid') AND i.issued_at >= v_start AND i.issued_at < v_end
    GROUP BY 1,2,3
  ) q;

  SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q.method), '[]'::jsonb)
    INTO v_collections FROM (
    SELECT p.method, COUNT(*) AS payments, SUM(p.amount) AS collected_amount
    FROM public.payments p WHERE p.organization_id = p_organization_id
      AND p.received_at >= v_start AND p.received_at < v_end
      AND EXISTS (SELECT 1 FROM public.dental_stages ds
        WHERE ds.organization_id = p_organization_id AND ds.invoice_id = p.invoice_id)
    GROUP BY p.method
  ) q;

  RETURN jsonb_build_object('ok',true,'date',p_day,'timezone',v_zone,'procedures',v_procedures,'collections',v_collections);
END;
$$;
REVOKE ALL ON FUNCTION public.api_dental_daily_billing(uuid,date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_dental_daily_billing(uuid,date) TO authenticated;
