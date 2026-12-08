-- Matrix D122: signing an inpatient stay's encounter with no note closed it, and the stay could then
-- never be discharged (api_apply_inpatient_transition and the readiness check need non-empty note text,
-- and an addendum does not supply it). Refuse the empty signature while the stay is open.
CREATE OR REPLACE FUNCTION public.api_finalize_encounter(p_encounter_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid    uuid;
  v_org    uuid;
  v_status text;
  v_id     uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT e.organization_id, e.status INTO v_org, v_status
  FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_status IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Signing is the author's act: the clinician who recorded the visit, or its assigned practitioner.
  IF NOT (authz.authored_encounter(p_encounter_id) OR EXISTS (
    SELECT 1 FROM public.encounters e JOIN public.practitioners pr ON pr.id = e.practitioner_id
     WHERE e.id = p_encounter_id AND pr.user_id = v_uid AND pr.active
  )) THEN
    RAISE EXCEPTION 'encounter_sign_author_only' USING ERRCODE = 'P0001';
  END IF;

  IF v_status <> 'in-progress' THEN
    RAISE EXCEPTION 'encounter_not_editable' USING ERRCODE = 'P0001';
  END IF;

  -- An open stay's encounter is its discharge record: signing it empty closed it for good, and the
  -- bed could then never be released (discharge needs a non-empty signed note; addenda do not count).
  IF EXISTS (SELECT 1 FROM authz.inpatient_stays s WHERE s.encounter_id = p_encounter_id AND s.discharged_at IS NULL)
     AND NOT EXISTS (SELECT 1 FROM public.encounters e WHERE e.id = p_encounter_id
                     AND NULLIF(btrim(authz.decrypt_phi(e.note_cipher)), '') IS NOT NULL) THEN
    RAISE EXCEPTION 'inpatient_discharge_note_required' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.encounters
    SET status = 'finished', period_end = now(), updated_at = now()
    WHERE id = p_encounter_id AND status = 'in-progress'
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$function$;
