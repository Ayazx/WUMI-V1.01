-- FB-D57: small-cohort suppression on patient experience counts distinct patients, not entries.
CREATE OR REPLACE FUNCTION public.api_get_facility_experience_summary(p_facility_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_total integer := 0;
  v_avg numeric := NULL;
  v_assisted integer := 0;
  v_breakdown jsonb := '[]'::jsonb;
  v_people integer := 0;
BEGIN
  IF v_uid IS NULL OR p_facility_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 300, 3600);

  -- FB-D57: the small-cohort rule counts PEOPLE, not entries; one patient writing five times is a cohort of one.
  SELECT
    count(*)::integer,
    count(DISTINCT patient_id)::integer,
    CASE WHEN count(DISTINCT patient_id) >= 5 THEN round(avg(rating)::numeric, 2) ELSE NULL END,
    CASE WHEN count(DISTINCT patient_id) >= 5 THEN count(*) FILTER (WHERE assisted_support)::integer ELSE NULL END
  INTO v_total, v_people, v_avg, v_assisted
  FROM authz.patient_feedback_entries
  WHERE facility_id = p_facility_id;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'rating', b.rating,
    'count', CASE WHEN b.cnt >= 5 THEN b.cnt ELSE NULL END,
    'suppressed', (b.cnt < 5)
  ) ORDER BY b.rating), '[]'::jsonb)
  INTO v_breakdown
  FROM (
    SELECT rating, count(DISTINCT patient_id)::integer AS cnt
    FROM authz.patient_feedback_entries
    WHERE facility_id = p_facility_id
    GROUP BY rating
  ) b;

  RETURN jsonb_build_object(
    'ok', true,
    'facility_id', p_facility_id,
    'cohort_suppressed', (v_people < 5),
    'total_responses', CASE WHEN v_people >= 5 THEN v_total ELSE NULL END,
    'average_rating', v_avg,
    'assisted_support_count', v_assisted,
    'breakdown', v_breakdown
  );
END;
$function$;
