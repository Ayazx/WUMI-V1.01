-- Matrix sim D108: after a signed correction the patient and the ordering clinician saw the new value
-- with a bare "Corrected" badge: nothing said what changed, when, or why. The lineage (…0253) was readable
-- only by the holding lab. This read gives each reader of the report its correction history: the
-- patient, a proxy, a clinician with lab access to the patient, or the clinician who ordered it.
-- VOLATILE: the rate-limit charge writes, and PostgREST runs STABLE functions read-only.
CREATE OR REPLACE FUNCTION public.api_list_report_corrections(p_report_ids uuid[])
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_report_ids IS NULL OR cardinality(p_report_ids) > 100 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('report_corrections_read', 600, 3600);
  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
      'report_id', a.diagnostic_report_id,
      'seq', a.amendment_seq,
      'kind', a.new_status,
      'amended_at', a.amended_at,
      'lab', f.name,
      'critical_after', a.critical_after,
      'reason', authz.decrypt_phi_bound(a.reason_cipher, 'lab_report_amendments:' || a.id::text),
      'changes', authz.decrypt_phi_bound(a.changes_cipher, 'lab_report_amendments:changes:' || a.id::text)::jsonb
    ) ORDER BY a.diagnostic_report_id, a.amendment_seq), '[]'::jsonb)
  INTO v_out
  FROM authz.lab_report_amendments a
  JOIN public.diagnostic_reports dr ON dr.id = a.diagnostic_report_id
  JOIN public.facilities f ON f.id = a.facility_id
  WHERE a.diagnostic_report_id = ANY (p_report_ids)
    AND dr.status IN ('amended', 'corrected')
    AND (authz.has_patient_access(dr.patient_id, 'labs')
         OR authz.is_patient_proxy(dr.patient_id)
         OR authz.ordered_by_caller(dr.service_request_id));

  RETURN jsonb_build_object('ok', true, 'corrections', v_out);
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_report_corrections(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_report_corrections(uuid[]) TO authenticated;
