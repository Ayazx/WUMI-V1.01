-- FB-D47: invoice numbers came from one sequence shared by every organisation. Pearl's second invoice was
-- INV-…-00002 because the Evening Clinic had issued the first; F2's were 00004 and 00005. Each org could read
-- its competitors' billing volume off its own numbers, and no org had a contiguous series.
CREATE TABLE IF NOT EXISTS authz.invoice_number_counters (
  organization_id uuid PRIMARY KEY REFERENCES public.facilities(id) ON DELETE CASCADE,
  last_value bigint NOT NULL CHECK (last_value > 0)
);
ALTER TABLE authz.invoice_number_counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.invoice_number_counters FORCE ROW LEVEL SECURITY;
REVOKE ALL ON authz.invoice_number_counters FROM PUBLIC, anon, authenticated;

-- Existing numbers stay as issued; each org continues above its highest suffix so no number repeats.
INSERT INTO authz.invoice_number_counters (organization_id, last_value)
SELECT organization_id, max(substring(number FROM '-(\d+)$')::bigint)
FROM public.invoices WHERE number ~ '-\d+$'
GROUP BY organization_id
ON CONFLICT (organization_id) DO UPDATE SET last_value = GREATEST(authz.invoice_number_counters.last_value, EXCLUDED.last_value);

CREATE OR REPLACE FUNCTION public.api_create_invoice(p_patient_id uuid, p_organization_id uuid, p_encounter_id uuid DEFAULT NULL::uuid, p_appointment_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid;
  v_invoice public.invoices;
  v_number text;
  v_seq    bigint;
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

  -- Per-organisation numbering in the facility's own date (FB-D47): the shared sequence told every org how
  -- many invoices the others issued, and gave each org gapped numbers.
  INSERT INTO authz.invoice_number_counters AS c (organization_id, last_value)
  VALUES (p_organization_id, 1)
  ON CONFLICT (organization_id) DO UPDATE SET last_value = c.last_value + 1
  RETURNING c.last_value INTO v_seq;
  v_number := 'INV-' || to_char(now() AT TIME ZONE authz.facility_zone(p_organization_id), 'YYYYMMDD') || '-'
              || lpad(v_seq::text, 5, '0');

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
$function$;
