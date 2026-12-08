-- FB-D58: the quality board lists each incident's request_id so staff can move it to investigating or closed
-- (api_upsert_quality_incident already updates status on (facility_id, request_id)).
CREATE OR REPLACE FUNCTION public.api_get_facility_quality_dashboard(p_facility_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_measures jsonb := '[]'::jsonb;
  v_incidents jsonb := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL OR p_facility_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 300, 3600);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', d.id,
    'measure_code', d.measure_code,
    'title', d.title,
    'numerator_definition', d.numerator_definition,
    'denominator_definition', d.denominator_definition,
    'denominator_count', COALESCE(o.denominator_count, 0),
    'cohort_suppressed', (COALESCE(o.denominator_count, 0) < 5),
    'numerator_count', CASE WHEN COALESCE(o.denominator_count, 0) >= 5 THEN o.numerator_count ELSE NULL END,
    'rate_percent', CASE WHEN COALESCE(o.denominator_count, 0) >= 5
      THEN round((o.numerator_count::numeric / o.denominator_count::numeric) * 100, 1)
      ELSE NULL END,
    'period_end', o.period_end
  ) ORDER BY d.measure_code), '[]'::jsonb)
  INTO v_measures
  FROM authz.quality_measure_definitions d
  LEFT JOIN LATERAL (
    SELECT * FROM authz.quality_measure_observations obs
    WHERE obs.measure_id = d.id
    ORDER BY obs.period_end DESC
    LIMIT 1
  ) o ON true
  WHERE d.facility_id = p_facility_id AND d.active = true;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', i.id,
    'title', i.title,
    'severity', i.severity,
    'status', i.status,
    'occurred_at', i.occurred_at,
    'closed_at', i.closed_at,
    'request_id', i.request_id
  ) ORDER BY i.occurred_at DESC), '[]'::jsonb)
  INTO v_incidents
  FROM authz.quality_incidents i
  WHERE i.facility_id = p_facility_id;

  RETURN jsonb_build_object(
    'ok', true,
    'facility_id', p_facility_id,
    'measures', v_measures,
    'incidents', v_incidents
  );
END;
$function$;
