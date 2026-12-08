-- FB-D39: after PAT-05 was admitted from his ED encounter and discharged, the same ED encounter was still
-- offered as an admission source and a second stay was opened from it; PAT-HERO, discharged home from
-- the ED board, was offered too. An admission source was any in-progress non-inpatient encounter with no
-- OPEN stay, and an ED encounter stays in-progress until the doctor signs it.
-- A source is closed once it has produced an inpatient encounter (part_of_encounter_id) or its ED triage
-- episode ended in discharge, left-without-being-seen or external transfer. A new arrival is a new encounter.
CREATE OR REPLACE FUNCTION authz.inpatient_source_closed(p_encounter_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.encounters i
                  WHERE i.part_of_encounter_id = p_encounter_id AND i.class_code = 'IMP')
      OR EXISTS (SELECT 1 FROM authz.ed_triage_episodes t
                  WHERE t.encounter_id = p_encounter_id
                    AND t.disposition IN ('discharged','left_without_being_seen','transferred_external'));
$function$;
REVOKE ALL ON FUNCTION authz.inpatient_source_closed(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_get_inpatient_board(p_facility_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        AND NOT authz.inpatient_source_closed(e.id)
      ORDER BY e.period_start DESC NULLS LAST,e.id LIMIT 80
    ) a;
  END IF;
  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (auth.uid(), authz.current_role_at(p_facility_id), 'facilities', p_facility_id,
      'READ', jsonb_build_object('op','read_inpatient_board'));
  RETURN jsonb_build_object('beds',v_beds,'sources',v_sources,'configure',v_configure,'operate',v_operate);
END;
$function$;

CREATE OR REPLACE FUNCTION public.api_apply_inpatient_transition(p_facility_id uuid, p_operation text, p_request_id uuid, p_source_encounter_id uuid DEFAULT NULL::uuid, p_stay_id uuid DEFAULT NULL::uuid, p_bed_id uuid DEFAULT NULL::uuid, p_expected_version integer DEFAULT NULL::integer, p_confirmed boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    IF authz.inpatient_source_closed(v_source.id) THEN
      RAISE EXCEPTION 'inpatient_source_closed' USING ERRCODE = 'P0001';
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
$function$;
