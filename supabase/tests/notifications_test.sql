-- ════════════════════════════════════════════════════════════════════════════
-- Phase-5 Labs Vertical — NOTIFICATIONS gate (LAB-04, NOTIF-01, D5-14/16) · GREENED 05-03.
-- The recipient-scoped notifications table (…0077) is proven here: a recipient reads /
-- marks-read ONLY their OWN rows; another recipient's rows are 0-row-denied in BOTH
-- directions (DF-49 "test the BYPASS, not the mechanism" — the incident log 2026-07-06).
-- Flipped from the Plan-05-01 skip stub to real assertions by Plan 05-03.
--
-- SCOPE OF THIS FILE: the TABLE + recipient RLS + the read/mark APIs + the no-PHI-payload
-- invariant (05-03), PLUS the publish FAN-OUT COUNT (05-08). A publish inserts EXACTLY ONE
-- row per recipient — the patient (patients.user_id) + the ordering provider (encounters.
-- recorded_by, NULL-safe → patient only) — with kind 'result_critical' when the canonical
-- C11 marker is TRUE else 'result_ready'. Section (d) below (05-08) proves the fan-out counts
-- + the critical kind + the NULL-safe standalone case + the C9 idempotent no-re-fan-out.
--
-- Matrix (asserted below under a role/JWT switch):
--   CONTRACT — notifications exists; the two read/mark APIs are SECURITY DEFINER; the
--              payload has NO bytea/cipher column (minimal, lock-screen-safe title only, D5-16).
--   ALLOW    — recipient A reads exactly A's rows; B reads exactly B's row; each RPC feed
--              is recipient-scoped (A→2, B→1).
--   DENY     — A reads 0 of B's rows and B reads 0 of A's (cross-recipient read denied,
--              both directions); a mark on another recipient's row → marked:false via the
--              RPC AND 0 rows via a direct UPDATE (the row's read_at stays NULL).
--   MARK     — a recipient marks their OWN row read (read_at flips); another's is untouched.
--
-- Analog: report_access_test.sql (recipient-scoped SELECT RLS + role/JWT switch L139-159) +
-- lab_inbox_rls_test.sql (the fixed-UUID cohort + signup-trigger fixture idiom) + …0077.
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- Fixed-UUID cohort: 2e…01 recipient A · 2e…02 recipient B ·
--   2f…a1/2f…a2 A's notifications (a1 unread → marked) · 2f…b1 B's notification (deny target).
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

-- 21 (05-03/05-08) + 3 (06-04: pharmacy decline/hold fan-out + the M7 note-preservation assertion)
-- + 2 (06-07: the dispense fan-out count + the D6-20 no-drug-name payload).
-- Counted, not remembered: `grep -cE '^SELECT (is|ok|has_table|throws_ok|lives_ok|results_eq)\(' ` = 26.
SELECT plan(26);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) Contract — the table, the two DEFINER read/mark APIs, and the no-cipher payload.
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. public.notifications exists (the durable recipient-scoped store).
SELECT has_table(
  'public', 'notifications',
  '(1) public.notifications exists (durable recipient-scoped notification store)');

-- 2. api_list_my_notifications(int,int) exists and is SECURITY DEFINER (recipient feed read).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_list_my_notifications'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(2) public.api_list_my_notifications(int,int) exists and is SECURITY DEFINER');

-- 3. api_mark_notification_read(uuid) exists and is SECURITY DEFINER (mark-read).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_mark_notification_read'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(3) public.api_mark_notification_read(uuid) exists and is SECURITY DEFINER');

-- 4. NO bytea/cipher column — the payload is minimal, non-PHI, lock-screen-safe (D5-16 / PDPB).
SELECT is(
  (SELECT count(*)::int FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'notifications' AND data_type = 'bytea'),
  0,
  '(4) notifications has NO bytea/cipher column — payload is minimal non-PHI (D5-16)');

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained). A bare auth.users insert fires the signup trigger →
-- an ACTIVE user_coarse_roles row, so is_active() is true for both recipients.
-- Notification rows are inserted here as superuser (no client INSERT path exists).
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','2e000000-0000-0000-0000-000000000001','authenticated','authenticated','notif_recipient_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','2e000000-0000-0000-0000-000000000002','authenticated','authenticated','notif_recipient_b@test.wumi');

INSERT INTO public.notifications (id, recipient_uid, kind, resource_type, resource_id, title) VALUES
  ('2f000000-0000-0000-0000-0000000000a1','2e000000-0000-0000-0000-000000000001','result_ready','diagnostic_report', gen_random_uuid(), 'New result ready'),
  ('2f000000-0000-0000-0000-0000000000a2','2e000000-0000-0000-0000-000000000001','order_on_hold','service_request',   gen_random_uuid(), 'A lab order was placed on hold'),
  ('2f000000-0000-0000-0000-0000000000b1','2e000000-0000-0000-0000-000000000002','result_ready','diagnostic_report', gen_random_uuid(), 'New result ready');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) The recipient-RLS read matrix under the real SELECT policy (allow + deny both ways).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;

-- ── As recipient A (2e…01) ──────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"2e000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 5. ALLOW — A sees exactly A's 2 rows (total visible = 2 proves B's row is filtered out).
SELECT is(
  (SELECT count(*)::int FROM public.notifications),
  2, '(5) ALLOW: recipient A sees exactly their OWN 2 notifications');

-- 6. DENY — A sees 0 of B's row (cross-recipient read denied, the bypass direction).
SELECT is(
  (SELECT count(*)::int FROM public.notifications WHERE id = '2f000000-0000-0000-0000-0000000000b1'),
  0, '(6) DENY: recipient A cannot read recipient B''s notification (DF-49 bypass)');

-- 9. api_list_my_notifications as A → exactly 2 rows (the DEFINER feed is recipient-scoped).
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(public.api_list_my_notifications(50, 0)) AS e),
  2, '(9) api_list_my_notifications as A returns exactly A''s 2 rows (recipient-scoped feed)');

-- ── As recipient B (2e…02) ──────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"2e000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 7. ALLOW — B sees exactly their own 1 row.
SELECT is(
  (SELECT count(*)::int FROM public.notifications),
  1, '(7) ALLOW: recipient B sees exactly their OWN 1 notification');

-- 8. DENY — B sees 0 of A's rows (cross-recipient read denied, the other direction).
SELECT is(
  (SELECT count(*)::int FROM public.notifications WHERE id = '2f000000-0000-0000-0000-0000000000a1'),
  0, '(8) DENY: recipient B cannot read recipient A''s notification (DF-49 bypass, both directions)');

-- 10. api_list_my_notifications as B → exactly 1 row.
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(public.api_list_my_notifications(50, 0)) AS e),
  1, '(10) api_list_my_notifications as B returns exactly B''s 1 row (recipient-scoped feed)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) Mark-read: a recipient marks their OWN row (allow); another's row is untouched (deny).
-- ══════════════════════════════════════════════════════════════════════════════
-- ── As recipient A (2e…01) ──────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"2e000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 11. ALLOW — A marks A's OWN unread row → marked:true (RPC called once).
SELECT is(
  (public.api_mark_notification_read('2f000000-0000-0000-0000-0000000000a1') ->> 'marked'),
  'true',
  '(11) ALLOW: a recipient marks their OWN notification read → marked:true');

-- 12. DENY — A marks B's row via the RPC → marked:false (the WHERE re-binds recipient = caller).
SELECT is(
  (public.api_mark_notification_read('2f000000-0000-0000-0000-0000000000b1') ->> 'marked'),
  'false',
  '(12) DENY: api_mark_notification_read on another recipient''s row → marked:false');

-- A also attempts a direct UPDATE of B's row — the RLS UPDATE policy filters it (0 rows; no error).
UPDATE public.notifications SET read_at = now() WHERE id = '2f000000-0000-0000-0000-0000000000b1';

RESET ROLE;

-- 13. Persisted state proves it: A's own row IS now read; B's row read_at is STILL NULL (neither the
--     RPC nor the direct UPDATE touched another recipient's row) — the mark-read bypass is denied.
SELECT ok(
  (SELECT read_at FROM public.notifications WHERE id = '2f000000-0000-0000-0000-0000000000a1') IS NOT NULL
  AND (SELECT read_at FROM public.notifications WHERE id = '2f000000-0000-0000-0000-0000000000b1') IS NULL,
  '(13) A''s OWN row is marked read; B''s row read_at stays NULL (cross-recipient mark denied both paths)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c2) I-7 + I-3 — NULL-safe feed limit + the narrowed UPDATE grant (read_at only).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"2e000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- I-7. an explicit NULL p_limit must NOT empty the feed (was GREATEST(NULL,0)=0 → LIMIT 0). A still returns 2.
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(public.api_list_my_notifications(NULL, 0)) AS e),
  2,
  '(I-7) api_list_my_notifications(NULL,0) returns the recipient''s 2 rows (a NULL limit no longer empties the feed)');

-- I-3. a recipient CANNOT rewrite a NON-read_at column of their own row — only UPDATE(read_at) is granted,
--      so a direct UPDATE of title is a column-privilege denial (42501); the mark-read DEFINER RPC is unaffected.
SELECT throws_ok(
  $$UPDATE public.notifications SET title = 'tampered' WHERE id = '2f000000-0000-0000-0000-0000000000a1'$$,
  '42501', NULL,
  '(I-3) a recipient''s direct UPDATE of a non-read_at column (title) is denied (only UPDATE(read_at) granted)');
RESET ROLE;

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) PUBLISH FAN-OUT (05-08) — publish_report inserts EXACTLY ONE notification per recipient.
--     Distinct 7x… cohort (a lab tech WITH a step-up password, a patient, an ordering doctor):
--       7a…01 lab tech @ Lab (7f…01), pw 'FanoutPass9!' — holds all three orders
--       7b…01 patient (user 7c…01) · 7d…01 ordering doctor @ clinic (7f…09), recorded_by on 7e…01
--       75…01 oN values-only + encounter → 2 notifs (patient + provider), kind result_ready
--       75…02 oC manual-critical + encounter → kind result_critical (C11 distinct)
--       75…03 oS standalone (encounter_id NULL) → patient only (NULL-safe provider resolution)
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000001','authenticated','authenticated','fanout_lab_tech@test.wumi',
     extensions.crypt('FanoutPass9!', extensions.gen_salt('bf')));
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','7d000000-0000-0000-0000-000000000001','authenticated','authenticated','fanout_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7c000000-0000-0000-0000-000000000001','authenticated','authenticated','fanout_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('7f000000-0000-0000-0000-000000000001','Fanout Test — Lab','lab'),
  ('7f000000-0000-0000-0000-000000000009','Fanout Test — Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('7a000000-0000-0000-0000-000000000001','7f000000-0000-0000-0000-000000000001','lab_technician'),
  ('7d000000-0000-0000-0000-000000000001','7f000000-0000-0000-0000-000000000009','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('7b000000-0000-0000-0000-000000000001','7c000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Fanout', 'Patient', 'male', '1988-08-08');

-- Ordering encounter (recorded_by = the doctor) — used by oN + oC (oS is standalone).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('7e000000-0000-0000-0000-000000000001','7b000000-0000-0000-0000-000000000001',
        '7f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),
        '7d000000-0000-0000-0000-000000000001');

INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_system, code_code, code_display,
   reason_narrative_cipher, fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('75000000-0000-0000-0000-000000000001','7b000000-0000-0000-0000-000000000001','7f000000-0000-0000-0000-000000000009','7e000000-0000-0000-0000-000000000001','active','order',
   'http://loinc.org','24323-8','Comprehensive metabolic 2000 panel',
   authz.encrypt_phi('r'),'lab','global','7a000000-0000-0000-0000-000000000001','7f000000-0000-0000-0000-000000000001', now()),
  ('75000000-0000-0000-0000-000000000002','7b000000-0000-0000-0000-000000000001','7f000000-0000-0000-0000-000000000009','7e000000-0000-0000-0000-000000000001','active','order',
   'http://loinc.org','24323-8','Comprehensive metabolic 2000 panel',
   authz.encrypt_phi('c'),'lab','global','7a000000-0000-0000-0000-000000000001','7f000000-0000-0000-0000-000000000001', now()),
  ('75000000-0000-0000-0000-000000000003','7b000000-0000-0000-0000-000000000001','7f000000-0000-0000-0000-000000000009',NULL,'active','order',
   'http://loinc.org','24323-8','Comprehensive metabolic 2000 panel',
   authz.encrypt_phi('s'),'lab','global','7a000000-0000-0000-0000-000000000001','7f000000-0000-0000-0000-000000000001', now());
-- FB-D27 (migration 329): a lab report is released only after the lab accessioned a specimen for its order.
INSERT INTO authz.lab_specimens (facility_id, service_request_id, accession_barcode, specimen_type, collected_at, accessioned_by, request_id, request_digest)
SELECT sr.accepted_by_org, sr.id, 'FX-' || right(sr.id::text, 6), 'serum', now(), sr.accepted_by, gen_random_uuid(), 'fixture'
  FROM public.service_requests sr WHERE sr.id::text LIKE '75000000-%' AND sr.fulfillment_actor = 'lab';

-- As the lab tech: enter one result per order, then publish each.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- oN — a normal in-range value (non-critical).
SELECT set_config('wumi.rN',
  public.api_get_or_create_lab_diagnostic_report('75000000-0000-0000-0000-000000000001', NULL, NULL, NULL)::text, true);
SELECT public.api_upsert_result_observation(
  '75000000-0000-0000-0000-000000000001', current_setting('wumi.rN')::uuid,
  'http://loinc.org','1558-6','Glucose','quantity', 88, NULL, NULL, NULL, NULL, NULL, NULL,
  'mg/dL', 70, 99, 'mg/dL', false, NULL, NULL);
SELECT public.publish_report(current_setting('wumi.rN')::uuid, 'FanoutPass9!');

-- oC — a MANUAL CRITICAL value below range → LL → kind result_critical.
SELECT set_config('wumi.rC',
  public.api_get_or_create_lab_diagnostic_report('75000000-0000-0000-0000-000000000002', NULL, NULL, NULL)::text, true);
SELECT public.api_upsert_result_observation(
  '75000000-0000-0000-0000-000000000002', current_setting('wumi.rC')::uuid,
  'http://loinc.org','1558-6','Glucose','quantity', 40, NULL, NULL, NULL, NULL, NULL, NULL,
  'mg/dL', 70, 99, 'mg/dL', true, NULL, NULL);
SELECT public.publish_report(current_setting('wumi.rC')::uuid, 'FanoutPass9!');

-- oS — a standalone order (encounter_id NULL) → patient only.
SELECT set_config('wumi.rS',
  public.api_get_or_create_lab_diagnostic_report('75000000-0000-0000-0000-000000000003', NULL, NULL, NULL)::text, true);
SELECT public.api_upsert_result_observation(
  '75000000-0000-0000-0000-000000000003', current_setting('wumi.rS')::uuid,
  'http://loinc.org','1558-6','Glucose','quantity', 88, NULL, NULL, NULL, NULL, NULL, NULL,
  'mg/dL', 70, 99, 'mg/dL', false, NULL, NULL);
SELECT public.publish_report(current_setting('wumi.rS')::uuid, 'FanoutPass9!');

RESET ROLE;

-- 14. FAN-OUT (patient) — exactly ONE result_ready notification for the patient for oN's report.
SELECT is(
  (SELECT count(*)::int FROM public.notifications
     WHERE recipient_uid = '7c000000-0000-0000-0000-000000000001'
       AND resource_id = current_setting('wumi.rN')::uuid AND kind = 'result_ready'),
  1,
  '(14) FAN-OUT: exactly ONE result_ready notification for the PATIENT on publish');

-- 15. FAN-OUT (provider) — exactly ONE result_ready notification for the ordering provider for oN's report.
SELECT is(
  (SELECT count(*)::int FROM public.notifications
     WHERE recipient_uid = '7d000000-0000-0000-0000-000000000001'
       AND resource_id = current_setting('wumi.rN')::uuid AND kind = 'result_ready'),
  1,
  '(15) FAN-OUT: exactly ONE result_ready notification for the ORDERING PROVIDER (encounters.recorded_by)');

-- 16. FAN-OUT count — EXACTLY TWO notifications total for oN's report (one per recipient; no dupes).
SELECT is(
  (SELECT count(*)::int FROM public.notifications WHERE resource_id = current_setting('wumi.rN')::uuid),
  2,
  '(16) FAN-OUT: a publish with an ordering encounter inserts EXACTLY TWO notifications (patient + provider)');

-- 17. CRITICAL kind (C11) — a critical publish emits kind result_critical to BOTH recipients (distinct).
SELECT is(
  (SELECT count(*)::int FROM public.notifications
     WHERE resource_id = current_setting('wumi.rC')::uuid AND kind = 'result_critical'),
  2,
  '(17) CRITICAL: a canonical-critical publish (LL) emits kind=result_critical to both recipients (C11)');

-- 18. NULL-safe standalone — a lab order with no ordering encounter → EXACTLY ONE notification (patient only).
SELECT is(
  (SELECT count(*)::int FROM public.notifications WHERE resource_id = current_setting('wumi.rS')::uuid),
  1,
  '(18) NULL-safe: a standalone order (no encounter/recorder) fans out to the PATIENT ONLY (1 row)');

-- 19. C9 idempotent no-re-fan-out — re-publishing oN inserts NO new notifications (still exactly 2).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.publish_report(current_setting('wumi.rN')::uuid, 'FanoutPass9!');
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.notifications WHERE resource_id = current_setting('wumi.rN')::uuid),
  2,
  '(19) C9 idempotent: re-publishing an already-final report inserts NO new notifications (still 2)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) PHARMACY LIFECYCLE FAN-OUT (06-04, …0102) — decline + hold each notify the PRESCRIBER
--     exactly once, and nobody else. Plus M7: the decline reason must NOT be written over the
--     prescriber's own clinical note.
--     Distinct 8x… cohort (a pharmacist holding two scripts, a patient, a prescribing doctor):
--       8a…01 pharmacist @ Pharmacy 8f…01 — holds both scripts
--       8b…01 patient (user 8c…01) · 8d…01 prescribing doctor @ clinic 8f…09, recorded_by on 8e…01
--       85…01 the DECLINE target (carries the prescriber's own note_cipher — the M7 subject)
--       85…02 the HOLD target
-- ══════════════════════════════════════════════════════════════════════════════
-- The pharmacist carries a bcrypt encrypted_password (GoTrue shape) — 06-07's dispense fan-out (f)
-- runs through api_dispense_medication, which SERVER-verifies a step-up before it will write.
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-000000000000','8a000000-0000-0000-0000-000000000001','authenticated','authenticated','rxnotif_pharmacist@test.wumi',
     extensions.crypt('RxNotif9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','8d000000-0000-0000-0000-000000000001','authenticated','authenticated','rxnotif_doc@test.wumi', NULL),
  ('00000000-0000-0000-0000-000000000000','8c000000-0000-0000-0000-000000000001','authenticated','authenticated','rxnotif_patient@test.wumi', NULL);

INSERT INTO public.facilities (id, name, type) VALUES
  ('8f000000-0000-0000-0000-000000000001','Rx Notif Test — Pharmacy','pharmacy'),
  ('8f000000-0000-0000-0000-000000000009','Rx Notif Test — Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('8a000000-0000-0000-0000-000000000001','8f000000-0000-0000-0000-000000000001','pharmacist'),
  ('8d000000-0000-0000-0000-000000000001','8f000000-0000-0000-0000-000000000009','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('8b000000-0000-0000-0000-000000000001','8c000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'RxNotif', 'Patient', 'female', '1991-03-03');

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('8e000000-0000-0000-0000-000000000001','8b000000-0000-0000-0000-000000000001',
        '8f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),
        '8d000000-0000-0000-0000-000000000001');

-- Both scripts are ALREADY ACCEPTED by the pharmacy (decline/hold require holding authority).
-- note_cipher on 85…01 is the PRESCRIBER's own clinical note — the M7 subject (assertion 22).
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent, medication_code_display,
   dosage_instruction_narrative_cipher, note_cipher, visibility_scope, priority,
   accepted_by, accepted_by_org, authored_on)
VALUES
  ('85000000-0000-0000-0000-000000000001','8b000000-0000-0000-0000-000000000001','8f000000-0000-0000-0000-000000000009','8e000000-0000-0000-0000-000000000001','active','order','Warfarin 5mg tablet',
   authz.encrypt_phi('Take one tablet daily.'), authz.encrypt_phi('No substitution; take with food'),
   'global','routine','8a000000-0000-0000-0000-000000000001','8f000000-0000-0000-0000-000000000001', now()),
  ('85000000-0000-0000-0000-000000000002','8b000000-0000-0000-0000-000000000001','8f000000-0000-0000-0000-000000000009','8e000000-0000-0000-0000-000000000001','active','order','Metformin 500mg tablet',
   authz.encrypt_phi('Take one tablet twice daily with meals.'), NULL,
   'global','routine','8a000000-0000-0000-0000-000000000001','8f000000-0000-0000-0000-000000000001', now());

-- 85…03 — the 06-07 DISPENSE target. RxNorm-coded (723) so ingredient resolution is deterministic:
-- an UNRESOLVED product emits a GATING `major` finding (M4) and would block the dispense, making this
-- fan-out test fail for a reason that has nothing to do with notifications.
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent,
   medication_code_system, medication_code_code, medication_code_display,
   dispense_quantity, refills_allowed, visibility_scope, priority,
   accepted_by, accepted_by_org, authored_on)
VALUES
  ('85000000-0000-0000-0000-000000000003','8b000000-0000-0000-0000-000000000001',
   '8f000000-0000-0000-0000-000000000009','8e000000-0000-0000-0000-000000000001','active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',
   10, 0, 'global','routine',
   '8a000000-0000-0000-0000-000000000001','8f000000-0000-0000-0000-000000000001', now());

-- As the holding pharmacist: decline one script, hold the other.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"8a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_decline_medication_request('85000000-0000-0000-0000-000000000001', 'Out of stock; please re-route to another pharmacy');
SELECT public.api_hold_medication_request('85000000-0000-0000-0000-000000000002', 'Awaiting prescriber clarification on the dose');
RESET ROLE;

-- 20. DECLINE FAN-OUT — EXACTLY ONE prescription_declined notification, to the PRESCRIBER
--     (encounters.recorded_by), and EXACTLY ONE row in total for that script: the patient is NOT
--     notified of a pharmacy-side decline (unlike a publish fan-out, which reaches both).
SELECT ok(
  (SELECT count(*)::int FROM public.notifications
     WHERE recipient_uid = '8d000000-0000-0000-0000-000000000001'
       AND kind = 'prescription_declined'
       AND resource_id = '85000000-0000-0000-0000-000000000001') = 1
  AND (SELECT count(*)::int FROM public.notifications
         WHERE resource_id = '85000000-0000-0000-0000-000000000001') = 1,
  '(20) DECLINE FAN-OUT: exactly ONE prescription_declined notification, to the PRESCRIBER only (1 row total)');

-- 21. HOLD FAN-OUT — exactly ONE prescription_on_hold notification to the prescriber, and NO drug name
--     in either title (D6-20: notifications are lock-screen-visible, so they never name the drug).
SELECT ok(
  (SELECT count(*)::int FROM public.notifications
     WHERE recipient_uid = '8d000000-0000-0000-0000-000000000001'
       AND kind = 'prescription_on_hold'
       AND resource_id = '85000000-0000-0000-0000-000000000002') = 1
  AND (SELECT count(*)::int FROM public.notifications
         WHERE resource_id IN ('85000000-0000-0000-0000-000000000001','85000000-0000-0000-0000-000000000002')
           AND (title ILIKE '%warfarin%' OR title ILIKE '%metformin%')) = 0,
  '(21) HOLD FAN-OUT: exactly ONE prescription_on_hold notification to the prescriber; NO drug name in any title (D6-20)');

-- 22. ══ M7 (review fix) — THE DECLINE DID NOT OVERWRITE THE PRESCRIBER'S CLINICAL NOTE ══
--     The labs analog stores its reject reason in note_cipher (…0079:159). Cloned verbatim onto
--     medication_requests, the prescriber's "No substitution; take with food" would now read "Out of
--     stock…" — the CURRENT clinical record corrupted by a pharmacy's operational message, and audit
--     history does not make the current record correct. Assert the note is byte-for-byte intact AND the
--     reason landed encrypted in the DEDICATED field instead.
SELECT ok(
  authz.decrypt_phi(
    (SELECT note_cipher FROM public.medication_requests
       WHERE id = '85000000-0000-0000-0000-000000000001')) = 'No substitution; take with food'
  AND authz.decrypt_phi(
        (SELECT decline_reason_cipher FROM public.medication_requests
           WHERE id = '85000000-0000-0000-0000-000000000001'))
      = 'Out of stock; please re-route to another pharmacy',
  '(22) M7: the decline left the PRESCRIBER''s note_cipher intact; its reason went to the dedicated decline_reason_cipher');

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) DISPENSE FAN-OUT (06-07, …0105) — D6-19/D6-20.
--     This file OWNS the notifications-table contract across every kind (publish 05-08, pharmacy
--     lifecycle 06-04, dispense here). `dispense_test.sql` separately owns the dispense RPC's own
--     behaviour; the overlap is deliberate and narrow — this asserts the STORE's invariant (one row
--     per recipient, no PHI in the payload), that one holds for EVERY kind or it holds for none.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"8a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_dispense_medication(
  p_medication_request_id := '85000000-0000-0000-0000-000000000003',
  p_quantity_value        := 10,
  p_quantity_unit         := 'tablet',
  p_stepup_password       := 'RxNotif9!');
RESET ROLE;

-- 23. DISPENSE FAN-OUT — EXACTLY ONE row to the patient (patients.user_id) and EXACTLY ONE to the
--     prescriber (encounters.recorded_by), and exactly TWO in total: no third recipient, no double.
SELECT ok(
  (SELECT count(*)::int FROM public.notifications n
     JOIN public.medication_dispenses d ON d.id = n.resource_id
    WHERE d.medication_request_id = '85000000-0000-0000-0000-000000000003'
      AND n.recipient_uid = '8c000000-0000-0000-0000-000000000001'
      AND n.kind = 'prescription_dispensed') = 1
  AND (SELECT count(*)::int FROM public.notifications n
         JOIN public.medication_dispenses d ON d.id = n.resource_id
        WHERE d.medication_request_id = '85000000-0000-0000-0000-000000000003'
          AND n.recipient_uid = '8d000000-0000-0000-0000-000000000001'
          AND n.kind = 'prescription_dispensed') = 1
  AND (SELECT count(*)::int FROM public.notifications n
         JOIN public.medication_dispenses d ON d.id = n.resource_id
        WHERE d.medication_request_id = '85000000-0000-0000-0000-000000000003') = 2,
  '(23) DISPENSE FAN-OUT (D6-19): EXACTLY ONE prescription_dispensed row to the patient and ONE to '
  'the prescriber — two in total, no third recipient and no double-notify');

-- 24. D6-20 — NO DRUG NAME in the dispense payload. Asserted as the ABSENCE of the drug, not merely
--     a row count: a regression that starts naming the drug must go RED here. This is STRICTER than
--     the labs analog (whose result_ready title was allowed to name the report type) because the drug
--     reveals the condition (HIV/psych/oncology — D6-28's whole premise) and this lands on a lock screen.
SELECT is(
  (SELECT count(*)::int FROM public.notifications n
     JOIN public.medication_dispenses d ON d.id = n.resource_id
    WHERE d.medication_request_id = '85000000-0000-0000-0000-000000000003'
      AND (n.title ILIKE '%amoxicillin%' OR n.title ILIKE '%723%')),
  0,
  '(24) D6-20: NEITHER dispense notification names the drug (nor its code) — the payload stays '
  'minimal and lock-screen-safe');

SELECT * FROM finish();

ROLLBACK;
