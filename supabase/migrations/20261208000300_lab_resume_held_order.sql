-- Matrix sim D102: a lab could place an order on hold but never take it off hold.
-- The held order then offered only "Reject", so a hold for clarification ended the order.
-- api_resume_service_request mirrors api_hold_service_request (…0079): only the holding lab,
-- only from on-hold, back to active, and the ordering clinician is told.
CREATE OR REPLACE FUNCTION public.api_resume_service_request(
  p_service_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_accepted_org uuid;
  v_status       text;
  v_enc          uuid;
  v_provider     uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT sr.accepted_by_org, sr.status, sr.encounter_id
    INTO v_accepted_org, v_status, v_enc
  FROM public.service_requests sr
  WHERE sr.id = p_service_request_id
    AND sr.fulfillment_actor = 'lab'
  FOR UPDATE;

  IF v_accepted_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_accepted_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_status <> 'on-hold' THEN
    RAISE EXCEPTION 'order_not_actionable' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.service_requests
     SET status = 'active', updated_at = now()
   WHERE id = p_service_request_id;

  SELECT e.recorded_by INTO v_provider FROM public.encounters e WHERE e.id = v_enc;
  IF v_provider IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_provider, 'order_resumed', 'service_request', p_service_request_id, 'A held lab order is being processed again');
  END IF;

  RETURN jsonb_build_object('id', p_service_request_id, 'status', 'active');
END;
$$;
REVOKE ALL ON FUNCTION public.api_resume_service_request(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_resume_service_request(uuid) TO authenticated;
