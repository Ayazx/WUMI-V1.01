-- api_list_prescription_refills: a clinician who may open the chart (consent,
-- open posture, break-glass, a visit in progress) gets the facility's refill
-- list for that patient, which is empty when the facility has none. Before this,
-- a facility with no refill, prescription or visit rows for the patient raised
-- not_authorized, and the chart showed "Refill requests are unavailable." to a
-- doctor who had just opened it under emergency access.
CREATE OR REPLACE FUNCTION public.api_list_prescription_refills(p_patient_id uuid DEFAULT NULL::uuid, p_facility_id uuid DEFAULT NULL::uuid, p_status text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_family uuid[];
  v_items jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_read',600,3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF p_facility_id IS NOT NULL AND NOT authz.wave9_facility_role(p_facility_id,false) THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;

  IF p_patient_id IS NOT NULL OR p_facility_id IS NULL THEN
    IF p_patient_id IS NULL THEN
      SELECT public.patient_root(p.id) INTO v_root FROM public.patients p
      WHERE p.user_id = v_uid AND p.merged_into IS NULL ORDER BY p.created_at,p.id LIMIT 1;
    ELSE
      SELECT public.patient_root(p.id) INTO v_root FROM public.patients p WHERE p.id = p_patient_id;
    END IF;
    IF v_root IS NULL THEN RAISE EXCEPTION 'not_authorized'; END IF;
    v_family := public.patient_ids(v_root);
    IF p_facility_id IS NULL THEN
      IF authz.is_patient_self(v_root) IS NOT TRUE AND authz.is_patient_proxy(v_root) IS NOT TRUE THEN
        RAISE EXCEPTION 'not_authorized';
      END IF;
    ELSIF NOT EXISTS (SELECT 1 FROM public.prescription_refill_requests r
                      WHERE r.facility_id = p_facility_id AND r.patient_id = ANY(v_family))
      AND NOT EXISTS (SELECT 1 FROM public.medication_requests m
                      WHERE m.organization_id = p_facility_id AND m.patient_id = ANY(v_family))
      AND NOT EXISTS (SELECT 1 FROM public.encounters e WHERE e.organization_id = p_facility_id
                      AND e.patient_id = ANY(v_family) AND e.status <> 'entered-in-error')
      AND (SELECT authz.has_patient_access(v_root, 'prescriptions')) IS NOT TRUE THEN
      RAISE EXCEPTION 'not_authorized';
    END IF;
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('requested','approved','declined','cancelled') THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;
  SELECT coalesce(jsonb_agg(authz.wave9_refill_json(r.id)
    ORDER BY (r.status = 'requested') DESC,r.created_at DESC,r.id), '[]'::jsonb)
  INTO v_items FROM public.prescription_refill_requests r
  WHERE (p_facility_id IS NULL OR r.facility_id = p_facility_id)
    AND (v_root IS NULL OR r.patient_id = ANY(v_family))
    AND (p_status IS NULL OR r.status = p_status);

  -- One READ per external chart. A specific authorized chart is audited even
  -- when its status filter matches no requests.
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  SELECT v_uid,authz.current_role_at(p_facility_id),'patients',read_chart.id,'READ',
         jsonb_build_object('op','list_prescription_refills','facility_id',p_facility_id)
  FROM (
    SELECT v_root AS id WHERE v_root IS NOT NULL
    UNION
    SELECT d.patient_id FROM jsonb_to_recordset(v_items) AS d(patient_id uuid) WHERE v_root IS NULL
  ) read_chart
  WHERE authz.is_patient_self(read_chart.id) IS NOT TRUE;
  RETURN v_items;
END;
$function$;


GRANT EXECUTE ON FUNCTION public.api_list_prescription_refills(uuid, uuid, text) TO authenticated;
