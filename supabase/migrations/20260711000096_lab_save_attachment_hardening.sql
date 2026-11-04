-- Migration 096 (Phase 5 — 05-REVIEW I-6 + I-8 fix) — harden api_lab_save_report_attachment.
--
--   I-6 (…0083 reserve→consume TOCTOU): the reservation was read with a bare
--        `SELECT … WHERE path=… AND consumed_at IS NULL` (no lock). Two concurrent saves for the same path
--        could both read the unconsumed reservation and both insert an attachment. FIX: add `FOR UPDATE` —
--        the first save row-locks + consumes the reservation; the second blocks, then re-evaluates the
--        WHERE against the now-consumed row (READ COMMITTED EvalPlanQual) → 0 rows → 'unreserved_path'. This
--        is the correct, sufficient serialization; a UNIQUE on attachments.storage_path is NOT viable — the
--        data model intentionally allows two attachment rows at one path (the …0071 dedupe-control seed
--        rows af…d2/af…d3 share a storage_path), so a UNIQUE there would fail to build.
--
--   I-8 (…0083 raw 22P02 on a malformed path): `split_part(p_path,'/',N)::uuid` cast a path segment to uuid
--        BEFORE validating its format, so a malformed path raised a raw 22P02 instead of the clean
--        path_patient_mismatch / path_report_mismatch. FIX: validate each segment against a uuid regex FIRST
--        (segment 1 → path_patient_mismatch, segment 2 → path_report_mismatch), then the existing equality
--        casts run safely.
--
-- The …0083 (4) body is reproduced VERBATIM except these two changes (the order-holding gate + the
-- report-belongs-to-order check + the object-vs-reservation verification + the dual-link INSERT are
-- unchanged). No signature change → plain CREATE OR REPLACE. Portable standard SQL (D-02): idempotent; no
-- secrets; no data migration; applies on top of …0095.

CREATE OR REPLACE FUNCTION public.api_lab_save_report_attachment(
  p_service_request_id   uuid,
  p_diagnostic_report_id uuid,
  p_path                 text,
  p_mime                 text,
  p_size                 bigint,
  p_sha256               text,
  p_title                text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_pid          uuid;
  v_accepted_org uuid;
  v_enc          uuid;
  v_res          public.upload_reservations%ROWTYPE;
  v_obj_size     bigint;
  v_obj_mime     text;
  v_id           uuid;
  c_uuid_re      constant text :=
    '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the order + gate on ORDER-HOLDING (same as the reserve; defence-in-depth over the policy).
  SELECT sr.patient_id, sr.accepted_by_org, sr.encounter_id
    INTO v_pid, v_accepted_org, v_enc
  FROM public.service_requests sr
  WHERE sr.id = p_service_request_id
    AND sr.fulfillment_actor = 'lab';
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_accepted_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_accepted_org
         AND fm.role IN ('lab_technician', 'lab_admin')
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The report MUST belong to THIS order's patient AND to THIS order (the dual-link target, C5).
  IF NOT EXISTS (
    SELECT 1 FROM public.diagnostic_reports dr
    WHERE dr.id = p_diagnostic_report_id
      AND dr.patient_id = v_pid
      AND dr.service_request_id = p_service_request_id
  ) THEN
    RAISE EXCEPTION 'report_not_for_order' USING ERRCODE = 'P0001';
  END IF;

  -- I-8: validate the path segment FORMAT before any ::uuid cast, so a malformed path yields the clean
  -- path_patient_mismatch / path_report_mismatch (never a raw 22P02).
  IF split_part(p_path, '/', 1) !~* c_uuid_re THEN
    RAISE EXCEPTION 'path_patient_mismatch' USING ERRCODE = 'P0001';
  END IF;
  IF split_part(p_path, '/', 2) !~* c_uuid_re THEN
    RAISE EXCEPTION 'path_report_mismatch' USING ERRCODE = 'P0001';
  END IF;

  -- Path integrity: the ROOT segment MUST equal the order's patient AND the 2nd segment the report
  -- (the server generated <patient_id>/<report_id>/… — a client cannot re-point it elsewhere).
  IF (split_part(p_path, '/', 1))::uuid <> v_pid THEN
    RAISE EXCEPTION 'path_patient_mismatch' USING ERRCODE = 'P0001';
  END IF;
  IF (split_part(p_path, '/', 2))::uuid <> p_diagnostic_report_id THEN
    RAISE EXCEPTION 'path_report_mismatch' USING ERRCODE = 'P0001';
  END IF;

  -- Reservation: the path MUST have an UNCONSUMED reservation the server made (…0063 anti-tamper). I-6:
  -- FOR UPDATE row-locks it so two concurrent saves serialize — the loser re-reads the consumed row → 0
  -- rows → unreserved_path (closes the reserve→consume TOCTOU).
  SELECT * INTO v_res
  FROM public.upload_reservations r
  WHERE r.path = p_path AND r.consumed_at IS NULL
  FOR UPDATE;
  IF v_res.id IS NULL THEN
    RAISE EXCEPTION 'unreserved_path' USING ERRCODE = 'P0001';
  END IF;

  -- The client-declared metadata MUST equal what it reserved (patient/category/size/mime/hash fixed at
  -- reservation time — the client cannot lie about the payload it is recording).
  IF v_res.patient_id <> v_pid
     OR v_res.category <> 'report'
     OR v_res.expected_size <> p_size
     OR v_res.expected_mime IS DISTINCT FROM p_mime
     OR v_res.expected_sha256 IS DISTINCT FROM p_sha256 THEN
    RAISE EXCEPTION 'object_metadata_mismatch' USING ERRCODE = 'P0001';
  END IF;

  -- Object verification: the uploaded object MUST exist in storage.objects and its ACTUAL metadata
  -- (size + mimetype, set by the Storage API on upload) MUST match the reservation.
  SELECT (o.metadata ->> 'size')::bigint, o.metadata ->> 'mimetype'
  INTO   v_obj_size, v_obj_mime
  FROM   storage.objects o
  WHERE  o.bucket_id = 'reports' AND o.name = p_path;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'object_not_found' USING ERRCODE = 'P0001';
  END IF;
  IF v_obj_size IS DISTINCT FROM v_res.expected_size
     OR v_obj_mime IS DISTINCT FROM v_res.expected_mime THEN
    RAISE EXCEPTION 'object_metadata_mismatch' USING ERRCODE = 'P0001';
  END IF;

  -- DUAL-LINK (D5-22): diagnostic_report_id AND encounter_id (from the order; NULL for a standalone
  -- lab-held order with no encounter), status='current'. gated on order-holding, never consent.
  INSERT INTO public.attachments
    (patient_id, diagnostic_report_id, encounter_id, storage_path, mime, size_bytes, sha256, title,
     category, uploaded_by, status)
  VALUES
    (v_pid, p_diagnostic_report_id, v_enc, p_path, p_mime, p_size, p_sha256, p_title,
     'report', v_uid, 'current')
  RETURNING id INTO v_id;

  UPDATE public.upload_reservations SET consumed_at = now() WHERE id = v_res.id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_lab_save_report_attachment(uuid, uuid, text, text, bigint, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_lab_save_report_attachment(uuid, uuid, text, text, bigint, text, text)
  TO authenticated;
