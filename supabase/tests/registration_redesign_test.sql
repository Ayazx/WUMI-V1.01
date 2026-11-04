-- ════════════════════════════════════════════════════════════════════════════
-- Phase-1 registration redesign pgTAP suite (DF-26/27/28/29 · D-25 refinement 2026-06-23)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves the role-first registration backbone:
--   • consume_registration_code (4-arg) — selected-role matching + the two code kinds
--       (Kind 2 single-use any-email; Kind 1 email-bound + REUSABLE), email match
--       case-insensitive.
--   • authz.on_signup trigger — the role-first branches: no-code staff/"Other" → pending
--       (with requested_role / reason stored for the admin); patient → active.
-- Run: `supabase test db`. All seeding + assertions run inside BEGIN/ROLLBACK — no data
-- persists. No founder credentials required — local Docker stack only.
-- (approve-with-role is runtime-validated against the live stack; its can_admin_user caller
--  setup is exercised by auth_rls_test.sql's super_admin/admin fixtures.)
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(11);

-- ── Subjects (e… prefix) ────────────────────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000001','authenticated','authenticated','k2user@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000002','authenticated','authenticated','k1a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000003','authenticated','authenticated','k1b@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000004','authenticated','authenticated','stranger@test.wumi');

-- Kind 2 (single-use, any email) + Kind 1 (email-bound, reusable).
INSERT INTO authz.registration_codes (code, role, allowed_emails, expires_at, status) VALUES
  ('K2DOC','doctor', NULL,                                       now() + interval '1 day','active'),
  ('K1DOC','doctor', ARRAY['k1a@test.wumi','k1b@test.wumi'],     now() + interval '1 day','active');

-- ══ Kind 2 — single-use + role match ══════════════════════════════════════════
SELECT is(
  authz.consume_registration_code('K2DOC','e0000000-0000-0000-0000-000000000001','k2user@test.wumi','doctor'),
  'doctor',
  '(1) Kind-2 consume with matching role returns the bound role'
);
SELECT is(
  (SELECT status FROM authz.registration_codes WHERE code = 'K2DOC'),
  'used',
  '(2) Kind-2 code is single-use → consumed (status=used)'
);

-- ══ Selected-role must match the code's bound role ════════════════════════════
SELECT throws_ok(
  $$SELECT authz.consume_registration_code('K1DOC','e0000000-0000-0000-0000-000000000002','k1a@test.wumi','nurse')$$,
  'P0001',
  'registration_code_role_mismatch',
  '(3) a selected role that differs from the code role raises registration_code_role_mismatch'
);

-- ══ Kind 1 — email-bound + REUSABLE ══════════════════════════════════════════
SELECT is(
  authz.consume_registration_code('K1DOC','e0000000-0000-0000-0000-000000000002','k1a@test.wumi','doctor'),
  'doctor',
  '(4) Kind-1 listed email + matching role returns the bound role'
);
SELECT is(
  (SELECT status FROM authz.registration_codes WHERE code = 'K1DOC'),
  'active',
  '(5) Kind-1 code is reusable → NOT consumed (still active)'
);
SELECT is(
  authz.consume_registration_code('K1DOC','e0000000-0000-0000-0000-000000000003','k1b@test.wumi','doctor'),
  'doctor',
  '(6) Kind-1 reusable for a SECOND listed email'
);
SELECT throws_ok(
  $$SELECT authz.consume_registration_code('K1DOC','e0000000-0000-0000-0000-000000000004','stranger@test.wumi','doctor')$$,
  'P0001',
  'registration_code_email_mismatch',
  '(7) Kind-1 non-listed email raises registration_code_email_mismatch'
);
SELECT is(
  authz.consume_registration_code('K1DOC','e0000000-0000-0000-0000-000000000002','K1A@TEST.WUMI','doctor'),
  'doctor',
  '(8) Kind-1 email match is case-insensitive'
);

-- ══ Signup trigger — role-first branches (DF-27/28) ═══════════════════════════
-- The AFTER INSERT trigger reads requested_role / role_request_reason from metadata.
INSERT INTO auth.users (instance_id, id, aud, role, email, raw_user_meta_data) VALUES
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000010','authenticated','authenticated','reqdoc@test.wumi',
   '{"requested_role":"doctor"}'),
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000011','authenticated','authenticated','reqother@test.wumi',
   '{"requested_role":"other","role_request_reason":"Physiotherapist"}'),
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000012','authenticated','authenticated','plainpatient@test.wumi',
   '{"requested_role":"patient"}');

SELECT results_eq(
  $$SELECT status, role, requested_role FROM authz.user_coarse_roles
      WHERE user_id = 'e0000000-0000-0000-0000-000000000010'$$,
  $$VALUES ('pending'::text, 'patient'::text, 'doctor'::text)$$,
  '(9) no-code staff request → pending + least-privilege patient placeholder + requested_role=doctor'
);
SELECT results_eq(
  $$SELECT status, requested_role, role_request_reason FROM authz.user_coarse_roles
      WHERE user_id = 'e0000000-0000-0000-0000-000000000011'$$,
  $$VALUES ('pending'::text, 'other'::text, 'Physiotherapist'::text)$$,
  '(10) Other request → pending + requested_role=other + explanation stored for the admin'
);
SELECT results_eq(
  $$SELECT status, role FROM authz.user_coarse_roles
      WHERE user_id = 'e0000000-0000-0000-0000-000000000012'$$,
  $$VALUES ('active'::text, 'patient'::text)$$,
  '(11) patient selection → active patient (no pending gate)'
);

SELECT * FROM finish();

ROLLBACK;
