-- P-09 — deterministic, explainable POSSIBLE-match detection for patient registration.
--
-- Strong identifier (CNIC) already has a DB boundary: the partial UNIQUE blind index in …0021,
-- with api_register_patient routing claimed/unclaimed duplicates. This migration does NOT relax
-- that rule and does NOT merge records. It adds a WARNING-ONLY helper for weak attributes:
--   • phone + surname + DOB  (shared family phone alone is never enough)
--   • given + family + DOB   (name alone is never enough)
-- Matches are restricted to patients the CALLER CAN ALREADY ACCESS (facility/consent boundary),
-- so the result cannot disclose another facility's patient. No patient ids/names are returned —
-- only reason codes and a count. The lookup itself is audited.
CREATE OR REPLACE FUNCTION public.api_find_possible_patient_duplicates(
  p_given_name  text,
  p_family_name text,
  p_birth_date  date,
  p_phone       text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_org        uuid;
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

  SELECT fm.facility_id INTO v_org
  FROM public.facility_memberships fm
  WHERE fm.user_id = v_uid
  ORDER BY fm.facility_id NULLS LAST
  LIMIT 1;

  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_permission('encounter.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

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
  WHERE p.phone = v_phone_norm
    AND lower(btrim(p.family_name)) = lower(btrim(p_family_name))
    AND p.birth_date = p_birth_date
    AND (SELECT authz.has_patient_access(p.id, 'demographics'));

  SELECT count(*)::int INTO v_name_hits
  FROM public.patients p
  WHERE lower(btrim(p.given_name)) = lower(btrim(p_given_name))
    AND lower(btrim(p.family_name)) = lower(btrim(p_family_name))
    AND p.birth_date = p_birth_date
    AND (SELECT authz.has_patient_access(p.id, 'demographics'));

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
END $$;

REVOKE ALL ON FUNCTION public.api_find_possible_patient_duplicates(text, text, date, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_find_possible_patient_duplicates(text, text, date, text)
  TO authenticated;

COMMENT ON FUNCTION public.api_find_possible_patient_duplicates(text, text, date, text) IS
  'P-09: warning-only possible-duplicate check; no merge, no cross-facility disclosure, no patient identifiers returned.';
