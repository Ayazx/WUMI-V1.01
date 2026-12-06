-- Organize priced, separately consented stages into a course of treatment.
-- An appointment stays owned by the shared scheduler.
CREATE TABLE authz.dental_treatment_plans (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  patient_id uuid NOT NULL REFERENCES public.patients(id),
  opened_encounter_id uuid NOT NULL REFERENCES public.encounters(id),
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 80),
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  request_id uuid NOT NULL,
  UNIQUE (organization_id, request_id)
);
CREATE INDEX dental_plans_patient_idx ON authz.dental_treatment_plans(organization_id, patient_id);
ALTER TABLE authz.dental_treatment_plans ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE authz.dental_treatment_plans FROM PUBLIC, anon, authenticated;
ALTER TABLE public.dental_stages ADD COLUMN plan_id uuid REFERENCES authz.dental_treatment_plans(id);
ALTER TABLE public.dental_stages ADD COLUMN planned_appointment_id uuid REFERENCES public.appointments(id);
CREATE INDEX dental_stages_plan_idx ON public.dental_stages(plan_id) WHERE plan_id IS NOT NULL;

CREATE FUNCTION public.api_create_dental_plan(
  p_organization_id uuid, p_encounter_id uuid, p_title text, p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_plan authz.dental_treatment_plans;
BEGIN
  IF authz.dental_enabled(p_organization_id) IS NOT TRUE
     OR authz.dental_treating_practitioner(p_organization_id,p_encounter_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.facility_freezes f WHERE f.organization_id = p_organization_id AND f.frozen) THEN
    RAISE EXCEPTION 'facility_frozen' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('db_write', 240, 60);
  IF p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 80 OR p_request_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO authz.dental_treatment_plans(organization_id,patient_id,opened_encounter_id,title,created_by,request_id)
  SELECT p_organization_id,e.patient_id,e.id,btrim(p_title),auth.uid(),p_request_id
  FROM public.encounters e WHERE e.id = p_encounter_id
  ON CONFLICT (organization_id,request_id) DO NOTHING RETURNING * INTO v_plan;
  IF FOUND THEN
    INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
    VALUES(auth.uid(),authz.current_role_at(p_organization_id),'dental_treatment_plans',v_plan.id,'INSERT',
      jsonb_build_object('op','create_dental_plan','organization_id',p_organization_id));
  ELSE
    SELECT * INTO v_plan FROM authz.dental_treatment_plans
      WHERE organization_id = p_organization_id AND request_id = p_request_id
        AND opened_encounter_id = p_encounter_id AND created_by = auth.uid() AND title = btrim(p_title);
    IF NOT FOUND THEN RAISE EXCEPTION 'request_changed' USING ERRCODE = 'P0001'; END IF;
  END IF;
  RETURN jsonb_build_object('ok',true,'plan_id',v_plan.id);
END;
$$;

CREATE FUNCTION public.api_link_dental_plan_stage(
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
  UPDATE public.dental_stages SET plan_id = p_plan_id, planned_appointment_id = p_appointment_id
  WHERE id = p_stage_id AND ROW(plan_id,planned_appointment_id) IS DISTINCT FROM ROW(p_plan_id,p_appointment_id);
  RETURN jsonb_build_object('ok',true);
END;
$$;

CREATE FUNCTION public.api_get_dental_plans(p_organization_id uuid, p_encounter_id uuid)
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
    'plan_id',s.plan_id,'appointment_id',a.id,'appointment_status',a.status,'appointment_start',a.start_time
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
REVOKE ALL ON FUNCTION public.api_create_dental_plan(uuid,uuid,text,uuid),
  public.api_link_dental_plan_stage(uuid,uuid,uuid,uuid,uuid), public.api_get_dental_plans(uuid,uuid)
FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.api_create_dental_plan(uuid,uuid,text,uuid),
  public.api_link_dental_plan_stage(uuid,uuid,uuid,uuid,uuid), public.api_get_dental_plans(uuid,uuid)
TO authenticated;
