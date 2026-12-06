-- The encrypted document is versioned independently of the note format used by existing clients.
-- Mutable drafts are edited through a facility-scoped, version-checked transaction.
CREATE TABLE authz.consultation_documents (
  encounter_id uuid PRIMARY KEY REFERENCES public.encounters(id) ON DELETE CASCADE,
  document_cipher bytea NOT NULL,
  note_fingerprint bytea,
  recorded_by uuid NOT NULL,
  create_request_id uuid UNIQUE,
  recorded_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE authz.consultation_documents ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.consultation_documents FROM PUBLIC, anon, authenticated;

CREATE FUNCTION authz.consultation_scope(
  p_encounter_id uuid,
  p_organization_id uuid,
  p_lock boolean DEFAULT false
)
RETURNS public.encounters
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_e public.encounters;
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_organization_id IS NULL OR NOT authz.is_active(v_uid)
    OR NOT authz.has_permission('encounter.write', p_organization_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_lock THEN
    SELECT e.* INTO v_e FROM public.encounters e
     WHERE e.id = p_encounter_id AND e.organization_id = p_organization_id
     FOR UPDATE;
  ELSE
    SELECT e.* INTO v_e FROM public.encounters e
     WHERE e.id = p_encounter_id AND e.organization_id = p_organization_id;
  END IF;
  IF v_e.id IS NULL
    OR (p_lock AND NOT authz.has_patient_write_access(v_e.patient_id, 'encounters'))
    OR (NOT p_lock AND NOT (authz.has_patient_access(v_e.patient_id, 'encounters')
      OR authz.authored_encounter(v_e.id)))
    OR authz.is_vault_blocked('encounter', v_e.id, v_e.patient_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  RETURN v_e;
END;
$$;
REVOKE ALL ON FUNCTION authz.consultation_scope(uuid, uuid, boolean) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.api_read_consultation(
  p_encounter_id uuid,
  p_organization_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_e public.encounters;
  v_document authz.consultation_documents;
  v_stale boolean;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  v_e := authz.consultation_scope(p_encounter_id, p_organization_id);
  SELECT * INTO v_document FROM authz.consultation_documents WHERE encounter_id = v_e.id;
  v_stale := v_document.encounter_id IS NOT NULL
    AND v_document.note_fingerprint IS DISTINCT FROM extensions.digest(v_e.note_cipher, 'sha256');
  INSERT INTO authz.audit_log(actor_uid, actor_role, table_name, row_pk, action, new_data)
    VALUES ((SELECT auth.uid()), authz.current_role_at(p_organization_id),
      'encounters', v_e.id, 'READ', jsonb_build_object('op', 'read_consultation'));
  RETURN jsonb_build_object(
    'document', CASE WHEN NOT v_stale THEN authz.decrypt_phi_bound(
      v_document.document_cipher, 'consultation|' || v_e.id::text || '|' || v_e.patient_id::text)::jsonb END,
    'stale', v_stale,
    'updated_at', v_e.updated_at,
    'status', v_e.status,
    'patient_id', v_e.patient_id,
    'reason', authz.decrypt_phi(v_e.reason_narrative_cipher),
    'assessment', authz.decrypt_phi(v_e.assessment_cipher),
    'note', authz.decrypt_phi(v_e.note_cipher),
    'class_code', v_e.class_code,
    'recorded_by', v_document.recorded_by,
    'recorded_at', v_document.recorded_at
  );
END;
$$;
REVOKE ALL ON FUNCTION public.api_read_consultation(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_read_consultation(uuid, uuid) TO authenticated;

CREATE FUNCTION public.api_save_consultation(
  p_patient_id uuid,
  p_organization_id uuid,
  p_encounter_id uuid,
  p_expected_updated_at timestamptz,
  p_reason text,
  p_assessment text,
  p_document jsonb,
  p_class_code text DEFAULT 'AMB',
  p_part_of_encounter_id uuid DEFAULT NULL,
  p_episode_of_care_id uuid DEFAULT NULL,
  p_request_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_e public.encounters;
  v_id uuid;
  v_note text;
  v_note_fingerprint bytea;
  v_previous authz.consultation_documents;
  v_class text := p_class_code;
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_organization_id IS NULL OR NOT authz.is_active(v_uid)
    OR NOT authz.has_permission('encounter.write', p_organization_id)
    OR NOT authz.has_patient_write_access(p_patient_id, 'encounters') THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_encounter_id IS NULL AND NOT (
    EXISTS (SELECT 1 FROM public.encounters e WHERE e.patient_id = p_patient_id
      AND e.organization_id = p_organization_id AND e.status = 'in-progress')
    OR EXISTS (SELECT 1 FROM public.consents c WHERE c.patient_id = p_patient_id
      AND c.status = 'active' AND (c.expires_at IS NULL OR c.expires_at > now())
      AND c.access_level = 'read_write' AND (c.scope = 'whole' OR c.category = 'encounters')
      AND (
        (c.grantee_type = 'provider' AND c.grantee_user_id = v_uid)
        OR (c.grantee_type = 'facility' AND c.grantee_facility_id = p_organization_id)
      ))
    OR EXISTS (SELECT 1 FROM public.break_glass_grants b WHERE b.patient_id = p_patient_id
      AND b.actor_user_id = v_uid AND b.facility_id = p_organization_id AND b.expires_at > now())
  ) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_document IS NULL OR jsonb_typeof(p_document) IS DISTINCT FROM 'object'
    OR p_document->'version' IS DISTINCT FROM '1'::jsonb
    OR coalesce(p_document->>'template', '') NOT IN
      ('acute-gp','chronic-followup','pediatric','telehealth','dental-focused')
    OR jsonb_typeof(p_document->'fields') IS DISTINCT FROM 'array'
    OR octet_length(p_document::text) > 65536
    OR length(coalesce(p_reason, '')) > 1000
    OR length(coalesce(p_assessment, '')) > 6000 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(p_document->'fields') > 110 OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_document->'fields') AS f(value)
    WHERE jsonb_typeof(f.value) IS DISTINCT FROM 'object'
      OR jsonb_typeof(f.value->'key') IS DISTINCT FROM 'string'
      OR (f.value->>'key') !~ '^[a-z][a-zA-Z0-9-]{0,63}$'
      OR jsonb_typeof(f.value->'label') IS DISTINCT FROM 'string'
      OR (f.value->>'label') ~ '[[:cntrl:]]'
      OR length(btrim(f.value->>'label')) NOT BETWEEN 1 AND 100
      OR jsonb_typeof(f.value->'value') IS DISTINCT FROM 'string'
      OR length(f.value->>'value') > 6000
  ) OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_document->'fields') AS f(value)
    GROUP BY f.value->>'key' HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  IF p_encounter_id IS NOT NULL THEN
    v_e := authz.consultation_scope(p_encounter_id, p_organization_id, true);
    IF p_patient_id IS DISTINCT FROM v_e.patient_id THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    IF p_expected_updated_at IS NULL OR p_expected_updated_at IS DISTINCT FROM v_e.updated_at THEN
      RAISE EXCEPTION 'encounter_conflict' USING ERRCODE = 'P0001';
    END IF;
    IF v_e.class_code IS NOT NULL AND v_e.class_code NOT IN ('AMB', 'VR') THEN
      v_class := v_e.class_code;
    END IF;
  END IF;

  IF p_encounter_id IS NULL AND p_request_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended(p_request_id::text, 1240));
    SELECT d.* INTO v_previous FROM authz.consultation_documents d
      WHERE d.create_request_id = p_request_id;
    IF v_previous.encounter_id IS NOT NULL THEN
      v_id := v_previous.encounter_id;
      v_e := authz.consultation_scope(v_id, p_organization_id);
      IF v_e.patient_id IS DISTINCT FROM p_patient_id OR v_e.recorded_by IS DISTINCT FROM v_uid THEN
        RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
      END IF;
      IF authz.decrypt_phi_bound(v_previous.document_cipher,
        'consultation|' || v_id::text || '|' || p_patient_id::text)::jsonb IS DISTINCT FROM p_document
        OR v_previous.note_fingerprint IS DISTINCT FROM extensions.digest(v_e.note_cipher, 'sha256')
        OR v_e.class_code IS DISTINCT FROM v_class
        OR v_e.part_of_encounter_id IS DISTINCT FROM p_part_of_encounter_id
        OR v_e.episode_of_care_id IS DISTINCT FROM p_episode_of_care_id
        OR authz.decrypt_phi(v_e.reason_narrative_cipher) IS DISTINCT FROM p_reason
        OR authz.decrypt_phi(v_e.assessment_cipher) IS DISTINCT FROM p_assessment THEN
        RAISE EXCEPTION 'idempotency_conflict' USING ERRCODE = 'P0001';
      END IF;
      RETURN v_id;
    END IF;
  END IF;

  WITH fields AS (
    SELECT f.value, f.position
    FROM jsonb_array_elements(p_document->'fields') WITH ORDINALITY AS f(value, position)
    WHERE length(btrim(f.value->>'value')) > 0
  ), fragments AS (
    SELECT (value->>'label') || ': ' || (value->>'value') AS body, position * 2 AS sort
      FROM fields
    UNION ALL
    SELECT 'Assessment: ' || p_assessment, COALESCE((
      SELECT min(position) * 2 - 1 FROM fields WHERE value->>'key' IN
        ('diagnosticCertainty','advice','returnPrecautions','followUp','followUpOwner','followUpDate','note')
    ), 2147483647)
    WHERE length(btrim(p_assessment)) > 0
  )
  SELECT string_agg(body, E'\n\n' ORDER BY sort) INTO v_note FROM fragments;

  v_id := public.api_save_encounter(
    p_patient_id => p_patient_id, p_organization_id => p_organization_id,
    p_class_code => v_class, p_reason => p_reason, p_note => v_note,
    p_assessment => p_assessment, p_encounter_id => p_encounter_id,
    p_expected_updated_at => p_expected_updated_at,
    p_part_of_encounter_id => p_part_of_encounter_id,
    p_episode_of_care_id => p_episode_of_care_id
  );

  SELECT extensions.digest(e.note_cipher, 'sha256') INTO v_note_fingerprint
    FROM public.encounters e WHERE e.id = v_id;

  INSERT INTO authz.consultation_documents(encounter_id, document_cipher, note_fingerprint, recorded_by, create_request_id)
  VALUES (v_id, authz.encrypt_phi_bound(p_document::text,
    'consultation|' || v_id::text || '|' || p_patient_id::text), v_note_fingerprint, v_uid,
    CASE WHEN p_encounter_id IS NULL THEN p_request_id END)
  ON CONFLICT (encounter_id) DO UPDATE SET document_cipher = EXCLUDED.document_cipher,
    note_fingerprint = EXCLUDED.note_fingerprint, recorded_by = EXCLUDED.recorded_by, recorded_at = now();

  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.api_save_consultation(uuid, uuid, uuid, timestamptz, text, text, jsonb, text, uuid, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_save_consultation(uuid, uuid, uuid, timestamptz, text, text, jsonb, text, uuid, uuid, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_finalize_consultation(
  p_encounter_id uuid,
  p_organization_id uuid,
  p_expected_updated_at timestamptz
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_e public.encounters;
BEGIN
  -- Separate the signing budget from the existing encounter table write budget.
  PERFORM authz.rate_limit('encounter_sign', 120, 60);
  v_e := authz.consultation_scope(p_encounter_id, p_organization_id, true);
  IF p_expected_updated_at IS NULL OR p_expected_updated_at IS DISTINCT FROM v_e.updated_at THEN
    RAISE EXCEPTION 'encounter_conflict' USING ERRCODE = 'P0001';
  END IF;
  RETURN public.api_finalize_encounter(p_encounter_id);
END;
$$;
REVOKE ALL ON FUNCTION public.api_finalize_consultation(uuid, uuid, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_finalize_consultation(uuid, uuid, timestamptz) TO authenticated;
