-- Migration 071 (Quick task 260709-bs2) — ATTACHMENT DE-DUPE CONTROLS (FILE-01/FILE-02).
-- Adds the two backend seams the client duplicate-file-detection flow needs, WITHOUT weakening
-- any write-Storage integrity gate:
--   (A) api_list_encounter_attachments now ALSO emits each row's sha256 (the content fingerprint)
--       so the client can content-match a freshly-picked file against what is already on the visit.
--   (B) api_save_attachment gains a trailing `p_allow_duplicate boolean DEFAULT false`. When TRUE it
--       SKIPS the sha256 de-dupe branch ONLY — so identical bytes fall through to a GENUINE new
--       attachments row (the "Add anyway" second-copy case). EVERY other gate is unchanged and runs
--       regardless of the flag; the DEFAULT false preserves the existing 8-named-param client call.
--
-- ── Why the DROP of the old 8-arg api_save_attachment is SAFE ──────────────────────────────────
-- A trailing parameter cannot be added by CREATE OR REPLACE alone (that would leave the 8-arg
-- function in place and make named-param calls ambiguous). api_save_attachment is only ever invoked
-- via a client RPC (upload_repository.dart uploadAttachment + setPatientPhoto); NO SQL object —
-- policy, trigger, view, or other function — references it, so dropping the 8-arg overload and
-- re-creating the single 9-arg version leaves no ambiguous overload and no dangling dependency.
--
-- ── FILE-01/02 preserved (no gate weakened — the whole point of this migration) ────────────────
-- The 9-arg api_save_attachment RE-EMITS every existing gate byte-for-byte: not_authenticated,
-- path_patient_mismatch, the reservation lookup (unreserved_path), the reservation-vs-declared
-- metadata check (object_metadata_mismatch), the storage.objects object verify
-- (object_not_found / object_metadata_mismatch), the size cap, the is_active + has_patient_access
-- consent gate, the photo-pointer branch, the encounter-in-progress
-- (linked_encounter_locked_or_invalid) gate, the single-use reservation consume, and the final
-- INSERT + RETURN. The ONLY behavioural change is the de-dupe branch's condition:
-- `IF p_sha256 IS NOT NULL` → `IF NOT p_allow_duplicate AND p_sha256 IS NOT NULL`. The list RPC's
-- self-or-cross-actor gate + is_provider_hidden exclusion are copied verbatim (a vaulted/hidden
-- row is still excluded before its sha256 is emitted → no new disclosure).
--
-- Depends on: migration 020 (public.patients), 025 (authz.is_active / is_patient_self), 030
-- (public.encounters), 038/065 (authz.has_patient_access), 053 (public.attachments + reports bucket),
-- 063 (api_save_attachment + upload_reservations), 065 (authz.is_provider_hidden), 070
-- (api_list_encounter_attachments). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE /
-- DROP FUNCTION IF EXISTS); no secrets; no clinical/dev data.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (A) public.api_list_encounter_attachments(p_encounter_id) — copy of the …0070 body VERBATIM with
--     exactly ONE added field in the inner jsonb_build_object: 'sha256', a.sha256. Same single-uuid
--     signature (CREATE OR REPLACE, no drop). Everything else is unchanged: plpgsql DEFINER
--     search_path='', the wumi.bypass_audit_lock set/reset bracket, the v_is_self branch, the
--     is_active + has_patient_access not_authorized gates, the is_provider_hidden exclusion, the
--     created_at DESC ordering, and the COALESCE to '[]'.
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

  -- Derive the patient FROM the encounter (never a client-trusted pid; encounter_not_found if absent).
  SELECT e.patient_id INTO v_patient
  FROM public.encounters e
  WHERE e.id = p_encounter_id;
  IF v_patient IS NULL THEN
    RAISE EXCEPTION 'encounter_not_found' USING ERRCODE = 'P0001';
  END IF;

  v_is_self := (SELECT authz.is_patient_self(v_patient));

  -- Cross-actor gate (the SAME shape as api_get_report_signed_url's provider path): a suspended provider
  -- keeps their membership → gate is_active first; then the consent/treatment/posture grant.
  IF NOT v_is_self THEN
    IF NOT (SELECT authz.is_active(v_uid)) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
    IF NOT (SELECT authz.has_patient_access(v_patient, 'labs')) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- Read the encounter's attachments under the self-or-bypass SELECT policy (…0053). A cross-actor caller
  -- needs the transaction-local bypass to see rows they don't own (the …0059 projection idiom); a hidden /
  -- vaulted row is STILL excluded by is_provider_hidden below (the bypass never lifts that).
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
-- (B) public.api_save_attachment — DROP the old 8-arg overload, then CREATE the 9-arg version. The body
--     is the …0063 body byte-for-byte with ONE behavioural change: the sha256 de-dupe branch now runs
--     only WHEN NOT p_allow_duplicate. Every integrity/consent/immutability gate is re-emitted unchanged.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP FUNCTION IF EXISTS public.api_save_attachment(uuid, text, text, bigint, text, uuid, text, text);

CREATE OR REPLACE FUNCTION public.api_save_attachment(
  p_patient_id     uuid,
  p_path           text,
  p_mime           text,
  p_size           bigint,
  p_sha256         text,
  p_encounter_id   uuid DEFAULT NULL,
  p_category       text DEFAULT 'report',
  p_title          text DEFAULT NULL,
  p_allow_duplicate boolean DEFAULT false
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
  -- CHANGED (…0071): skipped when p_allow_duplicate — a deliberate "Add anyway" second copy (Case 2)
  -- lets identical bytes fall through to a genuine new attachments row.
  IF NOT p_allow_duplicate AND p_sha256 IS NOT NULL THEN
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

REVOKE ALL ON FUNCTION public.api_save_attachment(uuid, text, text, bigint, text, uuid, text, text, boolean)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_save_attachment(uuid, text, text, bigint, text, uuid, text, text, boolean)
  TO authenticated;
