-- Keep external lab custody, clinician acceptance, and signed treatment separate.
ALTER TABLE public.dental_lab_cases
  ADD COLUMN accepted_at timestamptz,
  ADD COLUMN accepted_by uuid REFERENCES auth.users(id),
  ADD CONSTRAINT dental_lab_acceptance_complete CHECK (
    (accepted_at IS NULL AND accepted_by IS NULL)
    OR (accepted_at IS NOT NULL AND accepted_by IS NOT NULL AND status = 'received' AND stage_id IS NOT NULL)
  );
CREATE INDEX dental_lab_cases_stage_idx ON public.dental_lab_cases(stage_id) WHERE stage_id IS NOT NULL;

ALTER TABLE public.dental_reservations
  ADD COLUMN chair_version integer NOT NULL DEFAULT 1 CHECK (chair_version > 0);
CREATE TRIGGER dental_chair_window_before_reassignment
  BEFORE UPDATE OF chair_id ON public.dental_reservations
  FOR EACH ROW WHEN (OLD.chair_id IS DISTINCT FROM NEW.chair_id)
  EXECUTE FUNCTION authz.set_dental_chair_window();


CREATE OR REPLACE FUNCTION public.api_create_dental_lab_case(
  p_organization_id uuid, p_appointment_id uuid, p_laboratory text,
  p_reference text, p_due_local timestamp, p_request_id uuid, p_stage_id uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_case public.dental_lab_cases;
  v_patient_id uuid;
  v_due_at timestamptz;
  v_zone text;
BEGIN
  IF authz.can_manage_dental_lab(p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_request_id IS NULL OR p_due_local IS NULL OR NOT isfinite(p_due_local)
    OR p_laboratory IS NULL OR char_length(btrim(p_laboratory)) NOT BETWEEN 1 AND 100
    OR p_reference IS NULL OR char_length(btrim(p_reference)) NOT BETWEEN 1 AND 48
    OR btrim(p_reference) !~ '^[A-Za-z0-9._-]+$' THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  v_zone := authz.facility_zone(p_organization_id);
  v_due_at := p_due_local AT TIME ZONE v_zone;
  IF v_due_at AT TIME ZONE v_zone IS DISTINCT FROM p_due_local THEN
    RAISE EXCEPTION 'invalid_dental_case_due_time' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_case FROM public.dental_lab_cases
  WHERE organization_id = p_organization_id AND owner_id = auth.uid() AND request_id = p_request_id;

  IF NOT FOUND THEN
    -- Lock the stage before the appointment, matching the treatment planning path.
    IF p_stage_id IS NOT NULL THEN
      PERFORM 1 FROM public.dental_stages s
      WHERE s.id = p_stage_id AND s.organization_id = p_organization_id
        AND s.completed_at IS NULL
      FOR UPDATE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'dental_case_link_unavailable' USING ERRCODE = 'P0001';
      END IF;
    END IF;

    SELECT a.patient_id INTO v_patient_id
    FROM public.appointments a
    JOIN public.dental_reservations r ON r.id = a.id AND r.organization_id = p_organization_id
    JOIN public.patients p ON p.id = a.patient_id AND p.merged_into IS NULL
    WHERE a.organization_id = p_organization_id AND a.id = p_appointment_id
      AND a.status IN ('booked','arrived','checked-in')
    FOR SHARE OF a;

    IF NOT FOUND OR (p_stage_id IS NOT NULL AND NOT EXISTS (
      WITH RECURSIVE fitting AS (
        SELECT s.planned_appointment_id AS id, ARRAY[s.planned_appointment_id] AS visited
        FROM public.dental_stages s
        WHERE s.id = p_stage_id AND s.organization_id = p_organization_id
          AND s.patient_id = v_patient_id AND s.planned_appointment_id IS NOT NULL
        UNION ALL
        SELECT r.id, f.visited || r.id
        FROM fitting f
        JOIN public.dental_reservations r ON r.organization_id = p_organization_id AND r.replaces_id = f.id
        WHERE NOT r.id = ANY(f.visited)
      )
      SELECT 1 FROM fitting WHERE id = p_appointment_id
    )) THEN
      RAISE EXCEPTION 'dental_case_link_unavailable' USING ERRCODE = 'P0001';
    END IF;
    INSERT INTO public.dental_lab_cases (
      organization_id, appointment_id, stage_id, laboratory, reference, due_at, original_due_at, request_id, owner_id
    ) VALUES (
      p_organization_id, p_appointment_id, p_stage_id, btrim(p_laboratory),
      btrim(p_reference), v_due_at, v_due_at, p_request_id, auth.uid()
    ) ON CONFLICT (organization_id, owner_id, request_id) DO NOTHING RETURNING * INTO v_case;
    IF NOT FOUND THEN
      SELECT * INTO STRICT v_case FROM public.dental_lab_cases
      WHERE organization_id = p_organization_id AND owner_id = auth.uid() AND request_id = p_request_id;
    END IF;
  END IF;

  IF v_case.appointment_id IS DISTINCT FROM p_appointment_id
    OR v_case.stage_id IS DISTINCT FROM p_stage_id
    OR v_case.laboratory IS DISTINCT FROM btrim(p_laboratory)
    OR v_case.reference IS DISTINCT FROM btrim(p_reference)
    OR v_case.original_due_at IS DISTINCT FROM v_due_at THEN
    RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object('ok', true, 'id', v_case.id, 'version', v_case.version, 'status', v_case.status);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_update_dental_lab_case(
  p_organization_id uuid, p_case_id uuid, p_expected_version integer, p_status text,
  p_due_local timestamp DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_case public.dental_lab_cases;
  v_stage_id uuid;
  v_due_at timestamptz;
  v_zone text;
BEGIN
  IF authz.can_manage_dental_lab(p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_expected_version IS NULL OR p_expected_version <= 0
    OR p_status IS NULL OR p_status NOT IN ('due','dispatched','received','remake')
    OR (p_due_local IS NOT NULL AND NOT isfinite(p_due_local)) THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  SELECT stage_id INTO v_stage_id FROM public.dental_lab_cases
  WHERE organization_id = p_organization_id AND id = p_case_id;
  IF v_stage_id IS NOT NULL THEN
    PERFORM 1 FROM public.dental_stages s
    WHERE s.id = v_stage_id AND s.organization_id = p_organization_id
      AND s.completed_at IS NULL
    FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'stage_completed' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  SELECT * INTO v_case FROM public.dental_lab_cases
  WHERE organization_id = p_organization_id AND id = p_case_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'dental_case_unavailable' USING ERRCODE = 'P0001';
  END IF;
  IF v_case.version <> p_expected_version THEN
    RAISE EXCEPTION 'stale_dental_case' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (p_status = v_case.status
    OR (v_case.status IN ('due', 'remake') AND p_status = 'dispatched')
    OR (v_case.status = 'dispatched' AND p_status = 'received')
    OR (v_case.status = 'received' AND p_status = 'remake')) THEN
    RAISE EXCEPTION 'invalid_dental_case_transition' USING ERRCODE = 'P0001';
  END IF;
  IF p_due_local IS NOT NULL THEN
    v_zone := authz.facility_zone(p_organization_id);
    v_due_at := p_due_local AT TIME ZONE v_zone;
    IF v_due_at AT TIME ZONE v_zone IS DISTINCT FROM p_due_local THEN
      RAISE EXCEPTION 'invalid_dental_case_due_time' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  IF p_status = 'remake' AND v_case.status <> 'remake' AND p_due_local IS NULL THEN
    RAISE EXCEPTION 'dental_case_due_required' USING ERRCODE = 'P0001';
  END IF;

  IF p_status <> v_case.status OR COALESCE(v_due_at, v_case.due_at) <> v_case.due_at THEN
    UPDATE public.dental_lab_cases
      SET status = p_status, due_at = COALESCE(v_due_at, due_at),
          accepted_at = CASE WHEN p_status = 'received' THEN accepted_at END,
          accepted_by = CASE WHEN p_status = 'received' THEN accepted_by END,
          version = version + 1, updated_at = clock_timestamp()
    WHERE organization_id = p_organization_id AND id = p_case_id
    RETURNING * INTO v_case;
  END IF;
  RETURN jsonb_build_object('ok', true, 'id', v_case.id, 'version', v_case.version, 'status', v_case.status);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_list_dental_lab_cases(p_organization_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_cases jsonb;
  v_appointments jsonb;
BEGIN
  IF authz.can_manage_dental_lab(p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_inbox', 600, 3600);

  -- Follow replacement appointments in this facility without rewriting the
  -- originating link. Outstanding exceptions sort before routine cases.
  WITH RECURSIVE fittings AS (
    SELECT DISTINCT c.appointment_id origin_id, a.id, a.patient_id, a.start_time, a.status, 0 depth
    FROM public.dental_lab_cases c JOIN public.appointments a ON a.id = c.appointment_id
    WHERE c.organization_id = p_organization_id AND a.organization_id = p_organization_id
    UNION ALL
    SELECT f.origin_id, a.id, a.patient_id, a.start_time, a.status, f.depth + 1
    FROM fittings f
    JOIN public.dental_reservations r ON r.replaces_id = f.id AND r.organization_id = p_organization_id
    JOIN public.appointments a ON a.id = r.id AND a.organization_id = p_organization_id AND a.patient_id = f.patient_id
  ), latest AS (
    SELECT DISTINCT ON (origin_id) * FROM fittings ORDER BY origin_id, depth DESC
  ), rows AS (
    SELECT c.id, c.version, c.laboratory, c.reference, c.status, c.due_at,
      c.stage_id, stage.completed_at AS stage_completed_at, c.accepted_at, c.appointment_id, f.id fitting_id, f.start_time fitting_at, f.status fitting_status,
      r.chair_id, r.chair_version, chair.label chair_name,
      btrim(concat_ws(' ',p.given_name,p.family_name)) patient_name,
      c.status <> 'received' AND c.due_at <= statement_timestamp() overdue,
      c.status <> 'received' AND f.status IN ('booked','arrived','checked-in')
        AND c.due_at >= f.start_time fitting_at_risk,
      c.status <> 'received' AND f.status IN ('cancelled','noshow','entered-in-error') needs_fitting
    FROM public.dental_lab_cases c
    JOIN latest f ON f.origin_id = c.appointment_id
    LEFT JOIN public.dental_stages stage ON stage.id = c.stage_id AND stage.organization_id = c.organization_id
    JOIN public.dental_reservations r ON r.id = f.id AND r.organization_id = c.organization_id
    JOIN public.dental_resources chair ON chair.id = r.chair_id AND chair.organization_id = r.organization_id
    JOIN public.patients p ON p.id = f.patient_id AND p.merged_into IS NULL
    WHERE c.organization_id = p_organization_id
    ORDER BY (c.status = 'received'),
      (f.status IN ('cancelled','noshow','entered-in-error') OR c.due_at <= statement_timestamp()
        OR (f.status IN ('booked','arrived','checked-in') AND c.due_at >= f.start_time)) DESC,
      c.due_at, c.id
    LIMIT 100
  )
  SELECT COALESCE(jsonb_agg(to_jsonb(rows)), '[]'::jsonb) INTO v_cases FROM rows;

  SELECT COALESCE(jsonb_agg(to_jsonb(options)), '[]'::jsonb) INTO v_appointments
  FROM (
    SELECT a.id, a.start_time, btrim(concat_ws(' ',p.given_name,p.family_name)) patient_name
    FROM public.dental_reservations r
    JOIN public.appointments a ON a.id = r.id AND a.organization_id = p_organization_id
    JOIN public.patients p ON p.id = a.patient_id AND p.merged_into IS NULL
    WHERE r.organization_id = p_organization_id AND a.status IN ('booked','arrived','checked-in')
      AND a.start_time > statement_timestamp() - interval '1 day'
    ORDER BY a.start_time, a.id LIMIT 100
  ) options;

  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, action, new_data)
  VALUES (auth.uid(), authz.current_role_at(p_organization_id),'dental_lab_cases','READ',
    jsonb_build_object('op','list_dental_lab_cases','organization_id',p_organization_id));
  RETURN jsonb_build_object('ok', true, 'cases', v_cases, 'appointments', v_appointments,
    'chairs', (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', id, 'label', label) ORDER BY label, id), '[]'::jsonb)
      FROM public.dental_resources WHERE organization_id = p_organization_id AND kind = 'chair' AND active));
END;
$$;

CREATE OR REPLACE FUNCTION public.api_link_dental_plan_stage(
  p_organization_id uuid, p_encounter_id uuid, p_stage_id uuid, p_plan_id uuid, p_appointment_id uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_patient uuid;
  v_stage public.dental_stages;
BEGIN
  IF authz.dental_treating_practitioner(p_organization_id,p_encounter_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.facility_freezes f WHERE f.organization_id = p_organization_id AND f.frozen) THEN
    RAISE EXCEPTION 'facility_frozen' USING ERRCODE = 'P0001';
  END IF;
  SELECT patient_id INTO v_patient FROM public.encounters WHERE id = p_encounter_id;
  SELECT * INTO v_stage FROM public.dental_stages WHERE id = p_stage_id
    AND organization_id = p_organization_id AND patient_id = v_patient FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (
    SELECT 1 FROM authz.dental_treatment_plans
    WHERE id = p_plan_id AND organization_id = p_organization_id AND patient_id = v_patient
  ) THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  IF v_stage.completed_at IS NOT NULL THEN
    RAISE EXCEPTION 'stage_not_editable' USING ERRCODE = 'P0001';
  END IF;
  IF p_appointment_id IS NOT NULL THEN
    PERFORM 1 FROM public.appointments a JOIN public.dental_reservations r ON r.id = a.id
    WHERE a.id = p_appointment_id AND a.organization_id = p_organization_id AND a.patient_id = v_patient
      AND a.status = 'booked' AND r.active AND a.start_time > now() FOR SHARE OF a;
    IF NOT FOUND THEN RAISE EXCEPTION 'invalid_planned_appointment' USING ERRCODE = 'P0001'; END IF;
  END IF;
  -- Existing custody records follow their canonical fitting lineage. Keep the
  -- stage on the same fitting, or use the appointment reschedule workflow.
  IF EXISTS (SELECT 1 FROM public.dental_lab_cases c WHERE c.stage_id = v_stage.id)
    AND p_appointment_id IS DISTINCT FROM v_stage.planned_appointment_id
    AND EXISTS (
      WITH RECURSIVE fitting AS (
        SELECT c.id case_id, c.appointment_id id, ARRAY[c.appointment_id] AS visited
        FROM public.dental_lab_cases c
        WHERE c.stage_id = v_stage.id AND c.organization_id = p_organization_id
        UNION ALL
        SELECT f.case_id, r.id, f.visited || r.id
        FROM fitting f
        JOIN public.dental_reservations r ON r.organization_id = p_organization_id AND r.replaces_id = f.id
        WHERE NOT r.id = ANY(f.visited)
      )
      SELECT 1 FROM public.dental_lab_cases c
      WHERE c.stage_id = v_stage.id AND c.organization_id = p_organization_id
        AND NOT EXISTS (SELECT 1 FROM fitting f WHERE f.case_id = c.id AND f.id = p_appointment_id)
    ) THEN
    RAISE EXCEPTION 'dental_case_fitting_mismatch' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.dental_stages SET plan_id = p_plan_id, planned_appointment_id = p_appointment_id
  WHERE id = p_stage_id AND ROW(plan_id,planned_appointment_id) IS DISTINCT FROM ROW(p_plan_id,p_appointment_id);
  RETURN jsonb_build_object('ok',true);
END;
$$;

CREATE TABLE authz.dental_estimate_acknowledgements (
  stage_id uuid NOT NULL REFERENCES public.dental_stages(id),
  actor_id uuid NOT NULL REFERENCES auth.users(id),
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  currency text NOT NULL,
  acknowledged_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (stage_id, actor_id)
);
ALTER TABLE authz.dental_estimate_acknowledgements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.dental_estimate_acknowledgements FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_get_dental_plans(p_organization_id uuid, p_encounter_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_patient uuid;
  v_plans jsonb;
  v_stages jsonb;
  v_appointments jsonb;
  v_can_edit boolean;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('dental.stage.write',p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  SELECT e.patient_id INTO v_patient FROM public.encounters e
  WHERE e.id = p_encounter_id AND e.organization_id = p_organization_id
    AND (e.recorded_by = auth.uid() OR EXISTS (
      SELECT 1 FROM public.practitioners pr WHERE pr.id = e.practitioner_id AND pr.user_id = auth.uid() AND pr.active
    ));
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  v_can_edit := authz.dental_treating_practitioner(p_organization_id,p_encounter_id) IS TRUE;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id',p.id,'title',p.title) ORDER BY p.created_at DESC,p.id),'[]'::jsonb)
  INTO v_plans FROM authz.dental_treatment_plans p WHERE p.organization_id = p_organization_id AND p.patient_id = v_patient
    AND (v_can_edit OR p.created_by = auth.uid());
  SELECT COALESCE(jsonb_agg(authz.dental_stage_projection(s) || jsonb_build_object(
    'plan_id',s.plan_id,'appointment_id',a.id,'appointment_status',a.status,'appointment_start',a.start_time,
    'estimate_acknowledged_at',(SELECT max(q.acknowledged_at)
      FROM authz.dental_estimate_acknowledgements q WHERE q.stage_id = s.id),
    'lab_cases', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'id',c.id,'reference',c.reference,'status',c.status,'version',c.version,
      'due_at',c.due_at,'accepted_at',c.accepted_at
    ) ORDER BY c.created_at,c.id), '[]'::jsonb)
    FROM public.dental_lab_cases c WHERE c.stage_id = s.id AND c.organization_id = s.organization_id)
  ) ORDER BY s.created_at,s.id),'[]'::jsonb)
  INTO v_stages FROM public.dental_stages s LEFT JOIN LATERAL (
    WITH RECURSIVE lineage AS (
      SELECT ap.id,ap.status,ap.start_time,ARRAY[ap.id] AS visited
      FROM public.appointments ap WHERE ap.id = s.planned_appointment_id
      UNION ALL
      SELECT ap.id,ap.status,ap.start_time,l.visited || ap.id
      FROM lineage l JOIN public.appointments ap ON ap.previous_appointment_id = l.id
      WHERE ap.organization_id = s.organization_id AND ap.patient_id = s.patient_id
        AND NOT ap.id = ANY(l.visited)
    )
    SELECT id,status,start_time FROM lineage ORDER BY cardinality(visited) DESC,id LIMIT 1
  ) a ON true
  WHERE s.organization_id = p_organization_id AND s.patient_id = v_patient
    AND (v_can_edit OR auth.uid() IN (s.created_by,s.completed_by));
  SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY a.start_time),'[]'::jsonb) INTO v_appointments
  FROM (SELECT a.id,a.start_time FROM public.appointments a JOIN public.dental_reservations r ON r.id = a.id
    WHERE a.patient_id = v_patient AND a.organization_id = p_organization_id AND a.status = 'booked' AND r.active
      AND a.start_time > now() AND v_can_edit ORDER BY a.start_time LIMIT 60) a;

  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES(auth.uid(),authz.current_role_at(p_organization_id),'encounters',p_encounter_id,'READ',
    jsonb_build_object('op','view_dental_plan','organization_id',p_organization_id));
  RETURN jsonb_build_object('ok',true,'editable',v_can_edit,'plans',v_plans,'stages',v_stages,
    'appointments',v_appointments,'timezone',authz.facility_zone(p_organization_id));
END;
$$;

CREATE FUNCTION public.api_accept_dental_lab_case(
  p_organization_id uuid, p_encounter_id uuid, p_case_id uuid, p_expected_version integer
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_case public.dental_lab_cases;
  v_stage public.dental_stages;
BEGIN
  IF authz.dental_enabled(p_organization_id) IS NOT TRUE
     OR authz.dental_treating_practitioner(p_organization_id, p_encounter_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT s.* INTO v_stage
  FROM public.dental_stages s
  JOIN public.dental_lab_cases c ON c.stage_id = s.id AND c.organization_id = s.organization_id
  JOIN public.encounters e ON e.id = p_encounter_id AND e.organization_id = s.organization_id AND e.patient_id = s.patient_id
  WHERE c.id = p_case_id AND s.organization_id = p_organization_id
  FOR UPDATE OF s;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'dental_case_unavailable' USING ERRCODE = 'P0001';
  END IF;

  SELECT c.* INTO STRICT v_case
  FROM public.dental_lab_cases c
  WHERE c.id = p_case_id AND c.organization_id = p_organization_id
  FOR UPDATE;
  IF v_case.status <> 'received' THEN
    RAISE EXCEPTION 'dental_case_not_received' USING ERRCODE = 'P0001';
  END IF;
  IF v_case.accepted_by = auth.uid()
     AND v_case.version::bigint = p_expected_version::bigint + 1 THEN
    RETURN jsonb_build_object('ok', true, 'version', v_case.version);
  END IF;
  IF v_case.version IS DISTINCT FROM p_expected_version THEN
    RAISE EXCEPTION 'stale_dental_case' USING ERRCODE = 'P0001';
  END IF;
  IF v_stage.completed_at IS NOT NULL OR v_case.accepted_at IS NOT NULL THEN
    RAISE EXCEPTION 'stage_completed' USING ERRCODE = 'P0001';
  END IF;
  -- Keep verification tied to an open encounter while acceptance is written.
  PERFORM 1 FROM public.encounters WHERE id = p_encounter_id AND status = 'in-progress' FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'encounter_not_editable' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.dental_lab_cases
  SET accepted_at = clock_timestamp(), accepted_by = auth.uid(), version = version + 1,
      updated_at = clock_timestamp()
  WHERE id = p_case_id RETURNING * INTO v_case;
  RETURN jsonb_build_object('ok', true, 'version', v_case.version);
END;
$$;

CREATE FUNCTION authz.require_accepted_dental_lab_cases()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  -- All actions that can change a linked case take the dental stage lock first.
  IF EXISTS (
    SELECT 1 FROM public.dental_lab_cases c
    WHERE c.stage_id = NEW.id AND c.organization_id = NEW.organization_id
      AND (c.status <> 'received' OR c.accepted_at IS NULL)
  ) THEN
    RAISE EXCEPTION 'dental_lab_acceptance_required' USING ERRCODE = 'P0001';
  END IF;
  -- A linked fitting is completed in its own consultation, not a previous
  -- visit for the same patient. The latest reservation follows reschedules.
  IF EXISTS (
    WITH RECURSIVE fitting AS (
      SELECT c.id case_id, c.appointment_id id, ARRAY[c.appointment_id] AS visited
      FROM public.dental_lab_cases c
      WHERE c.stage_id = NEW.id AND c.organization_id = NEW.organization_id
      UNION ALL
      SELECT f.case_id, r.id, f.visited || r.id
      FROM fitting f
      JOIN public.dental_reservations r ON r.organization_id = NEW.organization_id AND r.replaces_id = f.id
      WHERE NOT r.id = ANY(f.visited)
    ), latest AS (
      SELECT DISTINCT ON (case_id) case_id, id
      FROM fitting ORDER BY case_id, cardinality(visited) DESC, id
    )
    SELECT 1 FROM latest l
    WHERE NOT EXISTS (
      SELECT 1 FROM public.encounters e
      WHERE e.id = NEW.completion_encounter_id AND e.organization_id = NEW.organization_id
        AND e.patient_id = NEW.patient_id AND e.appointment_id = l.id
    )
  ) THEN
    RAISE EXCEPTION 'dental_fitting_encounter_required' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER dental_stage_require_lab_acceptance
  BEFORE UPDATE OF completed_at ON public.dental_stages
  FOR EACH ROW WHEN (OLD.completed_at IS NULL AND NEW.completed_at IS NOT NULL)
  EXECUTE FUNCTION authz.require_accepted_dental_lab_cases();

CREATE FUNCTION public.api_reassign_dental_chair(
  p_organization_id uuid, p_appointment_id uuid, p_expected_version integer, p_chair_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_reservation public.dental_reservations;
BEGIN
  IF authz.can_manage_dental_lab(p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_chair_id IS NULL OR p_expected_version IS NULL OR p_expected_version <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.facility_freezes f WHERE f.organization_id = p_organization_id AND f.frozen
  ) THEN
    RAISE EXCEPTION 'facility_frozen' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('db_write', 240, 60);
  -- Lock the appointment first, as the canonical cancellation/move path does.
  PERFORM 1 FROM public.appointments a
  WHERE a.id = p_appointment_id AND a.organization_id = p_organization_id
    AND (a.status IN ('arrived','checked-in') OR (a.status = 'booked' AND a.end_time > now()))
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'dental_case_link_unavailable' USING ERRCODE = 'P0001';
  END IF;
  SELECT r.* INTO v_reservation FROM public.dental_reservations r
  WHERE r.id = p_appointment_id AND r.organization_id = p_organization_id AND r.active
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'dental_case_link_unavailable' USING ERRCODE = 'P0001';
  END IF;
  IF v_reservation.chair_id = p_chair_id
     AND (v_reservation.chair_version = p_expected_version
       OR v_reservation.chair_version::bigint = p_expected_version::bigint + 1) THEN
    RETURN jsonb_build_object('ok', true, 'version', v_reservation.chair_version);
  END IF;
  IF v_reservation.chair_version <> p_expected_version THEN
    RAISE EXCEPTION 'stale_dental_chair' USING ERRCODE = 'P0001';
  END IF;
  IF authz.valid_dental_resources(p_organization_id, p_chair_id, v_reservation.assistant_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'invalid_dental_resources' USING ERRCODE = 'P0001';
  END IF;

  BEGIN
    UPDATE public.dental_reservations
    SET chair_id = p_chair_id, chair_version = chair_version + 1
    WHERE id = p_appointment_id
    RETURNING * INTO v_reservation;
  EXCEPTION WHEN exclusion_violation THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'dental_chair_unavailable');
  END;
  RETURN jsonb_build_object('ok', true, 'version', v_reservation.chair_version);
END;
$$;

REVOKE ALL ON FUNCTION authz.require_accepted_dental_lab_cases() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.api_accept_dental_lab_case(uuid,uuid,uuid,integer),
  public.api_reassign_dental_chair(uuid,uuid,integer,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_accept_dental_lab_case(uuid,uuid,uuid,integer),
  public.api_reassign_dental_chair(uuid,uuid,integer,uuid) TO authenticated;

-- A financial estimate acknowledgement documents receipt of the displayed
-- amount. It does not grant treatment consent or authorize payment.
CREATE FUNCTION public.api_acknowledge_dental_estimate(
  p_organization_id uuid, p_stage_id uuid, p_amount numeric, p_currency text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_stage public.dental_stages;
  v_acknowledged_at timestamptz;
BEGIN
  IF authz.is_active(v_actor) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  -- Clinical guardian verification does not establish financial authority.
  SELECT s.* INTO v_stage FROM public.dental_stages s
  JOIN public.patients p ON p.id = s.patient_id AND p.merged_into IS NULL AND p.user_id = v_actor
  WHERE s.id = p_stage_id AND s.organization_id = p_organization_id
  FOR UPDATE OF s;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_stage.price IS DISTINCT FROM p_amount OR v_stage.currency IS DISTINCT FROM p_currency THEN
    RAISE EXCEPTION 'dental_estimate_changed' USING ERRCODE = 'P0001';
  END IF;
  SELECT acknowledged_at INTO v_acknowledged_at FROM authz.dental_estimate_acknowledgements
  WHERE stage_id = v_stage.id AND actor_id = v_actor;
  IF FOUND THEN
    RETURN jsonb_build_object('ok',true,'acknowledged_at',v_acknowledged_at);
  END IF;
  IF v_stage.completed_at IS NOT NULL THEN
    RAISE EXCEPTION 'stage_completed' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.facility_freezes WHERE organization_id = p_organization_id AND frozen) THEN
    RAISE EXCEPTION 'facility_frozen' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('db_write', 240, 60);
  INSERT INTO authz.dental_estimate_acknowledgements(stage_id,actor_id,amount,currency)
  VALUES (v_stage.id,v_actor,v_stage.price,v_stage.currency)
  RETURNING acknowledged_at INTO v_acknowledged_at;
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES (v_actor,authz.current_role_at(p_organization_id),'dental_stages',v_stage.id,'UPDATE',
    jsonb_build_object('op','acknowledge_dental_estimate','organization_id',p_organization_id));
  RETURN jsonb_build_object('ok',true,'acknowledged_at',v_acknowledged_at);
END;
$$;

REVOKE ALL ON FUNCTION public.api_acknowledge_dental_estimate(uuid,uuid,numeric,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_acknowledge_dental_estimate(uuid,uuid,numeric,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_list_my_dental_stages()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_rows jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('patient_self_read', 300, 3600);
  SELECT COALESCE(jsonb_agg(
    (authz.dental_stage_projection(s) - 'recall_owner_id') || jsonb_build_object(
      'patient_name', btrim(concat_ws(' ',p.given_name,p.family_name)), 'organization_name', f.name,
      'estimate_can_acknowledge', p.user_id = auth.uid(),
      'estimate_acknowledged_at', (SELECT acknowledged_at FROM authz.dental_estimate_acknowledgements q
        WHERE q.stage_id = s.id AND q.actor_id = auth.uid())
    ) ORDER BY s.created_at,s.id
  ), '[]'::jsonb)
  INTO v_rows
  FROM public.dental_stages s
  JOIN public.patients p ON p.id = s.patient_id AND p.merged_into IS NULL
  JOIN public.facilities f ON f.id = s.organization_id
  WHERE p.user_id = auth.uid() OR authz.dental_guardian_id(s.organization_id,s.patient_id) IS NOT NULL;
  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, action, new_data)
  VALUES(auth.uid(),authz.current_role_at(NULL),'dental_stages','READ',
    jsonb_build_object('op','list_my_dental_stages'));
  RETURN jsonb_build_object('ok',true,'stages',v_rows);
END;
$$;
