-- Chronic care plans. Staff write under encounter permissions and patient consent.
-- Patients can read plans from every facility in their own chart.

CREATE TABLE IF NOT EXISTS public.chronic_care_plans (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id           uuid NOT NULL REFERENCES public.patients(id),
  facility_id          uuid NOT NULL REFERENCES public.facilities(id),
  authored_by          uuid NOT NULL REFERENCES auth.users(id),
  title                text NOT NULL CHECK (btrim(title) <> ''),
  condition_code       text,
  category             text NOT NULL CHECK (category IN (
                         'diabetes', 'hypertension', 'cardiac', 'respiratory', 'renal', 'maternal', 'general')),
  status               text NOT NULL DEFAULT 'active'
                         CHECK (status IN ('active', 'on_hold', 'completed', 'cancelled')),
  target_metric        text NOT NULL CHECK (btrim(target_metric) <> ''),
  target_value         text NOT NULL CHECK (btrim(target_value) <> ''),
  current_value        text,
  review_interval_days integer NOT NULL DEFAULT 30 CHECK (review_interval_days BETWEEN 7 AND 365),
  next_review_date     date NOT NULL,
  care_instructions    text NOT NULL CHECK (char_length(btrim(care_instructions)) >= 10),
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_chronic_care_plans_patient_review
  ON public.chronic_care_plans (patient_id, next_review_date, id);
CREATE INDEX IF NOT EXISTS idx_chronic_care_plans_facility_patient
  ON public.chronic_care_plans (facility_id, patient_id);

ALTER TABLE public.chronic_care_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chronic_care_plans FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.chronic_care_plans FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.chronic_care_plans TO authenticated;

DROP POLICY IF EXISTS p_chronic_care_plans_select ON public.chronic_care_plans;
CREATE POLICY p_chronic_care_plans_select ON public.chronic_care_plans
  FOR SELECT TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(chronic_care_plans.patient_id))
      OR (SELECT authz.has_facility_access(chronic_care_plans.facility_id))
    )
  );

DROP TRIGGER IF EXISTS chronic_care_plans_audit ON public.chronic_care_plans;
CREATE TRIGGER chronic_care_plans_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.chronic_care_plans
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
DROP TRIGGER IF EXISTS rate_limit_write ON public.chronic_care_plans;
CREATE TRIGGER rate_limit_write
  BEFORE INSERT OR UPDATE ON public.chronic_care_plans
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- One projection keeps the two list responses and the update response in sync.
CREATE OR REPLACE FUNCTION authz.care_plan_json(p_plan public.chronic_care_plans)
RETURNS jsonb
LANGUAGE sql STABLE STRICT SECURITY INVOKER SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'id',                   (p_plan).id,
    'patient_id',           (p_plan).patient_id,
    'facility_id',          (p_plan).facility_id,
    'facility_name',        f.name,
    'authored_by_name',     COALESCE(NULLIF(btrim(concat_ws(' ', pr.given_name, pr.family_name)), ''),
                                     NULLIF(btrim(prof.display_name), ''), 'Clinician'),
    'title',                (p_plan).title,
    'condition_code',       (p_plan).condition_code,
    'category',             (p_plan).category,
    'status',               (p_plan).status,
    'target_metric',        (p_plan).target_metric,
    'target_value',         (p_plan).target_value,
    'current_value',        (p_plan).current_value,
    'review_interval_days', (p_plan).review_interval_days,
    'next_review_date',     (p_plan).next_review_date,
    'care_instructions',    (p_plan).care_instructions,
    'is_overdue',           (p_plan).status = 'active' AND (p_plan).next_review_date < CURRENT_DATE,
    'created_at',           (p_plan).created_at,
    'updated_at',           (p_plan).updated_at
  )
  FROM public.facilities f
  LEFT JOIN public.practitioners pr ON pr.user_id = (p_plan).authored_by
  LEFT JOIN public.profiles prof ON prof.id = (p_plan).authored_by
  WHERE f.id = (p_plan).facility_id;
$$;

REVOKE ALL ON FUNCTION authz.care_plan_json(public.chronic_care_plans) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_create_care_plan(
  p_patient_id uuid,
  p_facility_id uuid,
  p_title text,
  p_category text,
  p_target_metric text,
  p_target_value text,
  p_care_instructions text,
  p_condition_code text DEFAULT NULL,
  p_current_value text DEFAULT NULL,
  p_review_interval_days integer DEFAULT 30,
  p_next_review_date date DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_id uuid;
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

  SELECT public.patient_root(p.id) INTO v_root FROM public.patients p WHERE p.id = p_patient_id;
  IF v_root IS NULL OR authz.has_patient_write_access(v_root, 'encounters') IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NULLIF(btrim(p_title), '') IS NULL OR NULLIF(btrim(p_target_metric), '') IS NULL
     OR NULLIF(btrim(p_target_value), '') IS NULL
     OR p_category IS NULL OR p_category NOT IN (
       'diabetes', 'hypertension', 'cardiac', 'respiratory', 'renal', 'maternal', 'general')
     OR p_review_interval_days IS NULL OR p_review_interval_days NOT BETWEEN 7 AND 365
     OR p_care_instructions IS NULL OR char_length(btrim(p_care_instructions)) < 10 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.chronic_care_plans (
    patient_id, facility_id, authored_by, title, category, target_metric, target_value,
    care_instructions, condition_code, current_value, review_interval_days, next_review_date
  ) VALUES (
    v_root, p_facility_id, v_uid, btrim(p_title), p_category, btrim(p_target_metric), btrim(p_target_value),
    btrim(p_care_instructions), NULLIF(btrim(p_condition_code), ''), NULLIF(btrim(p_current_value), ''),
    p_review_interval_days, COALESCE(p_next_review_date, CURRENT_DATE + p_review_interval_days)
  ) RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_create_care_plan(uuid, uuid, text, text, text, text, text, text, text, integer, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_care_plan(uuid, uuid, text, text, text, text, text, text, text, integer, date) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_list_patient_care_plans(p_patient_id uuid, p_facility_id uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_self boolean;
  v_items jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT public.patient_root(p.id) INTO v_root FROM public.patients p WHERE p.id = p_patient_id;
  v_self := v_root IS NOT NULL AND authz.is_patient_self(v_root) IS TRUE;
  IF v_root IS NULL OR (NOT v_self AND (
    authz.has_patient_access(v_root, 'encounters') IS NOT TRUE
    OR (p_facility_id IS NOT NULL AND authz.has_facility_access(p_facility_id) IS NOT TRUE)
  )) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(authz.care_plan_json(cp) ORDER BY cp.next_review_date, cp.id), '[]'::jsonb)
    INTO v_items
    FROM public.chronic_care_plans cp
   WHERE cp.patient_id = ANY(public.patient_ids(v_root))
     AND (p_facility_id IS NULL OR cp.facility_id = p_facility_id)
     AND (v_self OR authz.has_facility_access(cp.facility_id));

  IF NOT v_self THEN
    INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES (v_uid, authz.current_role_at(p_facility_id), 'chronic_care_plans', NULL, 'READ',
            jsonb_build_object('op', 'list_patient_care_plans', 'patient_id', v_root,
                               'facility_id', p_facility_id, 'returned', jsonb_array_length(v_items)));
  END IF;
  RETURN v_items;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_patient_care_plans(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_patient_care_plans(uuid, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_list_my_care_plans()
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_items jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT public.patient_root(p.id) INTO v_root FROM public.patients p
   WHERE p.user_id = v_uid AND p.merged_into IS NULL;
  IF v_root IS NULL THEN
    RETURN '[]'::jsonb;
  END IF;

  SELECT COALESCE(jsonb_agg(authz.care_plan_json(cp) ORDER BY cp.next_review_date, cp.id), '[]'::jsonb)
    INTO v_items
    FROM public.chronic_care_plans cp
   WHERE cp.patient_id = ANY(public.patient_ids(v_root));
  RETURN v_items;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_my_care_plans() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_my_care_plans() TO authenticated;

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
   WHERE cp.id = p_plan_id AND cp.facility_id = p_facility_id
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

REVOKE ALL ON FUNCTION public.api_update_care_plan(uuid, uuid, text, text, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_update_care_plan(uuid, uuid, text, text, date, text) TO authenticated;
