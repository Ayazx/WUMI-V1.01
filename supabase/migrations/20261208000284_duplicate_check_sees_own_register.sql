-- Matrix sim D45: the desk's possible-duplicate check only counted patients the caller could already
-- open clinically (consent, in-progress encounter), so a second registration of the same person at the
-- same facility raised no warning. Count this facility's own register too. Still count-only, still
-- blind to other facilities' patients (patient_possible_duplicate_test (7)).
CREATE OR REPLACE FUNCTION public.api_find_possible_patient_duplicates(
  p_given_name text,
  p_family_name text,
  p_birth_date date,
  p_phone text DEFAULT NULL::text,
  p_organization_id uuid DEFAULT NULL::uuid
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $s2$
DECLARE
  v_uid        uuid;
  v_org        uuid;
  v_org_count  int;
  v_phone_norm text;
  v_phone_hits int := 0;
  v_name_hits  int := 0;
  v_reasons    text[] := '{}'::text[];
  v_result     jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_organization_id IS NOT NULL THEN
    v_org := p_organization_id;
  ELSE
    SELECT count(*)::int, (array_agg(fm.facility_id))[1]
      INTO v_org_count, v_org
      FROM public.facility_memberships fm
     WHERE fm.user_id = v_uid
       AND fm.valid_from <= now()
       AND (fm.valid_until IS NULL OR fm.valid_until > now());
    IF v_org_count <> 1 THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT ((SELECT authz.has_permission('encounter.write', v_org)) OR (SELECT authz.has_permission('patient.register', v_org))) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('clinical_read', 600, 3600);

  IF p_birth_date IS NULL
     OR btrim(coalesce(p_given_name, '')) = ''
     OR btrim(coalesce(p_family_name, '')) = '' THEN
    RETURN jsonb_build_object('possible', false, 'reasons', '[]'::jsonb, 'count', 0,
                              'note', 'insufficient_attributes');
  END IF;

  IF p_phone IS NOT NULL THEN
    v_phone_norm := authz.normalize_pk_phone(p_phone);
  END IF;

  SELECT count(*)::int INTO v_phone_hits
  FROM public.patients p
  WHERE p.merged_into IS NULL
    AND p.phone = v_phone_norm
    AND lower(btrim(p.family_name)) = lower(btrim(p_family_name))
    AND p.birth_date = p_birth_date
    AND (p.managing_organization = v_org OR (SELECT authz.has_patient_access(p.id, 'demographics')));

  SELECT count(*)::int INTO v_name_hits
  FROM public.patients p
  WHERE p.merged_into IS NULL
    AND lower(btrim(p.given_name)) = lower(btrim(p_given_name))
    AND lower(btrim(p.family_name)) = lower(btrim(p_family_name))
    AND p.birth_date = p_birth_date
    AND (p.managing_organization = v_org OR (SELECT authz.has_patient_access(p.id, 'demographics')));

  IF v_phone_hits > 0 THEN
    v_reasons := array_append(v_reasons, 'phone_surname_birth_date');
  END IF;
  IF v_name_hits > 0 THEN
    v_reasons := array_append(v_reasons, 'name_birth_date');
  END IF;

  v_result := jsonb_build_object(
    'possible',      (v_phone_hits + v_name_hits) > 0,
    'reasons',       to_jsonb(v_reasons),
    'count',         greatest(v_phone_hits, v_name_hits));

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(v_org)), 'patients', NULL, 'READ',
          jsonb_build_object('op', 'POSSIBLE_DUPLICATE_CHECK', 'reasons', v_result -> 'reasons',
                             'count', v_result -> 'count',
                             'phone_supplied', p_phone IS NOT NULL));

  RETURN v_result;
END $s2$;

REVOKE ALL ON FUNCTION public.api_find_possible_patient_duplicates(text,text,date,text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_find_possible_patient_duplicates(text,text,date,text,uuid) TO authenticated;
