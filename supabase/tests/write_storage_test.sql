-- ════════════════════════════════════════════════════════════════════════════
-- Phase-4 · WRITE-STORAGE gate (FILE-01/02 / D4-28..30) — the FIRST write-Storage,
-- the write mirror of the Phase-3 read side (…0053). GREENED BY PLAN 07.
-- (Plan 08 worklist + Plan 09 signed-URL vault-exclusion stay skip-gated below.)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves (RESEARCH §Pattern 5, the Validation map):
--   • the server GENERATES the path <patient_id>/[photo/]<uuid>.<ext> (never client-trusted);
--   • the storage.objects INSERT policy re-gates foldername()[1] via has_patient_access — a
--     CONSENTED provider may upload into the patient folder; a NON-consented provider is DENIED;
--   • api_create_upload_target reserves the server path + expected metadata; a bad extension /
--     oversize / a finalized-encounter target is rejected;
--   • api_save_attachment does NOT trust the client — it verifies the uploaded object against
--     storage.objects + the reservation, and rejects path_patient_mismatch / unreserved_path /
--     object_not_found / object_metadata_mismatch;
--   • a provider-uploaded attachment is visible to the patient (self) immediately;
--   • the patient photo is set against the canonical pointer (D4-09).
--
-- JWT context per test user (mirrors clinical_write_rpc_test.sql):
--   SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims','{"sub":"<uuid>"}',true);
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(40);

-- ── Anchors: the Phase-3 READ side + the NEW write mirror both present ────────
SELECT ok(
  to_regclass('public.attachments') IS NOT NULL,
  '(1) public.attachments exists (…0053 read side + …0063 write columns)');
SELECT ok(
  EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'reports'),
  '(2) the private `reports` bucket exists — uploads land in the SAME bucket');
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'public' AND p.proname = 'api_get_report_signed_url'),
  '(3) api_get_report_signed_url exists (…0053 read chokepoint) — reused for viewing uploads');
SELECT ok(
  EXISTS (SELECT 1 FROM information_schema.columns
          WHERE table_schema = 'public' AND table_name = 'attachments'
            AND column_name = 'encounter_id'),
  '(4) attachments.encounter_id EXISTS — Plan 07 added the encounter link');
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'public' AND p.proname = 'api_save_attachment'),
  '(5) public.api_save_attachment EXISTS — the verify-against-storage metadata write');
SELECT ok(
  EXISTS (SELECT 1 FROM pg_policies
          WHERE schemaname = 'storage' AND tablename = 'objects'
            AND policyname = 'p_reports_object_insert'),
  '(6) the storage.objects INSERT policy p_reports_object_insert EXISTS — the cross-actor-under-consent upload gate');
SELECT ok(
  to_regclass('public.upload_reservations') IS NOT NULL,
  '(7) public.upload_reservations EXISTS — the server records intent so the write is verified against it');
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'public' AND p.proname = 'api_create_upload_target'),
  '(8) public.api_create_upload_target EXISTS — the server-owned path reservation');

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained → cloud-portable). Prefixes a7…/f7…/b7…
--   a7…01  provider DOCTOR @ f7…01 (holds encounter.write → opens a grant-minting encounter)
--   a7…02  provider DOCTOR @ f7…02 (a DIFFERENT facility → NON-consented for b7…01)
--   a7…03  the patient's own account (self-photo + immediate-visibility)
--   b7…01  a CLAIMED patient (user_id = a7…03) at f7…01
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000001','authenticated','authenticated','up_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000002','authenticated','authenticated','up_otherfac@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000003','authenticated','authenticated','up_patient@test.wumi'),
  -- a7…04: a SUSPENDED doctor @ f7…01 — the is_active bypass fixture (gap-closure).
  ('00000000-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000004','authenticated','authenticated','up_suspended@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f7000000-0000-0000-0000-000000000001','Upload Test Facility A'),
  ('f7000000-0000-0000-0000-000000000002','Upload Test Facility B');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a7000000-0000-0000-0000-000000000001','f7000000-0000-0000-0000-000000000001','doctor'),
  ('a7000000-0000-0000-0000-000000000002','f7000000-0000-0000-0000-000000000002','doctor'),
  ('a7000000-0000-0000-0000-000000000004','f7000000-0000-0000-0000-000000000001','doctor');

-- Deactivate a7…04 (trigger created it active). The schema's only non-active coarse status is
-- 'pending' (…0003 CHECK: status IN ('active','pending')) → is_active()=false. It KEEPS its f7…01
-- doctor membership, so has_patient_access branch-2 (via the in-progress up_enc at f7…01) would
-- pass — ONLY is_active() refuses it on the write-Storage RPCs. Remove that gate and (29)/(30) pass.
UPDATE authz.user_coarse_roles SET status = 'pending'
  WHERE user_id = 'a7000000-0000-0000-0000-000000000004';

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b7000000-0000-0000-0000-000000000001','a7000000-0000-0000-0000-000000000003', authz.issue_app_id(),
        'Upload', 'Target', 'female', '1990-05-06');

-- ── As the treating DOCTOR (a7…01): open an in-progress encounter (mints the …0038 grant) ──
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT set_config('wumi.up_enc',
  public.api_save_encounter(
    'b7000000-0000-0000-0000-000000000001',
    'f7000000-0000-0000-0000-000000000001',
    'AMB', 'Upload visit', NULL, NULL, NULL, NULL, NULL)::text, true);

-- (9) api_create_upload_target GENERATES a server path rooted at the patient id (never client-trusted).
SELECT set_config('wumi.up_rep',
  public.api_create_upload_target(
    'b7000000-0000-0000-0000-000000000001', 'pdf', 'application/pdf', 1000, 'sha-report-aaa',
    current_setting('wumi.up_enc')::uuid, 'report'), true);
SELECT ok(
  split_part(current_setting('wumi.up_rep'), '/', 1) = 'b7000000-0000-0000-0000-000000000001',
  '(9) api_create_upload_target returns a SERVER-generated path rooted at the patient id (never client-trusted)');

-- (10) a bad extension is rejected at reservation.
SELECT throws_ok(
  $$SELECT public.api_create_upload_target('b7000000-0000-0000-0000-000000000001','exe','application/x-msdownload',1000,'x',current_setting('wumi.up_enc')::uuid,'report')$$,
  'P0001', 'bad_extension',
  '(10) api_create_upload_target rejects a non-whitelisted extension (bad_extension)');

-- (11) an oversize file is rejected server-side at reservation (~10 MB cap, T-04-26).
SELECT throws_ok(
  $$SELECT public.api_create_upload_target('b7000000-0000-0000-0000-000000000001','pdf','application/pdf',20971520,'x',current_setting('wumi.up_enc')::uuid,'report')$$,
  'P0001', 'file_too_large',
  '(11) api_create_upload_target rejects a > ~10MB size (file_too_large)');

-- (12) the CONSENTED provider may INSERT the object into the patient folder (the INSERT policy admits).
--      This doubles as the object-setup for the save below (simulates uploadToSignedUrl).
SELECT lives_ok(
  format($f$INSERT INTO storage.objects (bucket_id, name, owner, owner_id, metadata)
            VALUES ('reports', %L, 'a7000000-0000-0000-0000-000000000001',
                    'a7000000-0000-0000-0000-000000000001',
                    jsonb_build_object('size', 1000, 'mimetype', 'application/pdf'))$f$,
         current_setting('wumi.up_rep')),
  '(12) a CONSENTED provider INSERT into the patient folder is ADMITTED by p_reports_object_insert');

-- (13) a NON-consented provider (a7…02 @ the other facility, no grant for b7…01) is DENIED by the policy.
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$INSERT INTO storage.objects (bucket_id, name, owner, metadata)
      VALUES ('reports', 'b7000000-0000-0000-0000-000000000001/hijack.pdf',
              'a7000000-0000-0000-0000-000000000002',
              jsonb_build_object('size', 10, 'mimetype', 'application/pdf'))$$,
  '42501', NULL,
  '(13) a NON-consented provider INSERT into the patient folder is DENIED by RLS (42501)');

-- (14) … and api_create_upload_target itself refuses the non-consented provider (not_authorized).
SELECT throws_ok(
  $$SELECT public.api_create_upload_target('b7000000-0000-0000-0000-000000000001','jpg','image/jpeg',100,'x',NULL,'photo')$$,
  'P0001', 'not_authorized',
  '(14) api_create_upload_target refuses a non-consented caller (not_authorized)');

-- ── Back as the treating DOCTOR: save the reserved+uploaded object ──
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- (15) api_save_attachment verifies the object + reservation and records the attachment row.
--      (The row is checked RLS-bypassed below — the attachments SELECT policy is self-or-bypass, so
--      the uploading provider cannot see it via a direct select; the patient can, test 16.)
SELECT set_config('wumi.up_att',
  public.api_save_attachment(
    'b7000000-0000-0000-0000-000000000001', current_setting('wumi.up_rep'),
    'application/pdf', 1000, 'sha-report-aaa',
    current_setting('wumi.up_enc')::uuid, 'report', 'CBC report')::text, true);
RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM public.attachments
          WHERE id = current_setting('wumi.up_att')::uuid
            AND encounter_id = current_setting('wumi.up_enc')::uuid
            AND category = 'report'
            AND storage_path = current_setting('wumi.up_rep')),
  '(15) api_save_attachment recorded the attachment linked to the in-progress encounter + category');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- (17) an UNRESERVED path (root ok, but no reservation) is rejected.
SELECT throws_ok(
  $$SELECT public.api_save_attachment('b7000000-0000-0000-0000-000000000001',
      'b7000000-0000-0000-0000-000000000001/never-reserved.pdf','application/pdf',10,'x',
      current_setting('wumi.up_enc')::uuid,'report',NULL)$$,
  'P0001', 'unreserved_path',
  '(17) api_save_attachment rejects an UNRESERVED path (unreserved_path)');

-- (18) a path whose ROOT segment ≠ the patient id is rejected (Review HIGH path traversal).
SELECT throws_ok(
  $$SELECT public.api_save_attachment('b7000000-0000-0000-0000-000000000001',
      'aaaaaaaa-0000-0000-0000-000000000099/x.pdf','application/pdf',10,'x',
      current_setting('wumi.up_enc')::uuid,'report',NULL)$$,
  'P0001', 'path_patient_mismatch',
  '(18) api_save_attachment rejects a path whose root segment ≠ the patient uuid (path_patient_mismatch)');

-- (19) a reserved path whose object is MISSING from storage.objects is rejected.
SELECT set_config('wumi.up_missing',
  public.api_create_upload_target(
    'b7000000-0000-0000-0000-000000000001', 'pdf', 'application/pdf', 500, 'sha-missing',
    current_setting('wumi.up_enc')::uuid, 'report'), true);
SELECT throws_ok(
  format($f$SELECT public.api_save_attachment('b7000000-0000-0000-0000-000000000001',%L,
            'application/pdf',500,'sha-missing',current_setting('wumi.up_enc')::uuid,'report',NULL)$f$,
         current_setting('wumi.up_missing')),
  'P0001', 'object_not_found',
  '(19) api_save_attachment rejects a reserved path whose object is missing from storage.objects (object_not_found)');

-- (20) an object whose ACTUAL metadata (size) differs from the reservation is rejected.
SELECT set_config('wumi.up_bad',
  public.api_create_upload_target(
    'b7000000-0000-0000-0000-000000000001', 'pdf', 'application/pdf', 500, 'sha-bad',
    current_setting('wumi.up_enc')::uuid, 'report'), true);
SELECT lives_ok(
  format($f$INSERT INTO storage.objects (bucket_id, name, owner, owner_id, metadata)
            VALUES ('reports', %L, 'a7000000-0000-0000-0000-000000000001',
                    'a7000000-0000-0000-0000-000000000001',
                    jsonb_build_object('size', 999999, 'mimetype', 'application/pdf'))$f$,
         current_setting('wumi.up_bad')),
  '(20a) object uploaded with a size that does NOT match the reservation');
SELECT throws_ok(
  format($f$SELECT public.api_save_attachment('b7000000-0000-0000-0000-000000000001',%L,
            'application/pdf',500,'sha-bad',current_setting('wumi.up_enc')::uuid,'report',NULL)$f$,
         current_setting('wumi.up_bad')),
  'P0001', 'object_metadata_mismatch',
  '(20b) api_save_attachment rejects an object whose metadata ≠ the reservation (object_metadata_mismatch)');

-- (21) PHOTO (D4-09) as the PATIENT (self, branch 0): reserve → upload → save updates the canonical pointer.
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT set_config('wumi.up_photo',
  public.api_create_upload_target(
    'b7000000-0000-0000-0000-000000000001', 'jpg', 'image/jpeg', 400, 'sha-photo',
    NULL, 'photo'), true);
SELECT lives_ok(
  format($f$INSERT INTO storage.objects (bucket_id, name, owner, owner_id, metadata)
            VALUES ('reports', %L, 'a7000000-0000-0000-0000-000000000003',
                    'a7000000-0000-0000-0000-000000000003',
                    jsonb_build_object('size', 400, 'mimetype', 'image/jpeg'))$f$,
         current_setting('wumi.up_photo')),
  '(21a) the patient uploads their own photo object (self-consented, branch 0)');
SELECT public.api_save_attachment(
  'b7000000-0000-0000-0000-000000000001', current_setting('wumi.up_photo'),
  'image/jpeg', 400, 'sha-photo', NULL, 'photo', NULL);
RESET ROLE;
SELECT is(
  (SELECT fhir_extensions ->> 'photo_path' FROM public.patients
     WHERE id = 'b7000000-0000-0000-0000-000000000001'),
  current_setting('wumi.up_photo'),
  '(21b) the patient-set photo updated the CANONICAL pointer patients.fhir_extensions->>photo_path (D4-09)');

-- (16) the provider-uploaded report is visible to the PATIENT (self) IMMEDIATELY (self-or-bypass, D4-30).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT is(
  (SELECT count(*)::int FROM public.attachments
     WHERE patient_id = 'b7000000-0000-0000-0000-000000000001'
       AND id = current_setting('wumi.up_att')::uuid),
  1,
  '(16) the provider-uploaded attachment is visible to the patient (self) immediately (D4-30)');

-- ════════════════════════════════════════════════════════════════════════════
-- GAP-CLOSURE (Phase-4 audit) — sha256 de-dupe (…0063 lines 353-362) + the is_active
-- SUSPENDED-provider gate on the write-Storage RPCs. Run WHILE up_enc is still
-- in-progress (before the finalize in test 22).
-- ════════════════════════════════════════════════════════════════════════════

-- ── (27-28) sha256 DE-DUPE: a second save of the SAME bytes for the SAME patient RETURNS the
--    existing attachment id and inserts NO duplicate row (idempotent re-upload). ─────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- Reserve a NEW server path but with the SAME sha256 as the report saved in (15) ('sha-report-aaa').
SELECT set_config('wumi.up_dup',
  public.api_create_upload_target(
    'b7000000-0000-0000-0000-000000000001', 'pdf', 'application/pdf', 1000, 'sha-report-aaa',
    current_setting('wumi.up_enc')::uuid, 'report'), true);

-- Place the (identical-bytes) object at the new path — the consented doctor's INSERT is admitted.
INSERT INTO storage.objects (bucket_id, name, owner, owner_id, metadata)
  VALUES ('reports', current_setting('wumi.up_dup'), 'a7000000-0000-0000-0000-000000000001',
          'a7000000-0000-0000-0000-000000000001',
          jsonb_build_object('size', 1000, 'mimetype', 'application/pdf'));

-- Save again with the same (patient_id, sha256) → the de-dupe branch returns the EXISTING id.
SELECT set_config('wumi.up_dedup',
  public.api_save_attachment(
    'b7000000-0000-0000-0000-000000000001', current_setting('wumi.up_dup'),
    'application/pdf', 1000, 'sha-report-aaa',
    current_setting('wumi.up_enc')::uuid, 'report', 'CBC report (re-upload)')::text, true);

SELECT is(
  current_setting('wumi.up_dedup'),
  current_setting('wumi.up_att'),
  '(27) a second api_save_attachment with the same (patient_id, sha256) RETURNS the existing attachment id (de-dupe, …0063)');

RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.attachments
     WHERE patient_id = 'b7000000-0000-0000-0000-000000000001' AND sha256 = 'sha-report-aaa'),
  1,
  '(28) … and NO duplicate attachments row was inserted for the identical bytes (the de-dupe is real)');

-- ── (38-39) ALLOW-DUPLICATE (quick task 260709-bs2, …0071): a p_allow_duplicate=true save of the SAME
--    bytes for the SAME patient SKIPS the sha256 de-dupe branch and creates a GENUINE second attachments
--    row — the "Add anyway" deliberate second copy (Case 2). Run WHILE up_enc is still in-progress (after
--    the DEFAULT de-dupe proof in 27-28, before the finalize in 22). Targets a NEW path + a NEW row, so it
--    does NOT disturb tests 33/36/37 (which key off up_rep's path / up_att's id only). ──────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- Reserve a NEW server path but with the SAME sha256 as the report saved in (15) ('sha-report-aaa').
SELECT set_config('wumi.up_dup2',
  public.api_create_upload_target(
    'b7000000-0000-0000-0000-000000000001', 'pdf', 'application/pdf', 1000, 'sha-report-aaa',
    current_setting('wumi.up_enc')::uuid, 'report'), true);

-- Place the identical-bytes object at the new path — the consented doctor's INSERT is admitted.
INSERT INTO storage.objects (bucket_id, name, owner, owner_id, metadata)
  VALUES ('reports', current_setting('wumi.up_dup2'), 'a7000000-0000-0000-0000-000000000001',
          'a7000000-0000-0000-0000-000000000001',
          jsonb_build_object('size', 1000, 'mimetype', 'application/pdf'));

-- Save again with the same (patient_id, sha256) but p_allow_duplicate = true (positional 9th arg) →
-- the de-dupe is SKIPPED, so a NEW attachment id is returned (never the existing up_att id).
SELECT set_config('wumi.up_dup2_id',
  public.api_save_attachment(
    'b7000000-0000-0000-0000-000000000001', current_setting('wumi.up_dup2'),
    'application/pdf', 1000, 'sha-report-aaa',
    current_setting('wumi.up_enc')::uuid, 'report', 'CBC (deliberate 2nd copy)', true)::text, true);

SELECT isnt(
  current_setting('wumi.up_dup2_id'),
  current_setting('wumi.up_att'),
  '(38) a p_allow_duplicate=true save of identical bytes RETURNS a NEW attachment id (de-dupe SKIPPED, Case 2, …0071)');

RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.attachments
     WHERE patient_id = 'b7000000-0000-0000-0000-000000000001' AND sha256 = 'sha-report-aaa'),
  2,
  '(39) … and a GENUINE second attachments row now exists for the identical bytes (allow_duplicate skips the de-dupe)');

-- ── (29-30) the is_active SUSPENDED-provider gate on api_save_attachment + api_create_upload_target.
--    a7…04 keeps its f7…01 doctor membership (so has_patient_access branch-2 via the in-progress
--    up_enc would pass); ONLY is_active refuses it — a genuine bypass test. ──────────────────────
-- Reserve + place an object AS THE ACTIVE DOCTOR that the suspended save below will target
-- (the save's reservation lookup is not scoped to the reserver, so a suspended caller CAN reach
-- the consent gate — where is_active must refuse it).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.up_susp',
  public.api_create_upload_target(
    'b7000000-0000-0000-0000-000000000001', 'pdf', 'application/pdf', 700, 'sha-susp',
    current_setting('wumi.up_enc')::uuid, 'report'), true);
INSERT INTO storage.objects (bucket_id, name, owner, owner_id, metadata)
  VALUES ('reports', current_setting('wumi.up_susp'), 'a7000000-0000-0000-0000-000000000001',
          'a7000000-0000-0000-0000-000000000001',
          jsonb_build_object('size', 700, 'mimetype', 'application/pdf'));

-- Act as the SUSPENDED provider.
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT throws_ok(
  format($f$SELECT public.api_save_attachment('b7000000-0000-0000-0000-000000000001',%L,
            'application/pdf',700,'sha-susp',current_setting('wumi.up_enc')::uuid,'report',NULL)$f$,
         current_setting('wumi.up_susp')),
  'P0001', 'not_authorized',
  '(29) api_save_attachment refuses a SUSPENDED provider (is_active gate — the branch-2 grant alone would pass)');
SELECT throws_ok(
  $$SELECT public.api_create_upload_target('b7000000-0000-0000-0000-000000000001','pdf','application/pdf',800,'sha-x',
      current_setting('wumi.up_enc')::uuid,'report')$$,
  'P0001', 'not_authorized',
  '(30) api_create_upload_target refuses a SUSPENDED provider (is_active gate)');

RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- (31-35) VIEW-FILES read path (quick task 260709-9sm, …0070). Run WHILE up_enc is
-- still IN-PROGRESS (before the finalize in test 22), so the treating doctor's grant
-- is the branch-2 treatment grant. Proves: the list RPC exists + lists the saved
-- report for the treating clinician with the right shape; the SAME clinician can
-- SELECT the report OBJECT from storage.objects under the new additive policy
-- (so createSignedUrl/download succeed on-device); and a cross-facility clinician is
-- DENIED at BOTH layers (RPC raises + 0 storage rows).
-- ════════════════════════════════════════════════════════════════════════════
SELECT ok(
  EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'public' AND p.proname = 'api_list_encounter_attachments'),
  '(31) public.api_list_encounter_attachments EXISTS — the View-files read RPC');

-- As the treating DOCTOR (a7…01): the list contains the saved up_att report with the {id,title,mime,
-- size_bytes,category,created_at} shape.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  EXISTS (
    SELECT 1
    FROM jsonb_array_elements(
           public.api_list_encounter_attachments(current_setting('wumi.up_enc')::uuid)) AS a
    WHERE a ->> 'id' = current_setting('wumi.up_att')
      AND a ->> 'category' = 'report'
      AND a ? 'title' AND a ? 'mime' AND a ? 'size_bytes' AND a ? 'created_at'),
  '(32) the treating clinician''s list contains the saved report (up_att) with the correct shape');

-- (40) the list element for up_att also carries its sha256 (…0071) — the content fingerprint the client
--      content-matches a freshly-picked file against (a vaulted/hidden row is still excluded first, so no
--      new disclosure). Targets up_att's id specifically (the deliberate 2nd copy shares the same digest).
SELECT ok(
  EXISTS (
    SELECT 1
    FROM jsonb_array_elements(
           public.api_list_encounter_attachments(current_setting('wumi.up_enc')::uuid)) AS a
    WHERE a ->> 'id' = current_setting('wumi.up_att')
      AND a ? 'sha256'
      AND a ->> 'sha256' = 'sha-report-aaa'),
  '(40) the treating clinician''s list element for up_att carries sha256 = the stored digest (…0071)');

-- The treating clinician can SELECT the up_att object from storage.objects under p_reports_object_select_report.
SELECT is(
  (SELECT count(*)::int FROM storage.objects
     WHERE bucket_id = 'reports' AND name = current_setting('wumi.up_rep')),
  1,
  '(33) the treating clinician can SELECT the report object from storage.objects (the new additive policy → createSignedUrl/download succeed)');

-- The CROSS-FACILITY doctor (a7…02: member of f7…02, no grant/consent for b7…01) is denied at BOTH layers.
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  format($f$SELECT public.api_list_encounter_attachments(%L)$f$, current_setting('wumi.up_enc')),
  'P0001', 'not_authorized',
  '(34) a cross-facility clinician''s list RPC RAISES not_authorized');
SELECT is(
  (SELECT count(*)::int FROM storage.objects
     WHERE bucket_id = 'reports' AND name = current_setting('wumi.up_rep')),
  0,
  '(35) a cross-facility clinician SELECTs 0 report objects from storage.objects (RLS denies the mint)');
RESET ROLE;

-- (22) child-write immutability: finalize the encounter, then a new upload target on it is rejected.
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_finalize_encounter(current_setting('wumi.up_enc')::uuid);
SELECT throws_ok(
  $$SELECT public.api_create_upload_target('b7000000-0000-0000-0000-000000000001','pdf','application/pdf',100,'x',current_setting('wumi.up_enc')::uuid,'report')$$,
  'P0001', 'linked_encounter_locked_or_invalid',
  '(22) an upload target on a FINALIZED encounter raises linked_encounter_locked_or_invalid (child-write immutability, HIGH #1)');

RESET ROLE;

-- ── (Plan 09 — DF-54) the signed-URL MINT is the read-side access decision: it EXCLUDES a vaulted
--    attachment even from an otherwise-consented provider (…0065 cross-actor path). The finalized
--    encounter's treatment grant is gone, so grant the provider an EXPLICIT 'labs' consent (branch 1),
--    vault the saved report, then the provider's mint RAISES not_authorized (is_vault_blocked at mint
--    time — a stale grant cannot fetch bytes of a since-vaulted file; FILE-02 gap closed). ──────────────
RESET ROLE;
INSERT INTO public.consents (patient_id, grantee_type, grantee_user_id, scope, category, status)
VALUES ('b7000000-0000-0000-0000-000000000001','provider','a7000000-0000-0000-0000-000000000001',
        'category','labs','active');
INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
VALUES ('b7000000-0000-0000-0000-000000000001','attachment', current_setting('wumi.up_att')::uuid)
ON CONFLICT (patient_id, resource_type, resource_id) DO NOTHING;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  format($f$SELECT public.api_get_report_signed_url(%L)$f$, current_setting('wumi.up_att')),
  'P0001', 'not_authorized',
  '(23) the signed-URL mint EXCLUDES a VAULTED attachment even from a consented provider (is_vault_blocked at mint time — FILE-02 gap closed by Plan 09 …0065)');
RESET ROLE;

-- ── (36-37) VIEW-FILES + FILE-02 at BOTH layers (quick task 260709-9sm, …0070). up_att is now VAULTED
--    (test 23 setup) and a7…01 holds the explicit 'labs' consent — so has_patient_access still passes, but
--    is_provider_hidden('attachment', up_att, …) holds. Prove the vaulted attachment is EXCLUDED from the
--    treating clinician's list RPC AND its storage object is not selectable → no FILE-02 regression. ──────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM jsonb_array_elements(
           public.api_list_encounter_attachments(current_setting('wumi.up_enc')::uuid)) AS a
    WHERE a ->> 'id' = current_setting('wumi.up_att')),
  '(36) the treating clinician''s list EXCLUDES the now-VAULTED attachment (is_provider_hidden at the list RPC)');
SELECT is(
  (SELECT count(*)::int FROM storage.objects
     WHERE bucket_id = 'reports' AND name = current_setting('wumi.up_rep')),
  0,
  '(37) the treating clinician SELECTs 0 for the VAULTED report object from storage.objects (is_provider_hidden at the storage layer — FILE-02 not regressed)');
RESET ROLE;

-- ── (Plan 08 — D4-02) the AUDITED clinician worklist (…0064) surfaces the patient this provider just
--    documented + uploaded against today — the upload's work is discoverable on the daily worklist
--    (write→worklist linkage). The worklist's FULL audited-read contract (draft/today/order counts, the
--    ONE administrative 'READ' row, minimal labels, vault exclusion) is proven in
--    clinical_write_rpc_test.sql (37–42); here we prove the linkage with the SAME upload fixtures — as
--    the uploading provider a7…01, today_patients contains b7…01. (Replaces the earlier stale skip whose
--    "worklist surfaces the attachment" framing never matched the shipped RPC, which lists
--    patients/orders/drafts, not attachments — Phase-4 close: no skip-gated behaviour remains.) ────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  EXISTS (
    SELECT 1
    FROM jsonb_array_elements(
           public.api_get_clinician_worklist(NULL) -> 'today_patients') AS tp
    WHERE tp ->> 'id' = 'b7000000-0000-0000-0000-000000000001'),
  '(24) the AUDITED clinician worklist surfaces the patient this provider documented + uploaded against '
  'today (write→worklist linkage; full worklist contract proven in clinical_write_rpc_test 37–42)');
RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
