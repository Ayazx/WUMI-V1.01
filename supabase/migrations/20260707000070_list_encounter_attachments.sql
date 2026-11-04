-- Migration 070 (Quick task 260709-9sm) — VIEW-FILES read path (FILE-01/FILE-02).
-- Turns the clinician "Upload file" surface into a "View files" surface by adding the MISSING READ
-- side: (1) a list RPC that returns an in-progress encounter's already-saved attachments, and (2) the
-- cross-actor STORAGE-object read policy that lets a treating/consented clinician actually mint a
-- signed URL for those bytes — WITHOUT reopening the FILE-02 vault boundary.
--
-- ── WHY the storage policy is needed (the gap this closes) ─────────────────────────────────────────
-- The write side (…0063) + the cross-actor signed-URL MINT (…0065 api_get_report_signed_url) already
-- exist: a treating clinician's api_get_report_signed_url RETURNS the ownership-verified storage_path
-- (audited, is_provider_hidden-applied). BUT the client's next step —
-- `storage.from('reports').createSignedUrl(path)` — is RE-GATED by the storage.objects SELECT policies,
-- and today those are:
--   • p_reports_object_select        (…0053): is_patient_self(foldername()[1])                 — PATIENT-SELF only.
--   • p_reports_object_select_photo  (…0065): foldername()[2]='photo' AND has_patient_access…  — the PHOTO folder only.
-- There is NO cross-actor SELECT policy for a general report object, so the clinician's createSignedUrl /
-- download is DENIED at the storage layer even though the RPC handed back the path. This migration adds
-- the additive (permissive OR) report-object SELECT policy that closes that gap.
--
-- ── FILE-02 is preserved at BOTH layers (the vault boundary — DF-49 lesson) ────────────────────────
-- The new policy is gated on the SAME cross-actor predicate the mint uses AND on authz.is_provider_hidden
-- ('attachment', …): a record_shares-hidden OR a vaulted-unless-revealed attachment is NOT selectable
-- from storage.objects even by an otherwise-authorized treating clinician — so a since-vaulted / patient
-- -hidden file cannot have its bytes fetched. The list RPC applies the identical exclusion. The pgTAP in
-- write_storage_test.sql proves the deny at BOTH the list RPC AND the storage object.
--
-- ── No double-audit (the list is metadata for an already-opened, already-audited encounter) ────────
-- api_list_encounter_attachments writes NO audit READ row: the record/treatment open (…0059) already
-- logged the cross-actor READ, and listing attachment METADATA for that open is not a new PHI disclosure.
-- The file-BYTES mint stays separately audited inside api_get_report_signed_url (…0065, unchanged).
--
-- ── No RLS recursion / advisor parity (ENGINEERING "What NOT to Use" / …0047) ───────────────────────────
-- Both new functions are LANGUAGE plpgsql SECURITY DEFINER SET search_path='' (NEVER LANGUAGE sql — a
-- SQL DEFINER is inlined, stripping the DEFINER context → RLS recursion). Every auth.uid() is
-- initPlan-wrapped ((SELECT auth.uid())) so the cloud advisor stays clean. can_read_report_object lives
-- in `authz` and is referenced directly by the storage policy exactly like authz.has_patient_access is
-- by p_reports_object_select_photo (…0065) — REVOKE FROM PUBLIC/anon, GRANT EXECUTE TO authenticated.
--
-- Depends on: migration 020 (public.patients), 025 (authz.is_active / is_patient_self), 030
-- (public.encounters), 038/065 (authz.has_patient_access — the cross-actor gate), 053 (public.attachments
-- + the reports bucket + p_reports_object_select), 063 (attachments.encounter_id / category), 065
-- (authz.is_provider_hidden — the shared per-item deny + api_get_report_signed_url cross-actor mint).
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE / DROP POLICY IF EXISTS / CREATE INDEX IF
-- NOT EXISTS); no secrets; no clinical/dev data.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_list_encounter_attachments(p_encounter_id) — list the encounter's saved attachments.
--     Ownership is derived FROM the encounter (never a client-trusted patient id). Two shapes, mirroring
--     api_get_report_signed_url (…0065): the PATIENT-SELF sees ALL of the encounter's rows (no cross-actor
--     exclusion — hiding an item FROM PROVIDERS never hides it from the patient); a cross-actor caller is
--     gated is_active + has_patient_access(patient,'labs') and each row is excluded when
--     authz.is_provider_hidden('attachment', id, patient). Returns a jsonb ARRAY of
--     {id, title, mime, size_bytes, category, created_at} newest-first (COALESCE to '[]'). NO audit row.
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
-- (2) authz.can_read_report_object(p_name) — the per-object storage read predicate. Resolves the single
--     public.attachments row at that storage path; returns false when none (a photo has no attachments row
--     → excluded here, handled by its own policy; an unreserved / in-flight object is likewise excluded).
--     Otherwise: is_active(caller) AND has_patient_access(patient,'labs') AND NOT is_provider_hidden — so a
--     cross-facility provider (0 grant) is denied and a vaulted/hidden attachment is denied at the storage
--     layer too (FILE-02 preserved). plpgsql DEFINER search_path='' (never LANGUAGE sql). Referenced by
--     the storage policy exactly like authz.has_patient_access is by p_reports_object_select_photo.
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
BEGIN
  SELECT a.id, a.patient_id INTO v_att_id, v_att_patient
  FROM public.attachments a
  WHERE a.storage_path = p_name;

  IF v_att_id IS NULL THEN
    RETURN false;   -- photos / unreserved / in-flight objects: no attachments row → not selectable here.
  END IF;

  RETURN (SELECT authz.is_active((SELECT auth.uid())))
     AND (SELECT authz.has_patient_access(v_att_patient, 'labs'))
     AND NOT authz.is_provider_hidden('attachment', v_att_id, v_att_patient);
END;
$$;

REVOKE ALL ON FUNCTION authz.can_read_report_object(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.can_read_report_object(text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) storage.objects SELECT policy p_reports_object_select_report — ADDITIVE (permissive OR) to the
--     existing patient-self (…0053) + photo (…0065) policies; it NEVER narrows them. A treating/consented
--     clinician may now SELECT (and therefore createSignedUrl / download) a NON-hidden report object. The
--     idx_attachments_storage_path index keeps can_read_report_object's per-object lookup an index scan.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_reports_object_select_report ON storage.objects;
CREATE POLICY p_reports_object_select_report ON storage.objects
  FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'reports'
    AND (SELECT authz.can_read_report_object(name))
  );

CREATE INDEX IF NOT EXISTS idx_attachments_storage_path
  ON public.attachments (storage_path);
