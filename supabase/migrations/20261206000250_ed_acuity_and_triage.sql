INSERT INTO authz.permissions(permission, description) VALUES
  ('ed.triage.write', 'Register and manage emergency cases at an assigned hospital'),
  ('inpatient.transfer.external', 'Record hospital consultation and transfer milestones');

CREATE FUNCTION authz.hospital_track_permission(facility uuid, required_permission text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT authz.inpatient_verified_facility(facility)
    AND COALESCE(authz.current_role_at(facility) IN ('doctor','nurse'), false)
    AND authz.has_permission(required_permission, facility) IS TRUE
    AND EXISTS (SELECT 1 FROM authz.user_permission_overrides
      WHERE user_id = auth.uid() AND permission = required_permission
        AND facility_id = facility AND effect = 'grant')
$$;

CREATE FUNCTION authz.hospital_track_chart(patient uuid, encounter uuid, scope text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.patients WHERE id = patient AND merged_into IS NULL)
    AND authz.has_patient_access(patient, scope) IS TRUE
    AND authz.is_vault_blocked('encounter', encounter, patient) IS FALSE
$$;

-- The exact request is stored bound-encrypted to support retry conflict detection
-- without recording clinical text in audit data or a cleartext replay ledger.
CREATE TABLE authz.hospital_track_requests (
  facility_id uuid REFERENCES public.facilities(id),
  actor_id uuid REFERENCES auth.users(id),
  operation text,
  request_id uuid,
  payload_cipher bytea NOT NULL,
  response jsonb NOT NULL,
  PRIMARY KEY (facility_id, actor_id, operation, request_id)
);
CREATE FUNCTION authz.hospital_track_receipt(facility uuid, op text, request uuid, payload jsonb, result jsonb DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  binding text := concat_ws(':','hospital_track_requests',facility,auth.uid(),op,request);
  prior authz.hospital_track_requests;
BEGIN
  IF request IS NULL THEN RAISE EXCEPTION 'invalid_argument'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(binding, 0));
  SELECT * INTO prior FROM authz.hospital_track_requests r
    WHERE (r.facility_id,r.actor_id,r.operation,r.request_id) = (facility,auth.uid(),op,request);
  IF FOUND THEN
    IF authz.decrypt_phi_bound(prior.payload_cipher,binding)::jsonb IS DISTINCT FROM payload THEN
      RAISE EXCEPTION 'idempotency_conflict';
    END IF;
    RETURN prior.response;
  END IF;
  IF EXISTS (SELECT 1 FROM public.facility_freezes f WHERE f.organization_id=facility AND f.frozen) THEN
    RAISE EXCEPTION 'facility_frozen';
  END IF;
  IF result IS NOT NULL THEN
    INSERT INTO authz.hospital_track_requests
      VALUES (facility,auth.uid(),op,request,authz.encrypt_phi_bound(payload::text,binding),result);
  END IF;
  RETURN result;
END;
$$;

CREATE FUNCTION authz.hospital_track_audit(facility uuid, resource text, resource_id uuid, action_name text, event text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES (auth.uid(),authz.current_role_at(facility),resource,resource_id,action_name,
    jsonb_build_object('facility_id',facility,'event',event))
$$;

CREATE TABLE authz.ed_triage_episodes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  patient_id uuid REFERENCES public.patients(id),
  encounter_id uuid UNIQUE REFERENCES public.encounters(id),
  temp_alias bytea,
  acuity_level integer NOT NULL CHECK (acuity_level BETWEEN 1 AND 5),
  chief_complaint_cipher bytea NOT NULL,
  vitals_snapshot jsonb NOT NULL,
  identity_status text NOT NULL CHECK (identity_status IN ('verified','unverified_emergency','reconciled')),
  disposition text NOT NULL DEFAULT 'waiting' CHECK (disposition IN
    ('waiting','in_bay','admitted','transferred_external','discharged','left_without_being_seen')),
  escalated_at timestamptz,
  reconciled_by uuid REFERENCES auth.users(id),
  reconciled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  request_id uuid NOT NULL,
  UNIQUE (id,facility_id),
  CHECK ((identity_status = 'unverified_emergency' AND patient_id IS NULL AND encounter_id IS NULL AND temp_alias IS NOT NULL)
      OR (identity_status <> 'unverified_emergency' AND patient_id IS NOT NULL AND encounter_id IS NOT NULL)),
  CHECK (identity_status <> 'reconciled' OR (reconciled_at IS NOT NULL AND reconciled_by IS NOT NULL AND temp_alias IS NOT NULL)),
  CHECK (identity_status <> 'unverified_emergency' OR disposition NOT IN ('admitted','discharged'))
);
CREATE INDEX ed_triage_active ON authz.ed_triage_episodes(facility_id,acuity_level,created_at)
  WHERE disposition IN ('waiting','in_bay');

CREATE TABLE authz.inpatient_escalations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  stay_id uuid,
  ed_id uuid,
  trigger_type text NOT NULL CHECK (trigger_type IN ('NEWS2','PEWS','clinician_concern')),
  score integer CHECK (score >= 0),
  concern_cipher bytea NOT NULL,
  specialty_cipher bytea NOT NULL,
  accepting_facility_name bytea,
  accepting_clinician_name bytea,
  fallback_protocol bytea,
  transfer_status text NOT NULL DEFAULT 'requested' CHECK (transfer_status IN
    ('requested','accepted','no_service_available','departed','cancelled')),
  created_by uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  version integer NOT NULL DEFAULT 1,
  FOREIGN KEY (stay_id,facility_id) REFERENCES authz.inpatient_stays(id,facility_id),
  FOREIGN KEY (ed_id,facility_id) REFERENCES authz.ed_triage_episodes(id,facility_id),
  CHECK (num_nonnulls(stay_id,ed_id) = 1),
  CHECK ((trigger_type = 'clinician_concern') = (score IS NULL)),
  CHECK (transfer_status NOT IN ('accepted','departed') OR
    (accepting_facility_name IS NOT NULL AND accepting_clinician_name IS NOT NULL)),
  CHECK (transfer_status <> 'no_service_available' OR fallback_protocol IS NOT NULL)
);
CREATE INDEX inpatient_escalations_ed ON authz.inpatient_escalations(ed_id, transfer_status);
CREATE INDEX inpatient_escalations_stay ON authz.inpatient_escalations(stay_id, transfer_status);

CREATE TABLE authz.hospital_claim_checks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  episode_id uuid NOT NULL REFERENCES public.episode_of_care(id),
  payer_reference text NOT NULL,
  recorded_by uuid NOT NULL REFERENCES auth.users(id),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  request_id uuid NOT NULL,
  UNIQUE (episode_id,payer_reference)
);

ALTER TABLE authz.ed_triage_episodes ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.inpatient_escalations ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.hospital_claim_checks ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.hospital_track_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.ed_triage_episodes,authz.inpatient_escalations,authz.hospital_claim_checks,
  authz.hospital_track_requests FROM PUBLIC,anon,authenticated;

CREATE FUNCTION authz.ed_canonical_encounter(facility uuid, encounter uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE match uuid;
BEGIN
  -- Serialize duplicate registration and reconciliation for the same canonical encounter.
  PERFORM pg_advisory_xact_lock(hashtextextended('ed_canonical_encounter:' || encounter,0));
  SELECT e.patient_id INTO match FROM public.encounters e
    JOIN public.patients p ON p.id = e.patient_id AND p.merged_into IS NULL
    WHERE e.id = encounter AND e.organization_id = facility AND e.class_code = 'EMER'
      AND e.status IN ('in-progress','finished')
    FOR SHARE OF e,p;
  IF NOT FOUND OR NOT authz.hospital_track_chart(match,encounter,'encounters') THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;
  RETURN match;
END;
$$;

CREATE FUNCTION authz.ed_validate_vitals(vitals jsonb)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF jsonb_typeof(vitals) IS DISTINCT FROM 'object' OR EXISTS (
    SELECT 1 FROM jsonb_each(vitals) v
    WHERE v.key NOT IN ('heart_rate_bpm','respiratory_rate_bpm','spo2_percent','systolic_mmhg',
      'diastolic_mmhg','temperature_c')
      OR jsonb_typeof(v.value) <> 'number'
      OR CASE WHEN jsonb_typeof(v.value) = 'number' THEN
        CASE v.key WHEN 'temperature_c' THEN v.value::numeric NOT BETWEEN -50 AND 100
          WHEN 'spo2_percent' THEN v.value::numeric NOT BETWEEN 0 AND 100
          ELSE v.value::numeric NOT BETWEEN 0 AND 1000 END
        ELSE false END
  ) THEN RAISE EXCEPTION 'invalid_vitals'; END IF;
END;
$$;

CREATE FUNCTION authz.ed_urgent_signal(facility uuid, case_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM authz.hospital_track_audit(facility,'ed_triage_episodes',case_id,'UPDATE','urgent_triage_escalated');
  INSERT INTO public.notifications(recipient_uid,kind,resource_type,resource_id,title)
  SELECT DISTINCT m.user_id,'ed_urgent_triage','ed_triage_episode',case_id,'Urgent ED triage requires review'
  FROM public.facility_memberships m
  JOIN authz.user_permission_overrides o ON o.user_id=m.user_id AND o.facility_id=m.facility_id
  WHERE m.facility_id=facility AND m.role IN ('doctor','nurse')
    AND o.permission='ed.triage.write' AND o.effect='grant'
    AND m.valid_from<=now() AND (m.valid_until IS NULL OR m.valid_until>now())
    AND authz.is_active(m.user_id) IS TRUE
    AND NOT EXISTS (SELECT 1 FROM authz.user_permission_overrides denied
      WHERE denied.user_id=m.user_id AND (denied.facility_id=facility OR denied.facility_id IS NULL)
        AND denied.permission=o.permission AND denied.effect='deny');
END;
$$;

CREATE FUNCTION public.api_ed_register_and_triage(
  p_facility_id uuid,p_request_id uuid,p_encounter_id uuid,p_temp_alias text,
  p_acuity_level integer,p_chief_complaint text,p_vitals jsonb,
  p_case_id uuid DEFAULT NULL,p_version integer DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  item authz.ed_triage_episodes;
  request jsonb := jsonb_build_array(p_encounter_id,p_temp_alias,p_acuity_level,p_chief_complaint,p_vitals,p_case_id,p_version);
  result jsonb;
  canonical_patient uuid;
  item_id uuid := COALESCE(p_case_id,gen_random_uuid());
  escalated boolean;
BEGIN
  IF NOT authz.hospital_track_permission(p_facility_id,'ed.triage.write') THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('ed_triage_write',120,3600);
  IF p_case_id IS NOT NULL THEN
    SELECT * INTO item FROM authz.ed_triage_episodes WHERE id=p_case_id AND facility_id=p_facility_id FOR UPDATE;
    IF NOT FOUND OR (item.patient_id IS NOT NULL
      AND NOT authz.hospital_track_chart(item.patient_id,item.encounter_id,'encounters')) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  ELSIF p_encounter_id IS NOT NULL THEN
    canonical_patient := authz.ed_canonical_encounter(p_facility_id,p_encounter_id);
  END IF;
  result := authz.hospital_track_receipt(p_facility_id,'ed_triage',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF p_acuity_level IS NULL OR p_acuity_level NOT BETWEEN 1 AND 5
     OR COALESCE(length(btrim(p_chief_complaint)),0) NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'invalid_argument'; END IF;
  PERFORM authz.ed_validate_vitals(p_vitals);
  escalated := p_acuity_level <= 2 AND (p_case_id IS NULL OR item.acuity_level > 2);
  IF p_case_id IS NULL THEN
    IF p_version IS NOT NULL OR (p_encounter_id IS NULL AND COALESCE(length(btrim(p_temp_alias)),0) NOT BETWEEN 1 AND 60)
      OR (p_encounter_id IS NOT NULL AND p_temp_alias IS NOT NULL) THEN RAISE EXCEPTION 'invalid_argument'; END IF;
    IF EXISTS (SELECT 1 FROM authz.ed_triage_episodes WHERE encounter_id=p_encounter_id) THEN RAISE EXCEPTION 'ed_encounter_already_registered'; END IF;
    INSERT INTO authz.ed_triage_episodes(id,facility_id,patient_id,encounter_id,temp_alias,acuity_level,
      chief_complaint_cipher,vitals_snapshot,identity_status,escalated_at,request_id)
    VALUES (item_id,p_facility_id,canonical_patient,p_encounter_id,
      CASE WHEN p_temp_alias IS NOT NULL THEN authz.encrypt_phi_bound(btrim(p_temp_alias),'ed_alias:'||item_id) END,
      p_acuity_level,authz.encrypt_phi_bound(btrim(p_chief_complaint),'ed_complaint:'||item_id),
      p_vitals,CASE WHEN canonical_patient IS NULL THEN 'unverified_emergency' ELSE 'verified' END,
      CASE WHEN escalated THEN clock_timestamp() END,p_request_id)
    RETURNING * INTO item;
  ELSE
    IF item.version IS DISTINCT FROM p_version OR item.disposition NOT IN ('waiting','in_bay') THEN RAISE EXCEPTION 'conflict'; END IF;
    IF p_encounter_id IS NOT NULL OR p_temp_alias IS NOT NULL THEN RAISE EXCEPTION 'invalid_argument'; END IF;
    UPDATE authz.ed_triage_episodes SET acuity_level=p_acuity_level,vitals_snapshot=p_vitals,
      chief_complaint_cipher=authz.encrypt_phi_bound(btrim(p_chief_complaint),'ed_complaint:'||item_id),
      escalated_at=CASE WHEN escalated THEN clock_timestamp() ELSE escalated_at END,version=version+1
      WHERE id=item_id RETURNING * INTO item;
  END IF;
  IF escalated THEN PERFORM authz.ed_urgent_signal(p_facility_id,item_id); END IF;
  PERFORM authz.hospital_track_audit(p_facility_id,'ed_triage_episodes',item_id,
    CASE WHEN p_case_id IS NULL THEN 'INSERT' ELSE 'UPDATE' END,'triage_recorded');
  RETURN authz.hospital_track_receipt(p_facility_id,'ed_triage',p_request_id,request,
    jsonb_build_object('id',item.id,'version',item.version));
END;
$$;

CREATE FUNCTION public.api_ed_reconcile_emergency_identity(
  p_facility_id uuid,p_case_id uuid,p_encounter_id uuid,p_version integer,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  item authz.ed_triage_episodes;
  request jsonb := jsonb_build_array(p_case_id,p_encounter_id,p_version);
  result jsonb;
  canonical_patient uuid;
BEGIN
  IF NOT authz.hospital_track_permission(p_facility_id,'ed.triage.write') THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('ed_triage_write',120,3600);
  canonical_patient := authz.ed_canonical_encounter(p_facility_id,p_encounter_id);
  SELECT * INTO item FROM authz.ed_triage_episodes WHERE id=p_case_id AND facility_id=p_facility_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  result := authz.hospital_track_receipt(p_facility_id,'ed_reconcile',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF item.identity_status <> 'unverified_emergency' OR item.version IS DISTINCT FROM p_version THEN RAISE EXCEPTION 'conflict'; END IF;
  IF EXISTS (SELECT 1 FROM authz.ed_triage_episodes WHERE encounter_id=p_encounter_id) THEN RAISE EXCEPTION 'ed_encounter_already_registered'; END IF;
  UPDATE authz.ed_triage_episodes SET patient_id=canonical_patient,encounter_id=p_encounter_id,
    identity_status='reconciled',reconciled_by=auth.uid(),reconciled_at=clock_timestamp(),version=version+1
    WHERE id=item.id RETURNING * INTO item;
  PERFORM authz.hospital_track_audit(p_facility_id,'ed_triage_episodes',item.id,'UPDATE','identity_reconciled');
  RETURN authz.hospital_track_receipt(p_facility_id,'ed_reconcile',p_request_id,request,
    jsonb_build_object('id',item.id,'version',item.version));
END;
$$;

CREATE FUNCTION public.api_ed_set_disposition(
  p_facility_id uuid,p_case_id uuid,p_disposition text,p_version integer,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  item authz.ed_triage_episodes;
  request jsonb := jsonb_build_array(p_case_id,p_disposition,p_version);
  result jsonb;
BEGIN
  IF NOT authz.hospital_track_permission(p_facility_id,'ed.triage.write') THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('ed_triage_write',120,3600);
  SELECT * INTO item FROM authz.ed_triage_episodes WHERE id=p_case_id AND facility_id=p_facility_id FOR UPDATE;
  IF NOT FOUND OR (item.patient_id IS NOT NULL
    AND NOT authz.hospital_track_chart(item.patient_id,item.encounter_id,'encounters')) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  result := authz.hospital_track_receipt(p_facility_id,'ed_disposition',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF item.version IS DISTINCT FROM p_version THEN RAISE EXCEPTION 'conflict'; END IF;
  IF item.identity_status='unverified_emergency' AND p_disposition IN ('admitted','discharged') THEN
    RAISE EXCEPTION 'ed_identity_reconciliation_required';
  END IF;
  IF NOT COALESCE(
    (item.disposition='waiting' AND p_disposition IN ('in_bay','left_without_being_seen'))
    OR (item.disposition='in_bay' AND p_disposition IN ('admitted','transferred_external','discharged','left_without_being_seen')),false)
  THEN RAISE EXCEPTION 'ed_invalid_disposition'; END IF;
  IF p_disposition='discharged' AND authz.current_role_at(p_facility_id) IS DISTINCT FROM 'doctor' THEN
    RAISE EXCEPTION 'ed_disposition_requires_doctor';
  END IF;
  IF p_disposition='transferred_external' AND NOT EXISTS (
    SELECT 1 FROM authz.inpatient_escalations WHERE ed_id=item.id AND transfer_status='departed'
  ) THEN RAISE EXCEPTION 'ed_transfer_departure_required'; END IF;
  IF p_disposition='admitted' AND NOT EXISTS (SELECT 1 FROM authz.inpatient_stays s
    JOIN public.encounters inpatient ON inpatient.id=s.encounter_id
    WHERE s.patient_id=item.patient_id AND s.facility_id=p_facility_id AND s.discharged_at IS NULL
      AND inpatient.part_of_encounter_id=item.encounter_id)
  THEN RAISE EXCEPTION 'ed_inpatient_admission_required'; END IF;
  UPDATE authz.ed_triage_episodes SET disposition=p_disposition,version=version+1 WHERE id=item.id RETURNING * INTO item;
  PERFORM authz.hospital_track_audit(p_facility_id,'ed_triage_episodes',item.id,'UPDATE','disposition_recorded');
  RETURN authz.hospital_track_receipt(p_facility_id,'ed_disposition',p_request_id,request,
    jsonb_build_object('id',item.id,'version',item.version));
END;
$$;

CREATE FUNCTION public.api_record_inpatient_escalation(
  p_facility_id uuid,p_request_id uuid,p_stay_id uuid,p_ed_id uuid,p_escalation_id uuid,p_version integer,
  p_status text,p_trigger text,p_score integer,p_concern text,p_specialty text,
  p_accepting_facility text,p_accepting_clinician text,p_fallback text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  stay authz.inpatient_stays;
  episode authz.ed_triage_episodes;
  task authz.inpatient_escalations;
  item_id uuid := COALESCE(p_escalation_id,gen_random_uuid());
  binding text := 'hospital_escalation:' || item_id;
  request jsonb := jsonb_build_array(p_stay_id,p_ed_id,p_escalation_id,p_version,p_status,p_trigger,
    p_score,p_concern,p_specialty,p_accepting_facility,p_accepting_clinician,p_fallback);
  result jsonb;
BEGIN
  IF NOT authz.hospital_track_permission(p_facility_id,'inpatient.transfer.external') THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('hospital_escalation_write',120,3600);
  IF num_nonnulls(p_stay_id,p_ed_id) <> 1 THEN RAISE EXCEPTION 'invalid_argument'; END IF;
  IF p_stay_id IS NOT NULL THEN
    SELECT * INTO stay FROM authz.inpatient_stays WHERE id=p_stay_id AND facility_id=p_facility_id FOR UPDATE;
    IF NOT FOUND OR NOT authz.hospital_track_chart(stay.patient_id,stay.encounter_id,'encounters') THEN
      RAISE EXCEPTION 'not_authorized';
    END IF;
  ELSE
    SELECT * INTO episode FROM authz.ed_triage_episodes WHERE id=p_ed_id AND facility_id=p_facility_id FOR UPDATE;
    IF NOT FOUND OR NOT authz.hospital_track_permission(p_facility_id,'ed.triage.write') OR
      (episode.patient_id IS NOT NULL AND NOT authz.hospital_track_chart(episode.patient_id,episode.encounter_id,'encounters')) THEN
      RAISE EXCEPTION 'not_authorized';
    END IF;
  END IF;
  result := authz.hospital_track_receipt(p_facility_id,'hospital_escalation',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF (p_stay_id IS NOT NULL AND stay.discharged_at IS NOT NULL)
    OR (p_ed_id IS NOT NULL AND episode.disposition NOT IN ('waiting','in_bay')) THEN RAISE EXCEPTION 'conflict'; END IF;
  IF p_escalation_id IS NULL THEN
    IF p_status IS DISTINCT FROM 'requested' OR p_version IS NOT NULL
      OR NOT COALESCE(p_trigger IN ('NEWS2','PEWS','clinician_concern'),false)
      OR (p_trigger='clinician_concern') IS DISTINCT FROM (p_score IS NULL)
      OR COALESCE(p_score,0) NOT BETWEEN 0 AND 99
      OR COALESCE(length(btrim(p_concern)),0) NOT BETWEEN 1 AND 2000
      OR COALESCE(length(btrim(p_specialty)),0) NOT BETWEEN 1 AND 120
      OR num_nonnulls(p_accepting_facility,p_accepting_clinician,p_fallback) <> 0 THEN
      RAISE EXCEPTION 'invalid_argument';
    END IF;
    INSERT INTO authz.inpatient_escalations(id,facility_id,stay_id,ed_id,trigger_type,score,concern_cipher,specialty_cipher,created_by)
    VALUES (item_id,p_facility_id,p_stay_id,p_ed_id,p_trigger,p_score,
      authz.encrypt_phi_bound(btrim(p_concern),binding||':concern'),
      authz.encrypt_phi_bound(btrim(p_specialty),binding||':specialty'),auth.uid())
    RETURNING * INTO task;
  ELSE
    SELECT * INTO task FROM authz.inpatient_escalations WHERE id=p_escalation_id AND facility_id=p_facility_id
      AND stay_id IS NOT DISTINCT FROM p_stay_id AND ed_id IS NOT DISTINCT FROM p_ed_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
    IF task.version IS DISTINCT FROM p_version THEN RAISE EXCEPTION 'conflict'; END IF;
    IF num_nonnulls(p_trigger,p_score,p_concern,p_specialty) <> 0 OR NOT COALESCE(
      (task.transfer_status='requested' AND p_status IN ('accepted','no_service_available','cancelled'))
      OR (task.transfer_status='accepted' AND p_status IN ('departed','no_service_available','cancelled')), false)
      THEN RAISE EXCEPTION 'transfer_invalid_transition'; END IF;
    IF p_status='accepted' AND
      (COALESCE(length(btrim(p_accepting_facility)),0) NOT BETWEEN 1 AND 160
        OR COALESCE(length(btrim(p_accepting_clinician)),0) NOT BETWEEN 1 AND 160) THEN
      RAISE EXCEPTION 'transfer_acceptance_required';
    END IF;
    IF p_status<>'accepted' AND num_nonnulls(p_accepting_facility,p_accepting_clinician) <> 0 THEN
      RAISE EXCEPTION 'invalid_argument';
    END IF;
    IF p_status='no_service_available' AND COALESCE(length(btrim(p_fallback)),0) NOT BETWEEN 1 AND 2000 THEN
      RAISE EXCEPTION 'transfer_fallback_required';
    END IF;
    IF p_status<>'no_service_available' AND p_fallback IS NOT NULL THEN RAISE EXCEPTION 'invalid_argument'; END IF;
    UPDATE authz.inpatient_escalations SET transfer_status=p_status,version=version+1,updated_at=clock_timestamp(),
      accepting_facility_name=CASE WHEN p_status='accepted' THEN authz.encrypt_phi_bound(btrim(p_accepting_facility),binding||':facility') ELSE accepting_facility_name END,
      accepting_clinician_name=CASE WHEN p_status='accepted' THEN authz.encrypt_phi_bound(btrim(p_accepting_clinician),binding||':clinician') ELSE accepting_clinician_name END,
      fallback_protocol=CASE WHEN p_status='no_service_available' THEN authz.encrypt_phi_bound(btrim(p_fallback),binding||':fallback') END
      WHERE id=task.id RETURNING * INTO task;
  END IF;
  PERFORM authz.hospital_track_audit(p_facility_id,'inpatient_escalations',task.id,
    CASE WHEN p_escalation_id IS NULL THEN 'INSERT' ELSE 'UPDATE' END,p_status);
  RETURN authz.hospital_track_receipt(p_facility_id,'hospital_escalation',p_request_id,request,
    jsonb_build_object('id',task.id,'version',task.version));
END;
$$;

CREATE FUNCTION authz.hospital_escalation_feed(facility uuid, stay uuid, ed uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id',t.id,'version',t.version,'status',t.transfer_status,
    'trigger',t.trigger_type,'score',t.score,'updated_at',t.updated_at,
    'concern',authz.decrypt_phi_bound(t.concern_cipher,'hospital_escalation:'||t.id||':concern'),
    'specialty',authz.decrypt_phi_bound(t.specialty_cipher,'hospital_escalation:'||t.id||':specialty'),
    'accepting_facility',CASE WHEN t.accepting_facility_name IS NOT NULL THEN authz.decrypt_phi_bound(t.accepting_facility_name,'hospital_escalation:'||t.id||':facility') END,
    'accepting_clinician',CASE WHEN t.accepting_clinician_name IS NOT NULL THEN authz.decrypt_phi_bound(t.accepting_clinician_name,'hospital_escalation:'||t.id||':clinician') END,
    'fallback',CASE WHEN t.fallback_protocol IS NOT NULL THEN authz.decrypt_phi_bound(t.fallback_protocol,'hospital_escalation:'||t.id||':fallback') END)
    ORDER BY t.updated_at DESC),'[]'::jsonb)
  FROM (SELECT * FROM authz.inpatient_escalations WHERE facility_id=facility
    AND stay_id IS NOT DISTINCT FROM stay AND ed_id IS NOT DISTINCT FROM ed
    ORDER BY updated_at DESC,id LIMIT 30) t
$$;

CREATE FUNCTION public.api_get_ed_triage_board(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE can_transfer boolean;
BEGIN
  IF NOT authz.hospital_track_permission(p_facility_id,'ed.triage.write') THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('ed_triage_read',600,3600);
  can_transfer := authz.hospital_track_permission(p_facility_id,'inpatient.transfer.external');
  PERFORM authz.hospital_track_audit(p_facility_id,'facilities',p_facility_id,'READ','ed_board');
  RETURN jsonb_build_object('can_transfer',can_transfer,'cases',(
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',t.id,'version',t.version,'acuity_level',t.acuity_level,
      'created_at',t.created_at,'escalated_at',t.escalated_at,'identity_status',t.identity_status,'disposition',t.disposition,
      'patient_app_id',p.app_id,'alias',CASE WHEN t.identity_status='unverified_emergency'
        THEN authz.decrypt_phi_bound(t.temp_alias,'ed_alias:'||t.id) END,
      'chief_complaint',authz.decrypt_phi_bound(t.chief_complaint_cipher,'ed_complaint:'||t.id),
      'vitals',t.vitals_snapshot,'escalations',CASE WHEN can_transfer THEN authz.hospital_escalation_feed(p_facility_id,NULL,t.id) END)
      ORDER BY (t.disposition IN ('waiting','in_bay')) DESC,t.acuity_level,t.created_at),'[]'::jsonb)
    FROM (SELECT * FROM authz.ed_triage_episodes WHERE facility_id=p_facility_id
      AND (disposition IN ('waiting','in_bay') OR created_at > now()-interval '24 hours' OR identity_status='unverified_emergency')
      AND (patient_id IS NULL OR authz.hospital_track_chart(patient_id,encounter_id,'encounters'))
      ORDER BY (disposition IN ('waiting','in_bay')) DESC,acuity_level,created_at LIMIT 150) t
    LEFT JOIN public.patients p ON p.id=t.patient_id),
    'encounters',(
      SELECT COALESCE(jsonb_agg(jsonb_build_object('id',e.id,'patient_app_id',e.app_id,'period_start',e.period_start)
        ORDER BY e.period_start DESC),'[]'::jsonb)
      FROM (SELECT e.id,p.app_id,e.period_start FROM public.encounters e JOIN public.patients p ON p.id=e.patient_id
        WHERE e.organization_id=p_facility_id AND e.class_code='EMER' AND e.status IN ('in-progress','finished')
          AND authz.hospital_track_chart(e.patient_id,e.id,'encounters')
          AND NOT EXISTS (SELECT 1 FROM authz.ed_triage_episodes t WHERE t.encounter_id=e.id)
        ORDER BY e.period_start DESC NULLS LAST,e.id LIMIT 150) e));
END;
$$;

-- Local payer reconciliation ledger. No external submission is performed here.
-- A provisional ED case has no canonical episode and cannot enter the ledger.
CREATE FUNCTION public.api_record_hospital_claim_check(
  p_facility_id uuid,p_episode_id uuid,p_ed_id uuid,p_payer_reference text,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  emergency authz.ed_triage_episodes;
  episode public.episode_of_care;
  stay authz.inpatient_stays;
  receipt uuid;
  request jsonb := jsonb_build_array(p_episode_id,p_ed_id,p_payer_reference);
  result jsonb;
BEGIN
  IF NOT authz.inpatient_operate(p_facility_id) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('hospital_claim_write',120,3600);
  IF p_ed_id IS NOT NULL THEN
    SELECT * INTO emergency FROM authz.ed_triage_episodes WHERE id=p_ed_id AND facility_id=p_facility_id FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
    IF emergency.identity_status='unverified_emergency' THEN RAISE EXCEPTION 'ed_identity_reconciliation_required'; END IF;
  END IF;
  SELECT * INTO episode FROM public.episode_of_care WHERE id=p_episode_id AND organization_id=p_facility_id FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  SELECT * INTO stay FROM authz.inpatient_stays WHERE episode_id=episode.id AND facility_id=p_facility_id;
  IF FOUND THEN
    IF NOT authz.hospital_track_chart(stay.patient_id,stay.encounter_id,'encounters')
      OR (p_ed_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.encounters e
        WHERE e.id=stay.encounter_id AND e.part_of_encounter_id=emergency.encounter_id
          AND stay.patient_id=emergency.patient_id)) THEN RAISE EXCEPTION 'not_authorized'; END IF;
  ELSIF p_ed_id IS NULL OR episode.patient_id IS DISTINCT FROM emergency.patient_id
    OR NOT authz.hospital_track_chart(emergency.patient_id,emergency.encounter_id,'encounters')
    OR NOT EXISTS (SELECT 1 FROM public.encounters e WHERE e.id=emergency.encounter_id AND e.episode_of_care_id=episode.id) THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;
  result := authz.hospital_track_receipt(p_facility_id,'hospital_claim',p_request_id,request);
  IF result IS NOT NULL THEN RETURN result; END IF;
  IF p_payer_reference IS NULL OR p_payer_reference !~ '^[A-Za-z0-9][A-Za-z0-9_.-]{0,79}$' THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;
  INSERT INTO authz.hospital_claim_checks(facility_id,episode_id,payer_reference,recorded_by,request_id)
  VALUES (p_facility_id,episode.id,upper(p_payer_reference),auth.uid(),p_request_id)
  ON CONFLICT (episode_id,payer_reference) DO NOTHING RETURNING id INTO receipt;
  IF receipt IS NULL THEN RAISE EXCEPTION 'hospital_claim_already_recorded'; END IF;
  PERFORM authz.hospital_track_audit(p_facility_id,'hospital_claim_checks',receipt,'INSERT','claim_check_recorded');
  RETURN authz.hospital_track_receipt(p_facility_id,'hospital_claim',p_request_id,request,jsonb_build_object('id',receipt));
END;
$$;

REVOKE ALL ON FUNCTION authz.hospital_track_permission(uuid,text), authz.hospital_track_chart(uuid,uuid,text),
  authz.hospital_track_receipt(uuid,text,uuid,jsonb,jsonb), authz.hospital_track_audit(uuid,text,uuid,text,text),
  authz.ed_canonical_encounter(uuid,uuid),authz.ed_validate_vitals(jsonb),authz.ed_urgent_signal(uuid,uuid),
  authz.hospital_escalation_feed(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;

REVOKE ALL ON FUNCTION public.api_ed_register_and_triage(uuid,uuid,uuid,text,integer,text,jsonb,uuid,integer),
  public.api_ed_reconcile_emergency_identity(uuid,uuid,uuid,integer,uuid),
  public.api_ed_set_disposition(uuid,uuid,text,integer,uuid),
  public.api_record_inpatient_escalation(uuid,uuid,uuid,uuid,uuid,integer,text,text,integer,text,text,text,text,text),
  public.api_get_ed_triage_board(uuid),public.api_record_hospital_claim_check(uuid,uuid,uuid,text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.api_ed_register_and_triage(uuid,uuid,uuid,text,integer,text,jsonb,uuid,integer),
  public.api_ed_reconcile_emergency_identity(uuid,uuid,uuid,integer,uuid),
  public.api_ed_set_disposition(uuid,uuid,text,integer,uuid),
  public.api_record_inpatient_escalation(uuid,uuid,uuid,uuid,uuid,integer,text,text,integer,text,text,text,text,text),
  public.api_get_ed_triage_board(uuid),public.api_record_hospital_claim_check(uuid,uuid,uuid,text,uuid) TO authenticated;
