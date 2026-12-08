-- FB-D45: rehabilitation session entitlements (payer pre-authorisations) could only be inserted by SQL,
-- so the "Authorized session entitlements" panel and api_consume_rehab_entitlement were unreachable.
-- A clinician documenting an editable rehabilitation visit records the payer's authorisation for one of
-- the patient's active rehabilitation plans at this facility.
CREATE OR REPLACE FUNCTION public.api_record_rehab_entitlement(
  p_facility_id uuid,
  p_encounter_id uuid,
  p_plan_id uuid,
  p_authorized_sessions integer,
  p_valid_until date,
  p_payer_ref text
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_visit public.encounters;
  v_today date;
  v_ref text := btrim(COALESCE(p_payer_ref, ''));
  v_id uuid;
BEGIN
  -- Same gate as every rehabilitation write: facility access, encounter.write, rehabilitation.plan.write,
  -- an in-progress visit the caller owns, and current write access to the patient's chart.
  v_visit := authz.rehabilitation_encounter(p_facility_id, p_encounter_id, true);
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  v_today := (now() AT TIME ZONE authz.facility_zone(p_facility_id))::date;

  IF p_plan_id IS NULL OR p_authorized_sessions IS NULL OR p_authorized_sessions NOT BETWEEN 1 AND 100
     OR p_valid_until IS NULL OR NOT isfinite(p_valid_until)
     OR p_valid_until < v_today OR p_valid_until > v_today + 366
     OR char_length(v_ref) NOT BETWEEN 2 AND 80 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.chronic_care_plans c
    WHERE c.id = p_plan_id AND c.patient_id = v_visit.patient_id AND c.facility_id = p_facility_id
      AND c.category = 'rehabilitation' AND c.status = 'active'
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- One authorisation reference is recorded once per facility (a double submit or a second clerk).
  PERFORM pg_advisory_xact_lock(hashtextextended('rehab_entitlement|' || p_facility_id::text || '|' || lower(v_ref), 0));
  IF EXISTS (
    SELECT 1 FROM authz.rehab_visit_entitlements e
    WHERE e.facility_id = p_facility_id AND lower(btrim(e.payer_ref)) = lower(v_ref)
  ) THEN
    RAISE EXCEPTION 'rehab_entitlement_exists' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.rehab_visit_entitlements (facility_id, patient_id, plan_id, authorized_sessions, valid_until, payer_ref)
  VALUES (p_facility_id, v_visit.patient_id, p_plan_id, p_authorized_sessions, p_valid_until, v_ref)
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('ok', true, 'entitlement_id', v_id);
END;
$$;

REVOKE ALL ON FUNCTION public.api_record_rehab_entitlement(uuid, uuid, uuid, integer, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_record_rehab_entitlement(uuid, uuid, uuid, integer, date, text) TO authenticated;
