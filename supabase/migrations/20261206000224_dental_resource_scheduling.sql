-- Chair and assistant reservations extend the canonical appointment lifecycle.
-- Patients and channel adapters continue to use their existing entry points until
-- they have facility-approved resource selection and patient/proxy authorization.

CREATE TABLE authz.dental_enabled_facilities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL UNIQUE REFERENCES public.facilities (id)
);
ALTER TABLE authz.dental_enabled_facilities ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.dental_enabled_facilities FROM PUBLIC, anon, authenticated;
CREATE TRIGGER dental_enabled_facilities_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.dental_enabled_facilities
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE FUNCTION authz.dental_enabled(p_organization_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM authz.dental_enabled_facilities f WHERE f.organization_id = p_organization_id
  )
$$;

CREATE TABLE public.dental_resources (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities (id),
  kind text NOT NULL CHECK (kind IN ('chair', 'assistant')),
  label text NOT NULL CHECK (char_length(btrim(label)) BETWEEN 1 AND 100),
  UNIQUE (organization_id, id)
);

CREATE UNIQUE INDEX dental_resources_label_by_kind
  ON public.dental_resources (organization_id, kind, lower(label));

CREATE TABLE public.dental_reservations (
  id uuid PRIMARY KEY REFERENCES public.appointments (id) ON DELETE CASCADE,
  organization_id uuid NOT NULL REFERENCES public.facilities (id),
  practitioner_id uuid NOT NULL REFERENCES public.practitioners (id),
  chair_id uuid NOT NULL,
  assistant_id uuid NOT NULL,
  occupied tstzrange NOT NULL CHECK (NOT isempty(occupied)),
  active boolean NOT NULL,
  replaces_id uuid UNIQUE,
  request_actor uuid,
  request_id uuid,
  FOREIGN KEY (organization_id, chair_id)
    REFERENCES public.dental_resources (organization_id, id),
  FOREIGN KEY (organization_id, assistant_id)
    REFERENCES public.dental_resources (organization_id, id),
  CHECK (chair_id <> assistant_id),
  CHECK ((request_actor IS NULL) = (request_id IS NULL)),
  UNIQUE (organization_id, request_actor, request_id),
  CONSTRAINT dental_reservations_chair_overlap
    EXCLUDE USING gist (chair_id WITH =, occupied WITH &&) WHERE (active),
  CONSTRAINT dental_reservations_assistant_overlap
    EXCLUDE USING gist (assistant_id WITH =, occupied WITH &&) WHERE (active),
  CONSTRAINT dental_reservations_practitioner_overlap
    EXCLUDE USING gist (practitioner_id WITH =, occupied WITH &&) WHERE (active)
);

ALTER TABLE public.dental_resources ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.dental_reservations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.dental_resources, public.dental_reservations FROM PUBLIC, anon, authenticated;

CREATE TRIGGER dental_resources_audit AFTER INSERT OR UPDATE OR DELETE ON public.dental_resources
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
CREATE TRIGGER dental_resources_write_guard BEFORE INSERT OR UPDATE OR DELETE ON public.dental_resources
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();
CREATE TRIGGER dental_reservations_audit AFTER INSERT OR UPDATE OR DELETE ON public.dental_reservations
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE FUNCTION authz.can_schedule_dental(p_organization_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT p_organization_id IS NOT NULL AND (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('appointment.write', p_organization_id))
$$;

CREATE FUNCTION authz.dental_practitioners(p_organization_id uuid)
RETURNS TABLE (id uuid, given_name text, family_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT p.id, p.given_name, p.family_name
  FROM public.practitioners p
  WHERE p.active AND (SELECT authz.is_active(p.user_id)) AND EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = p.user_id AND fm.facility_id = p_organization_id AND fm.role = 'doctor'
      AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now())
  )
$$;

CREATE FUNCTION authz.valid_dental_resources(
  p_organization_id uuid,
  p_chair_id uuid,
  p_assistant_id uuid
)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.dental_resources r
    WHERE r.organization_id = p_organization_id AND r.id = p_chair_id AND r.kind = 'chair'
  ) AND EXISTS (
    SELECT 1 FROM public.dental_resources r
    WHERE r.organization_id = p_organization_id AND r.id = p_assistant_id AND r.kind = 'assistant'
  )
$$;

CREATE FUNCTION authz.dental_open_slots(
  p_organization_id uuid,
  p_practitioner_id uuid,
  p_chair_id uuid,
  p_assistant_id uuid,
  p_date date
)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT COALESCE(jsonb_agg(s.slot ORDER BY (s.slot->>'start')::timestamptz), '[]'::jsonb)
  FROM jsonb_array_elements(public.api_get_available_slots_unbudgeted(
    p_practitioner_id, p_organization_id, p_date
  )) AS s(slot)
  WHERE NOT (s.slot->>'taken')::boolean AND NOT EXISTS (
    SELECT 1 FROM public.dental_reservations r
    WHERE r.active AND (
      r.chair_id = p_chair_id OR r.assistant_id = p_assistant_id
      OR r.practitioner_id = p_practitioner_id
    )
    AND r.occupied && tstzrange((s.slot->>'start')::timestamptz, (s.slot->>'end')::timestamptz, '[)')
  )
$$;

CREATE FUNCTION public.api_list_dental_resources(p_organization_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  IF NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'dental_not_enabled');
  END IF;

  PERFORM authz.rate_limit('scheduling_read', 600, 3600);
  RETURN jsonb_build_object(
    'ok', true,
    'can_manage', (SELECT authz.has_permission('availability.write', p_organization_id)),
    'practitioners', (
      SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY p.family_name, p.given_name, p.id), '[]'::jsonb)
      FROM authz.dental_practitioners(p_organization_id) p
    ),
    'resources', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'label', label)
        ORDER BY kind, label, id), '[]'::jsonb)
      FROM public.dental_resources WHERE organization_id = p_organization_id
    )
  );
END;
$$;

CREATE FUNCTION public.api_add_dental_resource(
  p_organization_id uuid,
  p_kind text,
  p_label text
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_resource_id uuid;
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id)
     OR NOT (SELECT authz.has_permission('availability.write', p_organization_id)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  IF NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'dental_not_enabled');
  END IF;

  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  IF p_kind IS NULL OR p_kind NOT IN ('chair', 'assistant')
     OR p_label IS NULL OR char_length(btrim(p_label)) NOT BETWEEN 1 AND 100 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_arguments');
  END IF;

  INSERT INTO public.dental_resources (organization_id, kind, label)
  VALUES (p_organization_id, p_kind, btrim(p_label))
  ON CONFLICT (organization_id, kind, lower(label)) DO NOTHING
  RETURNING id INTO v_resource_id;

  IF v_resource_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'duplicate_resource');
  END IF;
  RETURN jsonb_build_object('ok', true, 'resource_id', v_resource_id);
END;
$$;

CREATE FUNCTION public.api_get_dental_slots(
  p_organization_id uuid,
  p_practitioner_id uuid,
  p_chair_id uuid,
  p_assistant_id uuid,
  p_date date
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  IF NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'dental_not_enabled');
  END IF;

  PERFORM authz.rate_limit('slot_read', 300, 3600);
  IF p_practitioner_id IS NULL OR p_date IS NULL OR NOT isfinite(p_date) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_arguments');
  END IF;
  IF NOT authz.valid_dental_resources(p_organization_id, p_chair_id, p_assistant_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_resources');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM authz.dental_practitioners(p_organization_id) p WHERE p.id = p_practitioner_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_practitioner');
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'timezone', authz.facility_zone(p_organization_id),
    'slots', authz.dental_open_slots(
      p_organization_id, p_practitioner_id, p_chair_id, p_assistant_id, p_date)
  );
END;
$$;

CREATE FUNCTION public.api_book_dental_appointment(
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
  IF NOT authz.can_schedule_dental(p_organization_id) THEN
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

-- Canonical cancellation and rescheduling operate on appointments. Keep their
-- dental reservations in the same transaction so a conflict restores the old slot.
CREATE FUNCTION authz.sync_dental_reservation()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_previous public.dental_reservations%ROWTYPE;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NOT EXISTS (SELECT 1 FROM public.dental_reservations WHERE id = OLD.id) THEN
      RETURN NEW;
    END IF;
    IF ROW(NEW.organization_id, NEW.practitioner_id, NEW.start_time, NEW.end_time,
           NEW.previous_appointment_id, NEW.is_overbook)
       IS DISTINCT FROM ROW(OLD.organization_id, OLD.practitioner_id, OLD.start_time, OLD.end_time,
                            OLD.previous_appointment_id, OLD.is_overbook) THEN
      RAISE EXCEPTION 'dental_reschedule_required' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.status IS DISTINCT FROM OLD.status THEN
      UPDATE public.dental_reservations
      SET active = NEW.status IN ('booked', 'arrived', 'checked-in', 'fulfilled', 'pending')
      WHERE id = NEW.id;
    END IF;
  ELSIF NEW.previous_appointment_id IS NOT NULL THEN
    SELECT * INTO v_previous FROM public.dental_reservations WHERE id = NEW.previous_appointment_id;
    IF FOUND THEN
      -- The canonical reschedule cancels the previous row first. Claimed predecessors
      -- can only have one replacement, even if a second concurrent writer saw it active.
      IF v_previous.active OR NEW.is_overbook OR NEW.status <> 'booked'
         OR NEW.organization_id IS DISTINCT FROM v_previous.organization_id
         OR NEW.practitioner_id IS DISTINCT FROM v_previous.practitioner_id
         OR NOT EXISTS (
           SELECT 1 FROM public.appointments a
           WHERE a.id = v_previous.id AND a.status = 'cancelled' AND a.cancellation_reason = 'rescheduled'
             AND a.patient_id = NEW.patient_id
         ) THEN
        RAISE EXCEPTION 'dental_reschedule_conflict' USING ERRCODE = '23P01';
      END IF;
      INSERT INTO public.dental_reservations (
        id, organization_id, practitioner_id, chair_id, assistant_id, occupied, active, replaces_id
      ) VALUES (
        NEW.id, NEW.organization_id, NEW.practitioner_id, v_previous.chair_id, v_previous.assistant_id,
        tstzrange(NEW.start_time, NEW.end_time, '[)'), true, v_previous.id
      ) ON CONFLICT (replaces_id) DO NOTHING;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'dental_reschedule_conflict' USING ERRCODE = '23P01';
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER sync_dental_reservation AFTER INSERT OR UPDATE ON public.appointments
  FOR EACH ROW EXECUTE FUNCTION authz.sync_dental_reservation();

-- Serialize the canonical reschedule's read and cancellation with a competing
-- cancellation or move. Preserve the existing operation for ordinary appointments.
ALTER FUNCTION public.api_reschedule_appointment(uuid, timestamptz, timestamptz, boolean, text)
  RENAME TO api_reschedule_appointment_before_dental;
REVOKE ALL ON FUNCTION public.api_reschedule_appointment_before_dental(
  uuid, timestamptz, timestamptz, boolean, text)
FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.api_reschedule_appointment(
  p_appointment_id uuid,
  p_new_start timestamptz,
  p_new_end timestamptz,
  p_is_overbook boolean DEFAULT false,
  p_overbook_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_appointment public.appointments%ROWTYPE;
  v_result jsonb;
  v_actor uuid := (SELECT auth.uid());
BEGIN
  IF EXISTS (SELECT 1 FROM public.dental_reservations WHERE id = p_appointment_id) THEN
    SELECT * INTO v_appointment FROM public.appointments WHERE id = p_appointment_id;
    IF v_actor IS NULL OR NOT (SELECT authz.is_active(v_actor)) OR NOT (
      authz.can_schedule_dental(v_appointment.organization_id)
      OR (SELECT authz.is_patient_self(v_appointment.patient_id))
      OR EXISTS (
        SELECT 1 FROM public.patient_relationships r
        WHERE r.patient_id = v_appointment.patient_id AND r.proxy_user_id = v_actor AND r.status = 'active'
      )
    ) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    PERFORM authz.rate_limit('dental_move', 300, 3600);
    -- Dental moves always retain the original team and capacity rule.
    IF COALESCE(p_is_overbook, false) THEN
      RETURN jsonb_build_object('rescheduled', false, 'reason', 'dental_overbook_unavailable', 'id', p_appointment_id);
    END IF;
    PERFORM 1 FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
    IF NOT EXISTS (
      SELECT 1 FROM authz.dental_practitioners(v_appointment.organization_id) p
      WHERE p.id = v_appointment.practitioner_id
    ) THEN
      RETURN jsonb_build_object('rescheduled', false, 'reason', 'invalid_practitioner', 'id', p_appointment_id);
    END IF;
  END IF;

  v_result := public.api_reschedule_appointment_before_dental(
    p_appointment_id, p_new_start, p_new_end, p_is_overbook, p_overbook_reason);

  -- The old advisory result knows only provider capacity. Do not offer a chair
  -- or assistant conflict as a valid alternative in the ordinary appointment UI.
  IF v_appointment.id IS NOT NULL AND v_result ? 'next_free' THEN
    v_result := v_result || jsonb_build_object('next_free', '[]'::jsonb);
  END IF;
  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.api_reschedule_appointment(uuid, timestamptz, timestamptz, boolean, text)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_reschedule_appointment(uuid, timestamptz, timestamptz, boolean, text)
TO authenticated;

REVOKE ALL ON FUNCTION authz.dental_enabled(uuid),
  authz.can_schedule_dental(uuid),
  authz.dental_practitioners(uuid),
  authz.valid_dental_resources(uuid, uuid, uuid),
  authz.dental_open_slots(uuid, uuid, uuid, uuid, date),
  authz.sync_dental_reservation()
FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.api_list_dental_resources(uuid),
  public.api_add_dental_resource(uuid, text, text),
  public.api_get_dental_slots(uuid, uuid, uuid, uuid, date),
  public.api_book_dental_appointment(uuid, uuid, uuid, uuid, uuid, timestamptz, timestamptz, uuid)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.api_list_dental_resources(uuid),
  public.api_add_dental_resource(uuid, text, text),
  public.api_get_dental_slots(uuid, uuid, uuid, uuid, date),
  public.api_book_dental_appointment(uuid, uuid, uuid, uuid, uuid, timestamptz, timestamptz, uuid)
TO authenticated;
