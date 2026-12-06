-- Dental lab cases track custody milestones and fitting risk. The appointment
-- remains canonical for scheduling, and a treatment stage is an optional link.
CREATE TABLE public.dental_lab_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  appointment_id uuid NOT NULL REFERENCES public.dental_reservations(id),
  stage_id uuid REFERENCES public.dental_stages(id),
  laboratory text NOT NULL CHECK (char_length(btrim(laboratory)) BETWEEN 1 AND 100),
  reference text NOT NULL CHECK (char_length(reference) BETWEEN 1 AND 48 AND reference ~ '^[A-Za-z0-9._-]+$'),
  status text NOT NULL DEFAULT 'due' CHECK (status IN ('due','dispatched','received','remake')),
  due_at timestamptz NOT NULL,
  original_due_at timestamptz NOT NULL,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  request_id uuid NOT NULL,
  owner_id uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (organization_id, owner_id, request_id)
);
CREATE INDEX dental_lab_cases_queue_idx ON public.dental_lab_cases(organization_id, due_at, id);
ALTER TABLE public.dental_lab_cases ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.dental_lab_cases FROM PUBLIC, anon, authenticated;
CREATE TRIGGER dental_lab_cases_write_guard BEFORE INSERT OR UPDATE
  ON public.dental_lab_cases FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();
CREATE TRIGGER dental_lab_cases_audit AFTER INSERT OR UPDATE
  ON public.dental_lab_cases FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE FUNCTION authz.can_manage_dental_lab(p_organization_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT COALESCE(authz.can_schedule_dental(p_organization_id)
    AND authz.has_facility_access(p_organization_id)
    AND authz.dental_enabled(p_organization_id), false);
$$;

CREATE FUNCTION public.api_create_dental_lab_case(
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
    SELECT a.patient_id INTO v_patient_id
    FROM public.appointments a
    JOIN public.dental_reservations r ON r.id = a.id AND r.organization_id = p_organization_id
    JOIN public.patients p ON p.id = a.patient_id AND p.merged_into IS NULL
    WHERE a.organization_id = p_organization_id AND a.id = p_appointment_id
      AND a.status IN ('booked','arrived','checked-in')
    FOR SHARE OF a;

    IF NOT FOUND OR (p_stage_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM public.dental_stages s WHERE s.id = p_stage_id
        AND s.organization_id = p_organization_id AND s.patient_id = v_patient_id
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

CREATE FUNCTION public.api_update_dental_lab_case(
  p_organization_id uuid, p_case_id uuid, p_expected_version integer, p_status text,
  p_due_local timestamp DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_case public.dental_lab_cases;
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
          version = version + 1, updated_at = clock_timestamp()
    WHERE organization_id = p_organization_id AND id = p_case_id
    RETURNING * INTO v_case;
  END IF;
  RETURN jsonb_build_object('ok', true, 'id', v_case.id, 'version', v_case.version, 'status', v_case.status);
END;
$$;

CREATE FUNCTION public.api_list_dental_lab_cases(p_organization_id uuid)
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
      c.appointment_id, f.id fitting_id, f.start_time fitting_at, f.status fitting_status,
      btrim(concat_ws(' ',p.given_name,p.family_name)) patient_name,
      c.status <> 'received' AND c.due_at <= statement_timestamp() overdue,
      c.status <> 'received' AND f.status IN ('booked','arrived','checked-in')
        AND c.due_at >= f.start_time fitting_at_risk,
      c.status <> 'received' AND f.status IN ('cancelled','noshow','entered-in-error') needs_fitting
    FROM public.dental_lab_cases c
    JOIN latest f ON f.origin_id = c.appointment_id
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
  RETURN jsonb_build_object('ok', true, 'cases', v_cases, 'appointments', v_appointments);
END;
$$;

REVOKE ALL ON FUNCTION authz.can_manage_dental_lab(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.api_create_dental_lab_case(uuid,uuid,text,text,timestamp,uuid,uuid),
  public.api_update_dental_lab_case(uuid,uuid,integer,text,timestamp),
  public.api_list_dental_lab_cases(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_dental_lab_case(uuid,uuid,text,text,timestamp,uuid,uuid),
  public.api_update_dental_lab_case(uuid,uuid,integer,text,timestamp),
  public.api_list_dental_lab_cases(uuid) TO authenticated;
