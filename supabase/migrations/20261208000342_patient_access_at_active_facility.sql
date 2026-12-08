-- FB-D52: authz.has_patient_access is per person. A clinician who works at two organisations (Dr. Ayesha:
-- Al-Shifa F1A and her own Evening Clinic F3) kept F1A's treatment access while working at F3, so the F3
-- chart showed PAT-05's Al-Shifa ICU admission, notes and discharge summary. This answers whether the
-- ACTIVE facility itself may open the chart: the same branches, with every facility-earned branch fixed to
-- p_organization_id. The chart uses it to fence the record out of the other organisation's context.
CREATE OR REPLACE FUNCTION public.api_patient_access_at(p_patient_id uuid, p_organization_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL OR p_patient_id IS NULL OR p_organization_id IS NULL
     OR authz.is_active(v_uid) IS NOT TRUE
     OR authz.has_facility_access(p_organization_id) IS NOT TRUE THEN
    RETURN false;
  END IF;

  RETURN authz.is_patient_self(p_patient_id)
    -- A consent to this clinician personally, or to the active facility.
    OR EXISTS (
      SELECT 1 FROM public.consents c
      WHERE c.patient_id = p_patient_id AND c.status = 'active'
        AND (c.expires_at IS NULL OR c.expires_at > now())
        AND ((c.grantee_type = 'provider' AND c.grantee_user_id = v_uid)
          OR (c.grantee_type = 'facility' AND c.grantee_facility_id = p_organization_id)))
    -- Treatment (and the Open posture, which needs the same treating encounter) at the active facility.
    OR EXISTS (
      SELECT 1 FROM public.encounters e
      WHERE e.patient_id = p_patient_id AND e.status = 'in-progress'
        AND e.organization_id = p_organization_id)
    -- The clinician's own live break-glass grant, taken at this facility.
    OR EXISTS (
      SELECT 1 FROM public.break_glass_grants b
      WHERE b.patient_id = p_patient_id AND b.actor_user_id = v_uid AND b.expires_at > now()
        AND (b.facility_id IS NULL OR b.facility_id = p_organization_id))
    OR EXISTS (
      SELECT 1 FROM public.patient_relationships r
      WHERE r.patient_id = p_patient_id AND r.proxy_user_id = v_uid AND r.status = 'active');
END;
$$;

REVOKE ALL ON FUNCTION public.api_patient_access_at(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_patient_access_at(uuid, uuid) TO authenticated;

-- The visit page needs the visit's facility to apply the same fence.
CREATE OR REPLACE FUNCTION public.api_get_encounter_visit(p_encounter_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid         uuid := (SELECT auth.uid());
  v_e           public.encounters;
  v_out         jsonb;
  v_author_only boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  SELECT * INTO v_e FROM public.encounters WHERE id = p_encounter_id;
  IF NOT FOUND OR NOT (authz.has_patient_access(v_e.patient_id) OR authz.authored_encounter(p_encounter_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  v_author_only := authz.authored_encounter(p_encounter_id)
                   AND NOT authz.has_patient_access(v_e.patient_id);

  SELECT jsonb_build_object(
    'id',           v_e.id,
    'patient_id',   v_e.patient_id,
    'organization_id', v_e.organization_id,
    'status',       v_e.status,
    'class',        v_e.class_code,
    'period_start', v_e.period_start,
    'period_end',   v_e.period_end,
    'diagnosis',    COALESCE(v_e.diagnosis_display, (SELECT string_agg(btrim(d.code_code || ' ' || COALESCE(d.code_display, '')), '; ' ORDER BY d.rank, d.created_at) FROM public.encounter_diagnoses d WHERE d.encounter_id = v_e.id)),
    'note',         authz.decrypt_phi(v_e.note_cipher),
    'reason',       authz.decrypt_phi(v_e.reason_narrative_cipher),
    'recorded_by',  v_e.recorded_by,
    'is_author',    v_e.recorded_by = v_uid,
    'observations', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'code_system', o.code_system, 'code', o.code_code, 'display', o.code_display,
               'value_quantity', o.value_quantity, 'value_unit', o.value_unit,
               'value_string', o.value_string, 'interpretation', o.interpretation,
               'effective_time', o.effective_time) ORDER BY o.effective_time), '[]'::jsonb)
        FROM public.observations o
       WHERE o.encounter_id = p_encounter_id
         AND (NOT v_author_only OR o.organization_id = v_e.organization_id)
    ),
    'addenda', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
               'id', a.id, 'note', authz.decrypt_phi(a.note_cipher),
               'recorded_by', a.recorded_by, 'created_at', a.created_at)
             ORDER BY a.created_at), '[]'::jsonb)
        FROM public.encounter_addenda a
       WHERE a.encounter_id = p_encounter_id
         AND (NOT v_author_only OR a.recorded_by = v_e.recorded_by)
    )
  ) INTO v_out;

  RETURN v_out;
END;
$function$;
