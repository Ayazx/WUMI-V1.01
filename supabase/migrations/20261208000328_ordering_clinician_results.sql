-- FB-D26 (Final Boss FB-04): the ordering clinician cannot read the results of her own order once the
-- visit is signed. Under private sharing a clinician sees a chart only while an encounter is in progress,
-- so after Dr. Ayesha signed PAT-HERO's visit and the STAT panel came back, she saw the one critical
-- potassium on /worklist/results and nothing else: sodium, urea, liver tests and any later amendment
-- were unreachable ("This record is not open to you"). Results management needs the full report.
-- This read returns released reports (final, amended, corrected, appended) for orders placed on the
-- caller's own encounters at this facility in the last 30 days, and nothing else from the chart.

CREATE OR REPLACE FUNCTION public.api_list_my_order_results(p_organization_id uuid, p_limit int DEFAULT 20)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_pr uuid;
  v_out jsonb;
BEGIN
  IF v_uid IS NULL OR p_organization_id IS NULL OR NOT COALESCE(authz.has_permission('encounter.write', p_organization_id), false) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  SELECT id INTO v_pr FROM public.practitioners WHERE user_id = v_uid;

  SELECT COALESCE(jsonb_agg(r.item ORDER BY r.issued_at DESC), '[]'::jsonb) INTO v_out
  FROM (
    SELECT dr.issued_at, jsonb_build_object(
      'report_id', dr.id, 'service_request_id', sr.id, 'status', dr.status, 'issued_at', dr.issued_at,
      'test', COALESCE(sr.code_display, dr.code_display), 'priority', sr.priority,
      'patient', jsonb_build_object('id', p.id, 'app_id', p.app_id,
                                    'name', NULLIF(btrim(concat_ws(' ', p.given_name, p.family_name)), '')),
      'lab', (SELECT f.name FROM public.facilities f WHERE f.id = dr.organization_id),
      'results', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
                    'name', ob.code_display, 'value', COALESCE(ob.value_quantity::text, ob.value_codeable_display, ob.value_string),
                    'unit', ob.value_unit, 'low', ob.reference_range_low, 'high', ob.reference_range_high,
                    'flag', ob.interpretation, 'status', ob.status) ORDER BY ob.code_display), '[]'::jsonb)
                  FROM public.observations ob
                  WHERE ob.diagnostic_report_id = dr.id AND ob.status IN ('final', 'amended', 'corrected'))) AS item
    FROM public.service_requests sr
    JOIN public.encounters e ON e.id = sr.encounter_id
    JOIN public.diagnostic_reports dr ON dr.service_request_id = sr.id
    JOIN public.patients p ON p.id = sr.patient_id
    WHERE sr.organization_id = p_organization_id
      -- encounters opened from the queue carry the clinician in recorded_by (practitioner_id is often empty)
      AND (e.practitioner_id = v_pr OR sr.requester_id = v_pr OR e.recorded_by = v_uid)
      AND dr.status IN ('final', 'amended', 'corrected', 'appended')
      AND dr.issued_at > now() - interval '30 days'
    ORDER BY dr.issued_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50)
  ) r;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_organization_id), 'diagnostic_reports', NULL, 'READ',
          jsonb_build_object('op', 'list_my_order_results', 'facility_id', p_organization_id,
                             'returned', jsonb_array_length(v_out)));
  RETURN jsonb_build_object('items', v_out);
END;
$$;
ALTER FUNCTION public.api_list_my_order_results(uuid, int) VOLATILE;
REVOKE ALL ON FUNCTION public.api_list_my_order_results(uuid, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_my_order_results(uuid, int) TO authenticated;
