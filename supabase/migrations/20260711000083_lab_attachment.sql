-- Migration 083 (Phase 5, Plan 05-07) — LAB FILE-ATTACH (LAB-03, D5-21/22 + RESEARCH §7).
--
-- Closes the load-bearing lab file-upload gap. Today BOTH the reserve step
-- (public.api_create_upload_target, …0063) AND the `reports` bucket INSERT/SELECT storage policies
-- gate authz.has_patient_access — which a LAB FAILS (a lab has no consent + no in-progress encounter;
-- the order self-consents instead, D5-36). So the Phase-4 upload pipeline would 403 for a lab at the
-- RESERVE step, at the client-side byte upload, AND at read-back. This migration adds the order-scoped
-- reserve RPC (C7), the order-scoped storage INSERT policy, a lab save path that dual-links report +
-- encounter (D5-22), and a NEW lab storage SELECT policy for read-back (C6) + its read-back RPC.
--
-- ── Why NEW storage policies are mandatory (a DEFINER RPC cannot bypass a storage policy) ────────────
-- The file BYTES upload CLIENT-SIDE (createSignedUploadUrl → uploadToSignedUrl), re-gated by the
-- storage.objects INSERT policy; and the read-back signed URL is minted CLIENT-SIDE (createSignedUrl),
-- re-gated by the storage.objects SELECT policy. A SECURITY DEFINER RPC runs server-side and cannot
-- carry the client through those policies — so an order-scoped storage INSERT policy
-- (p_reports_object_insert_lab) AND an order-scoped storage SELECT policy (p_reports_object_select_lab)
-- are BOTH required (RESEARCH §7 / Pitfall 2). Both are ADDITIVE (permissive OR) — the existing
-- consent-gated p_reports_object_insert (…0063) + patient-self p_reports_object_select (…0053) +
-- cross-actor p_reports_object_select_report (…0070) are LEFT UNTOUCHED.
--
-- ── Order-holding, not consent, is the lab's key (C5/C7, D5-34/36) ───────────────────────────────────
-- authz.lab_holds_order_for_patient(patient) = the caller is a lab_technician/lab_admin at the org that
-- ACCEPTED a lab order for that patient. api_lab_create_upload_target (C7) SERVER-generates the object
-- path `<patient_id>/<report_id>/<uuid>.<ext>` per reservation — the write is bound to the order/report
-- (C5), never a client-trusted path. api_lab_save_report_attachment reuses the …0063 reserve→verify
-- integrity idiom (path-root check, unconsumed-reservation, object-vs-reservation metadata match) but
-- gates on order-holding (NOT has_patient_access, NOT an in-progress encounter) and DUAL-LINKS
-- attachments.diagnostic_report_id AND encounter_id (encounter from the order; NULL fallback for a
-- standalone lab-held order with no encounter — D5-22).
--
-- ── Soft-remove seam (…0084) referenced here ─────────────────────────────────────────────────────────
-- attachments.status (DEFAULT 'current', CHECK includes 'entered-in-error') is created HERE — the C6
-- SELECT policy's read-back predicate AND api_lab_get_attachment_signed_url's status='current' filter
-- AND the api_list_encounter_attachments list projection all reference it, so co-locating the column
-- keeps the no-forward-reference invariant. …0084 adds ONLY the api_mark_attachment_entered_in_error
-- flip RPC (the column it flips lives here). The status='current' filter is ALSO added to the shared
-- cross-actor storage-read predicate authz.can_read_report_object (…0070) so a soft-removed file is
-- unreadable at the storage layer for a cross-actor provider too (fix-everywhere, ENGINEERING.md §2 pr.8).
--
-- ── No RLS recursion / advisor parity (ENGINEERING "What NOT to Use" / …0047) ─────────────────────────────
-- Every helper/RPC is `LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''`, fully-qualified — NEVER
-- `LANGUAGE sql` on an RLS-touching helper (a SQL DEFINER is inlined, stripping the DEFINER context →
-- RLS recursion). Every auth.uid()/current_setting is initPlan-wrapped `(SELECT …)`. The storage
-- policies reference the authz DEFINER helpers exactly as p_reports_object_select_photo (…0065) /
-- p_reports_object_select_report (…0070) reference authz.has_patient_access / can_read_report_object.
--
-- Depends on: migration 020 (public.patients), 025 (authz.is_active), 030 (public.encounters), 031/075
-- (public.service_requests + accepted_by_org/fulfillment_actor), 032 (public.diagnostic_reports — the
-- dual-link + report-ownership target), 018 (authz.audit_log / audit_row / current_role_at), 004/019
-- (public.facility_memberships — the accepted-org lab membership), 053 (public.attachments + the private
-- `reports` bucket + p_reports_object_select), 063 (public.upload_reservations + api_create_upload_target
-- + p_reports_object_insert — the reserve→verify pipeline REUSED here), 070/071 (api_list_encounter_
-- attachments + authz.can_read_report_object — CREATE OR REPLACE'd here to filter status). Portable
-- standard SQL (D-02): idempotent (ALTER … IF NOT EXISTS / CREATE OR REPLACE / DROP POLICY IF EXISTS);
-- no secrets; no clinical/file data (dev rows + bytes live ONLY in seed.sql — T-03-23 dev-seed guard).

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (0) public.attachments.status (D5-23) — the soft-remove flag. Created HERE (not …0084) so the C6
--     SELECT read-back predicate + the read-back RPC + the list projection can reference status='current'
--     with no forward reference. DEFAULT 'current' covers every existing row (no backfill). attachments
--     is already trigger-attached (…0053 attachments_audit) so a status flip is audited automatically —
--     no audit-gate change (attachments is a PHI table, never allow-listed).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.attachments
  ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'current';

ALTER TABLE public.attachments DROP CONSTRAINT IF EXISTS attachments_status_check;
ALTER TABLE public.attachments
  ADD CONSTRAINT attachments_status_check
  CHECK (status IN ('current', 'entered-in-error'));

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1a) authz.lab_holds_order_for_patient(patient) — the order-holding predicate (RESEARCH §7). TRUE iff
--      the caller is a lab_technician/lab_admin at the org that ACCEPTED a lab order for that patient.
--      This is the lab's key everywhere consent would otherwise be required (storage INSERT policy, the
--      save/read-back/soft-remove RPCs). plpgsql DEFINER search_path='' (NEVER LANGUAGE sql).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.lab_holds_order_for_patient(p_patient_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.service_requests sr
    JOIN public.facility_memberships fm ON fm.facility_id = sr.accepted_by_org
    WHERE sr.patient_id = p_patient_id
      AND sr.fulfillment_actor = 'lab'
      AND sr.accepted_by_org IS NOT NULL
      AND fm.user_id = v_uid
      AND fm.role IN ('lab_technician', 'lab_admin')
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.lab_holds_order_for_patient(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.lab_holds_order_for_patient(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1b) authz.lab_can_read_report_object(name) — the C6 read-back storage predicate. Resolves the single
--      attachments row at that object path; a soft-removed (status<>'current') OR in-flight (no row yet)
--      object is NOT readable. Otherwise TRUE iff the caller holds an order for that attachment's patient.
--      Mirrors authz.can_read_report_object (…0070) — resolve by storage_path (no foldername cast), a
--      DEFINER helper so it reads public.attachments past its self-or-bypass RLS inside a storage policy.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.lab_can_read_report_object(p_object_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_att_patient uuid;
  v_att_status  text;
BEGIN
  SELECT a.patient_id, a.status INTO v_att_patient, v_att_status
  FROM public.attachments a
  WHERE a.storage_path = p_object_name;

  IF v_att_patient IS NULL THEN
    RETURN false;   -- no attachments row (in-flight object before save, or a photo) → not readable here.
  END IF;

  -- A soft-removed file INSTANTLY loses read access (the flip alone revokes the mint — D5-23/DF-59).
  RETURN v_att_status = 'current'
     AND (SELECT authz.lab_holds_order_for_patient(v_att_patient));
END;
$$;

REVOKE ALL ON FUNCTION authz.lab_can_read_report_object(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.lab_can_read_report_object(text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_lab_create_upload_target (C7) — the ORDER-HOLDING-gated reserve. Does NOT reuse
--     api_create_upload_target (which gates has_patient_access at ~…0063:210 → a lab 403s at RESERVE).
--     SERVER-generates the path `<patient_id>/<report_id>/<uuid>.<ext>` (C5 — binds the write to the
--     order's report), whitelists the extension + caps the size, and persists a public.upload_reservations
--     row (…0063 reserve idiom) so api_lab_save_report_attachment can verify the uploaded object. NEVER
--     trusts a client path. A lab NOT holding the order → not_authorized (the DENY at the reserve step).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_lab_create_upload_target(
  p_service_request_id   uuid,
  p_diagnostic_report_id uuid,
  p_ext                  text,
  p_mime                 text,
  p_size                 bigint,
  p_sha256               text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_pid          uuid;
  v_accepted_org uuid;
  v_enc          uuid;
  v_ext          text;
  v_path         text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the order (lab orders only) + its patient / accepting org / encounter.
  SELECT sr.patient_id, sr.accepted_by_org, sr.encounter_id
    INTO v_pid, v_accepted_org, v_enc
  FROM public.service_requests sr
  WHERE sr.id = p_service_request_id
    AND sr.fulfillment_actor = 'lab';
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';   -- 0-leak: nothing to act on.
  END IF;

  -- ORDER-HOLDING gate (D5-34): the caller must be a lab staffer at the org that ACCEPTED this order.
  -- A pre-accept OR non-holding lab → not_authorized (the DENY at the RESERVE step — DF-49 bypass).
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

  -- The report MUST belong to THIS order's patient AND to THIS order (the path embeds report_id, C5).
  IF NOT EXISTS (
    SELECT 1 FROM public.diagnostic_reports dr
    WHERE dr.id = p_diagnostic_report_id
      AND dr.patient_id = v_pid
      AND dr.service_request_id = p_service_request_id
  ) THEN
    RAISE EXCEPTION 'report_not_for_order' USING ERRCODE = 'P0001';
  END IF;

  -- Extension whitelist (a lab report is a PDF or an image plate).
  v_ext := lower(p_ext);
  IF v_ext NOT IN ('pdf', 'jpg', 'jpeg', 'png') THEN
    RAISE EXCEPTION 'bad_extension' USING ERRCODE = 'P0001';
  END IF;

  -- Size cap re-validated server-side (~10 MB, belt to the client check).
  IF p_size IS NULL OR p_size <= 0 OR p_size > 10485760 THEN
    RAISE EXCEPTION 'file_too_large' USING ERRCODE = 'P0001';
  END IF;

  -- SERVER-generate the report-scoped path (C5): foldername()[1] = patient (the INSERT/SELECT policies
  -- re-gate it), foldername()[2] = report → the object is bound to this order's report, never a client path.
  v_path := v_pid::text || '/' || p_diagnostic_report_id::text || '/' || gen_random_uuid()::text || '.' || v_ext;

  -- Persist the reservation (…0063 shape). category='report' (an allowed upload_reservations category);
  -- the order's encounter (nullable — the D5-22 standalone case) travels for reference.
  INSERT INTO public.upload_reservations
    (reserved_by, patient_id, encounter_id, path, expected_mime, expected_size, expected_sha256, category)
  VALUES
    (v_uid, v_pid, v_enc, v_path, p_mime, p_size, p_sha256, 'report');

  RETURN v_path;
END;
$$;

REVOKE ALL ON FUNCTION public.api_lab_create_upload_target(uuid, uuid, text, text, bigint, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_lab_create_upload_target(uuid, uuid, text, text, bigint, text)
  TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) storage.objects INSERT policy p_reports_object_insert_lab (C7 storage) — ADDITIVE (permissive OR)
--     to the existing consent-gated p_reports_object_insert (…0063, LEFT UNTOUCHED). A lab HOLDING an
--     order for patient P may INSERT an object into reports/P/… ; a lab NOT holding it is DENIED here
--     (and has_patient_access denies it via the other policy too). foldername()[1] = the target patient.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_reports_object_insert_lab ON storage.objects;
CREATE POLICY p_reports_object_insert_lab ON storage.objects
  FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'reports'
    AND (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.lab_holds_order_for_patient(((storage.foldername(name))[1])::uuid))
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.api_lab_save_report_attachment — the metadata write. Reuses the …0063 reserve→verify
--     integrity idiom (path-root + report-path binding, unconsumed reservation, object-vs-reservation
--     metadata match) but gated on ORDER-HOLDING (NOT has_patient_access, NOT an in-progress encounter).
--     DUAL-LINKS attachments.diagnostic_report_id AND encounter_id (encounter from the order; NULL for a
--     standalone lab-held order — D5-22), status='current'. Marks the reservation consumed (single-use).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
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

  -- Path integrity: the ROOT segment MUST equal the order's patient AND the 2nd segment the report
  -- (the server generated <patient_id>/<report_id>/… — a client cannot re-point it elsewhere).
  IF (split_part(p_path, '/', 1))::uuid <> v_pid THEN
    RAISE EXCEPTION 'path_patient_mismatch' USING ERRCODE = 'P0001';
  END IF;
  IF (split_part(p_path, '/', 2))::uuid <> p_diagnostic_report_id THEN
    RAISE EXCEPTION 'path_report_mismatch' USING ERRCODE = 'P0001';
  END IF;

  -- Reservation: the path MUST have an UNCONSUMED reservation the server made (…0063 anti-tamper).
  SELECT * INTO v_res
  FROM public.upload_reservations r
  WHERE r.path = p_path AND r.consumed_at IS NULL;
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

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (5) storage.objects SELECT policy p_reports_object_select_lab (C6) — ADDITIVE (permissive OR) to the
--     existing patient-self p_reports_object_select (…0053) + cross-actor p_reports_object_select_report
--     (…0070), both LEFT UNTOUCHED. A lab HOLDING the order may SELECT (mint a signed URL for) its own
--     current report object; a lab NOT holding it CANNOT; a soft-removed (status<>'current') object is NOT
--     selectable even by the holding lab (authz.lab_can_read_report_object folds both gates).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_reports_object_select_lab ON storage.objects;
CREATE POLICY p_reports_object_select_lab ON storage.objects
  FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'reports'
    AND (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.lab_can_read_report_object(name))
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (6) public.api_lab_get_attachment_signed_url(p_attachment_id) — the order-scoped read-back chokepoint.
--     Returns the ownership-verified storage_path for a held-order attachment WHERE status='current';
--     the client mints the ~60s signed URL (createSignedUrl), re-gated by p_reports_object_select_lab.
--     Audited as a cross-actor PHI file access (one authz.audit_log READ row). A non-holding lab OR a
--     soft-removed attachment → not_authorized (0-leak). No SQL signer exists (…0053 header).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_lab_get_attachment_signed_url(p_attachment_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid         uuid;
  v_att_patient uuid;
  v_status      text;
  v_path        text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT a.patient_id, a.status, a.storage_path
    INTO v_att_patient, v_status, v_path
  FROM public.attachments a
  WHERE a.id = p_attachment_id;

  -- 0-leak: a missing OR soft-removed (status<>'current') attachment is not_authorized (read revoked).
  IF v_att_patient IS NULL OR v_status <> 'current' THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ORDER-HOLDING gate: only a lab holding an order for this patient may read the file back.
  IF NOT (SELECT authz.lab_holds_order_for_patient(v_att_patient)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- AUDIT-02: the cross-actor read-back mint is a PHI access → log ONE READ row before returning.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'attachments',
    p_attachment_id,
    'READ',
    jsonb_build_object('op', 'lab_report_signed_url_mint', 'patient_id', v_att_patient)
  );

  RETURN v_path;
END;
$$;

REVOKE ALL ON FUNCTION public.api_lab_get_attachment_signed_url(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_lab_get_attachment_signed_url(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (7) public.api_list_encounter_attachments — CREATE OR REPLACE the …0071 body VERBATIM with ONE added
--     filter: `AND a.status = 'current'` in the inner WHERE, so a soft-removed (entered-in-error) file
--     DROPS from the encounter attachment list for BOTH the patient-self and the cross-actor caller
--     (D5-23 "drop from lists"). Everything else (the DEFINER search_path='', the bypass bracket, the
--     v_is_self / is_active / has_patient_access gates, the is_provider_hidden exclusion, the sha256
--     field from …0071, the ordering + COALESCE) is unchanged.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_list_encounter_attachments(p_encounter_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid     uuid;
  v_patient uuid;
  v_is_self boolean;
  v_result  jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT e.patient_id INTO v_patient
  FROM public.encounters e
  WHERE e.id = p_encounter_id;
  IF v_patient IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  v_is_self := (SELECT authz.is_patient_self(v_patient));

  IF NOT v_is_self THEN
    IF NOT (SELECT authz.is_active(v_uid)) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    IF NOT (SELECT authz.has_patient_access(v_patient, 'labs')) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  SELECT COALESCE(jsonb_agg(item ORDER BY created_at DESC NULLS LAST), '[]'::jsonb)
  INTO v_result
  FROM (
    SELECT a.created_at,
           jsonb_build_object(
             'id',         a.id,
             'title',      a.title,
             'mime',       a.mime,
             'size_bytes', a.size_bytes,
             'category',   a.category,
             'sha256',     a.sha256,
             'created_at', a.created_at
           ) AS item
    FROM public.attachments a
    WHERE a.encounter_id = p_encounter_id
      AND a.status = 'current'                        -- D5-23: a soft-removed file drops from the list.
      AND (
        v_is_self
        OR NOT authz.is_provider_hidden('attachment', a.id, v_patient)
      )
  ) att;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_encounter_attachments(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_encounter_attachments(uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (8) authz.can_read_report_object — CREATE OR REPLACE the …0070 body VERBATIM with ONE added condition:
--     `AND v_att_status = 'current'`, so a soft-removed report object is unreadable at the storage layer
--     for a cross-actor provider too (fix-everywhere, ENGINEERING.md §2 principle 8 + D5-23 "revoke its storage
--     SELECT"). Non-regressing: a live report is status='current'; a vaulted one is still excluded by
--     is_provider_hidden (proven in write_storage_test 33/37). The patient-self policy is not touched.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.can_read_report_object(p_name text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_att_id      uuid;
  v_att_patient uuid;
  v_att_status  text;
BEGIN
  SELECT a.id, a.patient_id, a.status INTO v_att_id, v_att_patient, v_att_status
  FROM public.attachments a
  WHERE a.storage_path = p_name;

  IF v_att_id IS NULL THEN
    RETURN false;   -- photos / unreserved / in-flight objects: no attachments row → not selectable here.
  END IF;

  RETURN v_att_status = 'current'                     -- D5-23: a soft-removed file is not selectable.
     AND (SELECT authz.is_active((SELECT auth.uid())))
     AND (SELECT authz.has_patient_access(v_att_patient, 'labs'))
     AND NOT authz.is_provider_hidden('attachment', v_att_id, v_att_patient);
END;
$$;

REVOKE ALL ON FUNCTION authz.can_read_report_object(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.can_read_report_object(text) TO authenticated;
