-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- The lab report had no name.
--
-- Found 2026-11-12 by the write-path test: a released report reached the ordering clinician's Recent
-- results as a BLANK line. api_get_or_create_lab_diagnostic_report inserted a draft report with no
-- code_code / code_display / code_system, and publish_report does not set them either — so every
-- report this product creates is nameless, and the one place a clinician reads a result is the one
-- place the result has no title.
--
-- The name already exists on the ORDER (service_requests.code_display, e.g. "CBC panel"). A report is
-- the result of exactly one order, so the report inherits the order's code at creation. One write
-- path creates reports; naming it there is enough.
--
-- The UPDATE at the end repairs the reports created before this fix. It only fills NULLs, so a report
-- that already carries a code (seeded, or future-coded) is untouched.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION public.api_get_or_create_lab_diagnostic_report(
  p_service_request_id uuid,
  p_collected_at       timestamptz DEFAULT NULL,
  p_specimen_type      text        DEFAULT NULL,
  p_specimen_note      text        DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid     uuid;
  v_pid     uuid;
  v_lab_org uuid;
  v_report  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the order (lab orders only) + its patient + accepting lab org. A missing/patient order → NULL.
  SELECT sr.patient_id, sr.accepted_by_org
    INTO v_pid, v_lab_org
  FROM public.service_requests sr
  WHERE sr.id = p_service_request_id
    AND sr.fulfillment_actor = 'lab';
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Order-holding gate: the order must be ACCEPTED and the caller must be a lab staffer at the accepting
  -- org (you must hold the order to create/open its report). A pre-accept / non-holding caller → DENY.
  IF v_lab_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_lab_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
     OR NOT (SELECT authz.has_permission('diagnostic_report.write', v_lab_org))
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Serialize concurrent opens of the SAME order so two lab staff never create two drafts (idempotency
  -- under a race). Transaction-scoped; cloud-portable standard Postgres.
  PERFORM pg_advisory_xact_lock(hashtext('lab_report:' || p_service_request_id::text));

  -- Find the existing lab-owned report for this order; else create exactly one draft ('registered').
  SELECT dr.id INTO v_report
  FROM public.diagnostic_reports dr
  WHERE dr.service_request_id = p_service_request_id
    AND dr.organization_id = v_lab_org
  LIMIT 1;

  IF v_report IS NULL THEN
    INSERT INTO public.diagnostic_reports
      (patient_id, organization_id, service_request_id, status,
       collected_at, specimen_type, specimen_note_cipher,
       code_code, code_display, code_system)
    SELECT v_pid, v_lab_org, p_service_request_id, 'registered',
           p_collected_at, p_specimen_type,
           CASE WHEN p_specimen_note IS NULL THEN NULL ELSE authz.encrypt_phi(p_specimen_note) END,
           sr.code_code, sr.code_display, sr.code_system
      FROM public.service_requests sr
     WHERE sr.id = p_service_request_id
    RETURNING id INTO v_report;
  ELSE
    -- Idempotent re-open: refresh the specimen fields only when a new value is supplied (never wipe).
    UPDATE public.diagnostic_reports
       SET collected_at         = COALESCE(p_collected_at, collected_at),
           specimen_type        = COALESCE(p_specimen_type, specimen_type),
           specimen_note_cipher = CASE WHEN p_specimen_note IS NULL THEN specimen_note_cipher
                                       ELSE authz.encrypt_phi(p_specimen_note) END,
           updated_at           = now()
     WHERE id = v_report;
  END IF;

  RETURN v_report;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_or_create_lab_diagnostic_report(uuid, timestamptz, text, text) FROM PUBLIC, anon;

-- ── repair: reports created before this migration, named from their own order ─────────────────────
UPDATE public.diagnostic_reports dr
   SET code_code    = COALESCE(dr.code_code,    sr.code_code),
       code_display = COALESCE(dr.code_display, sr.code_display),
       code_system  = COALESCE(dr.code_system,  sr.code_system),
       updated_at   = now()
  FROM public.service_requests sr
 WHERE sr.id = dr.service_request_id
   AND (dr.code_display IS NULL OR dr.code_code IS NULL OR dr.code_system IS NULL);
