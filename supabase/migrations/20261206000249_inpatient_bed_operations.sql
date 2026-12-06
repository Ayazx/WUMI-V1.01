-- Bounded same-facility bed operations, linked to real clinical encounters and episodes.
-- Clinical permissions require an explicit grant. The hospital admin configures beds without chart access.
INSERT INTO authz.permissions(permission, description) VALUES
  ('inpatient.configure', 'Configure non-patient hospital bed availability'),
  ('inpatient.operate', 'Perform authorized hospital admissions, bed transfers and discharge recording')
ON CONFLICT DO NOTHING;
INSERT INTO authz.role_permissions(role, permission)
VALUES ('hospital_admin', 'inpatient.configure') ON CONFLICT DO NOTHING;

CREATE TABLE authz.inpatient_beds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  ward text NOT NULL CHECK (ward ~ '^[[:alnum:]][[:alnum:] _.\-]{0,39}$'),
  label text NOT NULL CHECK (label ~ '^[[:alnum:]][[:alnum:] _.\-]{0,29}$'),
  active boolean NOT NULL DEFAULT true,
  UNIQUE (id, facility_id)
);
CREATE UNIQUE INDEX inpatient_beds_ward_label
  ON authz.inpatient_beds(facility_id, lower(ward), lower(label));

CREATE TABLE authz.inpatient_stays (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  patient_id uuid NOT NULL REFERENCES public.patients(id),
  encounter_id uuid NOT NULL UNIQUE REFERENCES public.encounters(id),
  episode_id uuid NOT NULL UNIQUE REFERENCES public.episode_of_care(id),
  bed_id uuid NOT NULL,
  admitted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  discharged_at timestamptz,
  version integer NOT NULL DEFAULT 1 CHECK (version >= 1),
  UNIQUE (id, facility_id),
  FOREIGN KEY (bed_id, facility_id) REFERENCES authz.inpatient_beds(id, facility_id),
  CHECK (discharged_at IS NULL OR discharged_at >= admitted_at)
);
CREATE UNIQUE INDEX inpatient_stays_current_bed
  ON authz.inpatient_stays(facility_id, bed_id) WHERE discharged_at IS NULL;
CREATE UNIQUE INDEX inpatient_stays_current_patient
  ON authz.inpatient_stays(facility_id, patient_id) WHERE discharged_at IS NULL;

CREATE TABLE authz.inpatient_events (
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  actor_id uuid NOT NULL REFERENCES auth.users(id),
  request_id uuid NOT NULL,
  stay_id uuid NOT NULL,
  version integer NOT NULL,
  kind text NOT NULL CHECK (kind IN ('admit', 'transfer', 'discharge')),
  request jsonb NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (facility_id, actor_id, request_id),
  UNIQUE (stay_id, version),
  FOREIGN KEY (stay_id, facility_id) REFERENCES authz.inpatient_stays(id, facility_id)
);
ALTER TABLE authz.inpatient_beds ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.inpatient_stays ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.inpatient_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.inpatient_beds, authz.inpatient_stays, authz.inpatient_events FROM PUBLIC, anon, authenticated;
CREATE TRIGGER inpatient_beds_write_gate BEFORE INSERT OR UPDATE ON authz.inpatient_beds
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();
CREATE TRIGGER inpatient_stays_write_gate BEFORE INSERT OR UPDATE ON authz.inpatient_stays
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();
CREATE TRIGGER inpatient_events_write_gate BEFORE INSERT ON authz.inpatient_events
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- These guards preserve bed attribution if existing generic chart tools edit a linked row.
CREATE FUNCTION authz.protect_inpatient_links()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF TG_TABLE_NAME = 'patients' THEN
    IF NEW.merged_into IS DISTINCT FROM OLD.merged_into AND NEW.merged_into IS NOT NULL
      AND EXISTS (SELECT 1 FROM authz.inpatient_stays s WHERE s.patient_id = OLD.id AND s.discharged_at IS NULL)
      THEN RAISE EXCEPTION 'inpatient_stay_exists' USING ERRCODE = 'P0001';
    END IF;
  ELSIF TG_TABLE_NAME = 'encounters' THEN
    IF (NEW.patient_id IS DISTINCT FROM OLD.patient_id OR NEW.organization_id IS DISTINCT FROM OLD.organization_id
      OR NEW.class_code IS DISTINCT FROM OLD.class_code OR NEW.episode_of_care_id IS DISTINCT FROM OLD.episode_of_care_id
      OR NEW.part_of_encounter_id IS DISTINCT FROM OLD.part_of_encounter_id)
      AND EXISTS (SELECT 1 FROM authz.inpatient_stays s WHERE s.encounter_id = OLD.id)
      THEN RAISE EXCEPTION 'inpatient_link_is_immutable' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF (NEW.patient_id IS DISTINCT FROM OLD.patient_id OR NEW.organization_id IS DISTINCT FROM OLD.organization_id
      OR NEW.status IS DISTINCT FROM OLD.status OR NEW.period_end IS DISTINCT FROM OLD.period_end)
      AND EXISTS (SELECT 1 FROM authz.inpatient_stays s WHERE s.episode_id = OLD.id AND s.discharged_at IS NULL)
      THEN RAISE EXCEPTION 'inpatient_link_is_immutable' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.protect_inpatient_links() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER inpatient_patient_link_guard BEFORE UPDATE OF merged_into ON public.patients
  FOR EACH ROW EXECUTE FUNCTION authz.protect_inpatient_links();
CREATE TRIGGER inpatient_encounter_link_guard
  BEFORE UPDATE OF patient_id, organization_id, class_code, episode_of_care_id, part_of_encounter_id ON public.encounters
  FOR EACH ROW EXECUTE FUNCTION authz.protect_inpatient_links();
CREATE TRIGGER inpatient_episode_link_guard BEFORE UPDATE OF patient_id, organization_id, status, period_end ON public.episode_of_care
  FOR EACH ROW EXECUTE FUNCTION authz.protect_inpatient_links();

CREATE FUNCTION authz.inpatient_verified_facility(p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT authz.is_active(auth.uid()) IS TRUE
    AND authz.has_facility_access(p_facility_id) IS TRUE
    AND EXISTS (
      SELECT 1 FROM public.facilities f JOIN public.organizations o ON o.id = f.organization_id
      WHERE f.id = p_facility_id AND f.status = 'active' AND f.type = 'hospital'
        AND o.verification_status = 'verified'
    );
$$;
CREATE FUNCTION authz.inpatient_operate(p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT authz.inpatient_verified_facility(p_facility_id)
    AND authz.current_role_at(p_facility_id) = 'doctor'
    AND authz.has_permission('inpatient.operate', p_facility_id) IS TRUE
    AND authz.has_permission('encounter.write', p_facility_id) IS TRUE;
$$;
REVOKE ALL ON FUNCTION authz.inpatient_verified_facility(uuid), authz.inpatient_operate(uuid)
  FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.api_inpatient_bed_set(
  p_facility_id uuid, p_bed_id uuid, p_ward text, p_label text,
  p_enabled boolean, p_expected_enabled boolean DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_bed authz.inpatient_beds;
  v_id uuid;
BEGIN
  IF authz.inpatient_verified_facility(p_facility_id) IS NOT TRUE
    OR authz.has_permission('inpatient.configure', p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_enabled IS NULL THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001'; END IF;

  IF p_bed_id IS NULL THEN
    IF p_enabled IS NOT TRUE OR p_ward IS NULL OR p_label IS NULL
      OR btrim(p_ward) !~ '^[[:alnum:]][[:alnum:] _.\-]{0,39}$'
      OR btrim(p_label) !~ '^[[:alnum:]][[:alnum:] _.\-]{0,29}$' THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
    INSERT INTO authz.inpatient_beds (facility_id, ward, label)
    VALUES (p_facility_id, btrim(p_ward), btrim(p_label))
    ON CONFLICT (facility_id,lower(ward),lower(label)) DO NOTHING
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'inpatient_bed_exists' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT * INTO v_bed FROM authz.inpatient_beds
      WHERE id = p_bed_id AND facility_id = p_facility_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
    IF v_bed.active = p_enabled THEN RETURN v_bed.id; END IF;
    IF v_bed.active IS DISTINCT FROM p_expected_enabled THEN RAISE EXCEPTION 'conflict' USING ERRCODE = 'P0001'; END IF;
    IF NOT p_enabled AND EXISTS (
      SELECT 1 FROM authz.inpatient_stays WHERE facility_id = p_facility_id
        AND bed_id = p_bed_id AND discharged_at IS NULL
    ) THEN
      RAISE EXCEPTION 'inpatient_bed_occupied' USING ERRCODE = 'P0001';
    END IF;
    UPDATE authz.inpatient_beds SET active = p_enabled WHERE id = v_bed.id RETURNING id INTO v_id;
  END IF;

  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (auth.uid(), authz.current_role_at(p_facility_id), 'inpatient_beds', v_id,
    CASE WHEN p_bed_id IS NULL THEN 'INSERT' ELSE 'UPDATE' END,
    jsonb_build_object('op','inpatient_bed_set','facility_id',p_facility_id,'enabled',p_enabled));
  RETURN v_id;
END;
$$;

CREATE FUNCTION public.api_get_inpatient_board(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_operate boolean := authz.inpatient_operate(p_facility_id);
  v_configure boolean := authz.inpatient_verified_facility(p_facility_id)
    AND authz.has_permission('inpatient.configure', p_facility_id) IS TRUE;
  v_beds jsonb;
  v_sources jsonb := '[]'::jsonb;
BEGIN
  IF v_operate IS NOT TRUE AND v_configure IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id',b.id,'ward',b.ward,'label',b.label,'active',b.active,'occupied',s.id IS NOT NULL,
    'stay', CASE WHEN v_operate AND p.merged_into IS NULL
      AND (authz.has_patient_access(s.patient_id,'encounters')
        OR authz.authored_encounter(s.encounter_id))
      AND NOT authz.is_vault_blocked('encounter',s.encounter_id,s.patient_id) THEN jsonb_build_object(
        'id',s.id,'patient_id',s.patient_id,'patient_app_id',p.app_id,'encounter_id',s.encounter_id,
        'admitted_at',s.admitted_at,'version',s.version,'encounter_status',e.status
      ) END
  ) ORDER BY b.ward,b.label), '[]'::jsonb) INTO v_beds
  FROM authz.inpatient_beds b
  LEFT JOIN authz.inpatient_stays s ON s.facility_id = p_facility_id AND s.bed_id = b.id AND s.discharged_at IS NULL
  LEFT JOIN public.patients p ON p.id = s.patient_id
  LEFT JOIN public.encounters e ON e.id = s.encounter_id
  WHERE b.facility_id = p_facility_id;

  IF v_operate THEN
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',a.id,'patient_app_id',a.app_id,
      'period_start',a.period_start) ORDER BY a.period_start DESC NULLS LAST), '[]'::jsonb)
    INTO v_sources FROM (
      SELECT e.id,p.app_id,e.period_start
      FROM public.encounters e
      JOIN public.patients p ON p.id = e.patient_id AND p.merged_into IS NULL
      WHERE e.organization_id = p_facility_id AND e.status = 'in-progress'
        AND (e.class_code IS NULL OR e.class_code <> 'IMP')
        AND authz.has_patient_write_access(e.patient_id,'encounters') IS TRUE
        AND NOT authz.is_vault_blocked('encounter',e.id,e.patient_id)
        AND NOT EXISTS (SELECT 1 FROM authz.inpatient_stays s WHERE s.facility_id = p_facility_id
          AND s.patient_id = e.patient_id AND s.discharged_at IS NULL)
      ORDER BY e.period_start DESC NULLS LAST,e.id LIMIT 80
    ) a;
  END IF;
  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (auth.uid(), authz.current_role_at(p_facility_id), 'facilities', p_facility_id,
      'READ', jsonb_build_object('op','read_inpatient_board'));
  RETURN jsonb_build_object('beds',v_beds,'sources',v_sources,'configure',v_configure,'operate',v_operate);
END;
$$;

CREATE FUNCTION public.api_apply_inpatient_transition(
  p_facility_id uuid, p_operation text, p_request_id uuid,
  p_source_encounter_id uuid DEFAULT NULL, p_stay_id uuid DEFAULT NULL, p_bed_id uuid DEFAULT NULL,
  p_expected_version integer DEFAULT NULL, p_confirmed boolean DEFAULT false
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_source public.encounters;
  v_visit public.encounters;
  v_bed authz.inpatient_beds;
  v_stay authz.inpatient_stays;
  v_prior authz.inpatient_events;
  v_payload jsonb;
  v_episode uuid;
  v_encounter uuid;
BEGIN
  IF authz.inpatient_operate(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_request_id IS NULL OR p_operation IS NULL
    OR p_operation NOT IN ('admit','transfer','discharge') OR p_confirmed IS NOT TRUE
    OR (p_operation = 'admit' AND (p_source_encounter_id IS NULL OR p_stay_id IS NOT NULL
      OR p_bed_id IS NULL OR p_expected_version IS NOT NULL))
    OR (p_operation <> 'admit' AND (p_source_encounter_id IS NOT NULL OR p_stay_id IS NULL
      OR p_expected_version IS NULL OR p_expected_version < 1))
    OR (p_operation = 'transfer' AND p_bed_id IS NULL)
    OR (p_operation = 'discharge' AND p_bed_id IS NOT NULL) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  v_payload := jsonb_build_object('kind',p_operation,'source',p_source_encounter_id,'stay',p_stay_id,
    'bed',p_bed_id,'version',p_expected_version,'confirmed',p_confirmed);
  PERFORM pg_advisory_xact_lock(hashtextextended(p_facility_id::text || '|' || v_uid::text || '|' || p_request_id::text, 249));
  SELECT * INTO v_prior FROM authz.inpatient_events
    WHERE facility_id = p_facility_id AND actor_id = v_uid AND request_id = p_request_id;
  IF FOUND THEN
    IF v_prior.request IS DISTINCT FROM v_payload THEN
      RAISE EXCEPTION 'idempotency_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('id',v_prior.stay_id,'version',v_prior.version);
  END IF;

  IF p_operation = 'admit' THEN
    SELECT e.* INTO v_source FROM public.encounters e
      JOIN public.patients p ON p.id = e.patient_id AND p.merged_into IS NULL
    WHERE e.id = p_source_encounter_id AND e.organization_id = p_facility_id
      AND e.status = 'in-progress' AND (e.class_code IS NULL OR e.class_code <> 'IMP')
    FOR UPDATE OF p FOR SHARE OF e;
    IF NOT FOUND OR authz.has_patient_write_access(v_source.patient_id,'encounters') IS NOT TRUE
      OR authz.is_vault_blocked('encounter',v_source.id,v_source.patient_id) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    IF EXISTS (SELECT 1 FROM authz.inpatient_stays WHERE facility_id = p_facility_id
      AND patient_id = v_source.patient_id AND discharged_at IS NULL) THEN
      RAISE EXCEPTION 'inpatient_stay_exists' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT s.* INTO v_stay FROM authz.inpatient_stays s
      JOIN public.patients p ON p.id = s.patient_id AND p.merged_into IS NULL
      WHERE s.id = p_stay_id AND s.facility_id = p_facility_id FOR UPDATE OF s;
    IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001'; END IF;
    SELECT * INTO v_visit FROM public.encounters
      WHERE id = v_stay.encounter_id AND organization_id = p_facility_id
        AND patient_id = v_stay.patient_id AND episode_of_care_id = v_stay.episode_id FOR UPDATE;
    IF NOT FOUND OR authz.is_vault_blocked('encounter',v_visit.id,v_visit.patient_id)
      OR NOT (authz.has_patient_write_access(v_visit.patient_id,'encounters')
        OR (p_operation = 'discharge' AND authz.authored_encounter(v_visit.id))) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    IF v_stay.discharged_at IS NOT NULL OR v_stay.version <> p_expected_version THEN
      RAISE EXCEPTION 'conflict' USING ERRCODE = 'P0001';
    END IF;
    IF p_operation = 'transfer' AND (v_visit.status <> 'in-progress' OR v_stay.bed_id = p_bed_id) THEN
      RAISE EXCEPTION 'inpatient_transfer_unavailable' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF p_operation IN ('admit','transfer') THEN
    SELECT * INTO v_bed FROM authz.inpatient_beds
      WHERE id = p_bed_id AND facility_id = p_facility_id FOR UPDATE;
    IF NOT FOUND OR v_bed.active IS NOT TRUE OR EXISTS (
      SELECT 1 FROM authz.inpatient_stays WHERE facility_id = p_facility_id
        AND bed_id = p_bed_id AND discharged_at IS NULL
    ) THEN
      RAISE EXCEPTION 'inpatient_bed_unavailable' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF p_operation = 'admit' THEN
    INSERT INTO public.episode_of_care(patient_id, organization_id, status, type_code, type_display, title, period_start)
      VALUES (v_source.patient_id,p_facility_id,'active','inpatient','Inpatient','Hospital admission',now())
      RETURNING id INTO v_episode;
    v_encounter := public.api_save_encounter(p_patient_id => v_source.patient_id, p_organization_id => p_facility_id,
      p_class_code => 'IMP', p_reason => 'Hospital admission', p_part_of_encounter_id => v_source.id,
      p_episode_of_care_id => v_episode);
    INSERT INTO authz.inpatient_stays (facility_id, patient_id, encounter_id, episode_id, bed_id)
    VALUES (p_facility_id,v_source.patient_id,v_encounter,v_episode,p_bed_id) RETURNING * INTO v_stay;
  ELSIF p_operation = 'transfer' THEN
    UPDATE authz.inpatient_stays SET bed_id = p_bed_id, version = version+1
      WHERE id = v_stay.id RETURNING * INTO v_stay;
  ELSE
    IF v_visit.status NOT IN ('finished','amended') OR v_visit.period_end IS NULL
      OR NULLIF(btrim(authz.decrypt_phi(v_visit.note_cipher)), '') IS NULL THEN
      RAISE EXCEPTION 'inpatient_discharge_note_required' USING ERRCODE = 'P0001';
    END IF;
    UPDATE authz.inpatient_stays SET discharged_at = clock_timestamp(), version = version+1
      WHERE id = v_stay.id RETURNING * INTO v_stay;
    UPDATE public.episode_of_care SET status = 'finished', period_end = now(), updated_at = now()
    WHERE id = v_stay.episode_id AND patient_id = v_stay.patient_id AND organization_id = p_facility_id
      AND status = 'active';
    IF NOT FOUND THEN RAISE EXCEPTION 'conflict' USING ERRCODE = 'P0001'; END IF;
  END IF;

  INSERT INTO authz.inpatient_events(facility_id,actor_id,request_id,stay_id,version,kind,request)
    VALUES (p_facility_id,v_uid,p_request_id,v_stay.id,v_stay.version,p_operation,v_payload);
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
    VALUES (v_uid,authz.current_role_at(p_facility_id),'inpatient_stays',v_stay.id,
      CASE WHEN p_operation = 'admit' THEN 'INSERT' ELSE 'UPDATE' END,
      jsonb_build_object('op','inpatient_' || p_operation,'facility_id',p_facility_id,'version',v_stay.version));
  RETURN jsonb_build_object('id',v_stay.id,'version',v_stay.version);
END;
$$;

REVOKE ALL ON FUNCTION public.api_inpatient_bed_set(uuid,uuid,text,text,boolean,boolean),
  public.api_get_inpatient_board(uuid), public.api_apply_inpatient_transition(uuid,text,uuid,uuid,uuid,uuid,integer,boolean)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_inpatient_bed_set(uuid,uuid,text,text,boolean,boolean),
  public.api_get_inpatient_board(uuid), public.api_apply_inpatient_transition(uuid,text,uuid,uuid,uuid,uuid,integer,boolean)
  TO authenticated;
