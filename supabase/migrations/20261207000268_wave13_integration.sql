-- Migration 268 (Wave 13 integration): cross-track joins that no single track could build,
-- because 261-267 were written in parallel and none may depend on another (WAVE13-CONTRACTS §2).
--   1. api_list_deferred_intakes (T2, …0262) reads T1's authz.patient_onboarding_state (…0261)
--      directly instead of through a to_regclass/EXECUTE guard. Same signature, same result shape.
--   2. api_list_shared_symptom_summaries (new): the clinician read side of T5's shared symptom
--      summaries (…0265), for T2's patient-reported history panel. Same access rule as
--      api_list_patient_reported_history: facility access plus encounter.write or staff.view, and
--      patient access or a booking link at that facility. Only summaries the patient shared with
--      an appointment AT THIS FACILITY are returned. No model text (reason_plain_cipher) leaves.
--   3. api_get_symptom_navigator_config (T5, …0265) was declared STABLE but calls authz.rate_limit,
--      which writes. PostgREST runs STABLE functions in a read-only transaction, so every call over
--      the API failed with 25006 ("cannot execute INSERT in a read-only transaction"). Found by the
--      Playwright run on a real stack; pgTAP calls it in a read-write transaction and missed it.
--   4. api_list_practitioner_verifications (T3, …0263) cleared its temp page with a bare
--      `DELETE FROM _t3_page;`. Supabase loads pg-safeupdate for API connections, which refuses a
--      DELETE with no WHERE (21000), so the super-admin queue never loaded. Same body, TRUNCATE.
-- The wave-13 prelude ran once, in 261.

CREATE OR REPLACE FUNCTION public.api_list_deferred_intakes(p_facility_id uuid, p_cursor text DEFAULT NULL, p_limit int DEFAULT 25)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid      uuid := (SELECT auth.uid());
  v_limit    int := LEAST(GREATEST(COALESCE(p_limit, 25), 1), 100);
  v_after_ts timestamptz;
  v_after_id uuid;
  v_items    jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_facility_id IS NULL OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR (authz.has_permission('patient.register', p_facility_id) IS NOT TRUE
         AND authz.has_permission('encounter.write', p_facility_id) IS NOT TRUE) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_cursor IS NOT NULL THEN
    BEGIN
      v_after_ts := split_part(p_cursor, '|', 1)::timestamptz;
      v_after_id := split_part(p_cursor, '|', 2)::uuid;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END;
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.intake_candidates (patient_id uuid, appointment_id uuid, start_time timestamptz,
    arrived boolean, arrived_at timestamptz) ON COMMIT DROP;
  TRUNCATE pg_temp.intake_candidates;
  INSERT INTO pg_temp.intake_candidates
  SELECT DISTINCT ON (root) root, a.id, a.start_time, a.status IN ('arrived','checked-in'),
         CASE WHEN a.status IN ('arrived','checked-in') THEN a.updated_at END
  FROM public.appointments a
  CROSS JOIN LATERAL (SELECT public.patient_root(a.patient_id) AS root) r
  WHERE a.organization_id = p_facility_id AND a.status IN ('booked','arrived','checked-in')
    AND a.start_time >= now() - interval '12 hours' AND a.start_time < now() + interval '7 days'
    AND NOT EXISTS (SELECT 1 FROM public.patient_intake_submissions s WHERE s.patient_id = r.root)
  ORDER BY root, (a.status IN ('arrived','checked-in')) DESC, a.start_time;

  -- Only patients who chose "my doctor will help me" in Track 1's welcome flow (…0261). The state
  -- row holds the account's own patients row; candidates are keyed by patient_root().
  DELETE FROM pg_temp.intake_candidates c
  WHERE NOT EXISTS (SELECT 1 FROM authz.patient_onboarding_state s
                    WHERE s.path = 'defer_to_clinician' AND s.patient_id IS NOT NULL
                      AND public.patient_root(s.patient_id) = c.patient_id);

  SELECT COALESCE(jsonb_agg(x.j ORDER BY x.start_time, x.patient_id), '[]'::jsonb) INTO v_items FROM (
    SELECT c.start_time, c.patient_id, jsonb_strip_nulls(jsonb_build_object(
      'patient_id', c.patient_id, 'app_id', p.app_id,
      'display_name', NULLIF(btrim(concat_ws(' ', p.given_name, p.family_name)), ''),
      'appointment_id', c.appointment_id, 'appointment_start', c.start_time, 'arrived_at', c.arrived_at,
      'intake_progress_pct', (SELECT (100 * count(*) FILTER (WHERE g.status IN ('completed','skipped','declined')) / 14)::int
                              FROM authz.patient_intake_progress g WHERE g.patient_id = c.patient_id AND g.section <> 'review'))) AS j
    FROM pg_temp.intake_candidates c JOIN public.patients p ON p.id = c.patient_id
    WHERE v_after_ts IS NULL OR (c.start_time, c.patient_id) > (v_after_ts, v_after_id)
    ORDER BY c.start_time, c.patient_id LIMIT v_limit + 1) x;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_facility_id), 'patient_intake_progress', NULL, 'READ',
          jsonb_build_object('op', 'list_deferred_intakes', 'facility_id', p_facility_id,
                             'returned', LEAST(jsonb_array_length(v_items), v_limit)));
  RETURN jsonb_build_object(
    'items', CASE WHEN jsonb_array_length(v_items) > v_limit THEN v_items - v_limit ELSE v_items END,
    'next_cursor', CASE WHEN jsonb_array_length(v_items) > v_limit
      THEN (v_items->(v_limit - 1)->>'appointment_start') || '|' || (v_items->(v_limit - 1)->>'patient_id') END);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_list_shared_symptom_summaries(p_patient_id uuid, p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid  uuid := (SELECT auth.uid());
  v_root uuid;
  v_out  jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_patient_id IS NULL OR p_facility_id IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.patients p WHERE p.id = p_patient_id)
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR (authz.has_permission('encounter.write', p_facility_id) IS NOT TRUE
         AND authz.has_permission('staff.view', p_facility_id) IS NOT TRUE) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  v_root := public.patient_root(p_patient_id);
  IF authz.has_patient_access(v_root, 'encounters') IS NOT TRUE AND NOT authz.intake_staff_link(v_root, p_facility_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
           'session_id', s.id,
           'appointment_id', a.id,
           'appointment_start', a.start_time,
           'shared_at', s.shared_at,
           'category_key', s.category_key,
           'category_label', c.label_en,
           'urgency', s.urgency,
           'specialty_codes', to_jsonb(s.specialty_codes),
           'answers', s.answers,
           'review_status', 'patient_reported'))
         ORDER BY s.shared_at DESC), '[]'::jsonb)
    INTO v_out
  FROM (SELECT * FROM authz.symptom_navigation_sessions x
        WHERE x.shared_with_appointment_id IS NOT NULL AND x.status = 'finalized'
        ORDER BY x.shared_at DESC LIMIT 200) s
  JOIN public.appointments a ON a.id = s.shared_with_appointment_id
  LEFT JOIN authz.symptom_categories c ON c.key = s.category_key
  WHERE a.organization_id = p_facility_id
    AND public.patient_root(a.patient_id) = v_root
    AND s.shared_at > now() - interval '90 days';

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_facility_id), 'symptom_navigation_sessions', NULL, 'READ',
          jsonb_build_object('op', 'list_shared_symptom_summaries', 'patient_id', v_root, 'facility_id', p_facility_id,
                             'returned', jsonb_array_length(v_out)));
  RETURN jsonb_build_object('items', v_out);
END;
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.api_list_deferred_intakes(uuid, text, int)',
    'public.api_list_shared_symptom_summaries(uuid, uuid)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END $$;

ALTER FUNCTION public.api_get_symptom_navigator_config(text) VOLATILE;

CREATE OR REPLACE FUNCTION public.api_list_practitioner_verifications(
  p_status text DEFAULT NULL, p_cursor text DEFAULT NULL, p_limit int DEFAULT 25)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_limit int := LEAST(GREATEST(COALESCE(p_limit, 25), 1), 100);
  v_after_ts timestamptz; v_after_id uuid;
  v_items jsonb; v_last record; v_count int;
BEGIN
  PERFORM authz.rate_limit('practitioner_verification_read', 600, 3600);
  PERFORM authz.require_practitioner_reviewer();
  IF p_status IS NOT NULL AND p_status NOT IN
     ('open', 'submitted', 'in_review', 'needs_info', 'approved', 'rejected', 'suspended', 'expired') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF p_cursor IS NOT NULL THEN
    BEGIN
      v_after_ts := split_part(p_cursor, '|', 1)::timestamptz;
      v_after_id := split_part(p_cursor, '|', 2)::uuid;
    EXCEPTION WHEN OTHERS THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END;
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS _t3_page (id uuid, submitted_at timestamptz, item jsonb, ord int) ON COMMIT DROP;
  TRUNCATE _t3_page;  -- wave13:integration: pg-safeupdate refuses a DELETE with no WHERE over PostgREST
  INSERT INTO _t3_page
  SELECT q.id, q.submitted_at, jsonb_build_object(
           'id', q.id, 'submitted_at', q.submitted_at, 'practice_type', q.practice_type,
           'name_on_register', q.name_on_register, 'pmdc_registration_no', q.pmdc_registration_no,
           'specialty_codes', to_jsonb(q.specialty_codes), 'status', q.status,
           'age_hours', floor(extract(epoch FROM now() - q.submitted_at) / 3600)::int,
           'awaiting_second_approval', q.first_approval_by IS NOT NULL AND q.status = 'in_review'),
         row_number() OVER (ORDER BY q.submitted_at, q.id)::int
  FROM authz.practitioner_verification_requests q
  WHERE (CASE WHEN p_status IS NULL OR p_status = 'open' THEN q.status IN ('submitted', 'in_review', 'needs_info')
              ELSE q.status = p_status END)
    AND (v_after_ts IS NULL OR (q.submitted_at, q.id) > (v_after_ts, v_after_id))
  ORDER BY q.submitted_at, q.id
  LIMIT v_limit + 1;

  SELECT count(*) INTO v_count FROM _t3_page;
  SELECT COALESCE(jsonb_agg(item ORDER BY ord), '[]'::jsonb) INTO v_items FROM _t3_page WHERE ord <= v_limit;
  SELECT * INTO v_last FROM _t3_page WHERE ord = v_limit;
  RETURN jsonb_build_object('items', v_items,
    'next_cursor', CASE WHEN v_count > v_limit THEN v_last.submitted_at::text || '|' || v_last.id::text END);
END $$;
