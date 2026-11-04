-- ════════════════════════════════════════════════════════════════════════════
-- Phase-3 report signed-URL gate — PAT-04 (Plan 03-06 …0053; GREEN)
-- ════════════════════════════════════════════════════════════════════════════
-- Asserts the report-file access boundary Plan 03-06 (…0053) builds:
--   • public.attachments — report-file metadata (self-or-bypass RLS + audit trigger,
--     NO patient write policy — upload is Phase 4).
--   • private `reports` bucket (public=false) + a storage.objects SELECT policy
--     gating (storage.foldername(name))[1] = the caller's patient-id (owner-only read).
--   • public.api_get_report_signed_url(p_attachment_id uuid) — DEFINER; resolves the
--     caller's own patient_id and returns their attachment's storage_path (the client
--     mints a ~60s signed URL for it via the Storage API, which the storage RLS below
--     re-gates); a non-owner is DENIED (not_authorized), an unauth caller
--     not_authenticated (RESEARCH.md Pattern 5 / Pitfall 6).
--
-- Storage signs URLs in the storage SERVICE (there is NO storage.create_signed_url
-- SQL function), so the RPC is the ownership CHOKEPOINT returning the verified path;
-- the ~60s TTL is applied client-side at createSignedUrl(path, 60). This test asserts
-- the SQL boundary (ownership + storage RLS); the TTL is covered by the client repo.
--
-- Fixed UUID cohort (readable prefix e4…, distinct per file):
--   e4…01  reportOwner    (owns patient b4…01, owns attachment af…01)
--   e4…02  reportOutsider (a different patient — must be DENIED the path)
--   b4…01  the owner's patient row
--   af…01  the owner's attachment
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(11);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures — an owner patient (+ their attachment) and an outsider patient.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000001','authenticated','authenticated','reportowner@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e4000000-0000-0000-0000-000000000002','authenticated','authenticated','reportoutsider@test.wumi');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name)
VALUES
  ('b4000000-0000-0000-0000-000000000001','e4000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Report', 'Owner'),
  ('b4000000-0000-0000-0000-000000000002','e4000000-0000-0000-0000-000000000002', authz.issue_app_id(), 'Report', 'Outsider');

-- The owner's attachment — path convention <patient_id>/<uuid>.pdf so foldername()[1]
-- is the owner's patient id.
INSERT INTO public.attachments (id, patient_id, storage_path, mime, title)
VALUES (
  'af000000-0000-0000-0000-000000000001',
  'b4000000-0000-0000-0000-000000000001',
  'b4000000-0000-0000-0000-000000000001/report-1.pdf',
  'application/pdf', 'Blood test report'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) The attachments table + signed-URL RPC exist (contract shape).
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. public.attachments table exists.
SELECT has_table(
  'public', 'attachments',
  '(1) PAT-04 public.attachments table exists (report-file metadata)'
);

-- 2. attachments.storage_path column exists (the path the signed URL is minted for).
SELECT has_column(
  'public', 'attachments', 'storage_path',
  '(2) PAT-04 attachments.storage_path column exists (the private-bucket object path)'
);

-- 3. public.api_get_report_signed_url(uuid) exists.
SELECT has_function(
  'public', 'api_get_report_signed_url', ARRAY['uuid'],
  '(3) PAT-04 public.api_get_report_signed_url(uuid) exists (ownership-gated signed-URL RPC)'
);

-- 4. It is SECURITY DEFINER (mints/resolves after a server-side ownership check).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_get_report_signed_url'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(4) PAT-04 api_get_report_signed_url is SECURITY DEFINER (server-side ownership check + mint)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) attachments RLS discipline: audit trigger present, NO patient write policy.
-- ══════════════════════════════════════════════════════════════════════════════

-- 5. attachments has the AFTER-row audit trigger (append-only immutable trail, D2-18).
SELECT isnt_empty(
  $$SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
     WHERE c.relname = 'attachments' AND t.tgname = 'attachments_audit' AND NOT t.tgisinternal$$,
  '(5) PAT-04 attachments has the attachments_audit AFTER trigger'
);

-- 6. attachments has NO client write policy (INSERT/UPDATE/DELETE) — upload is Phase 4.
SELECT is(
  (SELECT count(*)::int FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'attachments' AND cmd <> 'SELECT'),
  0,
  '(6) PAT-04 attachments has NO patient write policy (read-only in Phase 3; upload = Phase 4)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) The `reports` bucket is PRIVATE + has an owner-only storage.objects SELECT policy.
-- ══════════════════════════════════════════════════════════════════════════════

-- 7. The reports bucket exists and is PRIVATE (public = false; Pitfall 6 / T-03-20).
SELECT is(
  (SELECT public FROM storage.buckets WHERE id = 'reports'),
  false,
  '(7) PAT-04 the reports bucket exists and is PRIVATE (public=false — never world-readable)'
);

-- 8. There is a storage.objects SELECT policy for the reports bucket gating on foldername().
SELECT isnt_empty(
  $$SELECT 1 FROM pg_policies
     WHERE schemaname = 'storage' AND tablename = 'objects'
       AND cmd = 'SELECT'
       AND (qual ILIKE '%reports%' AND qual ILIKE '%foldername%')$$,
  '(8) PAT-04 storage.objects has a reports SELECT policy gating on foldername() (owner-only read)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) Owner gets their path; unauth → not_authenticated; non-owner → not_authorized.
-- ══════════════════════════════════════════════════════════════════════════════

-- 9. An UNAUTHENTICATED call RAISEs not_authenticated (no anon leak).
SELECT throws_ok(
  $$SELECT public.api_get_report_signed_url('af000000-0000-0000-0000-000000000001')$$,
  'P0001',
  'not_authenticated',
  '(9) PAT-04 an unauthenticated call is rejected (not_authenticated)'
);

-- 10. The OWNER gets a non-null storage_path for their own attachment (which the client
--     then signs for ~60s via the Storage API).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e4000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(
  (SELECT public.api_get_report_signed_url('af000000-0000-0000-0000-000000000001')),
  'b4000000-0000-0000-0000-000000000001/report-1.pdf',
  '(10) PAT-04 the owner gets their attachment''s storage_path (client mints the ~60s signed URL)'
);

-- 11. A NON-OWNER (different patient) is DENIED — the RPC RAISEs not_authorized rather
--     than leaking the object path of someone else's report.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e4000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_report_signed_url('af000000-0000-0000-0000-000000000001')$$,
  'P0001',
  'not_authorized',
  '(11) PAT-04 a non-owner is DENIED (not_authorized) — no path for someone else''s report'
);

SELECT * FROM finish();

ROLLBACK;
