-- Structured record entries for an FDI odontogram and six-site periodontal chart.
-- Every correction is a new row. A void leaves the original and correction auditable.
CREATE TABLE public.dental_chart_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  patient_id uuid NOT NULL REFERENCES public.patients(id),
  encounter_id uuid NOT NULL REFERENCES public.encounters(id),
  kind text NOT NULL CHECK (kind IN ('finding','periodontal')),
  tooth text NOT NULL CHECK (tooth ~ '^([1-4][1-8]|[5-8][1-5])$'),
  surface text,
  finding text,
  depths integer[],
  observed_at timestamptz NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  recorded_by uuid NOT NULL,
  request_id uuid NOT NULL,
  supersedes_id uuid UNIQUE,
  reason_code text,
  UNIQUE (organization_id, request_id),
  UNIQUE (id, organization_id, patient_id, kind),
  FOREIGN KEY (supersedes_id, organization_id, patient_id, kind)
    REFERENCES public.dental_chart_entries(id, organization_id, patient_id, kind),
  CHECK (
    (kind = 'finding' AND surface IS NOT NULL AND finding IS NOT NULL AND depths IS NULL
      AND surface IN ('occlusal','incisal','mesial','distal','buccal','labial','lingual','palatal','whole')
      AND finding IN ('sound','caries','restored','missing','impacted','fractured','implant','prosthesis'))
    OR
    (kind = 'periodontal' AND surface IS NULL AND finding IS NULL AND
      CASE WHEN array_ndims(depths) = 1 AND array_lower(depths,1) = 1 AND cardinality(depths) = 6
        THEN array_position(depths,NULL) IS NULL AND 0 <= ALL(depths) AND 20 >= ALL(depths)
        ELSE false END)
  ),
  CHECK (
    (supersedes_id IS NULL AND reason_code IS NULL)
    OR (supersedes_id IS NOT NULL AND reason_code IS NOT NULL AND
        reason_code IN ('entry_error','site_error','measurement_error','entered_in_error'))
  )
);
CREATE INDEX dental_chart_patient_history_idx
  ON public.dental_chart_entries(organization_id,patient_id,kind,observed_at DESC,id);
ALTER TABLE public.dental_chart_entries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.dental_chart_entries FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.prevent_dental_chart_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'dental_chart_is_append_only' USING ERRCODE = 'P0001';
END;
$$;
CREATE TRIGGER dental_chart_immutable
  BEFORE UPDATE OR DELETE ON public.dental_chart_entries
  FOR EACH ROW EXECUTE FUNCTION authz.prevent_dental_chart_mutation();
CREATE TRIGGER dental_chart_write_gate
  BEFORE INSERT ON public.dental_chart_entries
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- The audited entry is resolvable to its full clinical payload in the record.
-- The audit entry itself contains only stable references, actor and action.
CREATE FUNCTION authz.audit_dental_chart_row()
RETURNS trigger LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES (auth.uid(),authz.current_role_at(NEW.organization_id),TG_TABLE_NAME,NEW.id,TG_OP,
    jsonb_build_object('organization_id',NEW.organization_id,'op',
      CASE WHEN NEW.supersedes_id IS NULL THEN 'record_dental_chart'
           WHEN NEW.reason_code = 'entered_in_error' THEN 'void_dental_chart_entry'
           ELSE 'correct_dental_chart_entry' END));
  RETURN NEW;
END;
$$;
CREATE TRIGGER dental_chart_entry_audit
  AFTER INSERT ON public.dental_chart_entries
  FOR EACH ROW EXECUTE FUNCTION authz.audit_dental_chart_row();

CREATE FUNCTION authz.write_dental_chart_entry(
  p_organization_id uuid, p_encounter_id uuid, p_kind text, p_tooth text,
  p_surface text, p_finding text, p_depths integer[], p_request_id uuid,
  p_supersedes_id uuid, p_reason_code text
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_encounter public.encounters;
  v_predecessor public.dental_chart_entries;
  v_entry public.dental_chart_entries;
  v_observed_at timestamptz;
BEGIN
  IF authz.dental_treating_practitioner(p_organization_id,p_encounter_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_encounter FROM public.encounters
    WHERE id = p_encounter_id AND organization_id = p_organization_id AND status = 'in-progress'
    FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'encounter_not_editable' USING ERRCODE = 'P0001';
  END IF;
  IF p_request_id IS NULL OR p_tooth IS NULL OR p_tooth !~ '^([1-4][1-8]|[5-8][1-5])$'
     OR (p_supersedes_id IS NULL AND p_reason_code IS NOT NULL)
     OR (p_supersedes_id IS NOT NULL AND (p_reason_code IS NULL OR p_reason_code NOT IN
        ('entry_error','site_error','measurement_error','entered_in_error'))) THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  IF p_kind = 'finding' THEN
    IF p_surface IS NULL OR p_surface NOT IN
         ('occlusal','incisal','mesial','distal','buccal','labial','lingual','palatal','whole')
       OR p_finding IS NULL OR p_finding NOT IN
         ('sound','caries','restored','missing','impacted','fractured','implant','prosthesis') THEN
      RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
    END IF;
  ELSIF p_kind = 'periodontal' THEN
    IF array_ndims(p_depths) IS DISTINCT FROM 1 OR array_lower(p_depths,1) IS DISTINCT FROM 1
       OR cardinality(p_depths) <> 6 THEN
      RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
    END IF;
    IF array_position(p_depths,NULL) IS NOT NULL OR NOT (0 <= ALL(p_depths) AND 20 >= ALL(p_depths)) THEN
      RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_entry FROM public.dental_chart_entries
    WHERE organization_id = p_organization_id AND request_id = p_request_id;
  IF NOT FOUND THEN
    IF p_supersedes_id IS NULL THEN
      IF authz.dental_enabled(p_organization_id) IS NOT TRUE THEN
        RAISE EXCEPTION 'dental_not_enabled' USING ERRCODE = 'P0001';
      END IF;
      v_observed_at := clock_timestamp();
    ELSE
      SELECT * INTO v_predecessor FROM public.dental_chart_entries
      WHERE id = p_supersedes_id AND organization_id = p_organization_id
        AND patient_id = v_encounter.patient_id AND kind = p_kind
      FOR UPDATE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
      END IF;
      IF v_predecessor.reason_code = 'entered_in_error' THEN
        RAISE EXCEPTION 'entry_voided' USING ERRCODE = 'P0001';
      END IF;
      IF p_reason_code <> 'site_error' AND (
          p_tooth <> v_predecessor.tooth OR p_surface IS DISTINCT FROM v_predecessor.surface
        ) THEN
        RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
      END IF;
      IF p_reason_code = 'entered_in_error' AND (
          p_finding IS DISTINCT FROM v_predecessor.finding OR p_depths IS DISTINCT FROM v_predecessor.depths
        ) THEN
        RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
      END IF;
      v_observed_at := v_predecessor.observed_at;
    END IF;
    INSERT INTO public.dental_chart_entries(
      organization_id,patient_id,encounter_id,kind,tooth,surface,finding,depths,
      observed_at,recorded_by,request_id,supersedes_id,reason_code
    ) VALUES (
      p_organization_id,v_encounter.patient_id,p_encounter_id,p_kind,p_tooth,p_surface,p_finding,p_depths,
      v_observed_at,auth.uid(),p_request_id,p_supersedes_id,p_reason_code
    )
    ON CONFLICT DO NOTHING RETURNING * INTO v_entry;
    IF NOT FOUND THEN
      SELECT * INTO v_entry FROM public.dental_chart_entries
      WHERE organization_id = p_organization_id AND request_id = p_request_id;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'chart_entry_conflict' USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END IF;
  IF v_entry.recorded_by <> auth.uid() OR v_entry.encounter_id <> p_encounter_id
     OR v_entry.kind <> p_kind OR v_entry.tooth <> p_tooth
     OR v_entry.surface IS DISTINCT FROM p_surface OR v_entry.finding IS DISTINCT FROM p_finding
     OR v_entry.depths IS DISTINCT FROM p_depths OR v_entry.supersedes_id IS DISTINCT FROM p_supersedes_id
     OR v_entry.reason_code IS DISTINCT FROM p_reason_code THEN
    RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
  END IF;
  RETURN jsonb_build_object('ok',true,'entry_id',v_entry.id);
END;
$$;

CREATE FUNCTION public.api_record_dental_chart_finding(
  p_organization_id uuid, p_encounter_id uuid, p_tooth text, p_surface text,
  p_finding text, p_request_id uuid, p_supersedes_id uuid DEFAULT NULL, p_reason_code text DEFAULT NULL
)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT authz.write_dental_chart_entry(p_organization_id,p_encounter_id,'finding',p_tooth,p_surface,
    p_finding,NULL,p_request_id,p_supersedes_id,p_reason_code);
$$;

CREATE FUNCTION public.api_record_dental_periodontal_measurement(
  p_organization_id uuid, p_encounter_id uuid, p_tooth text, p_depths integer[],
  p_request_id uuid, p_supersedes_id uuid DEFAULT NULL, p_reason_code text DEFAULT NULL
)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT authz.write_dental_chart_entry(p_organization_id,p_encounter_id,'periodontal',p_tooth,NULL,
    NULL,p_depths,p_request_id,p_supersedes_id,p_reason_code);
$$;

CREATE FUNCTION public.api_list_dental_chart(
  p_organization_id uuid,p_patient_id uuid,p_include_history boolean DEFAULT false
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_treating boolean;
  v_findings jsonb;
  v_periodontal jsonb;
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE OR p_organization_id IS NULL
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE
     OR authz.has_permission('dental.stage.write',p_organization_id) IS NOT TRUE
     OR NOT EXISTS (SELECT 1 FROM public.practitioners pr WHERE pr.user_id = auth.uid() AND pr.active)
     OR NOT EXISTS (SELECT 1 FROM public.patients p WHERE p.id = p_patient_id AND p.merged_into IS NULL) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_treating := EXISTS (
    SELECT 1 FROM public.encounters e
    WHERE e.patient_id = p_patient_id AND e.organization_id = p_organization_id
      AND e.status = 'in-progress' AND authz.dental_treating_practitioner(p_organization_id,e.id)
  );
  IF NOT v_treating AND NOT EXISTS (
    SELECT 1 FROM public.dental_chart_entries c
    WHERE c.organization_id = p_organization_id AND c.patient_id = p_patient_id AND c.recorded_by = auth.uid()
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read',600,3600);

  WITH entries AS (
    SELECT c.*, NOT EXISTS (
      SELECT 1 FROM public.dental_chart_entries next WHERE next.supersedes_id = c.id
    ) AND c.reason_code IS DISTINCT FROM 'entered_in_error' AS live_head
    FROM public.dental_chart_entries c
    WHERE c.organization_id = p_organization_id AND c.patient_id = p_patient_id
  ), latest_periodontal AS (
    SELECT DISTINCT ON (tooth) id
    FROM entries WHERE kind = 'periodontal' AND live_head
    ORDER BY tooth,observed_at DESC,recorded_at DESC,id
  ), docs AS (
    SELECT e.id,e.kind,e.observed_at,e.recorded_at,
      jsonb_build_object(
        'id',e.id,'encounter_id',e.encounter_id,'tooth',e.tooth,'surface',e.surface,
        'finding',e.finding,'depths',e.depths,'supersedes_id',e.supersedes_id,'reason_code',e.reason_code,
        'observed_at',e.observed_at,'recorded_at',e.recorded_at,'recorded_by',e.recorded_by,
        'recorded_by_name',NULLIF(btrim(concat_ws(' ',pr.given_name,pr.family_name)),''),
        'current',e.live_head AND (e.kind = 'finding' OR lp.id IS NOT NULL)
      ) AS doc
    FROM entries e
    LEFT JOIN latest_periodontal lp ON lp.id = e.id
    LEFT JOIN public.practitioners pr ON pr.user_id = e.recorded_by
    WHERE (v_treating OR e.recorded_by = auth.uid()) AND
      (p_include_history IS TRUE OR (e.live_head AND (e.kind = 'finding' OR lp.id IS NOT NULL)))
  )
  SELECT COALESCE(jsonb_agg(doc ORDER BY observed_at DESC,recorded_at DESC,id) FILTER (WHERE kind = 'finding'),'[]'),
    COALESCE(jsonb_agg(doc ORDER BY observed_at DESC,recorded_at DESC,id) FILTER (WHERE kind = 'periodontal'),'[]')
  INTO v_findings,v_periodontal FROM docs;

  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES(auth.uid(),authz.current_role_at(p_organization_id),'patients',p_patient_id,'READ',
    jsonb_build_object('op','list_dental_chart','organization_id',p_organization_id));
  RETURN jsonb_build_object('ok',true,'findings',v_findings,'periodontal',v_periodontal);
END;
$$;

REVOKE ALL ON FUNCTION authz.prevent_dental_chart_mutation(), authz.audit_dental_chart_row(),
  authz.write_dental_chart_entry(uuid,uuid,text,text,text,text,integer[],uuid,uuid,text)
FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.api_record_dental_chart_finding(uuid,uuid,text,text,text,uuid,uuid,text),
  public.api_record_dental_periodontal_measurement(uuid,uuid,text,integer[],uuid,uuid,text),
  public.api_list_dental_chart(uuid,uuid,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.api_record_dental_chart_finding(uuid,uuid,text,text,text,uuid,uuid,text),
  public.api_record_dental_periodontal_measurement(uuid,uuid,text,integer[],uuid,uuid,text),
  public.api_list_dental_chart(uuid,uuid,boolean) TO authenticated;

-- The coverage query detects direct writes from the API function's SQL body.
-- Pin only these two typed delegates to their actual budgeted storage boundary.
CREATE OR REPLACE FUNCTION authz.rate_limit_unwired()
RETURNS TABLE(fn text,writes boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT p.proname::text,
    (p.prosrc ~* '\m(insert\s+into|update\s+[a-z_.]+\s+set|delete\s+from)\M')
    OR (
      p.oid IN (
        'public.api_record_dental_chart_finding(uuid,uuid,text,text,text,uuid,uuid,text)'::regprocedure,
        'public.api_record_dental_periodontal_measurement(uuid,uuid,text,integer[],uuid,uuid,text)'::regprocedure
      )
      AND p.prosrc ~* '\mauthz\.write_dental_chart_entry\s*\('
      AND EXISTS (
        SELECT 1 FROM pg_proc writer WHERE writer.oid =
          'authz.write_dental_chart_entry(uuid,uuid,text,text,text,text,integer[],uuid,uuid,text)'::regprocedure
          AND writer.prosrc ~* '\minsert\s+into\s+public\.dental_chart_entries\M'
      )
      AND EXISTS (
        SELECT 1 FROM pg_trigger trg WHERE trg.tgrelid = 'public.dental_chart_entries'::regclass
          AND trg.tgfoid = 'authz.rate_limit_write()'::regprocedure AND trg.tgenabled IN ('O','A')
          AND (trg.tgtype & 7) = 7
      )
    )
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public' AND p.proname LIKE 'api\_%'
    AND p.prosrc NOT LIKE '%authz.rate_limit(%'
    AND has_function_privilege('authenticated',p.oid,'execute')
  ORDER BY 2 DESC,1;
$$;
