-- A facility explicitly configures the team offered for patient self-booking.
-- The same appointment and resource transaction still owns the reservation.
CREATE TABLE authz.dental_online_team (
  id uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  organization_id uuid PRIMARY KEY REFERENCES public.facilities(id),
  practitioner_id uuid NOT NULL REFERENCES public.practitioners(id),
  chair_id uuid NOT NULL REFERENCES public.dental_resources(id),
  assistant_id uuid NOT NULL REFERENCES public.dental_resources(id),
  enabled boolean NOT NULL DEFAULT false
);
ALTER TABLE authz.dental_online_team ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.dental_online_team FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER dental_online_team_audit AFTER INSERT OR UPDATE OR DELETE ON authz.dental_online_team
FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TABLE authz.whatsapp_portal_reply_budget (
  connection_id uuid NOT NULL REFERENCES authz.dental_whatsapp_connections(id),
  sender_key text NOT NULL CHECK (sender_key ~ '^[0-9a-f]{64}$'),
  bucket bigint NOT NULL,
  replies integer NOT NULL CHECK (replies BETWEEN 1 AND 4),
  PRIMARY KEY (connection_id,sender_key,bucket)
);
ALTER TABLE authz.whatsapp_portal_reply_budget ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.whatsapp_portal_reply_budget FROM PUBLIC,anon,authenticated,service_role;

-- A message asks for a fixed public entry point. No chart or session lookup.
-- The event claim and sender rate limit precede an external send. An ambiguous
-- provider result is not sent a second time on a duplicate delivery.
CREATE FUNCTION public.worker_claim_whatsapp_portal_reply(
  p_account_id text,p_number_id text,p_event_id text,p_sender_key text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_conn authz.dental_whatsapp_connections%ROWTYPE;
DECLARE v_bucket bigint := floor(extract(epoch FROM now()) / 600);
BEGIN
  IF p_event_id IS NULL OR length(p_event_id) NOT BETWEEN 1 AND 256
    OR p_sender_key IS NULL OR p_sender_key !~ '^[0-9a-f]{64}$' THEN RETURN NULL; END IF;
  SELECT * INTO v_conn FROM authz.dental_whatsapp_connections
    WHERE account_id = p_account_id AND number_id = p_number_id AND enabled;
  IF NOT FOUND OR authz.dental_enabled(v_conn.organization_id) IS NOT TRUE THEN RETURN NULL; END IF;
  DELETE FROM authz.whatsapp_portal_reply_budget WHERE connection_id = v_conn.id AND bucket < v_bucket - 12;
  INSERT INTO authz.dental_whatsapp_events(connection_id,provider_event_id)
    VALUES(v_conn.id,p_event_id) ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN NULL; END IF;
  INSERT INTO authz.whatsapp_portal_reply_budget(connection_id,sender_key,bucket,replies)
    VALUES(v_conn.id,p_sender_key,v_bucket,1)
    ON CONFLICT (connection_id,sender_key,bucket) DO UPDATE
      SET replies = whatsapp_portal_reply_budget.replies+1 WHERE whatsapp_portal_reply_budget.replies < 4;
  IF NOT FOUND THEN RETURN NULL; END IF;
  RETURN v_conn.organization_id;
END;
$$;

CREATE FUNCTION public.api_my_online_dental_calendar(p_organization_id uuid,p_date date DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_team authz.dental_online_team%ROWTYPE;
DECLARE v_zone text;
DECLARE v_day date;
DECLARE v_today date;
DECLARE v_patient uuid;
DECLARE v_slots jsonb := '[]'::jsonb;
DECLARE v_upcoming jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE OR authz.dental_enabled(p_organization_id) IS NOT TRUE THEN
    RETURN jsonb_build_object('ok',false);
  END IF;
  PERFORM authz.rate_limit('scheduling_read',300,3600);
  SELECT p.id INTO v_patient FROM public.patients p WHERE p.user_id = auth.uid() AND p.merged_into IS NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'reason','link_patient'); END IF;
  SELECT * INTO v_team FROM authz.dental_online_team WHERE organization_id = p_organization_id AND enabled;
  IF NOT FOUND OR authz.valid_dental_resources(p_organization_id,v_team.chair_id,v_team.assistant_id) IS NOT TRUE
    OR NOT EXISTS (SELECT 1 FROM authz.dental_practitioners(p_organization_id) p WHERE p.id = v_team.practitioner_id)
  THEN RETURN jsonb_build_object('ok',false,'reason','calendar_unavailable'); END IF;
  v_zone := authz.facility_zone(p_organization_id);
  v_today := (now() AT TIME ZONE v_zone)::date;
  v_day := COALESCE(p_date,v_today);
  IF NOT isfinite(v_day) OR v_day < v_today OR v_day >= v_today + 15 THEN
    RETURN jsonb_build_object('ok',false,'reason','date_unavailable');
  END IF;
  v_slots := authz.dental_open_slots(p_organization_id,v_team.practitioner_id,v_team.chair_id,v_team.assistant_id,v_day);
  SELECT COALESCE(jsonb_agg(to_jsonb(visit) ORDER BY visit.start_time),'[]'::jsonb)
  INTO v_upcoming FROM (
    SELECT a.id,a.start_time FROM public.appointments a JOIN public.dental_reservations r ON r.id = a.id
    WHERE a.organization_id = p_organization_id AND a.patient_id = v_patient
      AND a.status = 'booked' AND a.start_time > now() AND r.practitioner_id = v_team.practitioner_id
      AND r.chair_id = v_team.chair_id AND r.assistant_id = v_team.assistant_id
    ORDER BY a.start_time LIMIT 30
  ) visit;
  RETURN jsonb_build_object('ok',true,'facility',(SELECT name FROM public.facilities WHERE id = p_organization_id),
    'timezone',v_zone,'today',v_today,'date',v_day,'slots',v_slots,'upcoming',v_upcoming);
END;
$$;

CREATE FUNCTION public.api_commit_online_dental_slot(
  p_organization_id uuid,p_start timestamptz,p_end timestamptz,p_request_id uuid,p_appointment_id uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_team authz.dental_online_team%ROWTYPE;
DECLARE v_patient uuid;
DECLARE v_current public.appointments%ROWTYPE;
DECLARE v_result jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE OR authz.dental_enabled(p_organization_id) IS NOT TRUE THEN
    RETURN jsonb_build_object('ok',false,'reason','not_authorized');
  END IF;
  PERFORM authz.rate_limit('online_dental_change',60,3600);
  SELECT p.id INTO v_patient FROM public.patients p WHERE p.user_id = auth.uid() AND p.merged_into IS NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'reason','link_patient'); END IF;
  SELECT * INTO v_team FROM authz.dental_online_team WHERE organization_id = p_organization_id AND enabled FOR SHARE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'reason','calendar_unavailable'); END IF;
  IF p_appointment_id IS NULL THEN
    RETURN public.api_book_dental_appointment(p_organization_id,v_patient,v_team.practitioner_id,
      v_team.chair_id,v_team.assistant_id,p_start,p_end,p_request_id);
  END IF;
  SELECT a.* INTO v_current FROM public.appointments a JOIN public.dental_reservations r ON r.id = a.id
    WHERE a.id = p_appointment_id AND a.patient_id = v_patient AND a.organization_id = p_organization_id
      AND r.practitioner_id = v_team.practitioner_id AND r.chair_id = v_team.chair_id
      AND r.assistant_id = v_team.assistant_id FOR UPDATE OF a;
  IF NOT FOUND OR v_current.status <> 'booked' OR v_current.start_time <= now() OR
    p_start IS NULL OR p_end IS NULL OR NOT isfinite(p_start) OR NOT isfinite(p_end) OR p_start >= now() + interval '15 days'
    OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(authz.dental_open_slots(
      p_organization_id,v_team.practitioner_id,v_team.chair_id,v_team.assistant_id,
      (p_start AT TIME ZONE authz.facility_zone(p_organization_id))::date
    )) slot WHERE (slot->>'start')::timestamptz = p_start AND (slot->>'end')::timestamptz = p_end)
    THEN RETURN jsonb_build_object('ok',false,'reason','slot_unavailable'); END IF;

  v_result := public.api_reschedule_appointment(p_appointment_id,p_start,p_end,false,NULL);
  RETURN v_result || jsonb_build_object('ok',COALESCE((v_result->>'rescheduled')::boolean,false));
END;
$$;
REVOKE ALL ON FUNCTION public.worker_claim_whatsapp_portal_reply(text,text,text,text),
  public.api_my_online_dental_calendar(uuid,date), public.api_commit_online_dental_slot(uuid,timestamptz,timestamptz,uuid,uuid)
FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.worker_claim_whatsapp_portal_reply(text,text,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION public.api_my_online_dental_calendar(uuid,date),
  public.api_commit_online_dental_slot(uuid,timestamptz,timestamptz,uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_book_dental_appointment(
  p_organization_id uuid,
  p_patient_id uuid,
  p_practitioner_id uuid,
  p_chair_id uuid,
  p_assistant_id uuid,
  p_start_time timestamptz,
  p_end_time timestamptz,
  p_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_request record;
  v_result jsonb;
  v_appointment_id uuid;
BEGIN
  IF authz.can_schedule_dental(p_organization_id) IS NOT TRUE AND NOT (
    authz.is_active(v_actor) IS TRUE AND authz.is_patient_self(p_patient_id) IS TRUE
    AND EXISTS (SELECT 1 FROM authz.dental_online_team t
      WHERE t.organization_id = p_organization_id AND t.practitioner_id = p_practitioner_id
        AND t.chair_id = p_chair_id AND t.assistant_id = p_assistant_id AND t.enabled)
  ) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  IF NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'dental_not_enabled');
  END IF;

  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  IF p_patient_id IS NULL OR p_practitioner_id IS NULL OR p_request_id IS NULL
     OR p_start_time IS NULL OR p_end_time IS NULL
     OR NOT isfinite(p_start_time) OR NOT isfinite(p_end_time) OR p_end_time <= p_start_time THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_arguments');
  END IF;

  -- Serialize retries of a request. Distinct requests arbitrate through the exclusion constraints.
  PERFORM pg_advisory_xact_lock(hashtextextended(
    'dental-book:' || p_organization_id || ':' || v_actor || ':' || p_request_id, 0));
  SELECT r.id, r.chair_id, r.assistant_id, a.patient_id, a.practitioner_id, a.start_time, a.end_time,
         a.status INTO v_request
  FROM public.dental_reservations r JOIN public.appointments a ON a.id = r.id
  WHERE r.organization_id = p_organization_id AND r.request_actor = v_actor AND r.request_id = p_request_id;

  IF FOUND THEN
    IF ROW(p_patient_id, p_practitioner_id, p_chair_id, p_assistant_id, p_start_time, p_end_time)
       IS DISTINCT FROM ROW(v_request.patient_id, v_request.practitioner_id, v_request.chair_id,
                            v_request.assistant_id, v_request.start_time, v_request.end_time) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'request_changed');
    END IF;
    RETURN jsonb_build_object('ok', true, 'appointment_id', v_request.id, 'reused', true, 'status', v_request.status);
  END IF;

  IF NOT authz.valid_dental_resources(p_organization_id, p_chair_id, p_assistant_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_resources');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM authz.dental_practitioners(p_organization_id) p WHERE p.id = p_practitioner_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_practitioner');
  END IF;

  IF authz.can_schedule_dental(p_organization_id) IS NOT TRUE AND (
    p_start_time >= now() + interval '15 days' OR NOT EXISTS (
      SELECT 1 FROM jsonb_array_elements(authz.dental_open_slots(
        p_organization_id,p_practitioner_id,p_chair_id,p_assistant_id,
        (p_start_time AT TIME ZONE authz.facility_zone(p_organization_id))::date
      )) slot WHERE (slot->>'start')::timestamptz = p_start_time AND (slot->>'end')::timestamptz = p_end_time
    )
  ) THEN RETURN jsonb_build_object('ok',false,'reason','slot_taken'); END IF;

  -- Both writes live in a subtransaction so a resource conflict rolls back the
  -- appointment, its audit rows and the reservation before offering alternatives.
  BEGIN
    v_result := public.api_book_appointment(
      p_patient_id, p_practitioner_id, p_organization_id, p_start_time, p_end_time,
      false, NULL, 'Dental appointment');
    IF (v_result->>'booked')::boolean THEN
      v_appointment_id := (v_result->>'id')::uuid;
      INSERT INTO public.dental_reservations (
        id, organization_id, practitioner_id, chair_id, assistant_id, occupied, active, request_actor, request_id
      ) VALUES (
        v_appointment_id, p_organization_id, p_practitioner_id, p_chair_id, p_assistant_id,
        tstzrange(p_start_time, p_end_time, '[)'), true, v_actor, p_request_id
      );
      RETURN jsonb_build_object('ok', true, 'appointment_id', v_appointment_id, 'reused', false, 'status', 'booked');
    END IF;
  EXCEPTION WHEN exclusion_violation THEN
    v_result := jsonb_build_object('reason', 'slot_taken');
  END;

  RETURN jsonb_build_object(
    'ok', false, 'reason', COALESCE(v_result->>'reason', 'booking_refused'), 'detail', v_result->>'detail',
    'alternatives', authz.dental_open_slots(p_organization_id, p_practitioner_id, p_chair_id, p_assistant_id,
      (p_start_time AT TIME ZONE authz.facility_zone(p_organization_id))::date)
  );
END;
$$;


CREATE FUNCTION public.api_cancel_online_dental_appointment(p_organization_id uuid,p_appointment_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_current public.appointments%ROWTYPE;
DECLARE v_result jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE THEN
    RETURN jsonb_build_object('ok',false);
  END IF;
  PERFORM authz.rate_limit('online_dental_change',60,3600);
  SELECT a.* INTO v_current FROM public.appointments a JOIN public.dental_reservations r ON r.id = a.id
    WHERE a.id = p_appointment_id AND a.organization_id = p_organization_id AND authz.is_patient_self(a.patient_id)
    FOR UPDATE OF a;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false); END IF;
  IF v_current.status = 'cancelled' AND v_current.cancellation_reason = 'Patient cancelled online' THEN
    RETURN jsonb_build_object('ok',true,'id',v_current.id);
  END IF;
  IF v_current.status <> 'booked' OR v_current.start_time <= now() THEN RETURN jsonb_build_object('ok',false); END IF;
  v_result := public.api_cancel_appointment(p_appointment_id,'Patient cancelled online');
  RETURN v_result || jsonb_build_object('ok',COALESCE((v_result->>'cancelled')::boolean,false));
END;
$$;
REVOKE ALL ON FUNCTION public.api_cancel_online_dental_appointment(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.api_cancel_online_dental_appointment(uuid,uuid) TO authenticated;
