-- D118: a dose time before admission (or more than 30 days ahead) was refused as a generic
-- invalid_argument, so the screen said "Review the required fields" with every field filled.
-- Raise mar_schedule_outside_stay for the time window; the screen names the window.

CREATE OR REPLACE FUNCTION public.api_schedule_inpatient_mar_slot(p_facility_id uuid, p_stay_id uuid, p_order_id uuid, p_scheduled_for timestamp with time zone, p_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  IF p_scheduled_for IS NULL OR NOT isfinite(p_scheduled_for) THEN RAISE EXCEPTION 'invalid_argument'; END IF;
  IF p_scheduled_for < stay.admitted_at OR p_scheduled_for > now()+interval '30 days' THEN
    RAISE EXCEPTION 'mar_schedule_outside_stay';
  END IF;
  IF date_trunc('minute',p_scheduled_for) <> p_scheduled_for THEN RAISE EXCEPTION 'invalid_argument'; END IF;
  INSERT INTO authz.inpatient_mar_slots(stay_id,medication_request_id,scheduled_for,dose_quantity,dose_unit,route,product,scheduled_by)
    VALUES (stay.id,rx.id,p_scheduled_for,rx.dose_quantity,rx.dose_unit,rx.route,rx.medication_code_display,auth.uid())
    ON CONFLICT (stay_id,medication_request_id,scheduled_for) DO NOTHING RETURNING id INTO item_id;
  IF item_id IS NULL THEN RAISE EXCEPTION 'mar_slot_already_exists'; END IF;
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_mar_slots',item_id,'INSERT','dose_scheduled');
  RETURN authz.hospital_track_receipt(p_facility_id,'mar_schedule',p_request_id,request,jsonb_build_object('id',item_id));
END;
$function$;
