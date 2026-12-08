-- Matrix round 2: practitioner resubmission keeps its answers (D18); the reviewer sees which uploads are current (D19).
CREATE OR REPLACE FUNCTION public.api_get_practitioner_verification(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_uid uuid; r authz.practitioner_verification_requests%ROWTYPE;
BEGIN
  PERFORM authz.rate_limit('practitioner_verification_read', 600, 3600);
  v_uid := authz.require_practitioner_reviewer();
  SELECT * INTO r FROM authz.practitioner_verification_requests WHERE id = p_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_found' USING ERRCODE = 'P0001'; END IF;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, 'super_admin', 'practitioner_verification_requests', r.id, 'READ',
          jsonb_build_object('via', 'api_get_practitioner_verification'));

  -- Documents come back as bucket + path; the web server signs them for 5 minutes (see header).
  RETURN jsonb_build_object(
    'id', r.id, 'user_id', r.user_id, 'status', r.status, 'practice_type', r.practice_type,
    'pmdc_registration_no', r.pmdc_registration_no, 'registration_category', r.registration_category,
    'name_on_register', r.name_on_register, 'father_name_on_register', r.father_name_on_register,
    'cnic_on_file', true,
    'specialties', COALESCE((SELECT jsonb_agg(x || jsonb_build_object('display', sp.display,
                       'verified', (x ->> 'code') = ANY (r.verified_specialty_codes)))
                     FROM jsonb_array_elements(r.specialty_claims) x
                     LEFT JOIN public.specialties sp ON sp.code = x ->> 'code'), '[]'::jsonb),
    'documents', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'mime', d.mime,
                     'size_bytes', d.size_bytes, 'bucket', 'practitioner-credentials', 'path', d.storage_path,
                     'uploaded_at', d.created_at, 'current', d.id = ANY (r.document_ids))
                     ORDER BY d.id = ANY (r.document_ids) DESC, d.kind, d.created_at)
                   FROM authz.practitioner_credential_documents d
                   WHERE d.verification_request_id = r.id OR d.id = ANY (r.document_ids)), '[]'::jsonb),
    'evidence', r.evidence, 'decision_reason', r.decision_reason, 'expires_at', r.expires_at,
    'reviewer_id', r.reviewer_id, 'second_reviewer_id', r.second_reviewer_id,
    'awaiting_second_approval', r.first_approval_by IS NOT NULL AND r.status = 'in_review',
    'is_own_request', r.user_id = v_uid,
    'submitted_at', r.submitted_at, 'decided_at', r.decided_at,
    'practice', CASE WHEN r.facility_id IS NOT NULL THEN jsonb_build_object(
                  'org_group_id', r.org_group_id, 'facility_id', r.facility_id, 'practitioner_id', r.practitioner_id) END,
    'history', COALESCE((SELECT jsonb_agg(jsonb_build_object('decision', e.decision, 'from_status', e.from_status,
                     'to_status', e.to_status, 'actor_uid', e.actor_uid, 'reason', e.reason, 'evidence', e.evidence,
                     'at', e.created_at) ORDER BY e.created_at)
                   FROM authz.practitioner_verification_events e WHERE e.verification_request_id = r.id), '[]'::jsonb));
END $function$;

-- D18: "Update and send again" reopens the applicant's own answers. CNIC is kept only as a one-way
-- index, so it is typed again. Earlier documents come back only for needs_info, the one state where
-- the submit RPC accepts them again.
CREATE OR REPLACE FUNCTION public.api_get_my_practitioner_draft()
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  r authz.practitioner_verification_requests%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  PERFORM authz.rate_limit('practitioner_draft_read', 300, 3600);
  SELECT * INTO r FROM authz.practitioner_verification_requests q
   WHERE q.user_id = auth.uid() AND q.status IN ('needs_info', 'rejected')
   ORDER BY q.updated_at DESC LIMIT 1;
  IF NOT FOUND THEN RETURN NULL; END IF;
  RETURN jsonb_build_object(
    'status', r.status, 'practice_type', r.practice_type,
    'pmdc_registration_no', r.pmdc_registration_no, 'registration_category', r.registration_category,
    'name_on_register', r.name_on_register, 'father_name_on_register', r.father_name_on_register,
    'specialty_claims', COALESCE(r.specialty_claims, '[]'::jsonb),
    'documents', CASE WHEN r.status = 'needs_info' THEN COALESCE((
        SELECT jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'uploaded_at', d.created_at))
        FROM authz.practitioner_credential_documents d
        WHERE d.id = ANY (r.document_ids) AND d.uploaded_by = auth.uid()), '[]'::jsonb)
      ELSE '[]'::jsonb END);
END
$$;
REVOKE ALL ON FUNCTION public.api_get_my_practitioner_draft() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_my_practitioner_draft() TO authenticated;
