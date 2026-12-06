-- Rehabilitation uses the existing patient-visible care-plan summary and a
-- separate private, append-only clinical journal. A facility must explicitly
-- grant the rehabilitation permission to credentialed clinical staff.
INSERT INTO authz.permissions(permission,description)
VALUES ('rehabilitation.plan.write','Document an encounter-linked rehabilitation plan and its progress')
ON CONFLICT DO NOTHING;

ALTER TABLE public.chronic_care_plans DROP CONSTRAINT chronic_care_plans_category_check;
ALTER TABLE public.chronic_care_plans ADD CONSTRAINT chronic_care_plans_category_check
  CHECK (category IN ('diabetes','hypertension','cardiac','respiratory','renal','maternal','general','rehabilitation'));

-- A facility membership by itself does not expose the new clinical category.
ALTER POLICY p_chronic_care_plans_select ON public.chronic_care_plans USING (
  (SELECT authz.is_active((SELECT auth.uid())))
  AND (
    (SELECT authz.is_patient_self(chronic_care_plans.patient_id))
    OR (
      (SELECT authz.has_facility_access(chronic_care_plans.facility_id))
      AND (chronic_care_plans.category <> 'rehabilitation'
        OR (SELECT authz.has_patient_access(chronic_care_plans.patient_id, 'encounters')))
    )
  )
);

CREATE TABLE authz.rehabilitation_journal (
  plan_id uuid NOT NULL REFERENCES public.chronic_care_plans(id),
  sequence integer NOT NULL CHECK (sequence > 0),
  encounter_id uuid NOT NULL REFERENCES public.encounters(id),
  actor_id uuid NOT NULL REFERENCES auth.users(id),
  request_id uuid NOT NULL,
  event_kind text NOT NULL CHECK (event_kind IN ('baseline','progress','discharge')),
  event_cipher bytea NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (plan_id,sequence),
  UNIQUE (encounter_id,actor_id,request_id),
  CHECK ((sequence = 1) = (event_kind = 'baseline'))
);
ALTER TABLE authz.rehabilitation_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.rehabilitation_journal FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.rehabilitation_encounter(
  p_facility_id uuid, p_encounter_id uuid, p_editing boolean
)
RETURNS public.encounters
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_encounter public.encounters;
BEGIN
  IF authz.is_active(v_actor) IS NOT TRUE
    OR authz.has_facility_access(p_facility_id) IS NOT TRUE
    OR authz.has_permission('encounter.write',p_facility_id) IS NOT TRUE
    OR authz.has_permission('rehabilitation.plan.write',p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT e.* INTO v_encounter
  FROM public.encounters e JOIN public.patients p ON p.id = e.patient_id AND p.merged_into IS NULL
  WHERE e.id = p_encounter_id AND e.organization_id = p_facility_id
    AND (e.recorded_by = v_actor OR EXISTS (
      SELECT 1 FROM public.practitioners pr WHERE pr.id = e.practitioner_id AND pr.user_id = v_actor AND pr.active
    ))
  FOR SHARE OF e,p;
  IF NOT FOUND OR authz.has_patient_access(v_encounter.patient_id,'encounters') IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_editing AND (v_encounter.status <> 'in-progress'
    OR authz.has_patient_write_access(v_encounter.patient_id,'encounters') IS NOT TRUE) THEN
    RAISE EXCEPTION 'rehabilitation_visit_not_editable' USING ERRCODE = 'P0001';
  END IF;
  RETURN v_encounter;
END;
$$;

CREATE FUNCTION public.api_get_rehabilitation_workspace(p_facility_id uuid,p_encounter_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_visit public.encounters;
  v_items jsonb;
BEGIN
  v_visit := authz.rehabilitation_encounter(p_facility_id,p_encounter_id,false);
  PERFORM authz.rate_limit('clinical_read',600,3600);

  SELECT COALESCE(jsonb_agg(
    authz.care_plan_json(p) || jsonb_build_object('journal',j.events,'version',j.version)
    ORDER BY p.updated_at DESC,p.id
  ), '[]'::jsonb) INTO v_items
  FROM (
    SELECT cp.* FROM public.chronic_care_plans cp
    WHERE cp.category = 'rehabilitation' AND cp.facility_id = p_facility_id AND cp.patient_id = v_visit.patient_id
    ORDER BY cp.updated_at DESC,cp.id LIMIT 20
  ) p
  CROSS JOIN LATERAL (
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'sequence',x.sequence,'encounter_id',x.encounter_id,'kind',x.event_kind,'recorded_at',x.recorded_at,
      'content',authz.decrypt_phi_bound(x.event_cipher,'rehabilitation|' || x.plan_id::text || '|' || x.sequence::text)::jsonb
    ) ORDER BY x.sequence DESC),'[]'::jsonb) events, max(x.sequence) version
    FROM (
      SELECT * FROM authz.rehabilitation_journal WHERE plan_id = p.id ORDER BY sequence DESC LIMIT 50
    ) x
  ) j;

  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES (auth.uid(),authz.current_role_at(p_facility_id),'encounters',v_visit.id,'READ',
    jsonb_build_object('op','read_rehabilitation_workspace','facility_id',p_facility_id));

  RETURN jsonb_build_object('ok',true,'plans',v_items,'editable',v_visit.status = 'in-progress'
    AND authz.has_patient_write_access(v_visit.patient_id,'encounters') IS TRUE);
END;
$$;

CREATE FUNCTION public.api_create_rehabilitation_plan(
  p_facility_id uuid,p_encounter_id uuid,p_request_id uuid,p_title text,p_baseline text,
  p_metric text,p_target text,p_instructions text,p_review_date date
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_visit public.encounters;
  v_prior authz.rehabilitation_journal;
  v_id uuid;
  v_entry jsonb;
BEGIN
  v_visit := authz.rehabilitation_encounter(p_facility_id,p_encounter_id,true);
  PERFORM authz.rate_limit('clinical_write',120,3600);
  IF p_request_id IS NULL OR p_review_date IS NULL OR NOT isfinite(p_review_date)
    OR p_review_date < (now() AT TIME ZONE authz.facility_zone(p_facility_id))::date
    OR NOT COALESCE(char_length(btrim(p_title)) BETWEEN 1 AND 120
      AND char_length(btrim(p_baseline)) BETWEEN 1 AND 2000
      AND char_length(btrim(p_metric)) BETWEEN 1 AND 120
      AND char_length(btrim(p_target)) BETWEEN 1 AND 120
      AND char_length(btrim(p_instructions)) BETWEEN 10 AND 1000,false) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_entry := jsonb_build_object('baseline',btrim(p_baseline),'title',btrim(p_title),
    'metric',btrim(p_metric),'target',btrim(p_target),'instructions',btrim(p_instructions),'review_date',p_review_date);

  PERFORM pg_advisory_xact_lock(hashtextextended(v_visit.id::text || '|' || v_actor::text || '|' || p_request_id::text,0));
  SELECT * INTO v_prior FROM authz.rehabilitation_journal
  WHERE encounter_id = v_visit.id AND actor_id = v_actor AND request_id = p_request_id;
  IF FOUND THEN
    IF v_prior.event_kind <> 'baseline' OR authz.decrypt_phi_bound(
      v_prior.event_cipher,'rehabilitation|' || v_prior.plan_id::text || '|1')::jsonb IS DISTINCT FROM v_entry THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok',true,'plan_id',v_prior.plan_id);
  END IF;

  INSERT INTO public.chronic_care_plans (
    patient_id,facility_id,authored_by,title,category,target_metric,target_value,care_instructions,next_review_date
  ) VALUES (
    v_visit.patient_id,p_facility_id,v_actor,btrim(p_title),'rehabilitation',btrim(p_metric),btrim(p_target),
    btrim(p_instructions),p_review_date
  ) RETURNING id INTO v_id;

  INSERT INTO authz.rehabilitation_journal(plan_id,sequence,encounter_id,actor_id,request_id,event_kind,event_cipher)
  VALUES(v_id,1,v_visit.id,v_actor,p_request_id,'baseline',authz.encrypt_phi_bound(v_entry::text,
    'rehabilitation|' || v_id::text || '|1'));
  RETURN jsonb_build_object('ok',true,'plan_id',v_id);
END;
$$;

CREATE FUNCTION public.api_record_rehabilitation_update(
  p_facility_id uuid,p_encounter_id uuid,p_plan_id uuid,p_request_id uuid,p_version integer,
  p_kind text,p_note text,p_current text,p_review_date date DEFAULT NULL,p_disposition text DEFAULT NULL,
  p_instructions text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_visit public.encounters;
  v_plan public.chronic_care_plans;
  v_prior authz.rehabilitation_journal;
  v_version integer;
  v_entry jsonb;
BEGIN
  v_visit := authz.rehabilitation_encounter(p_facility_id,p_encounter_id,true);
  PERFORM authz.rate_limit('clinical_write',120,3600);
  IF p_request_id IS NULL OR p_version IS NULL OR p_version < 1
    OR p_kind IS NULL OR p_kind NOT IN ('progress','discharge')
    OR NOT COALESCE(char_length(btrim(p_note)) BETWEEN 1 AND 2000 AND char_length(btrim(p_current)) BETWEEN 1 AND 120,false)
    OR (p_kind = 'progress' AND (p_review_date IS NULL OR NOT isfinite(p_review_date)
      OR p_review_date < (now() AT TIME ZONE authz.facility_zone(p_facility_id))::date
      OR p_disposition IS NOT NULL OR p_instructions IS NOT NULL))
    OR (p_kind = 'discharge' AND (p_review_date IS NOT NULL
      OR NOT COALESCE(p_disposition IN ('goals_met','handover','discontinued','other')
      AND char_length(btrim(p_instructions)) BETWEEN 10 AND 1000,false))) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_plan FROM public.chronic_care_plans
  WHERE id = p_plan_id AND patient_id = v_visit.patient_id AND facility_id = p_facility_id
    AND category = 'rehabilitation' FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_entry := jsonb_build_object('note',btrim(p_note),'current',btrim(p_current),'review_date',p_review_date,
    'disposition',p_disposition,'instructions',btrim(p_instructions));
  PERFORM pg_advisory_xact_lock(hashtextextended(v_visit.id::text || '|' || v_actor::text || '|' || p_request_id::text,0));
  SELECT * INTO v_prior FROM authz.rehabilitation_journal
  WHERE encounter_id = v_visit.id AND actor_id = v_actor AND request_id = p_request_id;
  IF FOUND THEN
    IF v_prior.plan_id IS DISTINCT FROM p_plan_id OR v_prior.event_kind <> p_kind OR authz.decrypt_phi_bound(
      v_prior.event_cipher,'rehabilitation|' || v_prior.plan_id::text || '|' || v_prior.sequence::text)::jsonb
      IS DISTINCT FROM v_entry THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok',true,'version',v_prior.sequence);
  END IF;
  IF v_plan.status <> 'active' THEN
    RAISE EXCEPTION 'rehabilitation_plan_closed' USING ERRCODE = 'P0001';
  END IF;
  SELECT max(sequence) INTO v_version FROM authz.rehabilitation_journal WHERE plan_id = p_plan_id;
  IF v_version IS DISTINCT FROM p_version THEN
    RAISE EXCEPTION 'stale_rehabilitation_plan' USING ERRCODE = 'P0001';
  END IF;
  UPDATE public.chronic_care_plans SET
    status = CASE WHEN p_kind = 'discharge' THEN 'completed' ELSE status END,
    current_value = btrim(p_current), next_review_date = COALESCE(p_review_date,next_review_date),
    care_instructions = COALESCE(btrim(p_instructions),care_instructions), updated_at = clock_timestamp()
  WHERE id = v_plan.id;
  INSERT INTO authz.rehabilitation_journal(plan_id,sequence,encounter_id,actor_id,request_id,event_kind,event_cipher)
  VALUES(p_plan_id,v_version+1,v_visit.id,v_actor,p_request_id,p_kind,authz.encrypt_phi_bound(v_entry::text,
    'rehabilitation|' || p_plan_id::text || '|' || (v_version+1)::text));
  RETURN jsonb_build_object('ok',true,'version',v_version+1);
END;
$$;

REVOKE ALL ON FUNCTION authz.rehabilitation_encounter(uuid,uuid,boolean) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.api_get_rehabilitation_workspace(uuid,uuid),
  public.api_create_rehabilitation_plan(uuid,uuid,uuid,text,text,text,text,text,date),
  public.api_record_rehabilitation_update(uuid,uuid,uuid,uuid,integer,text,text,text,date,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_rehabilitation_workspace(uuid,uuid),
  public.api_create_rehabilitation_plan(uuid,uuid,uuid,text,text,text,text,text,date),
  public.api_record_rehabilitation_update(uuid,uuid,uuid,uuid,integer,text,text,text,date,text,text) TO authenticated;

-- Specialized plans can only be updated together with their journal.
CREATE OR REPLACE FUNCTION public.api_update_care_plan(
  p_plan_id uuid,
  p_facility_id uuid,
  p_status text DEFAULT NULL,
  p_current_value text DEFAULT NULL,
  p_next_review_date date DEFAULT NULL,
  p_care_instructions text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_plan public.chronic_care_plans;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_facility_id IS NULL
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR authz.has_permission('encounter.write', p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT cp.* INTO v_plan FROM public.chronic_care_plans cp
   WHERE cp.id = p_plan_id AND cp.facility_id = p_facility_id AND cp.category <> 'rehabilitation'
     AND authz.has_patient_write_access(public.patient_root(cp.patient_id), 'encounters') IS TRUE
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF (p_status IS NOT NULL AND p_status NOT IN ('active', 'on_hold', 'completed', 'cancelled'))
     OR (p_care_instructions IS NOT NULL AND char_length(btrim(p_care_instructions)) < 10) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  -- Omitted fields retain the latest stored values, including after waiting for another writer.
  UPDATE public.chronic_care_plans
     SET status = COALESCE(p_status, status),
         current_value = CASE WHEN p_current_value IS NULL THEN current_value
                              ELSE NULLIF(btrim(p_current_value), '') END,
         next_review_date = COALESCE(p_next_review_date, next_review_date),
         care_instructions = COALESCE(btrim(p_care_instructions), care_instructions),
         updated_at = clock_timestamp()
   WHERE id = v_plan.id
   RETURNING * INTO v_plan;
  RETURN authz.care_plan_json(v_plan);
END;
$$;
