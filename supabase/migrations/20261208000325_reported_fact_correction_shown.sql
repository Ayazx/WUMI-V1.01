-- FB-D21 (Final Boss FB-04): a clinician who corrects a patient-reported item ("Correct" on the
-- patient-reported history panel) gets a practitioner copy with the corrected wording, but the panel
-- kept showing the patient's own wording with "Confirmed by …", as if it had been accepted as written.
-- The list now carries corrected_to: the wording of the clinician copy when it differs from the patient's.

CREATE OR REPLACE FUNCTION authz.reported_fact_correction(p_table text, p_row_id uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_col text := CASE p_table WHEN 'allergy_intolerances' THEN 'code_display' WHEN 'conditions' THEN 'code_display'
                             WHEN 'patient_immunizations' THEN 'vaccine_name'
                             WHEN 'medication_statements' THEN 'display_name' WHEN 'procedures' THEN 'display_name'
                             WHEN 'family_member_history' THEN 'display_name' END;
  v_out text;
BEGIN
  IF v_col IS NULL THEN RETURN NULL; END IF;
  EXECUTE format('SELECT d.%1$I FROM public.%2$I d JOIN public.%2$I o ON o.id = d.derived_from_reported_id
                   WHERE d.derived_from_reported_id = $1 AND d.%1$I IS DISTINCT FROM o.%1$I
                   ORDER BY d.created_at DESC LIMIT 1', v_col, p_table)
    INTO v_out USING p_row_id;
  RETURN v_out;
END;
$$;
REVOKE ALL ON FUNCTION authz.reported_fact_correction(text, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_list_patient_reported_history(p_patient_id uuid, p_facility_id uuid, p_since timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid    uuid := (SELECT auth.uid());
  v_root   uuid;
  v_since  timestamptz;
  v_shared boolean;
  v_out    jsonb;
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

  -- "Don't share my intake by default": only a team treating the patient right now (open visit here) sees it.
  SELECT s.share_with_future_providers INTO v_shared FROM public.patient_intake_submissions s
  WHERE s.patient_id = v_root ORDER BY s.submitted_at DESC, s.id DESC LIMIT 1;
  IF v_shared IS FALSE AND NOT EXISTS (
       SELECT 1 FROM public.encounters e WHERE e.patient_id = ANY (public.patient_ids(v_root))
         AND e.organization_id = p_facility_id AND e.status = 'in-progress') THEN
    RETURN jsonb_build_object('shared', false, 'sections', '[]'::jsonb);
  END IF;

  v_since := COALESCE(p_since, (SELECT max(COALESCE(e.period_end, e.period_start)) FROM public.encounters e
             WHERE e.patient_id = ANY (public.patient_ids(v_root)) AND e.organization_id = p_facility_id
               AND e.status = 'finished'));

  WITH rows AS (SELECT * FROM authz.intake_reported_rows(v_root)),
  secs AS (
    SELECT r.section, jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'table', r.tbl, 'row_id', r.row_id, 'summary', r.summary, 'verification_status', r.verification_status,
      'protected', r.protected,
      'new_since_last_visit', v_since IS NULL OR r.created_at > v_since,
      'confirmed_by', CASE WHEN r.reviewed_by IS NOT NULL THEN COALESCE(
          NULLIF(btrim(concat_ws(' ', pr.given_name, pr.family_name)), ''), NULLIF(btrim(prof.display_name), ''), 'Clinic staff') END,
      'confirmed_at', r.reviewed_at,
      'corrected_to', authz.reported_fact_correction(r.tbl, r.row_id))) ORDER BY r.created_at DESC) AS items
    FROM rows r
    LEFT JOIN public.practitioners pr ON pr.user_id = r.reviewed_by
    LEFT JOIN public.profiles prof ON prof.id = r.reviewed_by
    WHERE r.verification_status <> 'entered-in-error'
    GROUP BY r.section
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object('key', g.section, 'answers', g.answers,
           'items', COALESCE(s.items, '[]'::jsonb))
           ORDER BY array_position(ARRAY['allergies','medications','conditions','procedures','hospital_stays','family_history',
             'lifestyle','womens_health','vaccinations','access_needs','care_preferences','about_you'], g.section)), '[]'::jsonb)
    INTO v_out
  FROM (SELECT DISTINCT ON (x.section) x.section, x.answers FROM (
          SELECT g.section, g.answers FROM authz.patient_intake_progress g WHERE g.patient_id = v_root
            AND g.section NOT IN ('emergency_contact','documents','review')
          UNION ALL SELECT r.section, '{}'::jsonb FROM rows r) x
        ORDER BY x.section, (x.answers = '{}'::jsonb)) g
  LEFT JOIN secs s ON s.section = g.section;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_facility_id), 'patient_intake_progress', NULL, 'READ',
          jsonb_build_object('op', 'list_patient_reported_history', 'patient_id', v_root, 'facility_id', p_facility_id));
  RETURN jsonb_build_object('shared', true, 'sections', v_out);
END;
$function$;
