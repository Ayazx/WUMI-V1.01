INSERT INTO authz.permissions(permission,description) VALUES
  ('inpatient.mar.administer','Document authorized scheduled inpatient medication administrations'),
  ('inpatient.handover.sign','Send and acknowledge a nursing handover at an assigned hospital');

CREATE TABLE authz.inpatient_mar_slots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  stay_id uuid NOT NULL REFERENCES authz.inpatient_stays(id),
  medication_request_id uuid NOT NULL REFERENCES public.medication_requests(id),
  scheduled_for timestamptz NOT NULL,
  dose_quantity numeric NOT NULL CHECK (dose_quantity > 0 AND dose_quantity < 'Infinity'::numeric),
  dose_unit text NOT NULL,
  route text NOT NULL,
  product text NOT NULL,
  scheduled_by uuid NOT NULL REFERENCES auth.users(id),
  cancelled_at timestamptz,
  UNIQUE (stay_id,medication_request_id,scheduled_for),
  UNIQUE (id,stay_id,medication_request_id,scheduled_for)
);

CREATE TABLE authz.inpatient_mar_administrations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slot_id uuid NOT NULL,
  stay_id uuid NOT NULL,
  medication_request_id uuid NOT NULL,
  scheduled_for timestamptz NOT NULL,
  outcome text NOT NULL CHECK (outcome IN ('administered','refused','omitted','held')),
  patient_identity_verified boolean NOT NULL,
  product_verified boolean NOT NULL,
  dose_verified boolean NOT NULL,
  route_verified boolean NOT NULL,
  time_verified boolean NOT NULL,
  dose_given numeric,
  dose_unit text,
  route_given text,
  reason_cipher bytea,
  administered_by uuid NOT NULL REFERENCES auth.users(id),
  administered_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  request_id uuid NOT NULL,
  supersedes uuid UNIQUE REFERENCES authz.inpatient_mar_administrations(id),
  FOREIGN KEY (slot_id,stay_id,medication_request_id,scheduled_for)
    REFERENCES authz.inpatient_mar_slots(id,stay_id,medication_request_id,scheduled_for),
  CHECK ((outcome='administered' AND patient_identity_verified AND product_verified AND dose_verified
      AND route_verified AND time_verified AND dose_given > 0 AND dose_given < 'Infinity'::numeric
      AND dose_given IS NOT NULL AND dose_unit IS NOT NULL AND route_given IS NOT NULL)
    OR (outcome<>'administered' AND dose_given IS NULL AND dose_unit IS NULL AND route_given IS NULL)),
  CHECK ((outcome='administered' AND supersedes IS NULL) OR reason_cipher IS NOT NULL)
);
CREATE UNIQUE INDEX inpatient_mar_original_slot ON authz.inpatient_mar_administrations(slot_id) WHERE supersedes IS NULL;
CREATE INDEX inpatient_mar_administration_slot ON authz.inpatient_mar_administrations(slot_id,administered_at);

CREATE TABLE authz.inpatient_shift_handovers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  stay_id uuid NOT NULL,
  shift_label bytea NOT NULL,
  sbar_cipher bytea NOT NULL,
  outgoing_nurse_id uuid NOT NULL REFERENCES auth.users(id),
  outgoing_signed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  incoming_nurse_id uuid NOT NULL REFERENCES auth.users(id),
  incoming_acknowledged_at timestamptz,
  status text NOT NULL DEFAULT 'pending_ack' CHECK (status IN ('pending_ack','acknowledged','disputed')),
  dispute_cipher bytea,
  supersedes uuid UNIQUE REFERENCES authz.inpatient_shift_handovers(id),
  FOREIGN KEY (stay_id,facility_id) REFERENCES authz.inpatient_stays(id,facility_id),
  CHECK (incoming_nurse_id <> outgoing_nurse_id),
  CHECK ((status='pending_ack') = (incoming_acknowledged_at IS NULL)),
  CHECK ((status='disputed') = (dispute_cipher IS NOT NULL))
);
CREATE INDEX inpatient_shift_handover_stay ON authz.inpatient_shift_handovers(stay_id,outgoing_signed_at DESC);

CREATE TABLE authz.discharge_med_reconciliations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  stay_id uuid NOT NULL REFERENCES authz.inpatient_stays(id),
  orders_cipher bytea NOT NULL,
  decisions_cipher bytea NOT NULL,
  reconciled_by uuid NOT NULL REFERENCES auth.users(id),
  reconciled_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX discharge_med_reconciliation_stay ON authz.discharge_med_reconciliations(stay_id,reconciled_at DESC);

ALTER TABLE authz.inpatient_mar_slots ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.inpatient_mar_administrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.inpatient_shift_handovers ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.discharge_med_reconciliations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.inpatient_mar_slots,authz.inpatient_mar_administrations,
  authz.inpatient_shift_handovers,authz.discharge_med_reconciliations FROM PUBLIC,anon,authenticated;

CREATE FUNCTION authz.hospital_stay_scope(facility uuid,target uuid,scope text)
RETURNS authz.inpatient_stays LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE stay authz.inpatient_stays;
BEGIN
  SELECT * INTO stay FROM authz.inpatient_stays WHERE id=target AND facility_id=facility FOR UPDATE;
  IF NOT FOUND OR NOT (
    authz.hospital_track_chart(stay.patient_id,stay.encounter_id,scope)
    OR (scope='encounters' AND authz.inpatient_operate(facility) AND authz.authored_encounter(stay.encounter_id)
      AND NOT authz.is_vault_blocked('encounter',stay.encounter_id,stay.patient_id))
  ) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  RETURN stay;
END;
$$;

CREATE FUNCTION authz.hospital_mar_order(stay authz.inpatient_stays, order_id uuid)
RETURNS public.medication_requests LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE rx public.medication_requests;
BEGIN
  SELECT * INTO rx FROM public.medication_requests m WHERE m.id=order_id
    AND m.organization_id=stay.facility_id AND m.patient_id=stay.patient_id
    AND m.encounter_id=stay.encounter_id FOR UPDATE;
  IF NOT FOUND OR authz.is_vault_blocked('medication_request',rx.id,stay.patient_id) IS NOT FALSE THEN
    RAISE EXCEPTION 'mar_order_mismatch';
  END IF;
  RETURN rx;
END;
$$;

-- A prescriber explicitly schedules a dose from the structured inpatient order.
-- The narrative frequency field cannot safely be expanded into administration slots.
CREATE FUNCTION public.api_schedule_inpatient_mar_slot(
  p_facility_id uuid,p_stay_id uuid,p_order_id uuid,p_scheduled_for timestamptz,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  stay authz.inpatient_stays;
  rx public.medication_requests;
  item_id uuid;
  request jsonb := jsonb_build_array(p_stay_id,p_order_id,p_scheduled_for);
  result jsonb;
BEGIN
  IF NOT authz.inpatient_operate(p_facility_id) OR NOT authz.hospital_track_permission(p_facility_id,'inpatient.mar.administer')
    THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('mar_schedule_write',120,3600);
  stay := authz.hospital_stay_scope(p_facility_id,p_stay_id,'prescriptions');
  rx := authz.hospital_mar_order(stay,p_order_id);
  result := authz.hospital_track_receipt(p_facility_id,'mar_schedule',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF stay.discharged_at IS NOT NULL THEN RAISE EXCEPTION 'inpatient_stay_closed'; END IF;
  IF rx.status <> 'active' OR rx.intent <> 'order' OR NOT COALESCE(rx.dose_quantity > 0 AND rx.dose_quantity < 'Infinity'::numeric,false)
    OR COALESCE(length(btrim(rx.dose_unit)),0)=0 OR COALESCE(length(btrim(rx.route)),0)=0
    OR COALESCE(length(btrim(rx.medication_code_display)),0)=0 THEN RAISE EXCEPTION 'mar_order_not_schedulable'; END IF;
  IF p_scheduled_for IS NULL OR NOT isfinite(p_scheduled_for)
    OR p_scheduled_for < stay.admitted_at OR p_scheduled_for > now()+interval '30 days'
    OR date_trunc('minute',p_scheduled_for) <> p_scheduled_for THEN RAISE EXCEPTION 'invalid_argument'; END IF;
  INSERT INTO authz.inpatient_mar_slots(stay_id,medication_request_id,scheduled_for,dose_quantity,dose_unit,route,product,scheduled_by)
    VALUES (stay.id,rx.id,p_scheduled_for,rx.dose_quantity,rx.dose_unit,rx.route,rx.medication_code_display,auth.uid())
    ON CONFLICT (stay_id,medication_request_id,scheduled_for) DO NOTHING RETURNING id INTO item_id;
  IF item_id IS NULL THEN RAISE EXCEPTION 'mar_slot_already_exists'; END IF;
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_mar_slots',item_id,'INSERT','dose_scheduled');
  RETURN authz.hospital_track_receipt(p_facility_id,'mar_schedule',p_request_id,request,jsonb_build_object('id',item_id));
END;
$$;

CREATE FUNCTION public.api_cancel_inpatient_mar_slot(
  p_facility_id uuid,p_stay_id uuid,p_slot_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  stay authz.inpatient_stays;
  item authz.inpatient_mar_slots;
  request jsonb := jsonb_build_array(p_stay_id,p_slot_id);
  result jsonb;
BEGIN
  IF NOT authz.inpatient_operate(p_facility_id) OR NOT authz.hospital_track_permission(p_facility_id,'inpatient.mar.administer')
    THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('mar_schedule_write',120,3600);
  stay := authz.hospital_stay_scope(p_facility_id,p_stay_id,'prescriptions');
  SELECT * INTO item FROM authz.inpatient_mar_slots WHERE id=p_slot_id AND stay_id=stay.id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.hospital_mar_order(stay,item.medication_request_id);
  result := authz.hospital_track_receipt(p_facility_id,'mar_cancel',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF stay.discharged_at IS NOT NULL OR item.cancelled_at IS NOT NULL
    OR EXISTS (SELECT 1 FROM authz.inpatient_mar_administrations WHERE slot_id=item.id) THEN
    RAISE EXCEPTION 'conflict';
  END IF;
  UPDATE authz.inpatient_mar_slots SET cancelled_at=clock_timestamp() WHERE id=item.id;
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_mar_slots',item.id,'UPDATE','dose_cancelled');
  RETURN authz.hospital_track_receipt(p_facility_id,'mar_cancel',p_request_id,request,jsonb_build_object('id',item.id));
END;
$$;

CREATE FUNCTION public.api_record_mar_administration(
  p_facility_id uuid,p_stay_id uuid,p_slot_id uuid,p_request_id uuid,p_outcome text,
  p_patient_verified boolean,p_product_verified boolean,p_dose_verified boolean,p_route_verified boolean,p_time_verified boolean,
  p_dose_given numeric,p_dose_unit text,p_route_given text,p_reason text,p_override_of uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  stay authz.inpatient_stays;
  slot authz.inpatient_mar_slots;
  rx public.medication_requests;
  prior authz.inpatient_mar_administrations;
  item_id uuid := gen_random_uuid();
  request jsonb := jsonb_build_array(p_stay_id,p_slot_id,p_outcome,p_patient_verified,p_product_verified,p_dose_verified,
    p_route_verified,p_time_verified,p_dose_given,p_dose_unit,p_route_given,p_reason,p_override_of);
  result jsonb;
BEGIN
  IF NOT authz.hospital_track_permission(p_facility_id,'inpatient.mar.administer') THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('mar_administration_write',180,3600);
  stay := authz.hospital_stay_scope(p_facility_id,p_stay_id,'prescriptions');
  SELECT * INTO slot FROM authz.inpatient_mar_slots WHERE id=p_slot_id AND stay_id=stay.id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'mar_order_mismatch'; END IF;
  rx := authz.hospital_mar_order(stay,slot.medication_request_id);
  result := authz.hospital_track_receipt(p_facility_id,'mar_record',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF stay.discharged_at IS NOT NULL THEN RAISE EXCEPTION 'inpatient_stay_closed'; END IF;
  IF slot.cancelled_at IS NOT NULL OR NOT COALESCE(p_outcome IN ('administered','refused','omitted','held'),false)
    OR num_nonnulls(p_patient_verified,p_product_verified,p_dose_verified,p_route_verified,p_time_verified)<>5
    OR length(p_reason)>2000 THEN RAISE EXCEPTION 'invalid_argument'; END IF;
  -- This is the recorded administration time, never a user-supplied timestamp.
  IF p_outcome IN ('administered','refused','omitted') AND slot.scheduled_for > clock_timestamp() THEN
    RAISE EXCEPTION 'mar_dose_not_due';
  END IF;
  SELECT * INTO prior FROM authz.inpatient_mar_administrations a WHERE a.slot_id=slot.id
    AND NOT EXISTS (SELECT 1 FROM authz.inpatient_mar_administrations successor WHERE successor.supersedes=a.id)
    FOR UPDATE OF a;
  IF p_override_of IS DISTINCT FROM prior.id THEN RAISE EXCEPTION 'mar_duplicate_administration'; END IF;
  IF p_override_of IS NOT NULL AND
    (NOT authz.inpatient_operate(p_facility_id) OR auth.uid()=prior.administered_by OR prior.outcome='administered') THEN
    RAISE EXCEPTION 'mar_override_not_authorized';
  END IF;
  IF (p_outcome<>'administered' OR p_override_of IS NOT NULL) AND COALESCE(length(btrim(p_reason)),0)=0 THEN
    RAISE EXCEPTION 'mar_reason_required';
  END IF;
  IF p_outcome='administered' THEN
    IF NOT (p_patient_verified AND p_product_verified AND p_dose_verified AND p_route_verified AND p_time_verified) THEN
      RAISE EXCEPTION 'mar_five_rights_required';
    END IF;
    IF rx.status <> 'active' OR rx.intent <> 'order'
      OR (rx.dose_quantity,rx.dose_unit,rx.route,rx.medication_code_display) IS DISTINCT FROM
         (slot.dose_quantity,slot.dose_unit,slot.route,slot.product) THEN RAISE EXCEPTION 'mar_order_changed'; END IF;
    IF (p_dose_given,p_dose_unit,p_route_given) IS DISTINCT FROM (slot.dose_quantity,slot.dose_unit,slot.route) THEN
      RAISE EXCEPTION 'mar_dose_route_mismatch';
    END IF;
    IF EXISTS (SELECT 1 FROM public.medication_safety_holds h
      WHERE h.medication_request_id=rx.id AND h.status IN ('active','overridden')) THEN
      RAISE EXCEPTION 'mar_safety_hold';
    END IF;
  ELSIF num_nonnulls(p_dose_given,p_dose_unit,p_route_given)<>0 THEN RAISE EXCEPTION 'invalid_argument';
  END IF;
  INSERT INTO authz.inpatient_mar_administrations(id,slot_id,stay_id,medication_request_id,scheduled_for,outcome,
    patient_identity_verified,product_verified,dose_verified,route_verified,time_verified,dose_given,dose_unit,route_given,
    reason_cipher,administered_by,request_id,supersedes)
  VALUES (item_id,slot.id,stay.id,rx.id,slot.scheduled_for,p_outcome,
    p_patient_verified,p_product_verified,p_dose_verified,p_route_verified,p_time_verified,p_dose_given,p_dose_unit,p_route_given,
    CASE WHEN NULLIF(btrim(p_reason),'') IS NOT NULL THEN authz.encrypt_phi_bound(btrim(p_reason),'mar_reason:'||item_id) END,
    auth.uid(),p_request_id,p_override_of);
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_mar_administrations',item_id,'INSERT',p_outcome);
  RETURN authz.hospital_track_receipt(p_facility_id,'mar_record',p_request_id,request,jsonb_build_object('id',item_id));
END;
$$;

CREATE FUNCTION authz.hospital_handover_nurse(facility uuid, nurse uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT authz.is_active(nurse) IS TRUE AND EXISTS (
    SELECT 1 FROM public.facility_memberships m
    JOIN authz.user_permission_overrides o ON o.user_id=m.user_id AND o.facility_id=m.facility_id
    WHERE m.facility_id=facility AND m.user_id=nurse AND m.role='nurse'
      AND m.valid_from<=now() AND (m.valid_until IS NULL OR m.valid_until>now())
      AND o.permission='inpatient.handover.sign' AND o.effect='grant'
  ) AND NOT EXISTS (
    SELECT 1 FROM authz.user_permission_overrides o
    WHERE o.user_id=nurse AND (o.facility_id=facility OR o.facility_id IS NULL)
      AND o.permission='inpatient.handover.sign' AND o.effect='deny'
  )
$$;

CREATE FUNCTION public.api_create_shift_handover(
  p_facility_id uuid,p_stay_id uuid,p_incoming_nurse_id uuid,p_shift_label text,p_sbar jsonb,
  p_request_id uuid,p_supersedes uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  stay authz.inpatient_stays;
  item_id uuid := gen_random_uuid();
  request jsonb := jsonb_build_array(p_stay_id,p_incoming_nurse_id,p_shift_label,p_sbar,p_supersedes);
  result jsonb;
BEGIN
  IF NOT authz.hospital_track_permission(p_facility_id,'inpatient.handover.sign')
    OR NOT authz.hospital_handover_nurse(p_facility_id,auth.uid()) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('handover_write',120,3600);
  stay := authz.hospital_stay_scope(p_facility_id,p_stay_id,'encounters');
  result := authz.hospital_track_receipt(p_facility_id,'handover_send',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF stay.discharged_at IS NOT NULL THEN RAISE EXCEPTION 'inpatient_stay_closed'; END IF;
  IF p_incoming_nurse_id IS NOT DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'handover_distinct_nurses_required'; END IF;
  IF NOT authz.hospital_handover_nurse(p_facility_id,p_incoming_nurse_id) THEN RAISE EXCEPTION 'handover_recipient_unavailable'; END IF;
  IF COALESCE(length(btrim(p_shift_label)),0) NOT BETWEEN 1 AND 80 OR jsonb_typeof(p_sbar) IS DISTINCT FROM 'object'
    OR NOT (p_sbar ?& ARRAY['situation','background','assessment','recommendation','open_actions']) THEN
    RAISE EXCEPTION 'invalid_sbar';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each(p_sbar) v WHERE v.key NOT IN
    ('situation','background','assessment','recommendation','open_actions')
    OR jsonb_typeof(v.value)<>'string' OR length(btrim(v.value #>> '{}')) NOT BETWEEN 1 AND 4000) THEN
    RAISE EXCEPTION 'invalid_sbar';
  END IF;
  IF p_supersedes IS NOT NULL AND (
    NOT EXISTS (SELECT 1 FROM authz.inpatient_shift_handovers WHERE id=p_supersedes AND stay_id=stay.id
      AND outgoing_nurse_id=auth.uid() AND status='disputed')
    OR EXISTS (SELECT 1 FROM authz.inpatient_shift_handovers WHERE supersedes=p_supersedes)) THEN
    RAISE EXCEPTION 'conflict';
  END IF;
  INSERT INTO authz.inpatient_shift_handovers(id,facility_id,stay_id,shift_label,sbar_cipher,outgoing_nurse_id,incoming_nurse_id,supersedes)
  VALUES (item_id,p_facility_id,stay.id,authz.encrypt_phi_bound(btrim(p_shift_label),'shift_label:'||item_id),
    authz.encrypt_phi_bound(p_sbar::text,'shift_sbar:'||item_id),auth.uid(),p_incoming_nurse_id,p_supersedes);
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_shift_handovers',item_id,'INSERT','handover_signed');
  RETURN authz.hospital_track_receipt(p_facility_id,'handover_send',p_request_id,request,jsonb_build_object('id',item_id));
END;
$$;

CREATE FUNCTION public.api_acknowledge_shift_handover(
  p_facility_id uuid,p_stay_id uuid,p_handover_id uuid,p_status text,p_dispute_reason text,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  stay authz.inpatient_stays;
  item authz.inpatient_shift_handovers;
  request jsonb := jsonb_build_array(p_stay_id,p_handover_id,p_status,p_dispute_reason);
  result jsonb;
BEGIN
  IF NOT authz.hospital_track_permission(p_facility_id,'inpatient.handover.sign')
    OR NOT authz.hospital_handover_nurse(p_facility_id,auth.uid()) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('handover_write',120,3600);
  stay := authz.hospital_stay_scope(p_facility_id,p_stay_id,'encounters');
  SELECT * INTO item FROM authz.inpatient_shift_handovers WHERE id=p_handover_id AND facility_id=p_facility_id
    AND stay_id=stay.id AND incoming_nurse_id=auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  result := authz.hospital_track_receipt(p_facility_id,'handover_ack',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF stay.discharged_at IS NOT NULL THEN RAISE EXCEPTION 'inpatient_stay_closed'; END IF;
  IF NOT COALESCE((p_status='acknowledged' AND p_dispute_reason IS NULL) OR
    (p_status='disputed' AND length(btrim(p_dispute_reason)) BETWEEN 1 AND 2000),false) THEN RAISE EXCEPTION 'invalid_argument'; END IF;
  IF item.status<>'pending_ack' THEN RAISE EXCEPTION 'conflict'; END IF;
  UPDATE authz.inpatient_shift_handovers SET status=p_status,incoming_acknowledged_at=clock_timestamp(),
    dispute_cipher=CASE WHEN p_status='disputed' THEN authz.encrypt_phi_bound(btrim(p_dispute_reason),'shift_dispute:'||item.id) END
    WHERE id=item.id;
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_shift_handovers',item.id,'UPDATE',p_status);
  RETURN authz.hospital_track_receipt(p_facility_id,'handover_ack',p_request_id,request,jsonb_build_object('id',item.id,'status',p_status));
END;
$$;

CREATE FUNCTION authz.hospital_reconciliation_orders(stay authz.inpatient_stays)
RETURNS TABLE (order_id uuid, source text, display text, dose_quantity numeric, dose_unit text, route text,
  frequency text, status text, last_changed timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT m.id,CASE WHEN m.encounter_id=stay.encounter_id THEN 'inpatient' ELSE 'pre_admission' END,
    m.medication_code_display,m.dose_quantity,m.dose_unit,m.route,m.frequency,m.status,m.updated_at
  FROM public.medication_requests m WHERE m.organization_id=stay.facility_id AND m.patient_id=stay.patient_id
    AND m.intent='order' AND (
      (m.encounter_id=stay.encounter_id AND m.status IN ('active','on-hold','stopped','completed'))
      OR (m.authored_on<=stay.admitted_at AND m.status IN ('active','on-hold'))
    )
$$;

CREATE FUNCTION authz.hospital_reconciliation_snapshot(stay authz.inpatient_stays)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT COALESCE(jsonb_agg(to_jsonb(o) ORDER BY o.order_id),'[]'::jsonb)
  FROM authz.hospital_reconciliation_orders(stay) o
$$;

CREATE FUNCTION authz.hospital_unresolved_critical_labs(stay authz.inpatient_stays)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.lab_critical_alerts a WHERE a.patient_id=stay.patient_id
    AND a.organization_id=stay.facility_id
    AND (a.status<>'acknowledged' OR NOT EXISTS (SELECT 1 FROM authz.critical_result_follow_ups f WHERE f.alert_id=a.id)))
$$;

CREATE FUNCTION authz.hospital_discharge_state(stay authz.inpatient_stays)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  meds authz.discharge_med_reconciliations;
  critical_labs boolean := authz.hospital_unresolved_critical_labs(stay);
  unsigned_handover boolean;
  med_reconciliation_required boolean;
  visit_note_required boolean;
  due_doses boolean;
BEGIN
  SELECT * INTO meds FROM authz.discharge_med_reconciliations WHERE stay_id=stay.id ORDER BY reconciled_at DESC,id LIMIT 1;
  med_reconciliation_required := meds.id IS NULL OR
    authz.decrypt_phi_bound(meds.orders_cipher,'reconciliation_orders:'||meds.id)::jsonb
      IS DISTINCT FROM authz.hospital_reconciliation_snapshot(stay);
  SELECT EXISTS (SELECT 1 FROM authz.inpatient_shift_handovers h WHERE h.stay_id=stay.id AND h.status<>'acknowledged'
    AND NOT EXISTS (SELECT 1 FROM authz.inpatient_shift_handovers next WHERE next.supersedes=h.id)) INTO unsigned_handover;
  SELECT NOT EXISTS (SELECT 1 FROM public.encounters e WHERE e.id=stay.encounter_id AND e.status IN ('finished','amended')
    AND e.period_end IS NOT NULL AND NULLIF(btrim(authz.decrypt_phi(e.note_cipher)),'') IS NOT NULL) INTO visit_note_required;
  SELECT EXISTS (SELECT 1 FROM authz.inpatient_mar_slots s WHERE s.stay_id=stay.id AND s.cancelled_at IS NULL
    AND s.scheduled_for<=COALESCE(stay.discharged_at,statement_timestamp())
    AND NOT EXISTS (SELECT 1 FROM authz.inpatient_mar_administrations a WHERE a.slot_id=s.id)) INTO due_doses;
  RETURN jsonb_build_object('ready',NOT (critical_labs OR unsigned_handover OR med_reconciliation_required OR visit_note_required OR due_doses),
    'unresolved_critical_labs',critical_labs,'unacknowledged_handover',unsigned_handover,
    'missing_med_reconciliation',med_reconciliation_required,'unsigned_discharge_note',visit_note_required,
    'undocumented_due_doses',due_doses);
END;
$$;

CREATE FUNCTION public.api_record_discharge_med_reconciliation(
  p_facility_id uuid,p_stay_id uuid,p_decisions jsonb,p_reviewed boolean,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  stay authz.inpatient_stays;
  snapshot jsonb;
  item_id uuid := gen_random_uuid();
  request jsonb := jsonb_build_array(p_stay_id,p_decisions,p_reviewed);
  result jsonb;
BEGIN
  IF NOT authz.inpatient_operate(p_facility_id) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('discharge_med_rec_write',120,3600);
  stay := authz.hospital_stay_scope(p_facility_id,p_stay_id,'encounters');
  result := authz.hospital_track_receipt(p_facility_id,'discharge_med_rec',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF stay.discharged_at IS NOT NULL THEN RAISE EXCEPTION 'inpatient_stay_closed'; END IF;
  IF authz.hospital_unresolved_critical_labs(stay) THEN RAISE EXCEPTION 'discharge_critical_labs_unresolved'; END IF;
  IF p_reviewed IS NOT TRUE OR jsonb_typeof(p_decisions) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'reconciliation_review_required'; END IF;
  PERFORM 1 FROM public.medication_requests m WHERE m.organization_id=stay.facility_id AND m.patient_id=stay.patient_id
    ORDER BY m.id FOR SHARE;
  IF EXISTS (SELECT 1 FROM authz.hospital_reconciliation_orders(stay) o
    WHERE authz.is_vault_blocked('medication_request',o.order_id,stay.patient_id) IS NOT FALSE) THEN
    RAISE EXCEPTION 'reconciliation_sealed_orders';
  END IF;
  snapshot := authz.hospital_reconciliation_snapshot(stay);
  IF (SELECT count(*) FROM jsonb_object_keys(p_decisions))<>jsonb_array_length(snapshot)
    OR EXISTS (SELECT 1 FROM jsonb_array_elements(snapshot) o WHERE NOT COALESCE(
      p_decisions -> (o->>'order_id') ->> 'action' IN ('continue','modify','stop','new')
      AND (p_decisions -> (o->>'order_id') ->> 'action' <> 'new' OR o->>'source'='inpatient')
      AND jsonb_typeof(p_decisions -> (o->>'order_id') -> 'rationale')='string'
      AND length(btrim(p_decisions -> (o->>'order_id') ->> 'rationale')) BETWEEN 1 AND 2000,false)) THEN
    RAISE EXCEPTION 'reconciliation_complete_decisions_required';
  END IF;
  INSERT INTO authz.discharge_med_reconciliations(id,stay_id,orders_cipher,decisions_cipher,reconciled_by)
  VALUES (item_id,stay.id,authz.encrypt_phi_bound(snapshot::text,'reconciliation_orders:'||item_id),
    authz.encrypt_phi_bound(p_decisions::text,'reconciliation_decisions:'||item_id),auth.uid());
  PERFORM authz.hospital_track_audit(p_facility_id,'discharge_med_reconciliations',item_id,'INSERT','reconciliation_signed');
  RETURN authz.hospital_track_receipt(p_facility_id,'discharge_med_rec',p_request_id,request,jsonb_build_object('id',item_id));
END;
$$;

CREATE FUNCTION public.api_verify_discharge_readiness(p_facility_id uuid,p_stay_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE stay authz.inpatient_stays;
BEGIN
  IF NOT authz.inpatient_operate(p_facility_id) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('hospital_track_read',600,3600);
  stay := authz.hospital_stay_scope(p_facility_id,p_stay_id,'encounters');
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_stays',stay.id,'READ','discharge_readiness');
  RETURN authz.hospital_discharge_state(stay);
END;
$$;

CREATE FUNCTION authz.hospital_enforce_discharge_readiness()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF OLD.discharged_at IS NULL AND NEW.discharged_at IS NOT NULL THEN
    PERFORM 1 FROM public.medication_requests m WHERE m.organization_id=OLD.facility_id AND m.patient_id=OLD.patient_id
      ORDER BY m.id FOR SHARE;
    IF (authz.hospital_discharge_state(OLD)->>'ready')::boolean IS NOT TRUE THEN
      RAISE EXCEPTION 'inpatient_discharge_requirements_pending';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER inpatient_discharge_readiness BEFORE UPDATE OF discharged_at ON authz.inpatient_stays
  FOR EACH ROW EXECUTE FUNCTION authz.hospital_enforce_discharge_readiness();

-- An alert written while a discharge is being committed must be ordered against
-- that same active stay. An alert raised after discharge remains in lab follow-up.
CREATE FUNCTION authz.hospital_order_critical_alert_against_discharge()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM 1 FROM authz.inpatient_stays s
    WHERE s.facility_id=NEW.organization_id AND s.patient_id=NEW.patient_id AND s.discharged_at IS NULL
    FOR UPDATE;
  RETURN NEW;
END;
$$;
CREATE TRIGGER critical_alert_hospital_discharge_order
  BEFORE INSERT OR UPDATE OF patient_id,organization_id ON public.lab_critical_alerts
  FOR EACH ROW EXECUTE FUNCTION authz.hospital_order_critical_alert_against_discharge();

CREATE FUNCTION public.api_get_hospital_workstation(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  mar boolean := authz.hospital_track_permission(p_facility_id,'inpatient.mar.administer');
  handover boolean := authz.hospital_track_permission(p_facility_id,'inpatient.handover.sign')
    AND authz.hospital_handover_nurse(p_facility_id,auth.uid());
  operate boolean := authz.inpatient_operate(p_facility_id);
  transfer boolean := authz.hospital_track_permission(p_facility_id,'inpatient.transfer.external');
  ed boolean := authz.hospital_track_permission(p_facility_id,'ed.triage.write');
BEGIN
  IF NOT (mar OR handover OR operate OR transfer OR ed) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('hospital_track_read',600,3600);
  PERFORM authz.hospital_track_audit(p_facility_id,'facilities',p_facility_id,'READ','hospital_workstation');
  RETURN jsonb_build_object('mar',mar,'handover',handover,'operate',operate,'transfer',transfer,'ed',ed,
    'stays',(
      SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY a.ward,a.bed_label,a.id),'[]'::jsonb)
      FROM (SELECT s.id,b.ward,b.label AS bed_label,p.app_id AS patient_app_id,s.admitted_at,
        mar AND authz.hospital_track_chart(s.patient_id,s.encounter_id,'prescriptions') AS can_mar,
        handover AND authz.hospital_track_chart(s.patient_id,s.encounter_id,'encounters') AS can_handover,
        operate AND (authz.hospital_track_chart(s.patient_id,s.encounter_id,'encounters')
          OR authz.authored_encounter(s.encounter_id)) AS can_discharge_review,
        transfer AND authz.hospital_track_chart(s.patient_id,s.encounter_id,'encounters') AS can_transfer
        FROM authz.inpatient_stays s JOIN authz.inpatient_beds b ON b.id=s.bed_id JOIN public.patients p ON p.id=s.patient_id
        WHERE s.facility_id=p_facility_id AND s.discharged_at IS NULL AND p.merged_into IS NULL
          AND authz.is_vault_blocked('encounter',s.encounter_id,s.patient_id) IS FALSE
          AND (((handover OR operate OR transfer) AND authz.hospital_track_chart(s.patient_id,s.encounter_id,'encounters'))
            OR (mar AND authz.hospital_track_chart(s.patient_id,s.encounter_id,'prescriptions'))
            OR (operate AND authz.authored_encounter(s.encounter_id)))
        ORDER BY b.ward,b.label,s.id LIMIT 150) a));
END;
$$;

CREATE FUNCTION public.api_list_stay_mar(p_facility_id uuid,p_stay_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  stay authz.inpatient_stays;
  can_mar boolean := authz.hospital_track_permission(p_facility_id,'inpatient.mar.administer');
  operate boolean := authz.inpatient_operate(p_facility_id);
  can_transfer boolean := authz.hospital_track_permission(p_facility_id,'inpatient.transfer.external');
  previous authz.discharge_med_reconciliations;
BEGIN
  IF NOT (can_mar OR operate OR can_transfer) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('hospital_track_read',600,3600);
  stay := authz.hospital_stay_scope(p_facility_id,p_stay_id,CASE WHEN NOT (operate OR can_transfer) THEN 'prescriptions' ELSE 'encounters' END);
  can_mar := can_mar AND authz.hospital_track_chart(stay.patient_id,stay.encounter_id,'prescriptions');
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_stays',stay.id,'READ','mar_and_discharge_workstation');
  IF operate THEN
    SELECT * INTO previous FROM authz.discharge_med_reconciliations WHERE stay_id=stay.id ORDER BY reconciled_at DESC,id LIMIT 1;
  END IF;
  RETURN jsonb_build_object('closed',stay.discharged_at IS NOT NULL,'can_mar',can_mar,'can_schedule',can_mar AND operate,
    'operate',operate,'can_transfer',can_transfer,
    'escalations',CASE WHEN can_transfer THEN authz.hospital_escalation_feed(p_facility_id,stay.id,NULL) END,
    'readiness',CASE WHEN operate THEN authz.hospital_discharge_state(stay) END,
    'reconciliation_items',CASE WHEN operate THEN (
      SELECT COALESCE(jsonb_agg(to_jsonb(o) || jsonb_build_object('previous',CASE WHEN previous.id IS NOT NULL
        THEN authz.decrypt_phi_bound(previous.decisions_cipher,'reconciliation_decisions:'||previous.id)::jsonb -> o.order_id::text END)
        ORDER BY o.source,o.display,o.order_id),'[]'::jsonb) FROM authz.hospital_reconciliation_orders(stay) o
      WHERE authz.is_vault_blocked('medication_request',o.order_id,stay.patient_id) IS FALSE) END,
    'hidden_medications',CASE WHEN operate THEN EXISTS (SELECT 1 FROM authz.hospital_reconciliation_orders(stay) o
      WHERE authz.is_vault_blocked('medication_request',o.order_id,stay.patient_id)) ELSE false END,
    'schedulable_orders',CASE WHEN can_mar AND operate THEN (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('id',m.id,'display',m.medication_code_display,
        'dose_quantity',m.dose_quantity,'dose_unit',m.dose_unit,'route',m.route,'frequency',m.frequency)
        ORDER BY m.medication_code_display,m.id),'[]'::jsonb)
      FROM public.medication_requests m WHERE m.organization_id=stay.facility_id AND m.patient_id=stay.patient_id
        AND m.encounter_id=stay.encounter_id AND m.intent='order' AND m.status='active'
        AND m.dose_quantity > 0 AND m.dose_quantity < 'Infinity'::numeric
        AND NULLIF(btrim(m.dose_unit),'') IS NOT NULL AND NULLIF(btrim(m.route),'') IS NOT NULL
        AND NULLIF(btrim(m.medication_code_display),'') IS NOT NULL
        AND authz.is_vault_blocked('medication_request',m.id,stay.patient_id) IS FALSE) END,
    'slots',CASE WHEN can_mar THEN (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('id',s.id,'scheduled_for',s.scheduled_for,'product',s.product,
        'dose_quantity',s.dose_quantity,'dose_unit',s.dose_unit,'route',s.route,'cancelled',s.cancelled_at IS NOT NULL,
        'due',s.scheduled_for<=clock_timestamp(),'safety_hold',EXISTS (
          SELECT 1 FROM public.medication_safety_holds h WHERE h.medication_request_id=s.medication_request_id
            AND h.status IN ('active','overridden')),
        'order_current',m.status='active' AND m.intent='order' AND
          (m.dose_quantity,m.dose_unit,m.route,m.medication_code_display) IS NOT DISTINCT FROM (s.dose_quantity,s.dose_unit,s.route,s.product),
        'outcomes',(
          SELECT COALESCE(jsonb_agg(jsonb_build_object('id',a.id,'outcome',a.outcome,'self',a.administered_by=auth.uid(),
            'recorded_at',a.administered_at,'dose_given',a.dose_given,'dose_unit',a.dose_unit,'route',a.route_given,
            'reason',CASE WHEN a.reason_cipher IS NOT NULL THEN authz.decrypt_phi_bound(a.reason_cipher,'mar_reason:'||a.id) END)
            ORDER BY a.administered_at DESC,a.id),'[]'::jsonb)
          FROM authz.inpatient_mar_administrations a WHERE a.slot_id=s.id))
        ORDER BY s.scheduled_for,s.id),'[]'::jsonb)
      FROM authz.inpatient_mar_slots s JOIN public.medication_requests m ON m.id=s.medication_request_id
      WHERE s.stay_id=stay.id AND m.organization_id=stay.facility_id AND m.patient_id=stay.patient_id
        AND m.encounter_id=stay.encounter_id AND authz.is_vault_blocked('medication_request',m.id,stay.patient_id) IS FALSE) END);
END;
$$;

CREATE FUNCTION public.api_list_shift_handovers(p_facility_id uuid,p_stay_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE stay authz.inpatient_stays;
BEGIN
  IF NOT authz.hospital_track_permission(p_facility_id,'inpatient.handover.sign')
    OR NOT authz.hospital_handover_nurse(p_facility_id,auth.uid()) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('hospital_track_read',600,3600);
  stay := authz.hospital_stay_scope(p_facility_id,p_stay_id,'encounters');
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_stays',stay.id,'READ','handover_queue');
  RETURN jsonb_build_object('closed',stay.discharged_at IS NOT NULL,'nurses',(
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',m.user_id,'name',p.display_name) ORDER BY p.display_name,m.user_id),'[]'::jsonb)
    FROM public.facility_memberships m LEFT JOIN public.profiles p ON p.id=m.user_id
    WHERE m.facility_id=p_facility_id AND m.role='nurse' AND m.user_id<>auth.uid()
      AND authz.hospital_handover_nurse(p_facility_id,m.user_id)),
    'handovers',(
      SELECT COALESCE(jsonb_agg(jsonb_build_object('id',h.id,'status',h.status,'signed_at',h.outgoing_signed_at,
        'acknowledged_at',h.incoming_acknowledged_at,'incoming',h.incoming_nurse_id=auth.uid(),'outgoing',h.outgoing_nurse_id=auth.uid(),
        'incoming_name',(SELECT p.display_name FROM public.profiles p WHERE p.id=h.incoming_nurse_id),
        'outgoing_name',(SELECT p.display_name FROM public.profiles p WHERE p.id=h.outgoing_nurse_id),
        'superseded',EXISTS (SELECT 1 FROM authz.inpatient_shift_handovers successor WHERE successor.supersedes=h.id),
        'shift_label',authz.decrypt_phi_bound(h.shift_label,'shift_label:'||h.id),
        'sbar',authz.decrypt_phi_bound(h.sbar_cipher,'shift_sbar:'||h.id)::jsonb,
        'dispute',CASE WHEN h.dispute_cipher IS NOT NULL THEN authz.decrypt_phi_bound(h.dispute_cipher,'shift_dispute:'||h.id) END)
        ORDER BY (h.status='pending_ack' AND h.incoming_nurse_id=auth.uid()) DESC,h.outgoing_signed_at DESC),'[]'::jsonb)
      FROM authz.inpatient_shift_handovers h WHERE h.stay_id=stay.id AND auth.uid() IN (h.incoming_nurse_id,h.outgoing_nurse_id)));
END;
$$;

REVOKE ALL ON FUNCTION authz.hospital_stay_scope(uuid,uuid,text),
  authz.hospital_mar_order(authz.inpatient_stays,uuid),authz.hospital_handover_nurse(uuid,uuid),
  authz.hospital_reconciliation_orders(authz.inpatient_stays),authz.hospital_reconciliation_snapshot(authz.inpatient_stays),
  authz.hospital_unresolved_critical_labs(authz.inpatient_stays),authz.hospital_discharge_state(authz.inpatient_stays),
  authz.hospital_enforce_discharge_readiness(),
  authz.hospital_order_critical_alert_against_discharge() FROM PUBLIC,anon,authenticated;

REVOKE ALL ON FUNCTION public.api_schedule_inpatient_mar_slot(uuid,uuid,uuid,timestamptz,uuid),
  public.api_cancel_inpatient_mar_slot(uuid,uuid,uuid,uuid),
  public.api_record_mar_administration(uuid,uuid,uuid,uuid,text,boolean,boolean,boolean,boolean,boolean,numeric,text,text,text,uuid),
  public.api_create_shift_handover(uuid,uuid,uuid,text,jsonb,uuid,uuid),
  public.api_acknowledge_shift_handover(uuid,uuid,uuid,text,text,uuid),
  public.api_record_discharge_med_reconciliation(uuid,uuid,jsonb,boolean,uuid),
  public.api_verify_discharge_readiness(uuid,uuid),public.api_get_hospital_workstation(uuid),
  public.api_list_stay_mar(uuid,uuid),public.api_list_shift_handovers(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.api_schedule_inpatient_mar_slot(uuid,uuid,uuid,timestamptz,uuid),
  public.api_cancel_inpatient_mar_slot(uuid,uuid,uuid,uuid),
  public.api_record_mar_administration(uuid,uuid,uuid,uuid,text,boolean,boolean,boolean,boolean,boolean,numeric,text,text,text,uuid),
  public.api_create_shift_handover(uuid,uuid,uuid,text,jsonb,uuid,uuid),
  public.api_acknowledge_shift_handover(uuid,uuid,uuid,text,text,uuid),
  public.api_record_discharge_med_reconciliation(uuid,uuid,jsonb,boolean,uuid),
  public.api_verify_discharge_readiness(uuid,uuid),public.api_get_hospital_workstation(uuid),
  public.api_list_stay_mar(uuid,uuid),public.api_list_shift_handovers(uuid,uuid) TO authenticated;
