-- Matrix sim D51: api_update_emergency_contact (…0205) could never succeed. It called a
-- 4-argument authz.rate_limit that does not exist, wrote audit columns that authz.audit_log does
-- not have, and passed (uuid, bigint) to assert_outbox_base_version(bigint, bigint). Every patient
-- save showed "request_failed". Same contract, working body; a phone must look like a phone.
CREATE OR REPLACE FUNCTION public.api_update_emergency_contact(
  p_name         text,
  p_phone        text,
  p_base_version bigint DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid := auth.uid();
  v_patient_id uuid;
  v_name       text := NULLIF(btrim(coalesce(p_name, '')), '');
  v_phone      text := NULLIF(btrim(coalesce(p_phone, '')), '');
  v_ext        jsonb;
  v_cur_ver    bigint;
  v_new_ver    bigint;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT authz.is_active(v_uid) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  PERFORM authz.rate_limit('self_write', 60, 3600);

  -- Same shape the health-history emergency contact accepts.
  IF v_phone IS NOT NULL AND v_phone !~ '^\+?[0-9][0-9 ()-]{6,19}$' THEN
    RAISE EXCEPTION 'invalid_phone' USING ERRCODE = 'P0001';
  END IF;
  IF (v_name IS NULL) <> (v_phone IS NULL) THEN
    RAISE EXCEPTION 'minimum_identity_required' USING ERRCODE = 'P0001';
  END IF;
  IF length(coalesce(v_name, '')) > 120 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  SELECT p.id, coalesce(p.fhir_extensions, '{}'::jsonb), (extract(epoch FROM p.updated_at) * 1000000)::bigint
    INTO v_patient_id, v_ext, v_cur_ver
  FROM public.patients p
  WHERE p.user_id = v_uid
    AND p.merged_into IS NULL
  ORDER BY p.created_at ASC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  IF p_base_version IS NOT NULL THEN
    PERFORM authz.assert_outbox_base_version(p_base_version, v_cur_ver);
  END IF;

  IF v_name IS NULL THEN
    v_ext := v_ext - 'emergency_contact';
  ELSE
    v_ext := jsonb_set(v_ext, '{emergency_contact}',
      jsonb_build_object('name', v_name, 'phone', v_phone), true);
  END IF;

  UPDATE public.patients
     SET fhir_extensions = v_ext,
         updated_at = clock_timestamp()
   WHERE id = v_patient_id
  RETURNING (extract(epoch FROM updated_at) * 1000000)::bigint
    INTO v_new_ver;

  -- No contact name or number in the audit row (PHI).
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, 'patient', 'patients', v_patient_id, 'UPDATE',
          jsonb_build_object('op', 'api_update_emergency_contact', 'cleared', v_name IS NULL));

  RETURN jsonb_build_object('patient_id', v_patient_id, 'updated', true, 'base_version', v_new_ver);
END;
$$;

REVOKE ALL ON FUNCTION public.api_update_emergency_contact(text, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_update_emergency_contact(text, text, bigint) TO authenticated;
