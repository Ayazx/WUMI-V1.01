-- FB-D48: the front desk could check a patient in to the waiting room on any day. On 8 Dec Pearl checked
-- in PAT-HERO for an 11 Dec 12:00 appointment, which then counted as "in the waiting room" and opened
-- billing three days early. A booked appointment arrives only on its own local date.
CREATE OR REPLACE FUNCTION authz.appointment_is_today(p_appt public.appointments)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT (p_appt.start_time AT TIME ZONE COALESCE(p_appt.timezone, authz.facility_zone(p_appt.organization_id)))::date
       = (now() AT TIME ZONE COALESCE(p_appt.timezone, authz.facility_zone(p_appt.organization_id)))::date;
$$;
REVOKE ALL ON FUNCTION authz.appointment_is_today(public.appointments) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_transition_reception_appointment(p_organization_id uuid, p_appointment_id uuid, p_patient_id uuid, p_transition text, p_identity_confirmed boolean DEFAULT false, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_appt public.appointments%ROWTYPE;
BEGIN
  IF p_organization_id IS NULL OR authz.is_active(v_actor) IS NOT TRUE
     OR authz.has_permission('appointment.write', p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_transition IS NULL OR p_transition NOT IN ('arrive', 'cancel', 'no_show') THEN
    RETURN jsonb_build_object('reason', 'invalid_arguments');
  END IF;
  IF p_transition = 'arrive' AND p_identity_confirmed IS NOT TRUE THEN
    RETURN jsonb_build_object('arrived', false, 'reason', 'arrival_identity_confirmation_required');
  END IF;

  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  SELECT a.* INTO v_appt FROM public.appointments AS a
  WHERE a.organization_id = p_organization_id AND a.id = p_appointment_id
    AND a.patient_id = p_patient_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('reason', 'appointment_context_changed');
  END IF;

  IF p_transition = 'cancel' THEN
    RETURN public.api_cancel_appointment(v_appt.id, p_reason);
  END IF;
  IF p_transition = 'no_show' THEN
    RETURN public.api_mark_noshow(v_appt.id);
  END IF;
  IF v_appt.status = 'arrived' THEN
    RETURN jsonb_build_object('arrived', true, 'id', v_appt.id, 'reused', true);
  END IF;
  IF v_appt.status <> 'booked' THEN
    RETURN jsonb_build_object('arrived', false, 'reason', 'not_arrivable');
  END IF;
  IF NOT authz.appointment_is_today(v_appt) THEN
    RETURN jsonb_build_object('arrived', false, 'reason', 'arrival_not_today');
  END IF;

  UPDATE public.appointments AS a SET status = 'arrived', updated_at = now() WHERE a.id = v_appt.id;
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_actor, authz.current_role_at(p_organization_id), 'patients', p_patient_id, 'READ',
    jsonb_build_object('op', 'arrive', 'organization_id', p_organization_id,
                       'appointment_id', v_appt.id, 'identity_confirmed', true)
  );

  RETURN jsonb_build_object('arrived', true, 'id', v_appt.id, 'reused', false);
END;
$function$;

CREATE OR REPLACE FUNCTION public.api_arrive_appointment(p_appointment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid        uuid;
  v_appt       public.appointments%ROWTYPE;
  v_is_staff   boolean := false;
  v_resumed    boolean := false;
  v_bootstrap  jsonb;
  v_encounter  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_appointment_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_appt FROM public.appointments WHERE id = p_appointment_id;
  IF v_appt.id IS NULL THEN
    RAISE EXCEPTION 'appointment_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- STAFF ONLY (D7-19/D7-20): arriving a patient is a front-desk / clinical act. A patient cannot
  -- mark themselves arrived, so `arrived` remains a statement the facility made.
  v_is_staff := (SELECT authz.has_permission('appointment.write', v_appt.organization_id))
                OR (SELECT authz.has_facility_access(v_appt.organization_id));

  IF NOT v_is_staff THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_appt.status NOT IN ('booked', 'arrived') THEN
    RETURN jsonb_build_object(
      'arrived', false, 'reason', 'not_arrivable',
      'id', v_appt.id, 'status', v_appt.status);
  END IF;

  IF v_appt.status = 'booked' AND NOT authz.appointment_is_today(v_appt) THEN
    RETURN jsonb_build_object('arrived', false, 'reason', 'arrival_not_today', 'id', v_appt.id, 'status', v_appt.status);
  END IF;

  -- Measured BEFORE the bootstrap runs, so `resumed` is an observation rather than an inference.
  v_resumed := EXISTS (
    SELECT 1 FROM public.encounters e
    WHERE e.patient_id      = v_appt.patient_id
      AND e.organization_id = v_appt.organization_id
      AND e.recorded_by     = v_uid
      AND e.status          = 'in-progress'
  );

  UPDATE public.appointments
     SET status = 'arrived', updated_at = now()
   WHERE id = p_appointment_id
     AND status IN ('booked', 'arrived')
  RETURNING * INTO v_appt;

  IF v_appt.id IS NULL THEN
    RETURN jsonb_build_object('arrived', false, 'reason', 'not_arrivable');
  END IF;

  -- The …0069 bracket: opens or RESUMES, mints the has_patient_access grant, writes its own
  -- purpose-carrying READ row, and returns {encounter_id, correlation_id, record}.
  v_bootstrap := public.api_start_treatment_encounter(
                   v_appt.patient_id, v_appt.organization_id, 'treatment');
  v_encounter := (v_bootstrap->>'encounter_id')::uuid;

  -- Stamp the link under the DEFINER marker, which names THIS appointment and nothing else. The
  -- BEFORE guard in section (2) is what refuses every other writer.
  PERFORM set_config('wumi.appointment_stamp', v_appt.id::text, true);

  UPDATE public.encounters
     SET appointment_id = v_appt.id,
         updated_at     = now()
   WHERE id = v_encounter;

  PERFORM set_config('wumi.appointment_stamp', '', true);

  INSERT INTO authz.audit_log
    (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(v_appt.organization_id)),
    'patients',
    v_appt.patient_id,
    'READ',
    jsonb_build_object(
      'op',              'arrive',
      'appointment_id',  v_appt.id::text,
      'patient_id',      v_appt.patient_id::text,
      'organization_id', v_appt.organization_id::text,
      'encounter_id',    v_encounter::text,
      'resumed',         v_resumed,
      'arrived_by',      v_uid::text
    )
  );

  RETURN jsonb_build_object(
    'arrived',        true,
    'id',             v_appt.id,
    'status',         v_appt.status,
    'encounter_id',   v_encounter,
    'correlation_id', v_bootstrap->>'correlation_id',
    'resumed',        v_resumed,
    'record',         v_bootstrap->'record');
END;
$function$;
