-- Mobile signs the encounter, its diagnoses and measurements in one transaction.
-- A local encrypted draft retains the request key through a lost response.
CREATE TABLE authz.mobile_consultation_receipts (
  actor_uid uuid NOT NULL,
  request_key text NOT NULL,
  encounter_id uuid NOT NULL REFERENCES public.encounters(id) ON DELETE CASCADE,
  request_fingerprint bytea NOT NULL,
  PRIMARY KEY (actor_uid, request_key)
);
ALTER TABLE authz.mobile_consultation_receipts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.mobile_consultation_receipts FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.api_commit_mobile_consultation(
  p_request_key text,
  p_patient_id uuid,
  p_organization_id uuid,
  p_encounter_id uuid,
  p_expected_updated_at timestamptz,
  p_reason text,
  p_assessment text,
  p_document jsonb,
  p_class_code text,
  p_part_of_encounter_id uuid,
  p_episode_of_care_id uuid,
  p_diagnoses jsonb,
  p_vitals jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_id uuid;
  v_version timestamptz;
  v_fingerprint bytea;
  v_receipt authz.mobile_consultation_receipts;
  v_row record;
  v_e public.encounters;
BEGIN
  IF v_uid IS NULL OR NOT authz.is_active(v_uid)
    OR NOT authz.has_permission('encounter.write', p_organization_id)
    OR NOT authz.has_patient_write_access(p_patient_id, 'encounters') THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_request_key IS NULL OR p_request_key !~ '^[0-9a-f]{32}$'
    OR jsonb_typeof(p_diagnoses) IS DISTINCT FROM 'array'
    OR jsonb_typeof(p_vitals) IS DISTINCT FROM 'array'
    OR octet_length(COALESCE(p_document::text, '')) > 65536
    OR octet_length(p_diagnoses::text) > 65536
    OR octet_length(p_vitals::text) > 65536
    OR length(COALESCE(p_reason, '')) > 1000
    OR length(COALESCE(p_assessment, '')) > 6000 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(p_diagnoses) > 100
    OR jsonb_array_length(p_vitals) > 100 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  v_fingerprint := extensions.digest(jsonb_build_array(
    p_request_key, p_patient_id, p_organization_id, p_encounter_id,
    extract(epoch FROM p_expected_updated_at), p_reason, p_assessment, p_document,
    p_class_code, p_part_of_encounter_id, p_episode_of_care_id, p_diagnoses, p_vitals
  )::text, 'sha256');
  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text || ':' || p_request_key, 0));

  SELECT * INTO v_receipt FROM authz.mobile_consultation_receipts
    WHERE actor_uid = v_uid AND request_key = p_request_key;
  IF FOUND THEN
    IF v_fingerprint IS DISTINCT FROM v_receipt.request_fingerprint THEN
      RAISE EXCEPTION 'encounter_conflict' USING ERRCODE = 'P0001';
    END IF;
    v_e := authz.consultation_scope(v_receipt.encounter_id, p_organization_id);
    IF v_e.patient_id IS DISTINCT FROM p_patient_id THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    RETURN v_e.id;
  END IF;

  v_id := public.api_save_consultation(
    p_patient_id, p_organization_id, p_encounter_id, p_expected_updated_at,
    p_reason, p_assessment, p_document, p_class_code,
    p_part_of_encounter_id, p_episode_of_care_id
  );

  FOR v_row IN
    SELECT f.value, f.position::integer AS rank
    FROM jsonb_array_elements(p_diagnoses) WITH ORDINALITY AS f(value, position)
    ORDER BY f.position
  LOOP
    IF jsonb_typeof(v_row.value) IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
    PERFORM public.api_add_encounter_diagnosis(
      v_id, v_row.value->>'code_system', v_row.value->>'code_code',
      v_row.value->>'display', v_row.rank, v_row.value->>'note'
    );
  END LOOP;

  FOR v_row IN SELECT value FROM jsonb_array_elements(p_vitals)
  LOOP
    IF jsonb_typeof(v_row.value) IS DISTINCT FROM 'object'
      OR jsonb_typeof(v_row.value->'value') IS DISTINCT FROM 'number'
      OR COALESCE(v_row.value->>'unit', '') = '' THEN
      RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
    END IF;
    PERFORM public.api_record_observation(
      v_id, 'http://loinc.org', v_row.value->>'loinc_code', v_row.value->>'label',
      (v_row.value->>'value')::numeric, v_row.value->>'unit'
    );
  END LOOP;

  -- api_save_consultation writes or locks this row until the transaction ends.
  SELECT updated_at INTO STRICT v_version FROM public.encounters WHERE id = v_id;
  PERFORM public.api_finalize_consultation(v_id, p_organization_id, v_version);

  INSERT INTO authz.mobile_consultation_receipts(
    actor_uid, request_key, encounter_id, request_fingerprint
  ) VALUES (v_uid, p_request_key, v_id, v_fingerprint);
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_commit_mobile_consultation(
  text, uuid, uuid, uuid, timestamptz, text, text, jsonb, text, uuid, uuid, jsonb, jsonb
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_commit_mobile_consultation(
  text, uuid, uuid, uuid, timestamptz, text, text, jsonb, text, uuid, uuid, jsonb, jsonb
) TO authenticated;
