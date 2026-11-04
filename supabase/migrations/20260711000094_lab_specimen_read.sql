-- Migration 094 (Phase 5 — 05-REVIEW W-7 fix) — the specimen is now READABLE (draft survives restart).
--
-- BUG (W-7): the lab specimen (collected_at / specimen_type / specimen_note_cipher on diagnostic_reports,
-- written by api_get_or_create_lab_diagnostic_report, …0082) is WRITE-ONLY — no read RPC returns it. So a
-- reopened draft (after an app restart, when the notifier's in-memory state is gone) shows "Not collected"
-- / empty specimen, violating D5-13 ("draft survives restart") and inviting re-entry. api_get_lab_result_draft
-- (…0090) re-hydrates the OBSERVATIONS but not the specimen; loadDraft never reads the specimen back.
--
-- FIX (SQL): a new READ RPC api_get_lab_specimen(p_service_request_id) returns the lab's own draft
-- report's specimen as jsonb {report_id, collected_at, specimen_type, specimen_note} with the note
-- DECRYPTED (authz.decrypt_phi — the row's own author is reading it back, mirroring the note decrypt in
-- …0090). Authority = the SAME order-holding gate the write path uses (a non-holding / non-lab caller →
-- not_authorized). Own-draft read → NO audited-read row (mirrors …0090 — the cross-actor audit fired on
-- order open, …0078). Returns '{}'::jsonb when there is no report/specimen yet (never NULL/error).
-- The Dart loadDraft (lab_result_repository.dart) reads this back into LabResultDraft.specimen, defensively
-- (a specimen-read failure must NOT blank the grid).
--
-- Depends on: 008 (authz.is_active), 017 (authz.decrypt_phi — DEFINER-only, callable here as owner), 031/075
-- (service_requests.accepted_by_org/fulfillment_actor/patient_id), 032/080 (diagnostic_reports specimen
-- cols), 004/019 (facility_memberships). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no
-- secrets; no forward reference; applies on top of …0093.

CREATE OR REPLACE FUNCTION public.api_get_lab_specimen(
  p_service_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid     uuid;
  v_pid     uuid;
  v_lab_org uuid;
  v_out     jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the order (lab orders only) → patient + accepting (holding) lab org. A missing / patient
  -- order → not_authorized (0-leak — the …0082 convention).
  SELECT sr.patient_id, sr.accepted_by_org
    INTO v_pid, v_lab_org
  FROM public.service_requests sr
  WHERE sr.id = p_service_request_id
    AND sr.fulfillment_actor = 'lab';
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Order-holding gate: the SAME predicate api_get_or_create_lab_diagnostic_report / the upsert write with
  -- (…0082) — the caller must be a lab_technician/lab_admin at the report's holding org. A non-holding lab
  -- / a non-lab caller → not_authorized BEFORE any projection (DF-49 "test the bypass").
  IF v_lab_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_lab_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The lab's own draft report for this order (there is at most one — …0082 idempotency + the …0095 partial
  -- UNIQUE). The specimen_note DECRYPTS for its own author (mirrors …0090's note decrypt). '{}' when there
  -- is no report/specimen yet (a fresh draft) — never NULL, never an error (no-regression / defensive Dart).
  SELECT jsonb_build_object(
           'report_id',     dr.id,
           'collected_at',  dr.collected_at,
           'specimen_type', dr.specimen_type,
           'specimen_note', authz.decrypt_phi(dr.specimen_note_cipher)
         )
  INTO v_out
  FROM public.diagnostic_reports dr
  WHERE dr.service_request_id = p_service_request_id
    AND dr.organization_id = v_lab_org
  LIMIT 1;

  RETURN COALESCE(v_out, '{}'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_lab_specimen(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_lab_specimen(uuid) TO authenticated;
