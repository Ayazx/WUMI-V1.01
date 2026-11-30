-- =============================================================================
-- Migration: 20261126000205_emergency_contact_rpc.sql
-- Purpose:   BUG-20: Provide SECURITY DEFINER RPC `api_update_emergency_contact`
--            matching Flutter ProfileRepository.updateEmergencyContact & outbox.
-- =============================================================================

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
  v_new_ver    bigint;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT authz.is_active(v_uid) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF NOT authz.rate_limit('self_write', v_uid::text, 60, 3600) THEN
    RAISE EXCEPTION 'rate_limit_exceeded' USING ERRCODE = 'P0001';
  END IF;

  SELECT p.id, coalesce(p.fhir_extensions, '{}'::jsonb)
    INTO v_patient_id, v_ext
  FROM public.patients p
  WHERE p.user_id = v_uid
    AND p.merged_into IS NULL
  ORDER BY p.created_at ASC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_base_version IS NOT NULL THEN
    PERFORM authz.assert_outbox_base_version(v_patient_id, p_base_version);
  END IF;

  IF v_name IS NULL AND v_phone IS NULL THEN
    v_ext := v_ext - 'emergency_contact';
  ELSE
    v_ext := jsonb_set(
      v_ext,
      '{emergency_contact}',
      jsonb_build_object(
        'name', coalesce(v_name, ''),
        'phone', coalesce(v_phone, '')
      ),
      true
    );
  END IF;

  UPDATE public.patients
     SET fhir_extensions = v_ext,
         updated_at = clock_timestamp()
   WHERE id = v_patient_id
  RETURNING (extract(epoch FROM updated_at) * 1000000)::bigint
    INTO v_new_ver;

  INSERT INTO authz.audit_log (
    actor_user_id, action, table_name, record_id, details
  ) VALUES (
    v_uid,
    'UPDATE',
    'patients',
    v_patient_id,
    jsonb_build_object('op', 'api_update_emergency_contact', 'cleared', (v_name IS NULL AND v_phone IS NULL))
  );

  RETURN jsonb_build_object(
    'patient_id', v_patient_id,
    'updated', true,
    'base_version', v_new_ver
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_update_emergency_contact(text, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_update_emergency_contact(text, text, bigint) TO authenticated;
