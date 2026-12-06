-- Intake measurements belong to a verified arrival. They remain separate from
-- signed clinical observations until the treating clinician reviews them.

INSERT INTO authz.permissions (permission, description) VALUES (
  'rooming.vitals.write',
  'Delegate rooming measurements within this facility. Recording requires an explicit facility-scoped staff grant.'
) ON CONFLICT (permission) DO NOTHING;

-- Existing permission administration only allows administrators to delegate
-- permissions they hold. The capture check below still needs an exact override.
INSERT INTO authz.role_permissions (role, permission) VALUES
  ('clinic_admin', 'rooming.vitals.write'),
  ('hospital_admin', 'rooming.vitals.write')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE IF NOT EXISTS authz.appointment_rooming_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  appointment_id uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  actor_uid uuid NOT NULL,
  actor_role text NOT NULL,
  request_id uuid NOT NULL,
  measured_at timestamptz NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  measurements jsonb NOT NULL CHECK (jsonb_typeof(measurements) = 'object'),
  method text NOT NULL CHECK (method IN ('manual', 'device', 'mixed', 'unspecified')),
  UNIQUE (appointment_id, actor_uid, request_id)
);
ALTER TABLE authz.appointment_rooming_batches ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.appointment_rooming_batches FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION authz.can_record_appointment_rooming(p_organization_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT p_organization_id IS NOT NULL
    AND authz.is_active((SELECT auth.uid())) IS TRUE
    AND authz.has_permission('rooming.vitals.write', p_organization_id) IS TRUE
    AND EXISTS (
      SELECT 1 FROM authz.user_permission_overrides AS o
      WHERE o.user_id = (SELECT auth.uid()) AND o.permission = 'rooming.vitals.write'
        AND o.facility_id = p_organization_id AND o.effect = 'grant'
    );
$$;
REVOKE ALL ON FUNCTION authz.can_record_appointment_rooming(uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.api_can_record_appointment_rooming(p_organization_id uuid)
RETURNS boolean
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF (SELECT auth.uid()) IS NOT NULL THEN
    PERFORM authz.rate_limit('rooming_capability', 600, 3600);
  END IF;
  RETURN authz.can_record_appointment_rooming(p_organization_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_get_appointment_rooming(
  p_organization_id uuid, p_appointment_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_can_record boolean := authz.can_record_appointment_rooming(p_organization_id);
  v_appt public.appointments%ROWTYPE;
  v_patient_label text;
  v_batches jsonb;
BEGIN
  IF p_organization_id IS NULL OR authz.is_active(v_actor) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_inbox', 600, 3600);
  SELECT a.* INTO v_appt FROM public.appointments AS a
  WHERE a.id = p_appointment_id AND a.organization_id = p_organization_id
    AND a.status IN ('arrived', 'fulfilled')
    AND (v_can_record OR (
      authz.has_permission('encounter.write', p_organization_id) IS TRUE
      AND EXISTS (SELECT 1 FROM public.practitioners AS pr
                  WHERE pr.id = a.practitioner_id AND pr.user_id = v_actor AND pr.active)
    ));
  IF NOT FOUND THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  SELECT concat_ws(' ', p.given_name, p.family_name) INTO v_patient_label
  FROM public.patients AS p WHERE p.id = v_appt.patient_id AND p.merged_into IS NULL;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('found', false);
  END IF;
  SELECT COALESCE(jsonb_agg(to_jsonb(b) ORDER BY b.recorded_at DESC, b.id DESC), '[]'::jsonb)
  INTO v_batches
  FROM (
    SELECT r.id, r.measurements, r.method, r.measured_at, r.recorded_at, r.actor_role,
           pr.display_name AS actor_label
    FROM authz.appointment_rooming_batches AS r
    LEFT JOIN public.profiles AS pr ON pr.id = r.actor_uid
    WHERE r.appointment_id = v_appt.id
    ORDER BY r.recorded_at DESC, r.id DESC LIMIT 20
  ) AS b;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_actor, authz.current_role_at(p_organization_id), 'patients', v_appt.patient_id, 'READ',
    jsonb_build_object('op', 'appointment_rooming_read', 'appointment_id', v_appt.id, 'organization_id', p_organization_id)
  );

  RETURN jsonb_build_object(
    'found', true, 'patient_id', v_appt.patient_id, 'patient_label', v_patient_label,
    'appointment_id', v_appt.id, 'timezone', v_appt.timezone, 'start_time', v_appt.start_time,
    'can_record', v_can_record AND v_appt.status = 'arrived', 'batches', v_batches
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_get_consultation_rooming(
  p_organization_id uuid, p_encounter_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_appointment uuid;
BEGIN
  IF p_organization_id IS NULL OR authz.is_active(v_actor) IS NOT TRUE
     OR authz.has_permission('encounter.write', p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  SELECT a.id INTO v_appointment
  FROM public.encounters AS e
  JOIN public.appointments AS a
    ON a.id = e.appointment_id AND a.organization_id = e.organization_id AND a.patient_id = e.patient_id
  WHERE e.id = p_encounter_id AND e.organization_id = p_organization_id AND e.recorded_by = v_actor;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('found', false);
  END IF;
  PERFORM authz.rate_limit('consultation_rooming', 300, 3600);
  RETURN public.api_get_appointment_rooming(p_organization_id, v_appointment);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_record_appointment_rooming(
  p_organization_id uuid, p_appointment_id uuid, p_patient_id uuid,
  p_request_id uuid, p_measurements jsonb, p_method text,
  p_measured_at timestamptz DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
  v_role text;
  v_appt public.appointments%ROWTYPE;
  v_previous authz.appointment_rooming_batches%ROWTYPE;
  v_id uuid;
BEGIN
  IF authz.can_record_appointment_rooming(p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_request_id IS NULL OR p_measurements IS NULL OR jsonb_typeof(p_measurements) <> 'object'
     OR p_measurements = '{}'::jsonb OR p_method IS NULL
     OR p_method NOT IN ('manual', 'device', 'mixed', 'unspecified') THEN
    RETURN jsonb_build_object('saved', false, 'reason', 'invalid_rooming_measurements');
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_each(p_measurements) AS m
    WHERE m.key NOT IN ('systolic', 'diastolic', 'pulse', 'temperature', 'weight', 'oxygen_saturation', 'respiratory_rate')
       OR jsonb_typeof(m.value) <> 'number'
  ) THEN
    RETURN jsonb_build_object('saved', false, 'reason', 'invalid_rooming_measurements');
  END IF;
  -- These are data-format bounds and units, not statements about normal ranges.
  IF EXISTS (
    SELECT 1 FROM jsonb_each_text(p_measurements) AS m
    WHERE m.value::numeric > 1000
      OR (m.key <> 'temperature' AND m.value::numeric <= 0)
      OR (m.key = 'temperature' AND (m.value::numeric < -100 OR m.value::numeric > 150))
      OR (m.key = 'oxygen_saturation' AND m.value::numeric > 100)
  ) OR (p_measurements ? 'systolic') <> (p_measurements ? 'diastolic')
    OR (p_measurements->>'systolic')::numeric < (p_measurements->>'diastolic')::numeric THEN
    RETURN jsonb_build_object('saved', false, 'reason', 'invalid_rooming_measurements');
  END IF;
  IF p_measured_at IS NOT NULL AND (
    NOT isfinite(p_measured_at) OR p_measured_at > now() + interval '1 minute'
    OR p_measured_at < now() - interval '24 hours'
  ) THEN
    RETURN jsonb_build_object('saved', false, 'reason', 'invalid_rooming_time');
  END IF;

  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  SELECT a.* INTO v_appt FROM public.appointments AS a
  WHERE a.id = p_appointment_id AND a.organization_id = p_organization_id AND a.patient_id = p_patient_id
    AND EXISTS (SELECT 1 FROM public.patients AS p WHERE p.id = a.patient_id AND p.merged_into IS NULL)
  FOR UPDATE OF a;
  IF NOT FOUND OR v_appt.status <> 'arrived' THEN
    RETURN jsonb_build_object('saved', false, 'reason', 'appointment_context_changed');
  END IF;

  SELECT r.* INTO v_previous FROM authz.appointment_rooming_batches AS r
  WHERE r.appointment_id = p_appointment_id AND r.actor_uid = v_actor AND r.request_id = p_request_id;
  IF FOUND THEN
    IF v_previous.measurements IS DISTINCT FROM p_measurements OR v_previous.method IS DISTINCT FROM p_method
       OR (p_measured_at IS NOT NULL AND v_previous.measured_at IS DISTINCT FROM p_measured_at) THEN
      RETURN jsonb_build_object('saved', false, 'reason', 'request_changed');
    END IF;
    RETURN jsonb_build_object('saved', true, 'id', v_previous.id, 'reused', true);
  END IF;

  v_role := authz.current_role_at(p_organization_id);
  INSERT INTO authz.appointment_rooming_batches (appointment_id, actor_uid, actor_role, request_id, measured_at, measurements, method)
  VALUES (p_appointment_id, v_actor, v_role, p_request_id, COALESCE(p_measured_at, now()), p_measurements, p_method)
  RETURNING id INTO v_id;
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_actor, v_role, 'appointment_rooming_batches', v_id, 'INSERT',
    jsonb_build_object('op', 'appointment_rooming_record', 'appointment_id', p_appointment_id,
                       'organization_id', p_organization_id, 'patient_id', p_patient_id)
  );
  RETURN jsonb_build_object('saved', true, 'id', v_id, 'reused', false);
END;
$$;

REVOKE ALL ON FUNCTION public.api_can_record_appointment_rooming(uuid),
  public.api_get_appointment_rooming(uuid,uuid), public.api_get_consultation_rooming(uuid,uuid),
  public.api_record_appointment_rooming(uuid,uuid,uuid,uuid,jsonb,text,timestamptz)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.api_can_record_appointment_rooming(uuid),
  public.api_get_appointment_rooming(uuid,uuid), public.api_get_consultation_rooming(uuid,uuid),
  public.api_record_appointment_rooming(uuid,uuid,uuid,uuid,jsonb,text,timestamptz)
TO authenticated;
