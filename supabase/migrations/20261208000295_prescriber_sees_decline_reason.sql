-- Matrix D88: a pharmacist's decline reason (decline_reason_cipher) was written and never read, so the
-- prescriber learned only "a prescription was declined" with no drug, patient or reason. The visit's
-- own clinician can now read the declines on that visit.
CREATE OR REPLACE FUNCTION public.api_list_declined_prescriptions(p_encounter_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  IF auth.uid() IS NULL OR NOT authz.authored_encounter(p_encounter_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  RETURN (
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'id', m.id,
      'medication', m.medication_code_display,
      'declined_at', m.updated_at,
      'reason', authz.decrypt_phi(m.decline_reason_cipher)
    ) ORDER BY m.updated_at DESC), '[]'::jsonb)
    FROM public.medication_requests m
    WHERE m.encounter_id = p_encounter_id AND m.status = 'cancelled' AND m.decline_reason_cipher IS NOT NULL
  );
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_declined_prescriptions(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_declined_prescriptions(uuid) TO authenticated;
