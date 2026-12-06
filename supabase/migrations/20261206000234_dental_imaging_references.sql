CREATE TABLE authz.dental_imaging_references (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  encounter_id uuid NOT NULL REFERENCES public.encounters(id),
  patient_id uuid NOT NULL REFERENCES public.patients(id),
  modality text NOT NULL CHECK (modality IN ('intraoral_radiograph','panoramic','cbct','photograph','external_report')),
  source_system text NOT NULL CHECK (source_system ~ '^[a-z][a-z0-9-]{0,31}$'),
  external_reference text NOT NULL CHECK (external_reference ~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,79}$'),
  study_date date NOT NULL,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  voided_by uuid,
  voided_at timestamptz,
  CHECK ((voided_by IS NULL) = (voided_at IS NULL))
);
CREATE UNIQUE INDEX dental_imaging_reference_active ON authz.dental_imaging_references
  (organization_id, patient_id, source_system, external_reference) WHERE voided_at IS NULL;
ALTER TABLE authz.dental_imaging_references ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.dental_imaging_references FROM PUBLIC,anon,authenticated;
CREATE TRIGGER dental_imaging_write_gate BEFORE INSERT OR UPDATE OR DELETE ON authz.dental_imaging_references
FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

CREATE FUNCTION public.api_link_dental_imaging_reference(
  p_organization_id uuid, p_encounter_id uuid, p_source_system text, p_external_reference text,
  p_modality text, p_study_date date
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  IF authz.dental_enabled(p_organization_id) IS NOT TRUE
     OR authz.dental_treating_practitioner(p_organization_id,p_encounter_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_study_date IS NULL OR NOT isfinite(p_study_date) OR p_study_date < DATE '1900-01-01'
     OR p_study_date > (now() AT TIME ZONE authz.facility_zone(p_organization_id))::date THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO authz.dental_imaging_references (
    organization_id,encounter_id,patient_id,source_system,external_reference,modality,study_date,created_by)
  SELECT p_organization_id,e.id,e.patient_id,p_source_system,p_external_reference,p_modality,p_study_date,auth.uid()
    FROM public.encounters e WHERE e.id = p_encounter_id
  ON CONFLICT (organization_id, patient_id, source_system, external_reference) WHERE voided_at IS NULL
  DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    SELECT r.id INTO v_id FROM authz.dental_imaging_references r JOIN public.encounters e ON e.id = p_encounter_id
    WHERE r.organization_id = p_organization_id AND r.patient_id = e.patient_id AND r.voided_at IS NULL
      AND r.source_system = p_source_system AND r.external_reference = p_external_reference
      AND r.modality = p_modality AND r.study_date = p_study_date;
    IF v_id IS NULL THEN RAISE EXCEPTION 'imaging_reference_conflict' USING ERRCODE = 'P0001'; END IF;
  ELSE
    INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
    VALUES(auth.uid(),authz.current_role_at(p_organization_id),'dental_imaging_references',v_id,'INSERT',
      jsonb_build_object('op','link_external_study','organization_id',p_organization_id));
  END IF;
  RETURN jsonb_build_object('ok',true,'id',v_id);
END;
$$;

CREATE FUNCTION public.api_void_dental_imaging_reference(p_organization_id uuid,p_encounter_id uuid,p_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_ref authz.dental_imaging_references;
BEGIN
  IF authz.dental_treating_practitioner(p_organization_id,p_encounter_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  SELECT r.* INTO v_ref FROM authz.dental_imaging_references r
  JOIN public.encounters e ON e.id = p_encounter_id AND e.patient_id = r.patient_id
  WHERE r.id = p_id AND r.organization_id = p_organization_id FOR UPDATE OF r;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  IF v_ref.voided_at IS NULL THEN
    UPDATE authz.dental_imaging_references SET voided_at = clock_timestamp(),voided_by = auth.uid() WHERE id = p_id;
    INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
    VALUES(auth.uid(),authz.current_role_at(p_organization_id),'dental_imaging_references',p_id,'UPDATE',
      jsonb_build_object('op','void_external_study_link','organization_id',p_organization_id));
  END IF;
  RETURN jsonb_build_object('ok',true);
END;
$$;

CREATE FUNCTION public.api_list_dental_imaging_references(p_organization_id uuid,p_encounter_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_edit boolean;
  v_patient uuid;
  v_rows jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('dental.stage.write',p_organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read',600,3600);
  v_edit := authz.dental_treating_practitioner(p_organization_id,p_encounter_id) IS TRUE;
  SELECT e.patient_id INTO v_patient FROM public.encounters e
    WHERE e.id = p_encounter_id AND e.organization_id = p_organization_id AND
      (e.recorded_by = auth.uid() OR EXISTS (
        SELECT 1 FROM public.practitioners p WHERE p.id = e.practitioner_id AND p.user_id = auth.uid() AND p.active));
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
  SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.study_date DESC,r.id),'[]'::jsonb) INTO v_rows
  FROM (SELECT id,source_system,external_reference,modality,study_date,voided_at
    FROM authz.dental_imaging_references WHERE organization_id = p_organization_id AND patient_id = v_patient
      AND (v_edit OR created_by = auth.uid()) ORDER BY study_date DESC,id LIMIT 100) r;
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES(auth.uid(),authz.current_role_at(p_organization_id),'encounters',p_encounter_id,'READ',
    jsonb_build_object('op','list_external_study_links','organization_id',p_organization_id));
  RETURN jsonb_build_object('ok',true,'can_link',v_edit AND authz.dental_enabled(p_organization_id),'can_void',v_edit,'studies',v_rows);
END;
$$;

REVOKE ALL ON FUNCTION public.api_link_dental_imaging_reference(uuid,uuid,text,text,text,date),
  public.api_void_dental_imaging_reference(uuid,uuid,uuid), public.api_list_dental_imaging_references(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.api_link_dental_imaging_reference(uuid,uuid,text,text,text,date),
  public.api_void_dental_imaging_reference(uuid,uuid,uuid), public.api_list_dental_imaging_references(uuid,uuid) TO authenticated;
