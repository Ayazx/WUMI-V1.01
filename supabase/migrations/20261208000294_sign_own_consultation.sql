-- Matrix D86: any facility member with encounter.write (every nurse) could sign and close another
-- clinician's open consultation, and nothing recorded who signed. Signing is now the author's act.
-- api_finalize_consultation and every other path reach the close through this function.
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

  UPDATE public.encounters
    SET status = 'finished', period_end = now(), updated_at = now()
    WHERE id = p_encounter_id AND status = 'in-progress'
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$function$;
