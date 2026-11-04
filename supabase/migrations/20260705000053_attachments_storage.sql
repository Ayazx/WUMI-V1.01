-- Migration 053 (Phase 3, Plan 03-06) — report-file metadata + private Storage READ (PAT-04).
--   public.attachments                     — report-file metadata (PHI-adjacent: self-or-bypass RLS + audit trigger).
--   private `reports` bucket               — the object bytes live here; NEVER public.
--   storage.objects RLS (reports bucket)   — owner-only READ via (storage.foldername(name))[1] = patient-id.
--   public.api_get_report_signed_url(uuid) — DEFINER; ownership-gated → returns the caller's OWN attachment's
--                                            storage_path so the client mints a short-TTL signed URL for it.
--
-- ── The Six-Hard-Parts #3 secure-file pattern, READ-ONLY (ENGINEERING.md; RESEARCH.md Pattern 5) ────────────────
-- This is the FIRST Supabase Storage usage in the repo — there is no prior `storage.objects` policy to copy,
-- so this file establishes the private-bucket + foldername() ownership pattern (D3-25/26/27). Upload/write is
-- Phase 4 (FILE-01/02) — Phase 3 is strictly READ: NO client INSERT/UPDATE/DELETE policy on the bucket or on
-- `attachments`, and NO create-URL/upload RPC.
--
-- ── attachments = the clinical-table template (…0033), MINUS the write path ────────────────────────────────
-- attachments is PHI-adjacent (it names + points at a patient's report file), so it copies the …0033/…0032
-- clinical-table shape: ENABLE RLS + a self-or-bypass SELECT policy (the owner reads self; a DEFINER RPC reads
-- via the transaction-local `wumi.bypass_audit_lock` bracket) + `GRANT SELECT … TO authenticated` (NO patient
-- write policy — upload is Phase 4) + the `attachments_audit AFTER INSERT OR UPDATE OR DELETE` audit trigger +
-- idx_attachments_patient_id + an index on diagnostic_report_id. There is no coded column, so no composite FK.
--
-- ── Why the RPC returns the storage_path, not a URL string (VERIFIED against the local + cloud storage) ────
-- Supabase Storage mints signed URLs in the Storage SERVICE (the Go `storage-api`), not in Postgres — there is
-- NO `storage.create_signed_url()` SQL function in the storage schema (verified locally: the only storage
-- functions are search/foldername/filename/can_insert_object/…; `create_signed_url` does not exist). Reproducing
-- the storage HMAC signer inside plpgsql would require the storage JWT secret as a GUC (not exposed) and would
-- be a fragile, non-cloud-portable re-implementation of a signer the client SDK already calls correctly. So the
-- SECURE, cloud-portable, standard-practice shape is a TWO-LAYER ownership boundary:
--   (1) `api_get_report_signed_url` (DEFINER) is the ownership CHOKEPOINT: it resolves the caller's own
--       patient_id and returns the storage_path ONLY for an attachment the caller owns (else RAISE
--       not_authorized) — a non-owner never even learns the object path.
--   (2) The client then calls `supabase.storage.from('reports').createSignedUrl(path, 60)` (the Storage API),
--       which INDEPENDENTLY re-checks ownership against the `storage.objects` SELECT policy below
--       (foldername()[1] = the caller's patient-id) before it will mint a ~60s URL — so even the path alone is
--       useless to a non-owner (the mint is denied by RLS), and the bucket is private (no unsigned access).
-- Both layers deny a non-owner; both hold identically on cloud (no local-only Docker/config dependency, D-02).
-- The ~60s TTL is applied client-side at the `createSignedUrl(path, 60)` call (Pitfall 6 short-lived URL).
--
-- Depends on: migration 020 (public.patients), migration 032 (public.diagnostic_reports FK target),
-- migration 018 (authz.audit_row), migration 025 (authz.is_patient_self / is_active — the self-or-bypass RLS),
-- the storage schema (storage.buckets / storage.objects / storage.foldername — provided by the Storage
-- extension on every env). Portable standard SQL (D-02): idempotent (IF NOT EXISTS / CREATE OR REPLACE /
-- ON CONFLICT / DROP POLICY IF EXISTS); no secrets; no clinical/file data (the dev sample rows + bytes live
-- ONLY in seed.sql, never here — T-03-23 dev-seed-leakage guard).

-- ════════════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.attachments — report-file metadata (self-or-bypass RLS + audit trigger; NO patient write path).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.attachments (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id            uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  diagnostic_report_id  uuid REFERENCES public.diagnostic_reports(id) ON DELETE SET NULL,
  storage_path          text NOT NULL,   -- the object path in the private `reports` bucket: <patient_id>/…/<uuid>.<ext>
  mime                  text,
  size_bytes            bigint,
  sha256                text,
  title                 text,
  uploaded_by           uuid REFERENCES auth.users(id),
  created_at            timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_attachments_patient_id
  ON public.attachments (patient_id);
CREATE INDEX IF NOT EXISTS idx_attachments_diagnostic_report_id
  ON public.attachments (diagnostic_report_id);

ALTER TABLE public.attachments ENABLE ROW LEVEL SECURITY;

-- SELECT: the owner reads their own attachment rows; a DEFINER RPC reads via the transaction-local bypass
-- bracket (identical to the …0033/…0032 clinical-table self-or-bypass shape). NO patient write policy — upload
-- is Phase 4 (a clinician/lab-gated write path arrives then; a patient never writes an attachment row here).
DROP POLICY IF EXISTS p_attachments_select ON public.attachments;
CREATE POLICY p_attachments_select ON public.attachments
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

GRANT SELECT ON public.attachments TO authenticated;

-- Audit trigger (PHI-adjacent → the append-only immutable audit trail, D2-18). AFTER INSERT/UPDATE/DELETE so a
-- future (Phase-4) upload/curation write is recorded even though the owner's own SELECTs are not (self-reads
-- unaudited, D2-15 — a SELECT does not fire an AFTER-row trigger anyway).
DROP TRIGGER IF EXISTS attachments_audit ON public.attachments;
CREATE TRIGGER attachments_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.attachments
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ════════════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) The PRIVATE `reports` bucket (public=false) — created idempotently. NEVER public (Pitfall 6 / T-03-20).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO storage.buckets (id, name, public)
VALUES ('reports', 'reports', false)
ON CONFLICT (id) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) storage.objects RLS for the `reports` bucket — OWNER-ONLY READ (Phase 3; cross-actor is Phase 4).
--     Path convention: <patient_id>/<...>/<uuid>.<ext>  ⇒  (storage.foldername(name))[1] = the owning patient's
--     id (storage.foldername is 1-BASED). A SELECT policy admits an object only when its first path segment is
--     the caller's own patient row → only the owner can list/read (and therefore sign) their folder. NO client
--     INSERT/UPDATE/DELETE policy: the bucket is read-only in Phase 3 (upload is Phase 4 with its own gate).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_reports_object_select ON storage.objects;
CREATE POLICY p_reports_object_select ON storage.objects
  FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'reports'
    AND (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.is_patient_self(((storage.foldername(name))[1])::uuid))
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.api_get_report_signed_url(p_attachment_id) — the ownership chokepoint.
--     Resolves the caller's own patient_id; returns the storage_path ONLY for an attachment the caller owns
--     (else RAISE not_authorized). The client mints the ~60s signed URL for that path via the Storage API
--     (which the storage.objects RLS above re-checks). NO audit READ row (self-read, D2-15). See the header for
--     why this returns the path, not a URL string (there is no storage.create_signed_url SQL function).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_report_signed_url(p_attachment_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_patient_id uuid;
  v_path       text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the caller's OWN patient row (the owner can only ever reach their own report file).
  SELECT p.id INTO v_patient_id FROM public.patients p WHERE p.user_id = v_uid;
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'no_patient_record' USING ERRCODE = 'P0001';
  END IF;

  -- Ownership check: the attachment MUST belong to the caller. A non-owned (or non-existent) id → not_authorized
  -- (0-leak: the caller never learns the object path of someone else's report).
  SELECT a.storage_path
  INTO   v_path
  FROM   public.attachments a
  WHERE  a.id = p_attachment_id
    AND  a.patient_id = v_patient_id;

  IF v_path IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Return the ownership-verified object path. The client mints the short-TTL (~60s) signed URL for it via the
  -- Storage API; the storage.objects SELECT policy (3) independently re-gates that mint on foldername()[1].
  RETURN v_path;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_report_signed_url(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_report_signed_url(uuid) TO authenticated;
