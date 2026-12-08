-- D114: a dental lab case could be created, or its due time revised, to a time already past.
-- The fitting-at-risk warning then fires at once and the lab gets an impossible deadline.
-- Refuse a new or revised due time that is not in the future. An unchanged due time on a
-- status update (dispatch, receive) still passes, so an overdue case can move forward.

CREATE OR REPLACE FUNCTION public.api_create_dental_lab_case(p_organization_id uuid, p_appointment_id uuid, p_laboratory text, p_reference text, p_due_local timestamp without time zone, p_request_id uuid, p_stage_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    -- A new case cannot already be overdue (D114); an exact retry above still returns the saved case.
    IF v_due_at <= now() THEN
      RAISE EXCEPTION 'dental_case_due_in_past' USING ERRCODE = 'P0001';
    END IF;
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
$function$;

CREATE OR REPLACE FUNCTION public.api_update_dental_lab_case(p_organization_id uuid, p_case_id uuid, p_expected_version integer, p_status text, p_due_local timestamp without time zone DEFAULT NULL::timestamp without time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    IF v_due_at <= now() AND v_due_at IS DISTINCT FROM v_case.due_at THEN
      RAISE EXCEPTION 'dental_case_due_in_past' USING ERRCODE = 'P0001';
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
$function$;
