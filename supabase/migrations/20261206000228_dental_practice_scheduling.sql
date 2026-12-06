-- A resource can have a weekly working window and a chair-only turnaround.
-- Persist the occupied range used at booking so edits affect new reservations.
ALTER TABLE public.dental_resources
  ADD COLUMN active boolean NOT NULL DEFAULT true,
  ADD COLUMN weekday_mask integer NOT NULL DEFAULT 127 CHECK (weekday_mask BETWEEN 1 AND 127),
  ADD COLUMN starts_at_local time,
  ADD COLUMN ends_at_local time,
  ADD COLUMN cleanup_minutes integer NOT NULL DEFAULT 0 CHECK (cleanup_minutes BETWEEN 0 AND 120),
  ADD CONSTRAINT dental_resource_hours CHECK (
    (starts_at_local IS NULL AND ends_at_local IS NULL)
    OR (starts_at_local IS NOT NULL AND ends_at_local IS NOT NULL AND starts_at_local < ends_at_local)
  ),
  ADD CONSTRAINT dental_resource_cleanup CHECK (kind = 'chair' OR cleanup_minutes = 0);

ALTER TABLE public.dental_reservations ADD COLUMN chair_occupied tstzrange;
UPDATE public.dental_reservations SET chair_occupied = occupied;
ALTER TABLE public.dental_reservations ALTER COLUMN chair_occupied SET NOT NULL;
ALTER TABLE public.dental_reservations
  ADD CONSTRAINT dental_chair_includes_procedure CHECK (chair_occupied @> occupied),
  DROP CONSTRAINT dental_reservations_chair_overlap,
  ADD CONSTRAINT dental_reservations_chair_overlap
    EXCLUDE USING gist (chair_id WITH =, chair_occupied WITH &&) WHERE (active);

CREATE FUNCTION authz.dental_resource_covers(
  p_resource public.dental_resources, p_start timestamptz, p_end timestamptz, p_zone text
)
RETURNS boolean LANGUAGE sql STABLE SET search_path = ''
AS $$
  SELECT p_resource.active
    AND (p_resource.weekday_mask & (1 << extract(dow FROM p_start AT TIME ZONE p_zone)::integer)) <> 0
    AND (p_end AT TIME ZONE p_zone) <= ((p_start AT TIME ZONE p_zone)::date + 1)::timestamp
    AND (
      p_resource.starts_at_local IS NULL
      OR ((p_start AT TIME ZONE p_zone) >= (p_start AT TIME ZONE p_zone)::date + p_resource.starts_at_local
          AND (p_end AT TIME ZONE p_zone) <= (p_start AT TIME ZONE p_zone)::date + p_resource.ends_at_local)
    )
$$;

CREATE FUNCTION authz.set_dental_chair_window()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_chair public.dental_resources%ROWTYPE;
  v_assistant public.dental_resources%ROWTYPE;
  v_chair_end timestamptz;
  v_zone text;
BEGIN
  -- Lock both policies in resource ID order. Capacity changes and bookers then
  -- have a single order even when the read-only projection was stale.
  PERFORM r.id FROM public.dental_resources r
  WHERE r.organization_id = NEW.organization_id AND r.id IN (NEW.chair_id, NEW.assistant_id)
  ORDER BY r.id FOR SHARE;
  SELECT * INTO v_chair FROM public.dental_resources r
  WHERE r.organization_id = NEW.organization_id AND r.id = NEW.chair_id AND r.kind = 'chair';
  SELECT * INTO v_assistant FROM public.dental_resources r
  WHERE r.organization_id = NEW.organization_id AND r.id = NEW.assistant_id AND r.kind = 'assistant';

  v_zone := authz.facility_zone(NEW.organization_id);
  v_chair_end := upper(NEW.occupied) + make_interval(mins => v_chair.cleanup_minutes);
  IF authz.dental_resource_covers(v_chair, lower(NEW.occupied), v_chair_end, v_zone) IS NOT TRUE
     OR authz.dental_resource_covers(v_assistant, lower(NEW.occupied), upper(NEW.occupied), v_zone) IS NOT TRUE THEN
    -- Existing booking/move operations translate this to their shared recovery shape.
    RAISE EXCEPTION 'dental_resource_outside_working_time' USING ERRCODE = '23P01';
  END IF;
  NEW.chair_occupied := tstzrange(lower(NEW.occupied), v_chair_end, '[)');
  RETURN NEW;
END;
$$;

CREATE TRIGGER dental_chair_window_before_insert
  BEFORE INSERT ON public.dental_reservations
  FOR EACH ROW EXECUTE FUNCTION authz.set_dental_chair_window();

CREATE OR REPLACE FUNCTION authz.dental_open_slots(
  p_organization_id uuid, p_practitioner_id uuid, p_chair_id uuid, p_assistant_id uuid, p_date date
)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT COALESCE(jsonb_agg(s.slot ORDER BY t.starts_at), '[]'::jsonb)
  FROM public.dental_resources chair
  JOIN public.dental_resources assistant ON assistant.organization_id = chair.organization_id
  CROSS JOIN LATERAL jsonb_array_elements(public.api_get_available_slots_unbudgeted(
    p_practitioner_id, p_organization_id, p_date
  )) AS s(slot)
  CROSS JOIN LATERAL (
    SELECT (s.slot->>'start')::timestamptz AS starts_at, (s.slot->>'end')::timestamptz AS ends_at,
           (s.slot->>'end')::timestamptz + make_interval(mins => chair.cleanup_minutes) AS chair_ends_at,
           s.slot->>'timezone' AS zone
  ) t
  WHERE chair.organization_id = p_organization_id AND chair.id = p_chair_id AND chair.kind = 'chair'
    AND assistant.id = p_assistant_id AND assistant.kind = 'assistant'
    AND NOT (s.slot->>'taken')::boolean
    AND authz.dental_resource_covers(chair, t.starts_at, t.chair_ends_at, t.zone)
    AND authz.dental_resource_covers(assistant, t.starts_at, t.ends_at, t.zone)
    AND NOT EXISTS (
      SELECT 1 FROM public.dental_reservations r
      WHERE r.active AND (
        (r.chair_id = p_chair_id AND r.chair_occupied && tstzrange(t.starts_at, t.chair_ends_at, '[)'))
        OR ((r.assistant_id = p_assistant_id OR r.practitioner_id = p_practitioner_id)
            AND r.occupied && tstzrange(t.starts_at, t.ends_at, '[)'))
      )
    )
$$;

CREATE OR REPLACE FUNCTION public.api_list_dental_resources(p_organization_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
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
    'ok', true, 'can_manage', (SELECT authz.has_permission('availability.write', p_organization_id)),
    'practitioners', (
      SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY p.family_name, p.given_name, p.id), '[]'::jsonb)
      FROM authz.dental_practitioners(p_organization_id) p
    ),
    'resources', (
      SELECT COALESCE(jsonb_agg(to_jsonb(r) - 'organization_id' ORDER BY r.kind, r.label, r.id), '[]'::jsonb)
      FROM public.dental_resources r WHERE r.organization_id = p_organization_id
    )
  );
END;
$$;

CREATE FUNCTION public.api_set_dental_resource_hours(
  p_organization_id uuid, p_resource_id uuid, p_active boolean, p_weekday_mask integer,
  p_starts_at_local time, p_ends_at_local time, p_cleanup_minutes integer
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id)
     OR NOT authz.has_permission('availability.write', p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  IF NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'dental_not_enabled');
  END IF;
  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  IF p_active IS NULL OR p_weekday_mask IS NULL OR p_weekday_mask NOT BETWEEN 1 AND 127
     OR p_cleanup_minutes IS NULL OR p_cleanup_minutes NOT BETWEEN 0 AND 120
     OR ((p_starts_at_local IS NULL) <> (p_ends_at_local IS NULL))
     OR p_starts_at_local >= p_ends_at_local THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_resource_hours');
  END IF;
  UPDATE public.dental_resources
  SET active = p_active, weekday_mask = p_weekday_mask, starts_at_local = p_starts_at_local,
      ends_at_local = p_ends_at_local, cleanup_minutes = p_cleanup_minutes
  WHERE organization_id = p_organization_id AND id = p_resource_id
    AND (kind = 'chair' OR p_cleanup_minutes = 0);
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_resources');
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$$;

CREATE TABLE public.dental_waitlist (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  patient_id uuid NOT NULL REFERENCES public.patients(id),
  on_or_after date NOT NULL CHECK (isfinite(on_or_after)),
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  disposition text NOT NULL DEFAULT 'waiting' CHECK (disposition IN ('waiting', 'dismissed', 'booked')),
  resolved_by uuid,
  resolved_at timestamptz,
  appointment_id uuid UNIQUE REFERENCES public.appointments(id),
  request_id uuid,
  CHECK ((resolved_at IS NULL) = (disposition = 'waiting')),
  CHECK ((resolved_by IS NULL) = (disposition = 'waiting')),
  CHECK ((appointment_id IS NOT NULL) = (disposition = 'booked')),
  CHECK ((request_id IS NOT NULL) = (disposition = 'booked'))
);
CREATE UNIQUE INDEX dental_waitlist_one_open_patient
  ON public.dental_waitlist(organization_id, patient_id) WHERE disposition = 'waiting';
CREATE INDEX dental_waitlist_open_queue ON public.dental_waitlist(organization_id, on_or_after, created_at)
  WHERE disposition = 'waiting';
ALTER TABLE public.dental_waitlist ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.dental_waitlist FROM PUBLIC, anon, authenticated;
CREATE TRIGGER dental_waitlist_audit AFTER INSERT OR UPDATE OR DELETE ON public.dental_waitlist
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
CREATE TRIGGER dental_waitlist_write_guard BEFORE INSERT OR UPDATE OR DELETE ON public.dental_waitlist
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

CREATE FUNCTION public.api_add_dental_waitlist(
  p_organization_id uuid, p_patient_id uuid, p_on_or_after date
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id) OR NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  IF p_on_or_after IS NULL OR NOT isfinite(p_on_or_after)
     OR p_on_or_after < (now() AT TIME ZONE authz.facility_zone(p_organization_id))::date THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_waitlist_date');
  END IF;
  -- An existing facility relationship is required before the patient appears in its roster.
  IF NOT EXISTS (
    SELECT 1 FROM public.patients p
    WHERE p.id = p_patient_id AND p.merged_into IS NULL AND (
      p.managing_organization = p_organization_id OR EXISTS (
        SELECT 1 FROM public.appointments a
        WHERE a.patient_id = p.id AND a.organization_id = p_organization_id AND a.status <> 'entered-in-error'
      ) OR EXISTS (
        SELECT 1 FROM public.encounters e WHERE e.patient_id = p.id AND e.organization_id = p_organization_id
      )
    )
  ) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'patient_not_registered_here');
  END IF;
  INSERT INTO public.dental_waitlist (organization_id, patient_id, on_or_after, created_by)
  VALUES (p_organization_id, p_patient_id, p_on_or_after, auth.uid())
  ON CONFLICT (organization_id, patient_id) WHERE disposition = 'waiting' DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'already_waitlisted');
  END IF;
  RETURN jsonb_build_object('ok', true, 'waitlist_id', v_id);
END;
$$;

CREATE FUNCTION public.api_dismiss_dental_waitlist(p_organization_id uuid, p_waitlist_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id) OR NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  UPDATE public.dental_waitlist SET disposition = 'dismissed', resolved_by = auth.uid(), resolved_at = now()
  WHERE organization_id = p_organization_id AND id = p_waitlist_id AND disposition = 'waiting';
  RETURN jsonb_build_object('ok', FOUND, 'reason', CASE WHEN NOT FOUND THEN 'waitlist_closed' END);
END;
$$;

CREATE FUNCTION public.api_book_dental_waitlist_appointment(
  p_organization_id uuid, p_waitlist_id uuid, p_practitioner_id uuid, p_chair_id uuid, p_assistant_id uuid,
  p_start_time timestamptz, p_end_time timestamptz, p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_item public.dental_waitlist%ROWTYPE;
  v_result jsonb;
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id) OR NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  PERFORM authz.rate_limit('dental_waitlist', 300, 3600);
  SELECT * INTO v_item FROM public.dental_waitlist
  WHERE organization_id = p_organization_id AND id = p_waitlist_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (
    SELECT 1 FROM public.patients p WHERE p.id = v_item.patient_id AND p.merged_into IS NULL
  ) OR (v_item.disposition <> 'waiting' AND NOT (
    v_item.disposition = 'booked' AND v_item.resolved_by = auth.uid()
    AND v_item.request_id IS NOT DISTINCT FROM p_request_id
  )) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'waitlist_closed');
  END IF;
  IF (p_start_time AT TIME ZONE authz.facility_zone(p_organization_id))::date < v_item.on_or_after THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'waitlist_before_earliest_date');
  END IF;
  v_result := public.api_book_dental_appointment(p_organization_id, v_item.patient_id, p_practitioner_id,
    p_chair_id, p_assistant_id, p_start_time, p_end_time, p_request_id);
  IF (v_result->>'ok')::boolean AND v_item.disposition = 'waiting' THEN
    IF EXISTS (
      SELECT 1 FROM public.dental_waitlist w
      WHERE w.appointment_id = (v_result->>'appointment_id')::uuid
    ) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'request_changed');
    END IF;
    UPDATE public.dental_waitlist
    SET disposition = 'booked', resolved_by = auth.uid(), resolved_at = now(),
        request_id = p_request_id, appointment_id = (v_result->>'appointment_id')::uuid
    WHERE id = v_item.id AND organization_id = p_organization_id;
  END IF;
  RETURN v_result;
END;
$$;

CREATE FUNCTION public.api_list_dental_followups(p_organization_id uuid, p_waitlist_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id) OR NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  PERFORM authz.rate_limit('staff_inbox', 600, 3600);
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (auth.uid(), authz.current_role_at(p_organization_id), 'dental_waitlist', p_waitlist_id, 'READ',
          jsonb_build_object('op', 'list_dental_followups', 'organization_id', p_organization_id));
  RETURN jsonb_build_object(
    'ok', true,
    'waitlist', (
      SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q.on_or_after, q.created_at, q.id), '[]'::jsonb) FROM (
        SELECT w.id, w.on_or_after, w.created_at, p.given_name, p.family_name, p.app_id
        FROM public.dental_waitlist w JOIN public.patients p ON p.id = w.patient_id AND p.merged_into IS NULL
        WHERE w.organization_id = p_organization_id AND w.disposition = 'waiting'
          AND (p_waitlist_id IS NULL OR w.id = p_waitlist_id)
        ORDER BY w.on_or_after, w.created_at, w.id LIMIT 50
      ) q
    ),
    'recalls', (
      SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q.recall_due, q.id), '[]'::jsonb) FROM (
        SELECT s.id, s.recall_due, p.given_name, p.family_name, p.app_id
        FROM public.dental_stages s JOIN public.patients p ON p.id = s.patient_id AND p.merged_into IS NULL
        WHERE p_waitlist_id IS NULL AND s.organization_id = p_organization_id AND s.recall_owner_id = auth.uid()
          AND s.completed_at IS NOT NULL AND s.recall_due IS NOT NULL AND s.recall_completed_at IS NULL
          AND authz.has_permission('dental.stage.write', p_organization_id)
        ORDER BY s.recall_due, s.id LIMIT 50
      ) q
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.dental_resource_covers(public.dental_resources,timestamptz,timestamptz,text),
  authz.set_dental_chair_window() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.api_set_dental_resource_hours(uuid,uuid,boolean,integer,time,time,integer),
  public.api_add_dental_waitlist(uuid,uuid,date), public.api_dismiss_dental_waitlist(uuid,uuid),
  public.api_book_dental_waitlist_appointment(uuid,uuid,uuid,uuid,uuid,timestamptz,timestamptz,uuid),
  public.api_list_dental_followups(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_dental_resource_hours(uuid,uuid,boolean,integer,time,time,integer),
  public.api_add_dental_waitlist(uuid,uuid,date), public.api_dismiss_dental_waitlist(uuid,uuid),
  public.api_book_dental_waitlist_appointment(uuid,uuid,uuid,uuid,uuid,timestamptz,timestamptz,uuid),
  public.api_list_dental_followups(uuid,uuid) TO authenticated;
