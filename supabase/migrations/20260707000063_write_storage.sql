-- Migration 063 (Phase 4, Plan 04-07) — WRITE-STORAGE (FILE-01/02, D4-28..30).
-- The FIRST write-Storage: the write mirror of the Phase-3 read side (…0053). A clinician
-- uploads a report file (PDF/image) into the private, consent-scoped `reports` bucket via a
-- SERVER-RESERVED path whose object is server-VERIFIED against storage.objects + a reservation;
-- and a patient photo (D4-09) is set/changed against a canonical pointer, from BOTH the provider
-- (treatment grant) and the patient (self) sides.
--
-- ── The Six-Hard-Parts #3 secure-file pattern, WRITE side (never trust the client) ────────────
-- The read side (…0053) established: private `reports` bucket, storage.objects SELECT policy on
-- foldername()[1]=patient_id, attachments self-or-bypass, api_get_report_signed_url returns the
-- path, the client mints the ~60s signed URL. This migration adds the WRITE mirror:
--   (1) a storage.objects INSERT policy (cross-actor upload UNDER consent — has_patient_access,
--       not just is_patient_self);
--   (2) public.upload_reservations — the SERVER's record of intent (server path + expected
--       size/MIME/hash/category/encounter) so the metadata write can be verified against it;
--   (3) public.api_create_upload_target — GENERATES the server-owned path (NEVER trust the client)
--       + reserves the expected metadata + asserts the encounter is in-progress (clinical) / gates
--       has_patient_access (all);
--   (4) public.api_save_attachment — VERIFIES the uploaded object against storage.objects (existence
--       + size + mimetype) AND against the reservation, enforces path_patient_mismatch + the
--       in-progress gate + the size cap + sha256 de-dupe, then records the attachments metadata row
--       (clinical) OR updates the canonical patient photo pointer (photo).
--
-- ── Review corrections landed here ────────────────────────────────────────────────────────────
-- • Consensus HIGH #2 / T-04-49 (Storage integrity): api_save_attachment does NOT trust client
--   p_path/p_mime/p_size/p_sha256. A server-side RESERVATION (api_create_upload_target) persists the
--   server path + expected metadata; api_save_attachment verifies the uploaded object against
--   storage.objects (existence + size + mimetype match the reservation) AND that the client-declared
--   metadata equals the reservation's expected values; an unreserved path is rejected (Review HIGH).
-- • Review HIGH (path traversal / T-04-25): api_save_attachment raises path_patient_mismatch when
--   (split_part(p_path,'/',1))::uuid <> p_patient_id; the storage.objects INSERT policy re-gates
--   foldername()[1] against has_patient_access — a non-consented provider upload is denied.
-- • Consensus HIGH #1/#2 (T-04-50): the attachment write derives patient/encounter ownership FROM
--   the reservation/encounter and asserts the linked encounter is in-progress
--   (linked_encounter_locked_or_invalid); a provider-uploaded file is visible to the patient (self)
--   immediately (the attachments SELECT policy stays self-or-bypass; is_vault_blocked still applies).
-- • Review MEDIUM (D4-09): the patient-photo set/change flow uses the SAME reserve→verify path against
--   a canonical pointer (patients.fhir_extensions->>'photo_path') — written by BOTH the provider
--   (treatment grant, branch 2) and the patient (self, branch 0), read the same way everywhere.
--
-- ── Why NO signed-URL SQL function (mint stays client-side, like the read side) ────────────────
-- There is NO storage.create_signed_url / create_signed_upload_url SQL function (…0053 header lines
-- 22-35 documents this). The client mints the signed UPLOAD url via the Storage API
-- (createSignedUploadUrl → uploadToSignedUrl), which the storage.objects INSERT policy below
-- independently re-gates on foldername()[1]. The server only RESERVES the path + VERIFIES the result.
--
-- Depends on: migration 020 (public.patients — photo pointer target), 025 (authz.is_active /
-- is_patient_self), 030 (public.encounters — the clinical-attachment container), 038
-- (has_patient_access branch 2 — the treatment grant an upload runs under), 018 (authz.audit_row),
-- 053 (public.attachments + the private `reports` bucket + the storage.objects SELECT policy this
-- mirrors). Portable standard SQL (D-02): idempotent (IF NOT EXISTS / CREATE OR REPLACE / DROP
-- POLICY IF EXISTS); no secrets; no clinical/file data (dev sample rows + bytes live ONLY in seed.sql
-- + the dev-only Storage-API upload script — T-03-23 dev-seed-leakage guard).

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) storage.objects INSERT policy for the `reports` bucket — cross-actor upload UNDER consent.
--     The read side (…0053) gates is_patient_self; the WRITE mirror gates has_patient_access (a
--     clinician uploads to a CONSENTED patient, not just self — branch 2 treatment grant; a patient
--     uploads their own photo — branch 0). Path convention <patient_id>/…/<uuid>.<ext> ⇒
--     foldername()[1] = the target patient's id (storage.foldername is 1-BASED). A non-consented
--     provider's INSERT is DENIED here even if it somehow bypassed the RPC (Review HIGH, T-04-25).
-- ════════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_reports_object_insert ON storage.objects;
CREATE POLICY p_reports_object_insert ON storage.objects
  FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'reports'
    AND (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_patient_access(((storage.foldername(name))[1])::uuid, 'labs'))
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.upload_reservations — the SERVER's record of an intended upload (Review HIGH). Records
--     the server-generated path + the EXPECTED size/MIME/hash/category/encounter so api_save_attachment
--     can verify the uploaded object AND the client-declared metadata against a trusted source. A row
--     is CONSUMED once its metadata write succeeds (single-use). Self-scoped RLS + AFTER audit trigger.
-- ════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.upload_reservations (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reserved_by      uuid NOT NULL REFERENCES auth.users(id),
  patient_id       uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  encounter_id     uuid REFERENCES public.encounters(id) ON DELETE CASCADE,  -- NULL for a photo
  path             text NOT NULL UNIQUE,          -- the SERVER-generated object path (never client)
  expected_mime    text NOT NULL,
  expected_size    bigint NOT NULL,
  expected_sha256  text,
  category         text NOT NULL CHECK (category IN ('report', 'scan', 'referral', 'other', 'photo')),
  created_at       timestamptz NOT NULL DEFAULT now(),
  consumed_at      timestamptz                    -- set when the metadata write consumes it (single-use)
);

CREATE INDEX IF NOT EXISTS idx_upload_reservations_reserved_by
  ON public.upload_reservations (reserved_by);
CREATE INDEX IF NOT EXISTS idx_upload_reservations_patient_id
  ON public.upload_reservations (patient_id);

ALTER TABLE public.upload_reservations ENABLE ROW LEVEL SECURITY;

-- SELECT: the reserver reads their OWN reservations (defence-in-depth; the DEFINER RPCs do the real
-- work). NO client INSERT/UPDATE/DELETE policy — api_create_upload_target / api_save_attachment are
-- the only writers (DEFINER, owner-privileged).
DROP POLICY IF EXISTS p_upload_reservations_select ON public.upload_reservations;
CREATE POLICY p_upload_reservations_select ON public.upload_reservations
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND reserved_by = (SELECT auth.uid())
  );

GRANT SELECT ON public.upload_reservations TO authenticated;

DROP TRIGGER IF EXISTS upload_reservations_audit ON public.upload_reservations;
CREATE TRIGGER upload_reservations_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.upload_reservations
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.attachments — the write-side additive columns (D4-30). encounter_id links the file to
--     the in-progress encounter it was uploaded during; category classifies it. uploaded_by already
--     exists (…0053 line 57). The SELECT policy stays self-or-bypass (…0053) — a provider-uploaded
--     file is visible to the patient (self) immediately; is_vault_blocked('attachment',…) (…0055)
--     still applies on the audited read.
-- ════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.attachments
  ADD COLUMN IF NOT EXISTS encounter_id uuid REFERENCES public.encounters(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS category     text CHECK (category IN ('report', 'scan', 'referral', 'other'));

CREATE INDEX IF NOT EXISTS idx_attachments_encounter_id
  ON public.attachments (encounter_id);

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.api_create_upload_target — RESERVE a server-owned path + the expected metadata.
--     NEVER trusts a client path: it GENERATES <patient_id>/[photo/]<uuid>.<ext>. For a clinical
--     category it derives ownership FROM the encounter + asserts the encounter is in-progress
--     (linked_encounter_locked_or_invalid); for a photo it needs no encounter. Both gate
--     is_active + has_patient_access(p_patient_id,'labs') (the same gate as the storage INSERT policy).
--     Whitelists the extension + caps the size, then persists the reservation and returns the path.
-- ════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_create_upload_target(
  p_patient_id   uuid,
  p_ext          text,
  p_mime         text,
  p_size         bigint,
  p_sha256       text,
  p_encounter_id uuid DEFAULT NULL,
  p_category     text DEFAULT 'report'
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_ext    text;
  v_epid   uuid;
  v_estat  text;
  v_path   text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF p_category NOT IN ('report', 'scan', 'referral', 'other', 'photo') THEN
    RAISE EXCEPTION 'bad_category' USING ERRCODE = 'P0001';
  END IF;

  -- Extension whitelist. A photo is an image only (never a PDF); a clinical attachment may be a PDF.
  v_ext := lower(p_ext);
  IF p_category = 'photo' THEN
    IF v_ext NOT IN ('jpg', 'jpeg', 'png') THEN
      RAISE EXCEPTION 'bad_extension' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF v_ext NOT IN ('pdf', 'jpg', 'jpeg', 'png') THEN
      RAISE EXCEPTION 'bad_extension' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- Size cap re-validated server-side (belt to the client's ~10 MB check, T-04-26).
  IF p_size IS NULL OR p_size <= 0 OR p_size > 10485760 THEN
    RAISE EXCEPTION 'file_too_large' USING ERRCODE = 'P0001';
  END IF;

  -- Clinical categories live inside an in-progress encounter (D4-19 mandatory container). Derive
  -- ownership FROM the encounter (never a client-trusted pid) + assert it is still in-progress.
  IF p_category <> 'photo' THEN
    IF p_encounter_id IS NULL THEN
      RAISE EXCEPTION 'encounter_required' USING ERRCODE = 'P0001';
    END IF;
    SELECT e.patient_id, e.status INTO v_epid, v_estat
    FROM public.encounters e WHERE e.id = p_encounter_id;
    IF v_epid IS NULL THEN
      RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
    END IF;
    IF v_epid <> p_patient_id THEN
      RAISE EXCEPTION 'path_patient_mismatch' USING ERRCODE = 'P0001';
    END IF;
    IF v_estat <> 'in-progress' THEN
      RAISE EXCEPTION 'linked_encounter_locked_or_invalid' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- Consent gate (the same predicate the storage.objects INSERT policy re-checks). A non-consented
  -- provider is refused here; a patient uploading their OWN photo passes via is_patient_self (branch 0).
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_patient_access(p_patient_id, 'labs')) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- GENERATE the server-owned path (never trust the client, T-04-25). A photo lives under a
  -- dedicated <pid>/photo/ prefix (still foldername()[1] = pid, so the INSERT policy re-gates it).
  IF p_category = 'photo' THEN
    v_path := p_patient_id::text || '/photo/' || gen_random_uuid()::text || '.' || v_ext;
  ELSE
    v_path := p_patient_id::text || '/' || gen_random_uuid()::text || '.' || v_ext;
  END IF;

  INSERT INTO public.upload_reservations
    (reserved_by, patient_id, encounter_id, path, expected_mime, expected_size, expected_sha256, category)
  VALUES
    (v_uid, p_patient_id, p_encounter_id, v_path, p_mime, p_size, p_sha256, p_category);

  RETURN v_path;
END;
$$;

REVOKE ALL ON FUNCTION public.api_create_upload_target(uuid, text, text, bigint, text, uuid, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_upload_target(uuid, text, text, bigint, text, uuid, text)
  TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (5) public.api_save_attachment — the metadata write. Does NOT trust the client (T-04-49): it
--     verifies path integrity + the reservation + the uploaded object (against storage.objects) before
--     recording anything. For a clinical category it inserts an attachments row linked to the
--     in-progress encounter (immediately visible to the patient/self); for a photo it updates the
--     canonical patient photo pointer. Marks the reservation consumed (single-use).
-- ════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_save_attachment(
  p_patient_id   uuid,
  p_path         text,
  p_mime         text,
  p_size         bigint,
  p_sha256       text,
  p_encounter_id uuid DEFAULT NULL,
  p_category     text DEFAULT 'report',
  p_title        text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid;
  v_res       public.upload_reservations%ROWTYPE;
  v_obj_size  bigint;
  v_obj_mime  text;
  v_epid      uuid;
  v_estat     text;
  v_existing  uuid;
  v_id        uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Path integrity (Review HIGH, T-04-25): the path's ROOT folder segment MUST equal the patient id.
  IF (split_part(p_path, '/', 1))::uuid <> p_patient_id THEN
    RAISE EXCEPTION 'path_patient_mismatch' USING ERRCODE = 'P0001';
  END IF;

  -- Reservation (Review HIGH, T-04-49): the path MUST have an UNCONSUMED reservation the server made.
  SELECT * INTO v_res
  FROM public.upload_reservations r
  WHERE r.path = p_path AND r.consumed_at IS NULL;
  IF v_res.id IS NULL THEN
    RAISE EXCEPTION 'unreserved_path' USING ERRCODE = 'P0001';
  END IF;

  -- The client-declared metadata MUST equal what it reserved (it cannot lie about the payload it is
  -- recording). patient/encounter/category/size/mime/hash are all fixed at reservation time.
  IF v_res.patient_id <> p_patient_id
     OR v_res.category <> p_category
     OR v_res.expected_size <> p_size
     OR v_res.expected_mime IS DISTINCT FROM p_mime
     OR v_res.expected_sha256 IS DISTINCT FROM p_sha256
     OR v_res.encounter_id IS DISTINCT FROM p_encounter_id THEN
    RAISE EXCEPTION 'object_metadata_mismatch' USING ERRCODE = 'P0001';
  END IF;

  -- Object verification (T-04-49): the uploaded object MUST exist in storage.objects and its ACTUAL
  -- metadata (size + mimetype, set by the Storage API on upload) MUST match the reservation's expected
  -- values. A missing object → object_not_found; a size/mimetype mismatch → object_metadata_mismatch.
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

  -- Size cap re-validated at save (belt, T-04-26).
  IF p_size > 10485760 THEN
    RAISE EXCEPTION 'file_too_large' USING ERRCODE = 'P0001';
  END IF;

  -- Consent gate (same predicate as the storage.objects INSERT policy).
  IF NOT (SELECT authz.is_active(v_uid))
     OR NOT (SELECT authz.has_patient_access(p_patient_id, 'labs')) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── Photo (D4-09): update the CANONICAL pointer (patients.fhir_extensions->>'photo_path'). Not an
  --    attachments row — a photo is identity, not a clinical report (it must not appear in the reports
  --    list). Written identically by the provider (grant) and the patient (self); read the same way.
  IF p_category = 'photo' THEN
    UPDATE public.patients
      SET fhir_extensions = jsonb_set(
            COALESCE(fhir_extensions, '{}'::jsonb), '{photo_path}', to_jsonb(p_path)),
          updated_at = now()
      WHERE id = p_patient_id;
    UPDATE public.upload_reservations SET consumed_at = now() WHERE id = v_res.id;
    RETURN p_patient_id;
  END IF;

  -- ── Clinical attachment: derive ownership FROM the encounter + assert it is still in-progress
  --    (child-write immutability, consensus HIGH #1/#2, T-04-50). A finalized encounter's attachments
  --    are immutable; a wrong-patient encounter is a path mismatch.
  SELECT e.patient_id, e.status INTO v_epid, v_estat
  FROM public.encounters e WHERE e.id = p_encounter_id;
  IF v_epid IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;
  IF v_epid <> p_patient_id THEN
    RAISE EXCEPTION 'path_patient_mismatch' USING ERRCODE = 'P0001';
  END IF;
  IF v_estat <> 'in-progress' THEN
    RAISE EXCEPTION 'linked_encounter_locked_or_invalid' USING ERRCODE = 'P0001';
  END IF;

  -- sha256 de-dupe: the SAME bytes for the SAME patient never create a duplicate metadata row
  -- (idempotent — a retried save returns the existing attachment). The reservation is still consumed.
  IF p_sha256 IS NOT NULL THEN
    SELECT a.id INTO v_existing
    FROM public.attachments a
    WHERE a.patient_id = p_patient_id AND a.sha256 = p_sha256
    LIMIT 1;
    IF v_existing IS NOT NULL THEN
      UPDATE public.upload_reservations SET consumed_at = now() WHERE id = v_res.id;
      RETURN v_existing;
    END IF;
  END IF;

  INSERT INTO public.attachments
    (patient_id, storage_path, mime, size_bytes, sha256, title, encounter_id, category, uploaded_by)
  VALUES
    (p_patient_id, p_path, p_mime, p_size, p_sha256, p_title, p_encounter_id, p_category, v_uid)
  RETURNING id INTO v_id;

  UPDATE public.upload_reservations SET consumed_at = now() WHERE id = v_res.id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.api_save_attachment(uuid, text, text, bigint, text, uuid, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_save_attachment(uuid, text, text, bigint, text, uuid, text, text)
  TO authenticated;
