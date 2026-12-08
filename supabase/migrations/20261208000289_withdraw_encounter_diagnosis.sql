-- Matrix D70: a diagnosis added to an open visit could not be seen in the visit or withdrawn. A wrong pick
-- (E11.2 "with renal complications" for E11.9) stayed on the problem list with no way back.
-- api_list_encounter_diagnoses shows the visit's diagnoses; api_withdraw_encounter_diagnosis removes one
-- while the visit is still open and marks its mirrored problem-list entry entered-in-error (kept, not
-- deleted). After signing, corrections stay an addendum.

CREATE OR REPLACE FUNCTION public.api_list_encounter_diagnoses(p_encounter_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 VOLATILE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_pid uuid;
  v_org uuid;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  SELECT e.patient_id, e.organization_id INTO v_pid, v_org FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_pid IS NULL
     OR NOT (SELECT authz.is_active((SELECT auth.uid())))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org))
     OR NOT (SELECT authz.has_patient_access(v_pid, 'encounters')) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object('id', d.id, 'code', d.code_code, 'display', d.code_display, 'rank', d.rank)
                     ORDER BY d.rank NULLS LAST, d.created_at)
      FROM public.encounter_diagnoses d WHERE d.encounter_id = p_encounter_id), '[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.api_withdraw_encounter_diagnosis(p_diagnosis_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_dx public.encounter_diagnoses%ROWTYPE;
  v_org uuid;
  v_status text;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_dx FROM public.encounter_diagnoses WHERE id = p_diagnosis_id FOR UPDATE;
  IF v_dx.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  SELECT e.organization_id, e.status INTO v_org, v_status FROM public.encounters e WHERE e.id = v_dx.encounter_id;
  IF NOT (SELECT authz.is_active((SELECT auth.uid())))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_status <> 'in-progress' THEN
    RAISE EXCEPTION 'linked_encounter_locked_or_invalid' USING ERRCODE = 'P0001';
  END IF;

  DELETE FROM public.encounter_diagnoses WHERE id = v_dx.id;

  -- The problem-list entry this visit created for the code, unless the visit still records it.
  IF v_dx.code_code IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.encounter_diagnoses o
        WHERE o.encounter_id = v_dx.encounter_id AND o.code_system = v_dx.code_system AND o.code_code = v_dx.code_code) THEN
    UPDATE public.conditions c
       SET verification_status = 'entered-in-error', clinical_status = 'inactive', updated_at = now()
     WHERE c.source_encounter_id = v_dx.encounter_id
       AND c.asserter = 'practitioner'
       AND c.derived_from_reported_id IS NULL
       AND c.code_system = v_dx.code_system AND c.code_code = v_dx.code_code
       AND c.clinical_status = 'active';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.api_list_encounter_diagnoses(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_withdraw_encounter_diagnosis(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_encounter_diagnoses(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_withdraw_encounter_diagnosis(uuid) TO authenticated;
