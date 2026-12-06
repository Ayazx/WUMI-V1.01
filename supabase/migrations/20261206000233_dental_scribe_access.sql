-- Minimal station gate for an external, clinician-initiated draft. No source
-- material or draft is passed to the database through this operation.
CREATE FUNCTION public.api_authorize_dental_scribe(
  p_organization_id uuid, p_encounter_id uuid, p_mode text DEFAULT NULL,
  p_consent_verified boolean DEFAULT false
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF authz.dental_treating_practitioner(p_organization_id,p_encounter_id) IS NOT TRUE OR NOT EXISTS (
    SELECT 1 FROM public.encounters e
    WHERE e.id = p_encounter_id AND e.organization_id = p_organization_id
      AND e.recorded_by = auth.uid() AND e.status = 'in-progress'
      AND NOT EXISTS (SELECT 1 FROM public.vault_items v WHERE v.resource_type = 'encounter' AND v.resource_id = e.id)
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF authz.dental_enabled(p_organization_id) IS NOT TRUE OR EXISTS (
    SELECT 1 FROM public.facility_freezes f WHERE f.organization_id = p_organization_id AND f.frozen
  ) THEN
    RAISE EXCEPTION 'scribe_unavailable' USING ERRCODE = 'P0001';
  END IF;
  IF p_mode IS NULL THEN
    PERFORM authz.rate_limit('clinical_read',600,3600);
    RETURN jsonb_build_object('ok',true);
  END IF;
  IF p_mode NOT IN ('draft','transcribe') OR p_consent_verified IS NOT TRUE THEN
    RAISE EXCEPTION 'scribe_attestation_required' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('dental_scribe_requests',12,3600);
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES(auth.uid(),authz.current_role_at(p_organization_id),'encounters',p_encounter_id,'READ',
    jsonb_build_object('op','authorize_dental_scribe','organization_id',p_organization_id,
      'mode',p_mode,'consent_attested',true));
  RETURN jsonb_build_object('ok',true);
END;
$$;
REVOKE ALL ON FUNCTION public.api_authorize_dental_scribe(uuid,uuid,text,boolean) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.api_authorize_dental_scribe(uuid,uuid,text,boolean) TO authenticated;
