-- Preserve the existing clinical arrival and booking contracts for installed clients.
-- The portal has a durable retry receipt; front-desk arrival is separate from
-- opening an encounter so reception does not acquire a treatment grant.

CREATE TABLE IF NOT EXISTS authz.patient_booking_requests (
  actor_uid uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  request_id uuid NOT NULL,
  appointment_id uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  PRIMARY KEY (actor_uid, request_id)
);
ALTER TABLE authz.patient_booking_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.patient_booking_requests FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.api_book_patient_appointment(
  p_patient_id uuid,
  p_practitioner_id uuid,
  p_organization_id uuid,
  p_start_time timestamptz,
  p_end_time timestamptz,
  p_request_id uuid,
  p_description text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_description text := NULLIF(btrim(p_description), '');
  v_existing public.appointments%ROWTYPE;
  v_result jsonb;
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_patient_id IS NULL OR p_practitioner_id IS NULL OR p_organization_id IS NULL
     OR p_request_id IS NULL OR p_start_time IS NULL OR p_end_time IS NULL
     OR NOT isfinite(p_start_time) OR NOT isfinite(p_end_time)
     OR p_end_time <= p_start_time OR length(v_description) > 120 THEN
    RETURN jsonb_build_object('booked', false, 'reason', 'invalid_arguments');
  END IF;

  -- Recheck current authority before returning a prior receipt.
  IF authz.is_active(v_actor) IS NOT TRUE OR NOT EXISTS (
    SELECT 1 FROM public.patients p
    WHERE p.id = p_patient_id AND p.merged_into IS NULL AND (
      p.user_id = v_actor OR EXISTS (
        SELECT 1 FROM public.patient_relationships r
        WHERE r.patient_id = p.id AND r.proxy_user_id = v_actor AND r.status = 'active'
      )
    )
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('patient_booking', 60, 3600);
  PERFORM pg_advisory_xact_lock(hashtextextended('patient-book:' || v_actor || ':' || p_request_id, 0));
  SELECT a.* INTO v_existing
  FROM authz.patient_booking_requests AS r
  JOIN public.appointments AS a ON a.id = r.appointment_id
  WHERE r.actor_uid = v_actor AND r.request_id = p_request_id
  FOR SHARE OF a;

  IF FOUND THEN
    IF v_existing.previous_appointment_id IS NOT NULL OR
       ROW(v_existing.patient_id, v_existing.practitioner_id, v_existing.organization_id,
           v_existing.start_time, v_existing.end_time, v_existing.description)
       IS DISTINCT FROM ROW(p_patient_id, p_practitioner_id, p_organization_id,
                            p_start_time, p_end_time, v_description) THEN
      RETURN jsonb_build_object('booked', false, 'reason', 'request_changed');
    END IF;
    IF v_existing.status <> 'booked' THEN
      RETURN jsonb_build_object('booked', false, 'reason', 'booking_no_longer_current');
    END IF;
    RETURN jsonb_build_object('booked', true, 'id', v_existing.id,
                              'status', v_existing.status, 'reused', true);
  END IF;

  v_result := public.api_book_appointment(p_patient_id, p_practitioner_id, p_organization_id,
                                        p_start_time, p_end_time, false, NULL, v_description);
  IF (v_result->>'booked')::boolean IS TRUE THEN
    INSERT INTO authz.patient_booking_requests (actor_uid, request_id, appointment_id)
    VALUES (v_actor, p_request_id, (v_result->>'id')::uuid);
  END IF;
  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.api_reschedule_patient_appointment(
  p_appointment_id uuid, p_start_time timestamptz, p_end_time timestamptz, p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_original public.appointments%ROWTYPE;
  v_existing public.appointments%ROWTYPE;
  v_result jsonb;
BEGIN
  IF authz.is_active(v_actor) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_appointment_id IS NULL OR p_request_id IS NULL OR p_start_time IS NULL OR p_end_time IS NULL
     OR NOT isfinite(p_start_time) OR NOT isfinite(p_end_time) OR p_end_time <= p_start_time THEN
    RETURN jsonb_build_object('rescheduled', false, 'reason', 'invalid_arguments');
  END IF;

  PERFORM authz.rate_limit('patient_booking', 60, 3600);
  PERFORM pg_advisory_xact_lock(hashtextextended('patient-book:' || v_actor || ':' || p_request_id, 0));
  SELECT a.* INTO v_original FROM public.appointments AS a
  JOIN public.patients AS p ON p.id = a.patient_id AND p.merged_into IS NULL
  WHERE a.id = p_appointment_id AND (
    p.user_id = v_actor OR EXISTS (
      SELECT 1 FROM public.patient_relationships AS r
      WHERE r.patient_id = p.id AND r.proxy_user_id = v_actor AND r.status = 'active'
    )
  )
  FOR UPDATE OF a;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT a.* INTO v_existing
  FROM authz.patient_booking_requests AS r JOIN public.appointments AS a ON a.id = r.appointment_id
  WHERE r.actor_uid = v_actor AND r.request_id = p_request_id
  FOR SHARE OF a;
  IF FOUND THEN
    IF ROW(v_existing.previous_appointment_id, v_existing.start_time, v_existing.end_time)
       IS DISTINCT FROM ROW(v_original.id, p_start_time, p_end_time) THEN
      RETURN jsonb_build_object('rescheduled', false, 'reason', 'request_changed');
    END IF;
    IF v_existing.status <> 'booked' THEN
      RETURN jsonb_build_object('rescheduled', false, 'reason', 'booking_no_longer_current');
    END IF;
    RETURN jsonb_build_object('rescheduled', true, 'id', v_existing.id, 'reused', true);
  END IF;

  IF EXISTS (SELECT 1 FROM public.dental_reservations AS r WHERE r.id = v_original.id) THEN
    RETURN jsonb_build_object('rescheduled', false, 'reason', 'dental_calendar_required');
  END IF;
  IF v_original.status NOT IN ('booked', 'pending') OR v_original.start_time <= now() THEN
    RETURN jsonb_build_object('rescheduled', false, 'reason', 'not_reschedulable');
  END IF;
  IF v_original.start_time = p_start_time AND v_original.end_time = p_end_time THEN
    RETURN jsonb_build_object('rescheduled', false, 'reason', 'request_unchanged');
  END IF;

  v_result := public.api_reschedule_appointment(v_original.id, p_start_time, p_end_time, false, NULL);
  IF (v_result->>'rescheduled')::boolean IS TRUE THEN
    INSERT INTO authz.patient_booking_requests (actor_uid, request_id, appointment_id)
    VALUES (v_actor, p_request_id, (v_result->>'id')::uuid);
  ELSIF v_result ? 'next_free' THEN
    v_result := v_result || jsonb_build_object('alternatives', v_result->'next_free');
  END IF;
  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.api_reception_check_in_slots(
  p_organization_id uuid, p_patient_id uuid
)
RETURNS TABLE (id uuid, status text, start_time_local timestamp, practitioner_label text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_day date;
BEGIN
  IF p_organization_id IS NULL OR authz.is_active(v_actor) IS NOT TRUE
     OR authz.has_permission('appointment.write', p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('staff_inbox', 600, 3600);
  v_day := (now() AT TIME ZONE authz.facility_zone(p_organization_id))::date;
  RETURN QUERY
    SELECT a.id, a.status, a.start_time_local,
           concat_ws(' ', pr.given_name, pr.family_name)
    FROM public.appointments AS a
    LEFT JOIN public.practitioners AS pr ON pr.id = a.practitioner_id
    WHERE a.organization_id = p_organization_id AND a.patient_id = p_patient_id
      AND a.status IN ('booked', 'arrived')
      AND a.start_time_local >= v_day::timestamp
      AND a.start_time_local < (v_day + 1)::timestamp
    ORDER BY a.start_time_local, a.id
    LIMIT 30;
END;
$$;

CREATE OR REPLACE FUNCTION public.api_transition_reception_appointment(
  p_organization_id uuid, p_appointment_id uuid, p_patient_id uuid,
  p_transition text, p_identity_confirmed boolean DEFAULT false, p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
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

  UPDATE public.appointments AS a SET status = 'arrived', updated_at = now() WHERE a.id = v_appt.id;
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_actor, authz.current_role_at(p_organization_id), 'patients', p_patient_id, 'READ',
    jsonb_build_object('op', 'arrive', 'organization_id', p_organization_id,
                       'appointment_id', v_appt.id, 'identity_confirmed', true)
  );

  RETURN jsonb_build_object('arrived', true, 'id', v_appt.id, 'reused', false);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_open_arrived_consultation(
  p_organization_id uuid, p_appointment_id uuid, p_patient_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_appt public.appointments%ROWTYPE;
  v_encounter uuid;
  v_previous_stamp text;
  v_reused boolean;
BEGIN
  IF p_organization_id IS NULL OR authz.is_active(v_actor) IS NOT TRUE
     OR authz.has_permission('encounter.write', p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  SELECT a.* INTO v_appt FROM public.appointments AS a
  JOIN public.practitioners AS pr ON pr.id = a.practitioner_id
  WHERE a.organization_id = p_organization_id AND a.id = p_appointment_id
    AND a.patient_id = p_patient_id AND pr.user_id = v_actor AND pr.active
  FOR UPDATE OF a;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('opened', false, 'reason', 'appointment_context_changed');
  END IF;
  IF v_appt.status <> 'arrived' THEN
    RETURN jsonb_build_object('opened', false, 'reason', 'not_arrivable');
  END IF;

  SELECT e.id INTO v_encounter FROM public.encounters AS e
  WHERE e.appointment_id = v_appt.id AND e.patient_id = p_patient_id
    AND e.organization_id = p_organization_id AND e.recorded_by = v_actor
    AND e.status = 'in-progress'
  ORDER BY e.period_start DESC, e.id
  LIMIT 1;
  v_reused := FOUND;

  IF NOT v_reused THEN
    IF EXISTS (SELECT 1 FROM public.encounters AS e WHERE e.appointment_id = v_appt.id) THEN
      RETURN jsonb_build_object('opened', false, 'reason', 'appointment_encounter_requires_review');
    END IF;

    v_previous_stamp := COALESCE(current_setting('wumi.appointment_stamp', true), '');
    PERFORM set_config('wumi.appointment_stamp', v_appt.id::text, true);
    INSERT INTO public.encounters (
      patient_id, organization_id, appointment_id, status, class_code, period_start, recorded_by
    ) VALUES (
      p_patient_id, p_organization_id, v_appt.id, 'in-progress', 'AMB', now(), v_actor
    ) RETURNING id INTO v_encounter;
    PERFORM set_config('wumi.appointment_stamp', v_previous_stamp, true);
  END IF;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_actor, authz.current_role_at(p_organization_id), 'patients', p_patient_id, 'READ',
    jsonb_build_object('op', 'treatment_open', 'purpose', 'treatment',
                       'correlation_id', gen_random_uuid(), 'encounter_id', v_encounter,
                       'organization_id', p_organization_id, 'appointment_id', v_appt.id)
  );

  RETURN jsonb_build_object('opened', true, 'encounter_id', v_encounter, 'reused', v_reused);
END;
$$;

REVOKE ALL ON FUNCTION public.api_book_patient_appointment(uuid,uuid,uuid,timestamptz,timestamptz,uuid,text),
  public.api_reschedule_patient_appointment(uuid,timestamptz,timestamptz,uuid),
  public.api_reception_check_in_slots(uuid,uuid),
  public.api_transition_reception_appointment(uuid,uuid,uuid,text,boolean,text),
  public.api_open_arrived_consultation(uuid,uuid,uuid)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.api_book_patient_appointment(uuid,uuid,uuid,timestamptz,timestamptz,uuid,text),
  public.api_reschedule_patient_appointment(uuid,timestamptz,timestamptz,uuid),
  public.api_reception_check_in_slots(uuid,uuid),
  public.api_transition_reception_appointment(uuid,uuid,uuid,text,boolean,text),
  public.api_open_arrived_consultation(uuid,uuid,uuid)
TO authenticated;
