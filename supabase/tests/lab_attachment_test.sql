-- ════════════════════════════════════════════════════════════════════════════
-- Phase-5 Labs Vertical — LAB ATTACHMENT gate (LAB-03, D5-22/23 + §7) · GREENED 05-07.
-- ════════════════════════════════════════════════════════════════════════════
-- Proves the load-bearing lab file-upload path (migrations …0083/…0084):
--   • RESERVE (C7) — a lab HOLDING an accepted order gets a SERVER-generated path
--       `<patient_id>/<report_id>/<uuid>.<ext>` (C5); a lab NOT holding it → not_authorized
--       (the DENY at the reserve step — api_lab_create_upload_target, NOT api_create_upload_target).
--   • STORAGE INSERT (C7 storage) — the holding lab CAN insert the object into reports/P/… (the new
--       order-scoped p_reports_object_insert_lab admits it); a NON-holding lab CANNOT (42501) — the
--       DF-49 bypass assertion, not just the allow.
--   • DUAL-LINK (D5-22) — a lab-saved attachment populates BOTH diagnostic_report_id AND encounter_id;
--       a STANDALONE lab-held order (no encounter) uses the NULL-encounter fallback.
--   • READ-BACK (C6) — the holding lab CAN select (mint a signed URL for) its own current report object
--       (the new p_reports_object_select_lab); a NON-holding lab CANNOT; api_lab_get_attachment_signed_url
--       returns the path for the holder + writes ONE audit READ row, and DENYs a non-holder.
--   • SOFT-REMOVE (D5-23 / …0084) — asserted in the second half (Task 2): entered-in-error keeps the row +
--       audit, drops it from lists, and INSTANTLY revokes read via the status gate; NEVER a hard DELETE.
--
-- Analog: report_access_test.sql (role/JWT switch L139-159) + write_storage_test.sql (reserve→object-
-- insert→save + the storage-policy allow/42501-deny idiom) + lab_claim_test.sql (lab + accepted-order
-- fixture idiom; a bare auth.users insert fires the signup trigger → an ACTIVE user_coarse_roles row,
-- so is_active() is true for every fixture user).
--
-- Fixed-UUID cohort (prefixes a5…/f5…/b5…/e5…/50…/d5…):
--   a5…01 Lab A tech @ lab f5…01 (HOLDS orders 50…a1 + 50…b1 for patient b5…01) — the ALLOW actor.
--   a5…02 Lab B tech @ lab f5…02 (holds NO order for b5…01)                       — the DENY actor.
--   a5…03 the patient's own account (self — used for the list projection in the soft-remove half).
--   a5…04 the ordering DOCTOR @ clinic f5…09 (encounters.recorded_by).
--   b5…01 patient · e5…01 the ordering encounter · 50…a1 order+encounter (dual-link) · 50…b1 order,
--   NO encounter (standalone NULL-encounter fallback) · d5…a1/d5…b1 the draft reports the files hang off.
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(33);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures (superuser → RLS-bypassed). A bare auth.users insert fires the signup
-- trigger → an ACTIVE user_coarse_roles row (is_active() true for every user).
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a5000000-0000-0000-0000-000000000001','authenticated','authenticated','att_labA_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a5000000-0000-0000-0000-000000000002','authenticated','authenticated','att_labB_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a5000000-0000-0000-0000-000000000003','authenticated','authenticated','att_patient@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a5000000-0000-0000-0000-000000000004','authenticated','authenticated','att_ordering_doc@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('f5000000-0000-0000-0000-000000000001','Lab Attachment Test — Lab A','lab'),
  ('f5000000-0000-0000-0000-000000000002','Lab Attachment Test — Lab B','lab'),
  ('f5000000-0000-0000-0000-000000000009','Lab Attachment Test — Ordering Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','lab_technician'),
  ('a5000000-0000-0000-0000-000000000002','f5000000-0000-0000-0000-000000000002','lab_technician'),
  ('a5000000-0000-0000-0000-000000000004','f5000000-0000-0000-0000-000000000009','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('b5000000-0000-0000-0000-000000000001','a5000000-0000-0000-0000-000000000003', authz.issue_app_id(), 'Attach', 'Patient', 'male', '1988-03-09');

-- The ordering provider's encounter (order 50…a1 links to it; the standalone order 50…b1 does not).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('e5000000-0000-0000-0000-000000000001','b5000000-0000-0000-0000-000000000001',
        'f5000000-0000-0000-0000-000000000009','in-progress','AMB', now(),
        'a5000000-0000-0000-0000-000000000004');

-- Two lab orders, BOTH accepted by Lab A (f5…01) → Lab A HOLDS them; Lab B holds neither.
--   50…a1 carries encounter_id = e5…01 (the dual-link case).
--   50…b1 carries encounter_id = NULL (the standalone / NULL-encounter fallback case, D5-22).
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_display,
   fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('50000000-0000-0000-0000-0000000000a1','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000009','e5000000-0000-0000-0000-000000000001','active','order','CBC panel',
   'lab','global','a5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001', now() - interval '2 hours'),
  ('50000000-0000-0000-0000-0000000000b1','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000009', NULL,'active','order','Urinalysis (self-collected)',
   'lab','global','a5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001', now() - interval '1 hour');

-- The draft reports the files hang off (created by api_get_or_create_lab_diagnostic_report in prod).
INSERT INTO public.diagnostic_reports (id, patient_id, organization_id, service_request_id, status) VALUES
  ('d5000000-0000-0000-0000-0000000000a1','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-0000000000a1','registered'),
  ('d5000000-0000-0000-0000-0000000000b1','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','50000000-0000-0000-0000-0000000000b1','registered');

-- W-1/W-18 fixture: Lab B HOLDS its OWN order 50…c1 for the SAME patient b5…01 (its own draft report
-- d5…c1). This is the cross-lab-same-patient case the OLD patient-scoped predicate wrongly allowed — the
-- report-scoped fix (…0091 authz.lab_holds_report) must STILL deny Lab B any access to Lab A's files.
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_display,
   fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('50000000-0000-0000-0000-0000000000c1','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000009', NULL,'active','order','Lipid panel (Lab B own order)',
   'lab','global','a5000000-0000-0000-0000-000000000002','f5000000-0000-0000-0000-000000000002', now() - interval '90 minutes');
INSERT INTO public.diagnostic_reports (id, patient_id, organization_id, service_request_id, status) VALUES
  ('d5000000-0000-0000-0000-0000000000c1','b5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000002','50000000-0000-0000-0000-0000000000c1','registered');

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) Contract — the column, helper, RPCs, and NEW storage policies exist; the
--     existing consent-gated policies are UNTOUCHED.
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. attachments.status exists (the soft-remove flag the C6 policy + read-back RPC reference).
SELECT has_column('public', 'attachments', 'status',
  '(1) D5-23 public.attachments.status column exists (soft-remove flag)');

-- 2. authz.lab_holds_order_for_patient(uuid) exists and is SECURITY DEFINER (the order-holding key).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'lab_holds_order_for_patient' AND pronamespace = 'authz'::regnamespace),
  true, '(2) authz.lab_holds_order_for_patient(uuid) exists and is SECURITY DEFINER');

-- 3-5. the three NEW lab RPCs exist and are SECURITY DEFINER.
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_lab_create_upload_target' AND pronamespace = 'public'::regnamespace),
  true, '(3) public.api_lab_create_upload_target exists and is SECURITY DEFINER (C7 reserve)');
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_lab_save_report_attachment' AND pronamespace = 'public'::regnamespace),
  true, '(4) public.api_lab_save_report_attachment exists and is SECURITY DEFINER (dual-link save)');
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_lab_get_attachment_signed_url' AND pronamespace = 'public'::regnamespace),
  true, '(5) public.api_lab_get_attachment_signed_url exists and is SECURITY DEFINER (C6 read-back)');

-- 6-7. the two NEW order-scoped storage.objects policies exist.
SELECT isnt_empty(
  $$SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='p_reports_object_insert_lab' AND cmd='INSERT'$$,
  '(6) the NEW order-scoped storage INSERT policy p_reports_object_insert_lab exists (C7)');
SELECT isnt_empty(
  $$SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='p_reports_object_select_lab' AND cmd='SELECT'$$,
  '(7) the NEW order-scoped storage SELECT policy p_reports_object_select_lab exists (C6)');

-- 8. the existing consent-gated INSERT + patient-self SELECT policies are UNTOUCHED (still present).
SELECT ok(
  EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='p_reports_object_insert')
  AND EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='p_reports_object_select'),
  '(8) the existing consent-gated INSERT + patient-self SELECT storage policies are UNTOUCHED');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) RESERVE (C7) + STORAGE INSERT (C7 storage) — as the HOLDING lab (a5…01).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- Reserve for order a1 / report d5…a1 → a SERVER-generated path <patient>/<report>/<uuid>.pdf.
SELECT set_config('wumi.att_repA',
  public.api_lab_create_upload_target(
    '50000000-0000-0000-0000-0000000000a1', 'd5000000-0000-0000-0000-0000000000a1',
    'pdf', 'application/pdf', 1000, 'sha-att-a1'), true);

-- 9. the reserve returns a path rooted at the patient (foldername[1]) AND scoped to the report
--    (foldername[2]) — the write is bound to the order's report (C5), never a client-trusted path.
SELECT ok(
  split_part(current_setting('wumi.att_repA'), '/', 1) = 'b5000000-0000-0000-0000-000000000001'
  AND split_part(current_setting('wumi.att_repA'), '/', 2) = 'd5000000-0000-0000-0000-0000000000a1',
  '(9) ALLOW (reserve, C7/C5): the holding lab gets a SERVER path <patient_id>/<report_id>/<uuid>.pdf');

-- 10. STORAGE INSERT ALLOW — the holding lab CAN insert the object into reports/<patient>/… (the new
--     order-scoped p_reports_object_insert_lab admits it). Doubles as the object setup for the save.
SELECT lives_ok(
  format($f$INSERT INTO storage.objects (bucket_id, name, owner, owner_id, metadata)
            VALUES ('reports', %L, 'a5000000-0000-0000-0000-000000000001',
                    'a5000000-0000-0000-0000-000000000001',
                    jsonb_build_object('size', 1000, 'mimetype', 'application/pdf'))$f$,
         current_setting('wumi.att_repA')),
  '(10) ALLOW (storage INSERT, C7): the holding lab inserts the object into reports/<patient>/… (p_reports_object_insert_lab)');

-- Save the dual-linked attachment for order a1 (report d5…a1 + encounter e5…01).
SELECT set_config('wumi.att_attA',
  public.api_lab_save_report_attachment(
    '50000000-0000-0000-0000-0000000000a1', 'd5000000-0000-0000-0000-0000000000a1',
    current_setting('wumi.att_repA'), 'application/pdf', 1000, 'sha-att-a1', 'CBC report')::text, true);

-- STANDALONE (order b1, NO encounter): reserve → object insert → save (the NULL-encounter fallback).
SELECT set_config('wumi.att_repB',
  public.api_lab_create_upload_target(
    '50000000-0000-0000-0000-0000000000b1', 'd5000000-0000-0000-0000-0000000000b1',
    'pdf', 'application/pdf', 500, 'sha-att-b1'), true);
INSERT INTO storage.objects (bucket_id, name, owner, owner_id, metadata)
  VALUES ('reports', current_setting('wumi.att_repB'), 'a5000000-0000-0000-0000-000000000001',
          'a5000000-0000-0000-0000-000000000001',
          jsonb_build_object('size', 500, 'mimetype', 'application/pdf'));
SELECT set_config('wumi.att_attB',
  public.api_lab_save_report_attachment(
    '50000000-0000-0000-0000-0000000000b1', 'd5000000-0000-0000-0000-0000000000b1',
    current_setting('wumi.att_repB'), 'application/pdf', 500, 'sha-att-b1', 'Urinalysis report')::text, true);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) The DENYs — as the NON-HOLDING lab (a5…02). It holds NO order for b5…01, so every
--     order-holding gate refuses it (DF-49 "test the bypass", threat T-05-22/23).
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 11. DENY (reserve) — a lab NOT holding the order cannot reserve an upload target → not_authorized.
SELECT throws_ok(
  $$SELECT public.api_lab_create_upload_target('50000000-0000-0000-0000-0000000000a1','d5000000-0000-0000-0000-0000000000a1','pdf','application/pdf',10,'x')$$,
  'P0001', 'not_authorized',
  '(11) DENY (reserve, C7): a lab NOT holding the order cannot reserve an upload target (not_authorized)');

-- 12. DENY (storage INSERT) — a non-holding lab is refused the object insert into the patient folder
--     by RLS (42501): p_reports_object_insert_lab (order-holding) AND p_reports_object_insert (consent)
--     both deny it — the load-bearing storage-policy bypass assertion (RESEARCH §7 / Pitfall 2).
SELECT throws_ok(
  $$INSERT INTO storage.objects (bucket_id, name, owner, metadata)
      VALUES ('reports', 'b5000000-0000-0000-0000-000000000001/hijack.pdf',
              'a5000000-0000-0000-0000-000000000002',
              jsonb_build_object('size', 10, 'mimetype', 'application/pdf'))$$,
  '42501', NULL,
  '(12) DENY (storage INSERT): a non-holding lab''s object insert into the patient folder is refused by RLS (42501)');

-- 13. DENY (read-back, C6 policy) — a non-holding lab SELECTs 0 report objects (createSignedUrl denied).
SELECT is(
  (SELECT count(*)::int FROM storage.objects
     WHERE bucket_id = 'reports' AND name = current_setting('wumi.att_repA')),
  0,
  '(13) DENY (read-back, C6): a non-holding lab SELECTs 0 for the report object (p_reports_object_select_lab denies the mint)');

-- 14. DENY (read-back RPC) — a non-holding lab cannot get the signed-URL path → not_authorized.
SELECT throws_ok(
  format($f$SELECT public.api_lab_get_attachment_signed_url(%L)$f$, current_setting('wumi.att_attA')),
  'P0001', 'not_authorized',
  '(14) DENY (read-back RPC): a non-holding lab cannot read back the attachment (not_authorized)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c2) W-1 / W-18 — the CROSS-LAB-SAME-PATIENT bypass. Lab B (a5…02) HOLDS its OWN order
--      50…c1 for the SAME patient b5…01, so the OLD patient-scoped predicate wrongly passed.
--      The report-scoped fix (…0091 authz.lab_holds_report) must STILL deny Lab B any access to
--      Lab A's report d5…a1 / its attachment att_attA (which is still 'current' here). Still Lab B.
-- ══════════════════════════════════════════════════════════════════════════════

-- 14a. DENY (storage INSERT, report-scoped) — Lab B, holding its OWN order for the patient, CANNOT
--      insert an object into Lab A's report folder <patient>/<d5…a1>/… (42501). The patient-scoped
--      policy would have ALLOWED this; the report-scoped p_reports_object_insert_lab denies it.
SELECT throws_ok(
  format($f$INSERT INTO storage.objects (bucket_id, name, owner, metadata)
              VALUES ('reports', %L, 'a5000000-0000-0000-0000-000000000002',
                      jsonb_build_object('size', 10, 'mimetype', 'application/pdf'))$f$,
         'b5000000-0000-0000-0000-000000000001/d5000000-0000-0000-0000-0000000000a1/'
           || gen_random_uuid()::text || '.pdf'),
  '42501', NULL,
  '(14a) DENY (W-1 storage INSERT): a lab holding its OWN order for the patient CANNOT insert into another lab''s report folder (report-scoped)');

-- 14b. DENY (save, report-scoped) — Lab B saving with its OWN order (50…c1) but Lab A's report (d5…a1)
--      → report_not_for_order (the report does not belong to Lab B's order).
SELECT throws_ok(
  $$SELECT public.api_lab_save_report_attachment(
      '50000000-0000-0000-0000-0000000000c1','d5000000-0000-0000-0000-0000000000a1',
      'b5000000-0000-0000-0000-000000000001/d5000000-0000-0000-0000-0000000000a1/x.pdf',
      'application/pdf', 10, 'sha-x', 'cross-lab hijack')$$,
  'P0001', 'report_not_for_order',
  '(14b) DENY (W-1 save): Lab B''s own order + Lab A''s report → report_not_for_order');

-- 14c. DENY (read-back RPC) — Lab B CANNOT mint a signed URL for Lab A's attachment → not_authorized.
SELECT throws_ok(
  format($f$SELECT public.api_lab_get_attachment_signed_url(%L)$f$, current_setting('wumi.att_attA')),
  'P0001', 'not_authorized',
  '(14c) DENY (W-1 read-back RPC): a lab holding its OWN order for the patient CANNOT read back another lab''s attachment');

-- 14d. DENY (read-back storage policy) — Lab B SELECTs 0 for Lab A's report object (the mint is denied).
SELECT is(
  (SELECT count(*)::int FROM storage.objects
     WHERE bucket_id = 'reports' AND name = current_setting('wumi.att_repA')),
  0,
  '(14d) DENY (W-1 read-back policy): a lab holding its OWN order for the patient SELECTs 0 for another lab''s report object');

-- 14e. DENY (soft-remove, report-scoped) — Lab B CANNOT withdraw Lab A's attachment → not_authorized
--      (att_attA is still 'current', so this proves report-scoping, not just the soft-removed-status gate).
SELECT throws_ok(
  format($f$SELECT public.api_mark_attachment_entered_in_error(%L, 'cross-lab tamper attempt')$f$, current_setting('wumi.att_attA')),
  'P0001', 'not_authorized',
  '(14e) DENY (W-1 soft-remove): a lab holding its OWN order for the patient CANNOT withdraw another lab''s attachment');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) The ALLOWs — back as the HOLDING lab (a5…01): read-back succeeds.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 15. ALLOW (read-back, C6 policy) — the holding lab CAN SELECT its current report object (count = 1).
SELECT is(
  (SELECT count(*)::int FROM storage.objects
     WHERE bucket_id = 'reports' AND name = current_setting('wumi.att_repA')),
  1,
  '(15) ALLOW (read-back, C6): the holding lab SELECTs its current report object (p_reports_object_select_lab admits the mint)');

-- 16. ALLOW (read-back RPC) — api_lab_get_attachment_signed_url returns the ownership-verified path.
SELECT is(
  (SELECT public.api_lab_get_attachment_signed_url(current_setting('wumi.att_attA')::uuid)),
  current_setting('wumi.att_repA'),
  '(16) ALLOW (read-back RPC): the holding lab gets its attachment''s storage_path (client mints the ~60s URL)');

RESET ROLE;

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) DUAL-LINK (D5-22) + the audited mint — asserted RLS-bypassed (superuser).
-- ══════════════════════════════════════════════════════════════════════════════

-- 17. the order-a1 attachment DUAL-LINKS diagnostic_report_id AND encounter_id (both non-null) + current.
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.attachments a
    WHERE a.id = current_setting('wumi.att_attA')::uuid
      AND a.diagnostic_report_id = 'd5000000-0000-0000-0000-0000000000a1'
      AND a.encounter_id = 'e5000000-0000-0000-0000-000000000001'
      AND a.status = 'current'),
  '(17) DUAL-LINK (D5-22): the lab-saved file links BOTH diagnostic_report_id AND encounter_id (status=current)');

-- 18. the STANDALONE (order-b1) attachment has a NULL encounter but a set report (the NULL-encounter fallback).
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.attachments a
    WHERE a.id = current_setting('wumi.att_attB')::uuid
      AND a.encounter_id IS NULL
      AND a.diagnostic_report_id = 'd5000000-0000-0000-0000-0000000000b1'
      AND a.status = 'current'),
  '(18) DUAL-LINK fallback (D5-22): a standalone lab-held order (no encounter) links the report with encounter_id NULL');

-- 19. the holding lab's successful read-back mint wrote EXACTLY ONE audit READ row (the non-holder's
--     DENY at (14) raised BEFORE the audit INSERT → no row).
SELECT is(
  (SELECT count(*)::int FROM authz.audit_log
     WHERE table_name = 'attachments' AND row_pk = current_setting('wumi.att_attA')::uuid
       AND action = 'READ' AND new_data ->> 'op' = 'lab_report_signed_url_mint'),
  1,
  '(19) the successful read-back mint wrote EXACTLY ONE audit READ row (the non-holder DENY wrote none)');

-- ════════════════════════════════════════════════════════════════════════════
-- (f) SOFT-REMOVE (DF-59 / D5-23, migration …0084) — entered-in-error keeps the row +
--     audit, drops it from lists, and INSTANTLY revokes read via the status gate; NEVER a DELETE.
-- ════════════════════════════════════════════════════════════════════════════

-- 20. api_mark_attachment_entered_in_error(uuid, text) exists and is SECURITY DEFINER.
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_mark_attachment_entered_in_error' AND pronamespace = 'public'::regnamespace),
  true, '(20) public.api_mark_attachment_entered_in_error exists and is SECURITY DEFINER');

-- DENY (authority) — a NON-holding lab (a5…02) cannot soft-remove another lab's attachment.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  format($f$SELECT public.api_mark_attachment_entered_in_error(%L, 'not my order')$f$, current_setting('wumi.att_attA')),
  'P0001', 'not_authorized',
  '(21) DENY: a lab NOT holding the order cannot soft-remove the attachment (not_authorized, DF-49 bypass)');

-- ALLOW — the HOLDING lab (a5…01) soft-removes attachment a1 → status flips to entered-in-error.
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.att_removed',
  public.api_mark_attachment_entered_in_error(current_setting('wumi.att_attA')::uuid, 'Wrong panel attached — replaced')::text, true);

-- 22. the flip RETURNs status='entered-in-error'.
SELECT is(
  (current_setting('wumi.att_removed')::jsonb ->> 'status'),
  'entered-in-error',
  '(22) ALLOW: the holding lab soft-removes the attachment → status entered-in-error');

-- 23. READ REVOKED (C6 policy) — the holding lab now SELECTs 0 for the object (the status gate denies it).
SELECT is(
  (SELECT count(*)::int FROM storage.objects
     WHERE bucket_id = 'reports' AND name = current_setting('wumi.att_repA')),
  0,
  '(23) SOFT-REMOVE revokes read (C6): the holding lab now SELECTs 0 for the object (status<>current denies the mint)');

-- 24. READ REVOKED (read-back RPC) — api_lab_get_attachment_signed_url now → not_authorized.
SELECT throws_ok(
  format($f$SELECT public.api_lab_get_attachment_signed_url(%L)$f$, current_setting('wumi.att_attA')),
  'P0001', 'not_authorized',
  '(24) SOFT-REMOVE revokes read (RPC): api_lab_get_attachment_signed_url for the removed file → not_authorized');

RESET ROLE;

-- 25. DROPS FROM LISTS — as the patient (self), api_list_encounter_attachments EXCLUDES the removed file.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a5000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM jsonb_array_elements(
           public.api_list_encounter_attachments('e5000000-0000-0000-0000-000000000001')) AS a
    WHERE a ->> 'id' = current_setting('wumi.att_attA')),
  '(25) SOFT-REMOVE drops from lists (D5-23): the removed file is ABSENT from api_list_encounter_attachments');
RESET ROLE;

-- 26. ROW REMAINS — the attachment row STILL EXISTS with status='entered-in-error' (NOT deleted).
SELECT is(
  (SELECT status FROM public.attachments WHERE id = current_setting('wumi.att_attA')::uuid),
  'entered-in-error',
  '(26) SOFT-REMOVE keeps the row: the attachment STILL EXISTS with status=entered-in-error (never deleted)');

-- 27. exactly ONE entered-in-error attachment exists (the removed one) — the row was flipped, not purged.
SELECT is(
  (SELECT count(*)::int FROM public.attachments WHERE status = 'entered-in-error'),
  1,
  '(27) SOFT-REMOVE is a status flip: exactly ONE entered-in-error attachment row exists (the removed one)');

-- 28. AUDITED — the attachments AFTER trigger captured the status flip to entered-in-error (immutable trail).
SELECT isnt_empty(
  $$SELECT 1 FROM authz.audit_log
     WHERE table_name = 'attachments'
       AND row_pk = current_setting('wumi.att_attA')::uuid
       AND action = 'UPDATE'
       AND new_data ->> 'status' = 'entered-in-error'$$,
  '(28) SOFT-REMOVE is audited: an UPDATE audit row captured the status flip to entered-in-error');

SELECT * FROM finish();

ROLLBACK;
