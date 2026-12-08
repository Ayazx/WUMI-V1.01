-- Matrix D98: a lab could mark a confirmed booking as missed a day before it was due,
-- releasing the order and telling the patient they missed it.
CREATE OR REPLACE FUNCTION public.api_lab_confirm_booking(p_booking_id uuid, p_decision text, p_reason text, p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_b public.lab_bookings;
  v_digest text;
  v_prior jsonb;
  v_items jsonb := '[]'::jsonb;
  v_item jsonb;
  v_sr uuid;
  v_claim jsonb;
  v_status text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT b.* INTO v_b FROM public.lab_bookings b WHERE b.id = p_booking_id FOR UPDATE;
  IF v_b.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.require_lab_governance_access(v_b.facility_id, 'lab.booking.manage');
  IF p_request_id IS NULL OR p_decision IS NULL OR p_decision NOT IN ('confirm', 'decline', 'no_show') THEN
    RAISE EXCEPTION 'invalid_decision' USING ERRCODE = 'P0001';
  END IF;
  IF p_decision = 'decline' AND COALESCE(p_reason, '') NOT IN
       ('slot_unavailable', 'area_not_served', 'test_unavailable', 'order_problem', 'other') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_digest := authz.lab_digest(jsonb_build_array(p_booking_id, p_decision, p_reason));
  v_prior := authz.lab_receipt_get('lab_confirm_booking', p_request_id, v_digest);
  IF v_prior IS NOT NULL THEN RETURN v_prior; END IF;
  IF (p_decision IN ('confirm', 'decline') AND v_b.status <> 'requested')
     OR (p_decision = 'no_show' AND v_b.status <> 'confirmed') THEN
    RAISE EXCEPTION 'booking_not_pending' USING ERRCODE = 'P0001';
  END IF;
  -- A visit cannot be missed before its time (Matrix D98).
  IF p_decision = 'no_show' AND v_b.slot_start > now() THEN
    RAISE EXCEPTION 'booking_not_due' USING ERRCODE = 'P0001';
  END IF;

  IF p_decision = 'confirm' THEN
    FOR v_item IN SELECT value FROM jsonb_array_elements(v_b.offerings) LOOP
      IF v_b.self_ordered THEN
        -- A self-ordered test gets its own order, already held by this lab, so the existing
        -- accession, report and critical-result paths apply unchanged (…0211, …0253).
        INSERT INTO public.service_requests (patient_id, organization_id, status, intent, code_system, code_code,
          code_display, priority, fulfillment_actor, accepted_by, accepted_by_org, accepted_at, visibility_scope, fhir_extensions)
        SELECT v_b.patient_id, v_b.facility_id, 'active', 'order', 'http://loinc.org', v_item->>'loinc_code',
          c.display, 'routine', 'lab', v_uid, v_b.facility_id, now(), 'named',
          jsonb_build_object('wumi_origin', 'patient_self_order', 'lab_booking_id', v_b.id)
        FROM public.codes c WHERE c.system = 'http://loinc.org' AND c.code = v_item->>'loinc_code'
        RETURNING id INTO v_sr;
        v_item := v_item || jsonb_build_object('service_request_id', v_sr, 'claimed_by_booking', true);
      ELSE
        IF NOT EXISTS (SELECT 1 FROM public.service_requests sr WHERE sr.id = v_b.service_request_id
                         AND sr.status = 'active' AND sr.accepted_by_org = v_b.facility_id) THEN
          v_claim := public.api_accept_service_request_unbudgeted(v_b.service_request_id, v_b.facility_id);
          IF (v_claim->>'claimed')::boolean IS NOT TRUE THEN
            RAISE EXCEPTION 'order_not_bookable' USING ERRCODE = 'P0001';
          END IF;
          v_item := v_item || jsonb_build_object('claimed_by_booking', true);
        END IF;
      END IF;
      v_items := v_items || jsonb_build_array(v_item);
    END LOOP;
    v_status := 'confirmed';
    UPDATE public.lab_bookings SET status = v_status, offerings = v_items, decided_by = v_uid, decided_at = now(),
      version = version + 1, updated_at = now() WHERE id = v_b.id;
  ELSE
    v_status := CASE p_decision WHEN 'decline' THEN 'cancelled' ELSE 'no_show' END;
    UPDATE public.lab_bookings SET status = v_status, status_reason = CASE WHEN p_decision = 'decline' THEN p_reason END,
      decided_by = v_uid, decided_at = now(), version = version + 1, updated_at = now() WHERE id = v_b.id;
    PERFORM authz.lab_release_booking_claims(v_b);
  END IF;

  INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
  VALUES (v_b.booked_by, 'lab_booking_' || v_status, 'lab_booking', v_b.id,
          CASE v_status WHEN 'confirmed' THEN 'Your lab booking is confirmed'
                        WHEN 'cancelled' THEN 'The lab could not take your booking'
                        ELSE 'Your lab visit was marked as missed' END);
  RETURN authz.lab_receipt_put('lab_confirm_booking', p_request_id, v_digest, jsonb_build_object('status', v_status));
END;
$$;
