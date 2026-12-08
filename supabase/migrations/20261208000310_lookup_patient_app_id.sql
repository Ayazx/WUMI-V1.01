-- D132: a doctor's App ID search on Find a patient was refused (not_authorized) because the
-- only App ID path was the merge finder, which needs patient.merge. Let api_lookup_patient
-- (encounter.write) resolve an App ID too.
CREATE OR REPLACE FUNCTION public.api_lookup_patient(p_cnic text DEFAULT NULL::text, p_card_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid        uuid := (SELECT auth.uid());
  v_org        uuid;
  v_org_count  int;
  v_patient_id uuid;
  v_root       uuid;
  v_out        jsonb;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT count(*)::int, (array_agg(fm.facility_id))[1]
    INTO v_org_count, v_org
    FROM public.facility_memberships fm
   WHERE fm.user_id = v_uid
     AND fm.valid_from <= now()
     AND (fm.valid_until IS NULL OR fm.valid_until > now());
  IF v_org_count = 1 THEN
    NULL;
  ELSE
    v_org := NULL;
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF (p_cnic IS NULL AND p_card_token IS NULL)
     OR (p_cnic IS NOT NULL AND p_card_token IS NOT NULL) THEN
    RAISE EXCEPTION 'invalid_lookup_input' USING ERRCODE = 'P0001';
  END IF;

  IF p_cnic IS NOT NULL AND NOT (p_cnic ~ '^\d{13}$') THEN
    RAISE EXCEPTION 'invalid_cnic' USING ERRCODE = 'P0001';
  END IF;

  IF p_card_token IS NOT NULL THEN
    SELECT p.id INTO v_patient_id
      FROM public.patients p
     WHERE p.card_token = p_card_token
     LIMIT 1;
    -- Clinicians type the Wumi App ID shown on the patient's portal; card tokens never start with WMH-.
    IF v_patient_id IS NULL AND upper(btrim(p_card_token)) LIKE 'WMH-%' THEN
      SELECT p.id INTO v_patient_id
        FROM public.patients p
       WHERE p.app_id = upper(btrim(p_card_token));
    END IF;
  ELSE
    SELECT pi.patient_id INTO v_patient_id
      FROM public.patient_identifiers pi
     WHERE pi.type = 'cnic'
       AND pi.value_bidx = authz.cnic_blind_index(p_cnic)
     LIMIT 1;
  END IF;

  IF v_patient_id IS NULL THEN
    RETURN jsonb_build_object('found', false);
  END IF;

  v_root := public.patient_root(v_patient_id);

  SELECT jsonb_build_object(
    'found',       true,
    'patient_id',  p.id,
    'app_id',      p.app_id,
    'given_name',  p.given_name,
    'family_name', p.family_name,
    'gender',      p.gender,
    'birth_date',  p.birth_date,
    'photo_path',  p.fhir_extensions ->> 'photo_path',
    'claim_state', CASE WHEN p.user_id IS NULL THEN 'unclaimed' ELSE 'already_active' END
  )
  INTO v_out
  FROM public.patients p
  WHERE p.id = v_root;

  RETURN v_out;
END;
$function$;
