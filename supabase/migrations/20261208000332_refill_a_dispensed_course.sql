-- FB-D33: PAT-07's warfarin, aspirin and metformin were dispensed in full at CityCare, which set each
-- prescription to 'completed'. The refill RPCs accepted only 'active' prescriptions, so the patient's
-- "Request refill" button disappeared at the moment a chronic course needs one, and an approval could
-- never reach a dispensed prescription. A completed course can now be refilled; approval adds one fill
-- and returns the prescription to 'active' at the pharmacy that already holds the claim.
CREATE OR REPLACE FUNCTION public.api_request_prescription_refill(p_medication_request_id uuid, p_patient_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_root uuid;
  v_facility uuid;
  v_status text;
  v_note text;
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;

  SELECT public.patient_root(m.patient_id), m.organization_id, m.status
    INTO v_root, v_facility, v_status
    FROM public.medication_requests AS m
   WHERE m.id = p_medication_request_id
     AND (authz.is_patient_self(public.patient_root(m.patient_id))
          OR authz.is_patient_proxy(public.patient_root(m.patient_id)))
   FOR SHARE OF m;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  -- FB-D33: a fully dispensed course ('completed') is exactly the one that runs out and needs a refill.
  IF v_status NOT IN ('active', 'completed') OR v_facility IS NULL THEN RAISE EXCEPTION 'invalid_state'; END IF;
  v_note := NULLIF(regexp_replace(p_patient_note, '^[[:space:]]+|[[:space:]]+$', '', 'g'), '');
  IF char_length(v_note) > 500 THEN RAISE EXCEPTION 'invalid_argument'; END IF;

  INSERT INTO public.prescription_refill_requests
    (medication_request_id, patient_id, facility_id, requested_by, patient_note_cipher)
  VALUES (p_medication_request_id, v_root, v_facility, v_uid,
          CASE WHEN v_note IS NOT NULL THEN authz.encrypt_phi(v_note) END)
  ON CONFLICT (medication_request_id) WHERE status = 'requested' DO NOTHING
  RETURNING id INTO v_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'already_requested'; END IF;
  RETURN authz.wave9_refill_json(v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.api_review_prescription_refill(p_refill_request_id uuid, p_facility_id uuid, p_decision text, p_decision_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_rx uuid;
  v_root uuid;
  v_status text;
  v_note text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);
  IF authz.is_active(v_uid) IS NOT TRUE OR p_facility_id IS NULL
     OR authz.wave9_facility_role(p_facility_id, true) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized';
  END IF;

  SELECT r.medication_request_id INTO v_rx
    FROM public.prescription_refill_requests AS r
   WHERE r.id = p_refill_request_id AND r.facility_id = p_facility_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  -- Match the filing order (prescription before refill) when updating both rows.
  IF p_decision = 'approved' THEN
    PERFORM 1 FROM public.medication_requests WHERE id = v_rx FOR NO KEY UPDATE;
  END IF;
  SELECT public.patient_root(r.patient_id), r.status INTO v_root, v_status
    FROM public.prescription_refill_requests AS r
   WHERE r.id = p_refill_request_id AND r.facility_id = p_facility_id AND r.medication_request_id = v_rx
   FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF v_status <> 'requested' THEN RAISE EXCEPTION 'invalid_state'; END IF;
  v_note := NULLIF(regexp_replace(p_decision_note, '^[[:space:]]+|[[:space:]]+$', '', 'g'), '');
  IF p_decision IS NULL OR p_decision NOT IN ('approved','declined')
     OR char_length(v_note) > 500 OR (p_decision = 'declined' AND coalesce(char_length(v_note), 0) < 5) THEN
    RAISE EXCEPTION 'invalid_argument';
  END IF;

  IF p_decision = 'approved' THEN
    UPDATE public.medication_requests AS m
       SET refills_allowed = coalesce(m.refills_allowed, 0) + 1,
           -- FB-D33: an approved refill of a fully dispensed course reopens it for the pharmacy that holds it.
           status = 'active', updated_at = now()
     WHERE m.id = v_rx AND m.status IN ('active', 'completed') AND m.organization_id = p_facility_id
       AND public.patient_root(m.patient_id) = v_root;
    IF NOT FOUND THEN RAISE EXCEPTION 'invalid_state'; END IF;
  END IF;
  UPDATE public.prescription_refill_requests
     SET status = p_decision, reviewed_by = v_uid, reviewed_at = now(), updated_at = now(),
         decision_note_cipher = CASE WHEN v_note IS NOT NULL THEN authz.encrypt_phi(v_note) END
   WHERE id = p_refill_request_id;
  RETURN authz.wave9_refill_json(p_refill_request_id);
END;
$function$;
