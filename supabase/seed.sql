-- ════════════════════════════════════════════════════════════════════════════
-- DEVELOPMENT SEED ONLY. Never run against production. These accounts and their
-- credentials are for LOCAL TESTING ONLY (ENGINEERING.md §9 testing backdoor, D-18).
-- ════════════════════════════════════════════════════════════════════════════
--
-- `supabase db reset` applies every migration, then runs THIS file. It seeds one
-- login account per coarse role (9 roles, ENGINEERING.md §9) plus a dev clinic and a
-- dev hospital, so the Flutter debug "jump to screen" + seeded-login surfaces
-- (lib/features/debug/seed_accounts.dart) have REAL Supabase-backed credentials
-- to sign in with — not placeholders (the named prior-build defect was fake/baked
-- demo accounts; here the auth rows are genuine, only the environment is local).
--
-- Credentials (ALL roles share one dev password):
--   patient@wumihealth.dev        doctor@wumihealth.dev        nurse@wumihealth.dev
--   lab.tech@wumihealth.dev       lab.admin@wumihealth.dev     pharmacist@wumihealth.dev
--   clinic.admin@wumihealth.dev   hospital.admin@wumihealth.dev superadmin@wumihealth.dev
--   password: Wumi@DevTest2026
--
-- HOW THE ROLE GETS SET (the auth backbone, not a shortcut):
--   1. Inserting a row into auth.users fires authz.on_signup() (migration 012),
--      which atomically writes authz.user_coarse_roles (patient/active by default)
--      AND a public.profiles row. So after each INSERT every user already has a
--      coarse role + profile — we never leave a roleless user.
--   2. We then REFINE the coarse role (UPDATE user_coarse_roles) and add the
--      facility_memberships row that the live resolver actually reads
--      (authz.has_permission / current_role_at read memberships, NOT the JWT —
--      AUTHZ-05). The coarse role only picks the landing shell; the membership is
--      the real scope (D-41).
--   3. The password is hashed by Postgres at seed time via crypt()/gen_salt('bf')
--      (pgcrypto, schema `extensions`) — no rotting hardcoded bcrypt string.
--
-- Idempotent: ON CONFLICT DO NOTHING / guarded UPDATEs, so re-running db reset (or
-- this file) is safe.

-- pgcrypto (extensions schema) provides crypt() + gen_salt('bf') for bcrypt hashing.
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- ── Dev facilities (stable ids) ─────────────────────────────────────────────
-- HQ ('…0001') is already seeded by migration 011. Add a dev clinic + dev hospital
-- so clinic_admin / hospital_admin have a real facility to be scoped to.
INSERT INTO public.facilities (id, name) VALUES
  ('00000000-0000-0000-0000-0000000000c1', 'Wumi Dev Clinic'),
  ('00000000-0000-0000-0000-0000000000d1', 'Wumi Dev Hospital')
ON CONFLICT (id) DO NOTHING;

-- (05-01, Labs Vertical) A dev DIAGNOSTIC-LAB facility (Organization.type='lab') — the lab org the
-- pre-seeded lab_technician/lab_admin accounts are members of, so the Phase-5 inbox/claim/publish path
-- has a real lab Organization to scope orders to (RESEARCH Assumption A5 — a missing lab membership
-- blocks the whole inbox/claim/publish path on device). Separate INSERT because it sets the `type`
-- column (…0019 free-text Organization.type). Must exist BEFORE the facility_memberships block below
-- (the membership FK references it). Idempotent.
INSERT INTO public.facilities (id, name, type) VALUES
  ('00000000-0000-0000-0000-0000000000fa', 'Wumi Dev Diagnostic Lab', 'lab')
ON CONFLICT (id) DO NOTHING;

-- (06-03, Pharmacy Vertical) A dev PHARMACY facility (Organization.type='pharmacy') — the exact sibling
-- of the Dev Diagnostic Lab above, for the identical reason (RESEARCH Assumption A5 / the labs lesson: a
-- missing pharmacy membership blocks the whole inbox/claim/dispense path on device). It must be a REAL
-- type='pharmacy' row because two Phase-6 gates read that column and not the membership: the …0100
-- target-validity guard filters p_target_pharmacy_ids to `type='pharmacy' AND status='active'` (a
-- non-pharmacy target RAISEs no_valid_targets), and trg_medication_request_targets_validate re-asserts it.
-- Must exist BEFORE the facility_memberships block below (the membership FK references it). Idempotent.
INSERT INTO public.facilities (id, name, type) VALUES
  ('00000000-0000-0000-0000-0000000000fb', 'Wumi Dev Pharmacy', 'pharmacy')
ON CONFLICT (id) DO NOTHING;

-- ── Seed auth.users (fires authz.on_signup → coarse role + profile per row) ──
-- instance_id / aud / role satisfy GoTrue's NOT NULL columns. email_confirmed_at
-- is set so the accounts are immediately usable (local dev has email confirmations
-- off anyway — config.toml [auth.email].enable_confirmations = false). raw_app_meta_data
-- / raw_user_meta_data carry the standard GoTrue email provider + a display_name the
-- trigger copies into profiles. Passwords are bcrypt-hashed in-place.
INSERT INTO auth.users (
  instance_id, id, aud, role, email,
  encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data,
  created_at, updated_at
)
VALUES
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-000000000001','authenticated','authenticated','patient@wumihealth.dev',
   extensions.crypt('Wumi@DevTest2026', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"display_name":"Dev Patient"}', now(), now()),
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-000000000002','authenticated','authenticated','doctor@wumihealth.dev',
   extensions.crypt('Wumi@DevTest2026', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"display_name":"Dev Doctor"}', now(), now()),
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-000000000003','authenticated','authenticated','nurse@wumihealth.dev',
   extensions.crypt('Wumi@DevTest2026', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"display_name":"Dev Nurse"}', now(), now()),
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-000000000004','authenticated','authenticated','lab.tech@wumihealth.dev',
   extensions.crypt('Wumi@DevTest2026', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"display_name":"Dev Lab Technician"}', now(), now()),
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-000000000005','authenticated','authenticated','lab.admin@wumihealth.dev',
   extensions.crypt('Wumi@DevTest2026', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"display_name":"Dev Lab Admin"}', now(), now()),
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-000000000006','authenticated','authenticated','pharmacist@wumihealth.dev',
   extensions.crypt('Wumi@DevTest2026', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"display_name":"Dev Pharmacist"}', now(), now()),
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-000000000007','authenticated','authenticated','clinic.admin@wumihealth.dev',
   extensions.crypt('Wumi@DevTest2026', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"display_name":"Dev Clinic Admin"}', now(), now()),
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-000000000008','authenticated','authenticated','hospital.admin@wumihealth.dev',
   extensions.crypt('Wumi@DevTest2026', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"display_name":"Dev Hospital Admin"}', now(), now()),
  ('00000000-0000-0000-0000-000000000000','d0000000-0000-0000-0000-000000000009','authenticated','authenticated','superadmin@wumihealth.dev',
   extensions.crypt('Wumi@DevTest2026', extensions.gen_salt('bf')), now(),
   '{"provider":"email","providers":["email"]}', '{"display_name":"Dev Super Admin"}', now(), now())
ON CONFLICT (id) DO NOTHING;

-- ── GoTrue token columns MUST be '' not NULL ────────────────────────────────
-- GoTrue (Go) scans confirmation_token / recovery_token / email_change_token_* /
-- reauthentication_token / phone_change* into non-nullable strings. A manually
-- seeded auth.users row leaves them NULL, so EVERY password grant 500s with
-- "Scan error on column confirmation_token: converting NULL to string is
-- unsupported" → the whole testing backdoor is dead. Normalise them to ''.
-- Idempotent via COALESCE, so db reset re-runs are safe.
UPDATE auth.users SET
  confirmation_token         = COALESCE(confirmation_token, ''),
  recovery_token             = COALESCE(recovery_token, ''),
  email_change_token_new     = COALESCE(email_change_token_new, ''),
  email_change               = COALESCE(email_change, ''),
  email_change_token_current = COALESCE(email_change_token_current, ''),
  phone_change               = COALESCE(phone_change, ''),
  phone_change_token         = COALESCE(phone_change_token, ''),
  reauthentication_token     = COALESCE(reauthentication_token, '')
WHERE email LIKE '%@wumihealth.dev';

-- ── auth.identities (GoTrue needs an email identity row to sign in) ──────────
-- Without an identities row the password grant fails ("Invalid login credentials").
-- provider_id = the user id (the email-provider convention); identity_data carries
-- the email + sub the GoTrue email provider expects.
INSERT INTO auth.identities (
  provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at
)
SELECT
  u.id::text, u.id,
  jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true),
  'email', now(), now(), now()
FROM auth.users u
WHERE u.id IN (
  'd0000000-0000-0000-0000-000000000001','d0000000-0000-0000-0000-000000000002',
  'd0000000-0000-0000-0000-000000000003','d0000000-0000-0000-0000-000000000004',
  'd0000000-0000-0000-0000-000000000005','d0000000-0000-0000-0000-000000000006',
  'd0000000-0000-0000-0000-000000000007','d0000000-0000-0000-0000-000000000008',
  'd0000000-0000-0000-0000-000000000009'
)
ON CONFLICT (provider_id, provider) DO NOTHING;

-- ── Refine the coarse role per user (the trigger wrote patient/active for all) ─
-- The coarse role drives the landing shell (RouterNotifier._roleShell). All 9 stay
-- 'active' so they can sign straight in (no pending gate for the dev backdoor).
UPDATE authz.user_coarse_roles SET role = 'patient'        WHERE user_id = 'd0000000-0000-0000-0000-000000000001';
UPDATE authz.user_coarse_roles SET role = 'doctor'         WHERE user_id = 'd0000000-0000-0000-0000-000000000002';
UPDATE authz.user_coarse_roles SET role = 'nurse'          WHERE user_id = 'd0000000-0000-0000-0000-000000000003';
UPDATE authz.user_coarse_roles SET role = 'lab_technician' WHERE user_id = 'd0000000-0000-0000-0000-000000000004';
UPDATE authz.user_coarse_roles SET role = 'lab_admin'      WHERE user_id = 'd0000000-0000-0000-0000-000000000005';
UPDATE authz.user_coarse_roles SET role = 'pharmacist'     WHERE user_id = 'd0000000-0000-0000-0000-000000000006';
UPDATE authz.user_coarse_roles SET role = 'clinic_admin'   WHERE user_id = 'd0000000-0000-0000-0000-000000000007';
UPDATE authz.user_coarse_roles SET role = 'hospital_admin' WHERE user_id = 'd0000000-0000-0000-0000-000000000008';
UPDATE authz.user_coarse_roles SET role = 'super_admin'    WHERE user_id = 'd0000000-0000-0000-0000-000000000009';

-- ── Facility memberships — the EFFECTIVE scope the live resolver reads (D-41) ─
-- Doctor/nurse + clinic_admin sit at the Dev Clinic; the lab_technician / lab_admin
-- sit at the Dev Diagnostic Lab (…fa, type='lab' — a lab tech belongs to a lab
-- Organization, not a clinic; the Phase-5 inbox/claim/publish scopes to THIS lab
-- via accepted_by_org, 05-01); the pharmacist sits at the Dev Pharmacy (…fb,
-- type='pharmacy' — 06-03, for the identical reason: a pharmacist belongs to a
-- pharmacy Organization, and the Phase-6 inbox/claim/dispense scopes to THIS pharmacy
-- via accepted_by_org); hospital_admin at the Dev Hospital; super_admin gets a
-- GLOBAL (NULL facility) membership so the resolver treats them as all-facility (the
-- super_admin fix). patient needs no membership.
--
-- (06-03) The pharmacist MOVED from the Dev Clinic (…c1) to the Dev Pharmacy (…fb).
-- Verified before moving (repo-wide grep for d0…0006): nothing outside this file
-- referenced the pharmacist seed account, so the move has zero blast radius. It is
-- required, not cosmetic — accepted_by_org must be a pharmacy for the D6-30 dispense
-- authority check, and a script targeted at the clinic would be rejected by the …0100
-- target-validity guard (type='pharmacy'). The DELETE below re-homes an existing dev
-- DB idempotently (the INSERT alone would leave the stale clinic row behind, silently
-- making the pharmacist a member of BOTH).
DELETE FROM public.facility_memberships
 WHERE user_id = 'd0000000-0000-0000-0000-000000000006'
   AND role = 'pharmacist'
   AND facility_id = '00000000-0000-0000-0000-0000000000c1';

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d0000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-0000000000c1','doctor'),
  ('d0000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-0000000000c1','nurse'),
  ('d0000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-0000000000fa','lab_technician'),  -- (05-01) at the Dev Diagnostic Lab
  ('d0000000-0000-0000-0000-000000000005','00000000-0000-0000-0000-0000000000fa','lab_admin'),       -- (05-01) at the Dev Diagnostic Lab
  ('d0000000-0000-0000-0000-000000000006','00000000-0000-0000-0000-0000000000fb','pharmacist'),      -- (06-03) at the Dev Pharmacy
  ('d0000000-0000-0000-0000-000000000007','00000000-0000-0000-0000-0000000000c1','clinic_admin'),
  ('d0000000-0000-0000-0000-000000000008','00000000-0000-0000-0000-0000000000d1','hospital_admin'),
  ('d0000000-0000-0000-0000-000000000009', NULL,                                 'super_admin')
ON CONFLICT (user_id, facility_id, role) DO NOTHING;

-- ── Provider badge (Plan 04-10, DF-45) — a FIXED badge token on the Dev Doctor's
-- practitioner row so the debug "Scan provider badge" leg resolves the Dev Doctor
-- WITHOUT a live camera (mirrors the fixed patient card_token, Plan 04-02). Local-
-- only (db push never runs seed.sql). api_get_my_provider_badge would mint one on
-- first call; seeding a KNOWN value makes the debug ?debugToken deterministic. The
-- badge identity (name/role/facility) still comes from profiles+roles+membership.
INSERT INTO public.practitioners (user_id, given_name, family_name, badge_token) VALUES
  ('d0000000-0000-0000-0000-000000000002', 'Dev', 'Doctor', 'wumi-dev-provider-badge-doctor')
ON CONFLICT (user_id) DO UPDATE SET badge_token = EXCLUDED.badge_token;

-- ── AUTHZ-03 live demo: two same-role admins, different access (D-33/D-48) ────
-- Give the clinic_admin a doctor co-located at the SAME facility so the admin
-- Users-list / User-detail screens have real users to manage at the Dev Clinic.
-- (clinic_admin holds users.view + staff.manage by role default — migration 011 —
-- so api_list_admin_users returns the Dev Clinic members for this admin.)
-- A concrete per-user override is left for the admin to set live through the
-- step-up-gated User-detail UI (UI-SPEC 7.2) so the toggle flow is exercised
-- end-to-end during the founder review, rather than pre-baked here.

-- ── Dev staff registration codes (test BOTH code kinds, D-25/D-26 refinement 2026-06-23) ─
-- Codes bind a role; the signup also confirms the user's SELECTED role matches. Two kinds:
--   • Kind 2 (allowed_emails NULL) — any email, SINGLE-USE (consumed on first signup):
--       DOCTOR123 / NURSE1234 / PHARMA123.
--   • Kind 1 (allowed_emails set) — only the listed emails, REUSABLE (never consumed):
--       CLINICDOCS → doctor, valid for newdoc1@ / newdoc2@wumihealth.dev (sign up with either).
-- A `db reset` restores all to 'active' (single-use ones reset too) so the paths are repeatably
-- testable. issued_by = the dev clinic admin. Idempotent via ON CONFLICT.
INSERT INTO authz.registration_codes (code, role, allowed_emails, issued_by, expires_at, status) VALUES
  ('DOCTOR123', 'doctor',     NULL,                                                       'd0000000-0000-0000-0000-000000000007', now() + interval '365 days','active'),
  ('NURSE1234', 'nurse',      NULL,                                                       'd0000000-0000-0000-0000-000000000007', now() + interval '365 days','active'),
  ('PHARMA123', 'pharmacist', NULL,                                                       'd0000000-0000-0000-0000-000000000007', now() + interval '365 days','active'),
  ('CLINICDOCS','doctor',     ARRAY['newdoc1@wumihealth.dev','newdoc2@wumihealth.dev'],   'd0000000-0000-0000-0000-000000000007', now() + interval '365 days','active')
ON CONFLICT (code) DO UPDATE
  SET role = excluded.role, allowed_emails = excluded.allowed_emails, expires_at = excluded.expires_at,
      status = 'active', used_by = NULL, used_at = NULL;

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 02-09 — seeded UNCLAIMED patient + printed claim code (D2-05/§A4, Review HIGH)
-- ════════════════════════════════════════════════════════════════════════════
-- This is the "local-only guard" for the claim-flow dev seed the plan requires (Review HIGH —
-- a seeded unclaimed record + its claim code must NEVER apply on cloud). Rather than a runtime
-- `current_setting`/`current_database()` check INSIDE a migration (which some future cloud
-- environment value could inadvertently satisfy), this seed lives HERE, in seed.sql — the SAME
-- already-audited local-only seam the 9 dev-backdoor login accounts above use. `supabase db
-- reset` runs this file only on the local stack; `supabase db push` (the command that deploys
-- migrations to `wumi-health-dev`/prod) NEVER executes seed.sql — so a cloud apply of migrations
-- …0041/…0042 creates ZERO seed rows here, by construction, not by a guard that could be
-- defeated. The FND-06 debug-menu entries for A4b/A4c target THIS exact seeded row.
--
-- Fixed UUIDs (readable prefix 'c9…', distinct from every other seeded/test cohort):
--   c9…01  the seeded UNCLAIMED patient (patients.id) — user_id stays NULL until claimed.
--   Claim code (plaintext, for the debug-menu/manual-test walkthrough — NEVER logged elsewhere):
--     654321 (kind='printed_code') — the A4b/A4c "code from the slip" to redeem.
--   [Rule 1 fix, Plan 02-08 Task 2, DF-40 E2E authoring] `code_hash` has no length/format
--   CHECK — any string hashes — but BOTH `claim_probe_screen.dart` and `claim_redeem_screen.dart`
--   drive code entry via `OtpCodeField`, whose hidden TextField is `FilteringTextInputFormatter.
--   digitsOnly` + `maxLength: 6` (matching every other OTP entry point in this codebase — email
--   verify, password reset, MFA, phone-add — ALL are 6-digit numeric). The original seed value
--   'PRINTED-CODE-DEV1' has exactly ONE digit in it, so it could never actually be entered
--   through the real UI (an alphanumeric code was never reachable, not merely awkward) — found by
--   claim_flow_test.dart actually driving the real OtpCodeField instead of asserting against the
--   RPC directly. Changed to a genuine 6-digit numeric code, consistent with every other code
--   field in the app.
--   Seed CNIC (plaintext, for the A4c probe walkthrough — matches the masked-CNIC display
--   1111100000999): CNIC digits below.
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES (
  'c9000000-0000-0000-0000-000000000001',
  NULL,
  authz.issue_app_id(),
  'Dev', 'UnclaimedPatient', 'other', '1990-01-01'
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
SELECT
  'c9000000-0000-0000-0000-000000000001',
  'cnic',
  'urn:pk:nadra:cnic',
  authz.encrypt_phi('1111100000999'),
  authz.cnic_blind_index('1111100000999')
WHERE NOT EXISTS (
  SELECT 1 FROM public.patient_identifiers
  WHERE patient_id = 'c9000000-0000-0000-0000-000000000001' AND type = 'cnic'
);

INSERT INTO public.patient_claim_codes (patient_id, code_hash, kind, status)
SELECT
  'c9000000-0000-0000-0000-000000000001',
  authz.claim_code_hash('654321'),
  'printed_code',
  'active'
WHERE NOT EXISTS (
  SELECT 1 FROM public.patient_claim_codes
  WHERE patient_id = 'c9000000-0000-0000-0000-000000000001' AND status = 'active'
);

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 02-08 — a SECOND seeded unclaimed patient, dedicated to the E2E
-- 2nd-wrong-code -> ADMIN-REVIEW escalation leg (claim_flow_test.dart)
-- ════════════════════════════════════════════════════════════════════════════
-- `api_claim_with_code` only SELECTs a claim-code row WHERE status = 'active'
-- (migration …0042) — once a code's status flips to 'admin_review' (the 2nd
-- wrong attempt), it is PERMANENTLY unselectable, by design (T-02-40/41: no
-- reset-and-retry path exists, because that would be exactly the takeover
-- vector the admin-review escalation exists to close). So the E2E test that
-- deliberately exhausts a code into admin_review needs its OWN row — reusing
-- the c9…01 "happy path" row above would poison it for every subsequent E2E
-- run (including the debug-menu manual walkthrough this file's header
-- documents c9…01 for). Same local-only guard as c9…01 (this file is never
-- executed by `supabase db push`).
--
-- Fixed UUID c9…02, CNIC 2222200000998 (masked-CNIC display 22222-•••••••-•),
-- claim code 987654 (6-digit, matching OtpCodeField's digits-only/length-6
-- constraint — deliberately never redeemed by any other test/debug flow,
-- only claim_flow_test.dart's admin-review leg consumes it, which always
-- submits WRONG codes so this real value is never actually entered).
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES (
  'c9000000-0000-0000-0000-000000000002',
  NULL,
  authz.issue_app_id(),
  'Dev', 'UnclaimedAdminReviewTarget', 'other', '1988-05-15'
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
SELECT
  'c9000000-0000-0000-0000-000000000002',
  'cnic',
  'urn:pk:nadra:cnic',
  authz.encrypt_phi('2222200000998'),
  authz.cnic_blind_index('2222200000998')
WHERE NOT EXISTS (
  SELECT 1 FROM public.patient_identifiers
  WHERE patient_id = 'c9000000-0000-0000-0000-000000000002' AND type = 'cnic'
);

INSERT INTO public.patient_claim_codes (patient_id, code_hash, kind, status)
SELECT
  'c9000000-0000-0000-0000-000000000002',
  authz.claim_code_hash('987654'),
  'printed_code',
  'active'
WHERE NOT EXISTS (
  SELECT 1 FROM public.patient_claim_codes
  WHERE patient_id = 'c9000000-0000-0000-0000-000000000002' AND status = 'active'
);

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 02-08 — test-only audit-log inspection RPC (DF-40, Review HIGH T-02-55)
-- ════════════════════════════════════════════════════════════════════════════
-- `authz.audit_log` is REVOKE'd from every client role (anon/authenticated/
-- service_role) by design (migration 018's immutability boundary) — a pgTAP
-- test reads it directly via SQL because it runs INSIDE the DB, but Patrol's
-- E2E tests are a PostgREST/Dart client with no such access. AUDIT-02 (the
-- audited-cross-actor-read proof, `audited_cross_actor_read_test.dart`) needs
-- SOME client-reachable way to assert a `READ` row was written.
--
-- Rather than a migration (which `supabase db push` WOULD deploy to
-- `wumi-health-dev`/prod — never acceptable for a raw audit-log reader, even
-- a narrowly-scoped one), this function is defined HERE, in seed.sql — the
-- SAME already-audited local-only seam the Plan-09 unclaimed-patient seed and
-- the 9 dev-backdoor login accounts use. `supabase db reset` (local) runs
-- this file; `supabase db push` (the cloud-deploy command) NEVER executes
-- seed.sql — so this function does not exist on `wumi-health-dev`/prod by
-- construction, not by a defeatable runtime guard (mirrors the Plan-09
-- dev-seed-leakage mitigation exactly).
--
-- Deliberately narrow: returns ONLY a count + the most recent `action` for a
-- given (table_name, row_pk, actor_uid) tuple — never the full audit row,
-- never old_data/new_data (which may carry decrypted PHI in some tables).
-- SECURITY DEFINER is required because authz.audit_log has no client-facing
-- SELECT grant at all; this function is the ONE narrow read-only chokepoint,
-- and only it (not the raw table) receives an authenticated GRANT below.
--
-- Authorization (WR-05, 02-REVIEW.md): callable ONLY by (a) the local test
-- harness itself — the `service_role` PostgREST channel the Patrol seed
-- helpers already use (patrol_harness.dart) — or (b) a signed-in caller
-- holding the GLOBAL `audit.view` permission (super_admin, per migration
-- 011's role defaults). A plain patient/staff seed account can NOT probe
-- arbitrary rows' audit counts, even in the local sandbox — this environment
-- deliberately mirrors production RLS/authz behavior everywhere else, so an
-- "is authenticated"-only gate was an unscoped PHI-adjacent disclosure
-- surface (any signed-in user could learn read/write counts against any row).
CREATE OR REPLACE FUNCTION public.dev_inspect_audit_log(
  p_table_name text,
  p_row_pk     uuid,
  p_actor_uid  uuid DEFAULT NULL,
  p_action     text DEFAULT NULL
)
RETURNS TABLE (match_count bigint, latest_action text, latest_ts timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF COALESCE(
       (current_setting('request.jwt.claims', true)::jsonb)->>'role', ''
     ) <> 'service_role' THEN
    IF (SELECT auth.uid()) IS NULL THEN
      RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
    END IF;
    IF NOT authz.has_permission('audit.view', NULL) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  RETURN QUERY
  SELECT
    count(*)::bigint,
    (array_agg(al.action ORDER BY al.ts DESC))[1],
    max(al.ts)
  FROM authz.audit_log al
  WHERE al.table_name = p_table_name
    AND al.row_pk = p_row_pk
    AND (p_actor_uid IS NULL OR al.actor_uid = p_actor_uid)
    AND (p_action IS NULL OR al.action = p_action);
END;
$$;

REVOKE ALL ON FUNCTION public.dev_inspect_audit_log(text, uuid, uuid, text) FROM PUBLIC, anon;
-- authenticated retains EXECUTE so an admin (audit.view) can call it; every
-- other signed-in caller is rejected by the in-function permission gate
-- above. service_role EXECUTE is the test harness's own channel (WR-05).
GRANT EXECUTE ON FUNCTION public.dev_inspect_audit_log(text, uuid, uuid, text) TO authenticated, service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 02-08 — test-only patients.user_id inspection RPC (claim_flow_test.dart)
-- ════════════════════════════════════════════════════════════════════════════
-- `public.patients` SELECT RLS is self-only (a caller can read a row only once
-- THEY own it, migration …0025's p_patients_select), so an E2E claimant who is
-- deliberately testing the "2nd-wrong-code never links" guarantee (T-02-40/41)
-- has no RLS-safe client path to confirm a DIFFERENT (still-unclaimed) row's
-- user_id genuinely stayed NULL — that is exactly the fact under test. The
-- local demo `service_role` key also cannot read it directly: this project
-- deliberately grants `public.patients` SELECT to `authenticated` ONLY
-- (migration …0020) rather than relying on `service_role`'s implicit
-- BYPASSRLS, so PostgREST-as-service_role gets a bare `permission denied`
-- (42501), not a masked-empty result. Same local-only seam as
-- dev_inspect_audit_log above (never a migration — `db push` never runs this
-- file). Deliberately narrow: returns ONLY user_id (never any PHI column).
--
-- Authorization (WR-05, 02-REVIEW.md): same two-channel gate as
-- dev_inspect_audit_log — the harness's `service_role` channel, or a
-- signed-in caller holding the GLOBAL `users.view` permission
-- (hospital/clinic/super admin). A plain patient seed account can no longer
-- probe whether an arbitrary patient record is claimed.
CREATE OR REPLACE FUNCTION public.dev_inspect_patient_user_id(p_patient_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
BEGIN
  IF COALESCE(
       (current_setting('request.jwt.claims', true)::jsonb)->>'role', ''
     ) <> 'service_role' THEN
    IF (SELECT auth.uid()) IS NULL THEN
      RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
    END IF;
    IF NOT authz.has_permission('users.view', NULL) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  SELECT user_id INTO v_user_id FROM public.patients WHERE id = p_patient_id;
  RETURN v_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.dev_inspect_patient_user_id(uuid) FROM PUBLIC, anon;
-- authenticated retains EXECUTE for admin callers (users.view); the
-- in-function gate rejects everyone else. service_role = harness channel.
GRANT EXECUTE ON FUNCTION public.dev_inspect_patient_user_id(uuid) TO authenticated, service_role;

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 03-01 — DEV CLINICAL SEED (D3-01): real longitudinal data for the
-- pre-seeded patient so every Phase-3 read path has something to project.
-- ════════════════════════════════════════════════════════════════════════════
-- WHY HERE (local + cloud-dev ONLY, NEVER prod): this is clinical data for the
-- dev backdoor patient. It lives in seed.sql — the SAME already-audited local-only
-- seam the 9 dev-login accounts + the Plan-09 unclaimed-patient seed use. `supabase
-- db reset` (local) runs this file; `supabase db push` (the cloud-DEPLOY command)
-- NEVER executes seed.sql, so a migration deploy to wumi-health-dev/prod creates
-- ZERO clinical rows here — by construction, not by a defeatable runtime guard
-- (T-03-01 dev-seed-leakage mitigation; ENGINEERING §9). NO clinical row is ever placed
-- in a migration.
--
-- THE OWNER ROW (critical): the signup trigger (authz.on_signup, …0012/…0023)
-- DELIBERATELY does NOT create a public.patients row (the consensus-#3/Review-H1
-- claim-safe deadlock fix — the row is created at Save-Identity / linked at claim).
-- So after a fresh `db reset` the dev patient (patient@wumihealth.dev,
-- d0…0001) has an auth account + coarse role + profile but NO patients row — and
-- therefore no clinical data can attach. We create that patients row HERE (the
-- Save-Identity step's equivalent for the seeded backdoor account), then hang the
-- longitudinal record off it. Idempotent via ON CONFLICT.
--
-- Fixed readable-UUID cohort for the dev patient's clinical record (distinct from
-- the c0…/c9… test + claim cohorts):
--   e0…d1  the dev patient's own public.patients row (user_id = d0…0001)
--   Encounters ec…, observations ob…, reports dr…, prescriptions mr…, attachments af…
--
-- Narratives are encrypted with authz.encrypt_phi(...) so the owner-decrypt RPC
-- (Plan 03-02) has REAL ciphertext to decrypt (never plaintext at rest — D2-17).

-- ── The dev patient's public.patients row (the owner of everything below) ────
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES (
  'e0000000-0000-0000-0000-0000000000d1',
  'd0000000-0000-0000-0000-000000000001',
  authz.issue_app_id(),
  'Dev', 'Patient', 'male', '1990-04-12'
)
ON CONFLICT (user_id) DO NOTHING;

-- ── A CNIC identifier for the dev patient (so identity surfaces have data) ───
INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
SELECT
  'e0000000-0000-0000-0000-0000000000d1', 'cnic', 'urn:pk:nadra:cnic',
  authz.encrypt_phi('3520112223334'), authz.cnic_blind_index('3520112223334')
WHERE NOT EXISTS (
  SELECT 1 FROM public.patient_identifiers
  WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1' AND type = 'cnic'
);

-- ── Encounters (two visits) — narratives ENCRYPTED via authz.encrypt_phi ─────
-- Both at the Dev Clinic (…c1). recorded_by = the dev patient (self-seeded).
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, period_end,
   diagnosis_system, diagnosis_code, diagnosis_display, note_cipher, reason_narrative_cipher, recorded_by)
VALUES
  ('ec000000-0000-0000-0000-0000000000d1',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'finished', 'AMB', now() - interval '120 days', now() - interval '120 days',
   'http://hl7.org/fhir/sid/icd-10', 'I10', 'Essential (primary) hypertension',
   authz.encrypt_phi('Routine check-up. BP mildly elevated; advised lifestyle changes and follow-up in 3 months.'),
   authz.encrypt_phi('Patient presented for a routine annual check-up.'),
   'd0000000-0000-0000-0000-000000000001'),
  ('ec000000-0000-0000-0000-0000000000d2',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'finished', 'AMB', now() - interval '30 days', now() - interval '30 days',
   'http://hl7.org/fhir/sid/icd-10', 'E11.9', 'Type 2 diabetes mellitus without complications',
   authz.encrypt_phi('Follow-up. Fasting glucose improved on metformin. Continue current plan.'),
   authz.encrypt_phi('Follow-up for blood pressure and glucose review.'),
   'd0000000-0000-0000-0000-000000000001')
ON CONFLICT (id) DO NOTHING;

-- ── Observations — ≥2 SAME-UNIT readings per charted vital so trends render ──
-- (D3-18: a metric needs ≥2 same-unit quantity readings to surface in api_get_my_trends.)
-- Charted (all codes exist in public.codes after …0028 + …0050): systolic BP 8480-6 mmHg,
-- heart rate 8867-4 beats/min, body weight 29463-7 kg, fasting glucose 1558-6 mg/dL,
-- BMI 39156-5 kg/m2. Two readings each (120d ago + 30d ago) → a real trend line.
INSERT INTO public.observations
  (id, patient_id, organization_id, encounter_id, status, code_system, code_code, code_display,
   value_type, value_quantity, value_unit, effective_time)
VALUES
  -- Systolic BP (mmHg)
  ('0b000000-0000-0000-0000-000000000001','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d1','final','http://loinc.org','8480-6','Systolic blood pressure','quantity',138,'mmHg', now() - interval '120 days'),
  ('0b000000-0000-0000-0000-000000000002','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d2','final','http://loinc.org','8480-6','Systolic blood pressure','quantity',128,'mmHg', now() - interval '30 days'),
  -- Heart rate (beats/min)
  ('0b000000-0000-0000-0000-000000000003','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d1','final','http://loinc.org','8867-4','Heart rate','quantity',82,'beats/min', now() - interval '120 days'),
  ('0b000000-0000-0000-0000-000000000004','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d2','final','http://loinc.org','8867-4','Heart rate','quantity',76,'beats/min', now() - interval '30 days'),
  -- Body weight (kg)
  ('0b000000-0000-0000-0000-000000000005','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d1','final','http://loinc.org','29463-7','Body weight','quantity',84,'kg', now() - interval '120 days'),
  ('0b000000-0000-0000-0000-000000000006','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d2','final','http://loinc.org','29463-7','Body weight','quantity',81,'kg', now() - interval '30 days'),
  -- Fasting glucose (mg/dL)
  ('0b000000-0000-0000-0000-000000000007','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d1','final','http://loinc.org','1558-6','Fasting glucose','quantity',132,'mg/dL', now() - interval '120 days'),
  ('0b000000-0000-0000-0000-000000000008','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d2','final','http://loinc.org','1558-6','Fasting glucose','quantity',108,'mg/dL', now() - interval '30 days'),
  -- BMI (kg/m2)
  ('0b000000-0000-0000-0000-000000000009','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d1','final','http://loinc.org','39156-5','Body mass index (BMI)','quantity',27.4,'kg/m2', now() - interval '120 days'),
  ('0b000000-0000-0000-0000-00000000000a','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d2','final','http://loinc.org','39156-5','Body mass index (BMI)','quantity',26.4,'kg/m2', now() - interval '30 days')
ON CONFLICT (id) DO NOTHING;

-- ── A diagnostic report — conclusion ENCRYPTED via authz.encrypt_phi ─────────
INSERT INTO public.diagnostic_reports
  (id, patient_id, organization_id, status, code_system, code_code, code_display,
   conclusion_cipher, effective_time, issued_at)
VALUES
  ('d5000000-0000-0000-0000-0000000000d1',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'final', 'http://loinc.org', '4548-4', 'Hemoglobin A1c/Hemoglobin.total in Blood',
   authz.encrypt_phi('HbA1c 6.8% — improved glycaemic control. Continue metformin; recheck in 3 months.'),
   now() - interval '30 days', now() - interval '29 days')
ON CONFLICT (id) DO NOTHING;

-- ── A medication request (e-prescription) — narrative ENCRYPTED ──────────────
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent,
   medication_code_system, medication_code_code, medication_code_display,
   note_cipher, dosage_instruction_narrative_cipher, authored_on)
VALUES
  ('ed000000-0000-0000-0000-0000000000d1',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'ec000000-0000-0000-0000-0000000000d2', 'active', 'order',
   'urn:wumi:formulary', 'METF-500', 'Metformin 500mg tablet',
   authz.encrypt_phi('Continue metformin for type 2 diabetes.'),
   authz.encrypt_phi('Take one tablet twice daily with meals.'),
   now() - interval '30 days')
ON CONFLICT (id) DO NOTHING;

-- ── Attachment metadata rows (Plan 03-06 …0053 now CREATES public.attachments, so
--    the to_regclass guard below now FIRES on every `db reset`; kept as a guard for
--    idempotence/order-safety). These are the report-file rows the Reports list
--    (PAT-04) projects; each `storage_path` MUST match a real object seeded into the
--    private `reports` bucket by `scripts/seed_report_files.sh` (which uploads the
--    sample bytes via the Storage API — bytes live in the storage volume, never in
--    the DB / a migration, so `db push` can never carry them; T-03-23 dev-seed
--    guard). Two rows so the list shows two report TYPES (a PDF + a PNG image, to
--    exercise the thumbnail path). Idempotent (ON CONFLICT). Path convention
--    `<patient_id>/<report_id>/<file>` → storage.foldername()[1] = the owner's id. ─
DO $$
BEGIN
  IF to_regclass('public.attachments') IS NOT NULL THEN
    INSERT INTO public.attachments
      (id, patient_id, diagnostic_report_id, storage_path, mime, size_bytes, title, uploaded_by)
    VALUES
      (
        'af000000-0000-0000-0000-0000000000d1',
        'e0000000-0000-0000-0000-0000000000d1',
        'd5000000-0000-0000-0000-0000000000d1',
        'e0000000-0000-0000-0000-0000000000d1/d5000000-0000-0000-0000-0000000000d1/hba1c-report.pdf',
        'application/pdf', 84213, 'HbA1c lab report (PDF)',
        'd0000000-0000-0000-0000-000000000001'
      ),
      (
        'af000000-0000-0000-0000-0000000000d2',
        'e0000000-0000-0000-0000-0000000000d1',
        'd5000000-0000-0000-0000-0000000000d1',
        'e0000000-0000-0000-0000-0000000000d1/d5000000-0000-0000-0000-0000000000d1/cbc-scan.png',
        'image/png', 41027, 'CBC report scan (image)',
        'd0000000-0000-0000-0000-000000000001'
      )
    ON CONFLICT (id) DO NOTHING;
  END IF;
END $$;

-- ── Medical-info facts (GUARDED — public.allergy_intolerances lands in Plan 03-02
--    …0049, a LATER wave). Seed BOTH a clinician-asserted fact (asserter=
--    'practitioner' — the PAT-05 read-only-to-patient row the UAT block copy is
--    verified against) AND a patient-asserted fact (asserter='patient' — the
--    editable row), so the medical-info screen's two-layer provenance is
--    UAT-verifiable. Allergen codes come from the urn:wumi:allergen catalog
--    (…0050). Guarded so `db reset` stays green until …0049 exists. ─────────────
DO $$
BEGIN
  IF to_regclass('public.allergy_intolerances') IS NOT NULL THEN
    -- source_encounter_id links the CLINICIAN-asserted allergy to the Dev-Clinic visit that
    -- documented it (ec…d1) so the Plan-04-03 clinician summary's Private facility-scoping treats
    -- it as an active-facility row (a treating Dev-Clinic provider sees it). The patient-asserted
    -- allergy has no source encounter (it is the patient's own declaration → always visible).
    INSERT INTO public.allergy_intolerances
      (id, patient_id, code_system, code_code, code_display, clinical_status,
       verification_status, asserter, recorder_user_id, recorded_date, source_encounter_id, note_cipher)
    VALUES
      -- Clinician-asserted (read-only to the patient — PAT-05 block target).
      ('a0000000-0000-0000-0000-0000000000d1',
       'e0000000-0000-0000-0000-0000000000d1', 'urn:wumi:allergen', 'penicillin', 'Penicillin',
       'active', 'confirmed', 'practitioner', 'd0000000-0000-0000-0000-000000000002',
       now() - interval '120 days', 'ec000000-0000-0000-0000-0000000000d1',
       authz.encrypt_phi('Documented rash on penicillin during a prior admission.')),
      -- Patient-asserted (editable by the patient — asserter=patient).
      ('a0000000-0000-0000-0000-0000000000d2',
       'e0000000-0000-0000-0000-0000000000d1', 'urn:wumi:allergen', 'dust-mite', 'House dust mite',
       'active', 'unconfirmed', 'patient', 'd0000000-0000-0000-0000-000000000001',
       now() - interval '20 days', NULL,
       authz.encrypt_phi('Self-reported seasonal dust allergy.'))
    ON CONFLICT (id) DO NOTHING;
  END IF;
END $$;

-- ── Vault seed (Plan 03-10 …0055 now CREATES public.vault_items / vault_pin, so this
--    block FIRES on every `db reset`; guarded by to_regclass for order/idempotence). Vaults a
--    COUPLE of the dev patient's clinical rows so the Vault deny boundary + masked-placeholder
--    timeline row are UAT-verifiable on the emulator, and sets a KNOWN Vault PIN for the dev
--    patient so the Plan-11 unlock ladder + vault_pin_test have a credential to exercise.
--
--    Vaulted rows (both the dev patient e0…d1's own):
--      • the FIRST encounter  ec…d1  (resource_type 'encounter')       → timeline shows a masked
--        'Protected record' in its place; the Records/timeline detail is denied until unlock.
--      • the HbA1c report      d5…d1  (resource_type 'diagnostic_report') → the Reports list hides it
--        (RLS deny) until unlock; the timeline shows it masked.
--    So on a fresh reset the dev patient has 2 vaulted rows demonstrating both the mask (timeline)
--    and the plain deny (reports) sides of the D3-09 boundary.
--
--    Dev Vault PIN = 246810 (6-digit, dev-only — NEVER logged elsewhere). Stored as a bcrypt hash
--    via extensions.crypt(...,gen_salt('bf')) — the SAME server-side bcrypt api_set_vault_pin uses —
--    so no plaintext at rest and the Plan-11 verify flow / vault_pin_test have a known credential.
--    Local-only (seed.sql is never run by `supabase db push`), like every other dev seam here.
DO $$
BEGIN
  IF to_regclass('public.vault_items') IS NOT NULL THEN
    INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
    VALUES
      ('e0000000-0000-0000-0000-0000000000d1', 'encounter',         'ec000000-0000-0000-0000-0000000000d1'),
      ('e0000000-0000-0000-0000-0000000000d1', 'diagnostic_report', 'd5000000-0000-0000-0000-0000000000d1')
    ON CONFLICT (patient_id, resource_type, resource_id) DO NOTHING;
  END IF;

  IF to_regclass('public.vault_pin') IS NOT NULL THEN
    INSERT INTO public.vault_pin (user_id, pin_hash, attempt_count, locked_until)
    VALUES (
      'd0000000-0000-0000-0000-000000000001',
      extensions.crypt('246810', extensions.gen_salt('bf')),
      0, NULL
    )
    ON CONFLICT (user_id) DO NOTHING;
  END IF;
END $$;

-- ════════════════════════════════════════════════════════════════════════════
-- Access-history UAT rows (Plan 03-07, CONSENT-04) — so the patient-facing
-- api_get_my_access_history projection has REAL other-actor activity to show and
-- a break-glass entry to flag HIGH-visibility on the emulator (a plan must-have:
-- the receipt list + the break-glass banner are otherwise un-UAT-able against a
-- freshly-reset DB, since the owner's OWN self-reads are unaudited by design).
-- This block owns these rows exactly as the attachments/allergy blocks above own
-- theirs. The Dev Doctor (d0…0002, "Dev Doctor", doctor@Wumi Dev Clinic) is the
-- cross-actor accessor, so the enrichment resolves to a real name/role/facility.
--
-- 1) A break-glass grant on the dev patient's record (patient-readable via …0024
--    RLS; its own audit INSERT row also lands via the break_glass_grants_audit
--    trigger) → the is_break_glass=true HIGH-visibility banner + row.
-- 2) A cross-actor READ audit row (…0027's READ shape) — the Dev Doctor VIEWED
--    the dev patient's first encounter (ec…d1). The trigger writes only INSERT/
--    UPDATE/DELETE; a READ row is written by api_get_patient_record at runtime,
--    so we seed one directly here (authz.audit_log is REVOKE'd from clients but
--    seed.sql runs as the superuser). Owner self-reads are NEVER logged (D2-15),
--    so without this the list would show only the patient's own seed-time writes.
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO public.break_glass_grants (id, patient_id, actor_user_id, facility_id, reason, started_at, expires_at)
VALUES (
  'bd000000-0000-0000-0000-0000000000d1',
  'e0000000-0000-0000-0000-0000000000d1',            -- the dev patient
  'd0000000-0000-0000-0000-000000000002',            -- the Dev Doctor
  '00000000-0000-0000-0000-0000000000c1',            -- Wumi Dev Clinic
  'Emergency access during an unscheduled admission',
  now() - interval '10 days',
  now() - interval '10 days' + interval '1 hour'     -- a short, already-expired window
)
ON CONFLICT (id) DO NOTHING;

-- The cross-actor READ audit row (the Dev Doctor viewed the dev patient's
-- encounter ec…d1). Guarded on the encounter existing (it is seeded above) and
-- idempotent (skip if a matching READ row is already present) so re-running
-- `db reset` does not stack duplicates.
INSERT INTO authz.audit_log (ts, actor_uid, actor_role, table_name, row_pk, action, new_data)
SELECT
  now() - interval '9 days',
  'd0000000-0000-0000-0000-000000000002', 'doctor',
  'encounters', 'ec000000-0000-0000-0000-0000000000d1', 'READ', NULL
WHERE EXISTS (
  SELECT 1 FROM public.encounters WHERE id = 'ec000000-0000-0000-0000-0000000000d1'
)
AND NOT EXISTS (
  SELECT 1 FROM authz.audit_log
  WHERE table_name = 'encounters'
    AND row_pk = 'ec000000-0000-0000-0000-0000000000d1'
    AND action = 'READ'
    AND actor_uid = 'd0000000-0000-0000-0000-000000000002'
);

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 04-01 — PROVIDER-AUTHORED clinical seed (Phase 4 Wave 0) + a registered/
-- unclaimed patient. Gives every NEW Phase-4 screen (worklist, lookup, history,
-- encounter, orders, prescribe, upload) + the D4-33 Patrol E2E realistic data.
-- ════════════════════════════════════════════════════════════════════════════
-- Same local-only seam as everything above (seed.sql is NEVER run by `supabase db
-- push` → these rows never reach cloud/prod, only local + a manual cloud-dev seed).
-- DISTINCT from the Phase-3 self-seeded rows (recorded_by = the patient): these are
-- authored by the Dev DOCTOR (d0…0002) at the Dev Clinic — what a clinician CREATES
-- in Phase 4. New readable-UUID cohort: encounter ec…d3, observations 0b…0b/0c,
-- service_request 5e…d1, medication_request 3d…d3, attachment af…d3; the
-- registered/unclaimed patient c9…03. Narratives ENCRYPTED via authz.encrypt_phi.
--
-- NOTE on attachment.encounter_id: the encounter↔attachment link column + the
-- write-Storage path land in Plan 07; the provider attachment below therefore links
-- via the existing diagnostic_report + reuses a REAL seeded object path (no dangling
-- file). Plan 07 re-seeds provider attachments with the new encounter_id link.

-- ── A provider-authored encounter (recorded_by = the Dev Doctor) ─────────────
-- A recent outpatient visit; diagnosis uses a NEWLY-seeded ICD-10 (J06.9 URTI, …0057)
-- to prove the expanded seed is usable in a real clinical row.
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, period_end,
   diagnosis_system, diagnosis_code, diagnosis_display, note_cipher, reason_narrative_cipher, recorded_by)
VALUES
  ('ec000000-0000-0000-0000-0000000000d3',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'finished', 'AMB', now() - interval '7 days', now() - interval '7 days',
   'http://hl7.org/fhir/sid/icd-10', 'J06.9', 'Acute upper respiratory infection, unspecified',
   authz.encrypt_phi('Sore throat and mild fever x3 days. Throat mildly injected, no exudate. Advised rest, fluids, symptomatic care; review if not settling.'),
   authz.encrypt_phi('Presented with sore throat and low-grade fever.'),
   'd0000000-0000-0000-0000-000000000002')
ON CONFLICT (id) DO NOTHING;

-- ── Provider-recorded vitals at that visit (linked to ec…d3) ─────────────────
INSERT INTO public.observations
  (id, patient_id, organization_id, encounter_id, status, code_system, code_code, code_display,
   value_type, value_quantity, value_unit, effective_time)
VALUES
  ('0b000000-0000-0000-0000-00000000000b','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d3','final','http://loinc.org','8480-6','Systolic blood pressure','quantity',124,'mmHg', now() - interval '7 days'),
  ('0b000000-0000-0000-0000-00000000000c','e0000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','ec000000-0000-0000-0000-0000000000d3','final','http://loinc.org','8310-5','Body temperature','quantity',37.8,'°C', now() - interval '7 days')
ON CONFLICT (id) DO NOTHING;

-- ── A provider-authored lab ORDER (ServiceRequest) — a CBC panel (one order =
--    one panel LOINC, D4-21), linked to the visit; reason ENCRYPTED. ───────────
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent,
   code_system, code_code, code_display, reason_narrative_cipher, authored_on)
VALUES
  ('5e000000-0000-0000-0000-0000000000d1',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'ec000000-0000-0000-0000-0000000000d3', 'active', 'order',
   'http://loinc.org', '58410-2', 'CBC panel - Blood by Automated count',
   authz.encrypt_phi('Rule out bacterial infection given persistent fever.'),
   now() - interval '7 days')
ON CONFLICT (id) DO NOTHING;

-- ── A provider-authored prescription (MedicationRequest) — paracetamol from the
--    local formulary; narrative + dosage ENCRYPTED; linked to the visit. ───────
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent,
   medication_code_system, medication_code_code, medication_code_display,
   note_cipher, dosage_instruction_narrative_cipher, authored_on)
VALUES
  ('3d000000-0000-0000-0000-0000000000d3',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'ec000000-0000-0000-0000-0000000000d3', 'active', 'order',
   'urn:wumi:formulary', 'PARA-500', 'Paracetamol 500mg tablet',
   authz.encrypt_phi('Symptomatic relief of fever and sore throat.'),
   authz.encrypt_phi('Take one tablet every 6 hours as needed, max 4 per day.'),
   now() - interval '7 days')
ON CONFLICT (id) DO NOTHING;

-- ── A provider-uploaded attachment (metadata) — reuses the REAL seeded CBC-scan
--    object path (a genuine de-dupe scenario) so it resolves on-device; uploaded_by
--    the Dev Doctor. (The encounter_id link column lands in Plan 07.) ────────────
DO $$
BEGIN
  IF to_regclass('public.attachments') IS NOT NULL THEN
    INSERT INTO public.attachments
      (id, patient_id, diagnostic_report_id, storage_path, mime, size_bytes, title, uploaded_by)
    VALUES
      ('af000000-0000-0000-0000-0000000000d3',
       'e0000000-0000-0000-0000-0000000000d1',
       'd5000000-0000-0000-0000-0000000000d1',
       'e0000000-0000-0000-0000-0000000000d1/d5000000-0000-0000-0000-0000000000d1/cbc-scan.png',
       'image/png', 41027, 'CBC report scan (provider-uploaded)',
       'd0000000-0000-0000-0000-000000000002')
    ON CONFLICT (id) DO NOTHING;
  END IF;
END $$;

-- ── A REGISTERED / UNCLAIMED patient (D4-07 provider-registered, not yet claimed).
--    For the ENC-01 lookup + register flow + the D4-33 E2E register-new leg. Minimal
--    provider capture (CNIC/name/DoB/gender) + a printed claim code (no-email path).
--    Fixed UUID c9…03 (distinct from the c9…01/c9…02 claim cohorts). Claim code
--    445566 (6-digit, OtpCodeField-compatible). user_id stays NULL until claimed.
--    A FIXED card_token (normally a random DEFAULT) so the Plan-04-02 debug scan
--    leg (`/clinician/lookup/scan?debugToken=…`) + the Plan-12 Patrol E2E can
--    resolve a KNOWN QR health-card token WITHOUT a live camera (FND-06). Local-only
--    (seed.sql is never run by `db push`), like every other dev seam here.
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date, card_token)
VALUES (
  'c9000000-0000-0000-0000-000000000003',
  NULL,
  authz.issue_app_id(),
  'Registered', 'UnclaimedByProvider', 'female', '1995-08-20',
  'wumi-dev-scan-card-c90003'
)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
SELECT
  'c9000000-0000-0000-0000-000000000003',
  'cnic',
  'urn:pk:nadra:cnic',
  authz.encrypt_phi('3333300000997'),
  authz.cnic_blind_index('3333300000997')
WHERE NOT EXISTS (
  SELECT 1 FROM public.patient_identifiers
  WHERE patient_id = 'c9000000-0000-0000-0000-000000000003' AND type = 'cnic'
);

INSERT INTO public.patient_claim_codes (patient_id, code_hash, kind, status)
SELECT
  'c9000000-0000-0000-0000-000000000003',
  authz.claim_code_hash('445566'),
  'printed_code',
  'active'
WHERE NOT EXISTS (
  SELECT 1 FROM public.patient_claim_codes
  WHERE patient_id = 'c9000000-0000-0000-0000-000000000003' AND status = 'active'
);

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 04-03 — POINT-OF-CARE HISTORY seed (ENC-03). Two things so the debug
-- jump-menu "Clinician · Patient record" entry opens the dev patient's record
-- WITH a coherent, complete safety summary (never a not_authorized error or an
-- empty header):
--   1) A LIVE in-progress encounter by the Dev Doctor (d0…0002) at the Dev Clinic
--      for the dev patient — this is exactly the post-bootstrap state (…0038
--      branch-2 treatment grant) that authorises api_get_clinician_summary and
--      resolves the ACTIVE FACILITY = Dev Clinic (so the Private facility-scoping
--      surfaces the dev patient's Dev-Clinic rows). Without a live grant the read
--      RAISEs not_authorized (the seeded break-glass grant is already expired).
--   2) Two PROVIDER-asserted conditions (hypertension I10 + type-2 diabetes E11.9)
--      mirroring the documented encounter diagnoses — so the summary's "active
--      problems" group is non-empty (the conditions link table is otherwise
--      populated by the Plan-04-04 encounter-documentation flow). ICD-10 codes
--      exist in public.codes (…0028) so the composite FK validates.
-- Local-only (seed.sql is NEVER run by `supabase db push`), like every dev seam here.
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES
  ('ec000000-0000-0000-0000-0000000000d4',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'in-progress', 'AMB', now() - interval '5 minutes',
   'd0000000-0000-0000-0000-000000000002')
ON CONFLICT (id) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 04-11 (D4-35/36) — a THREADED visit so the care-thread debug entry
-- (/clinician/visit/ec…d4) opens on a populated spine: a named episode groups the
-- two finished visits + the current in-progress one; a refill links back to the
-- Metformin original (refill→original); an order chains to its result
-- (order→result). Guarded on public.episode_of_care (…0068) for order-safety.
-- Local-only (seed.sql is NEVER run by `supabase db push`).
-- ════════════════════════════════════════════════════════════════════════════
DO $$
BEGIN
  IF to_regclass('public.episode_of_care') IS NOT NULL THEN
    -- The nameable topic (EpisodeOfCare).
    INSERT INTO public.episode_of_care
      (id, patient_id, organization_id, status, title, period_start)
    VALUES
      ('eb000000-0000-0000-0000-0000000000e1',
       'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
       'active', 'Hypertension management', now() - interval '120 days')
    ON CONFLICT (id) DO NOTHING;

    -- Attach all three Dev-Clinic visits to the episode so the current visit's
    -- thread shows the two earlier visits below it.
    UPDATE public.encounters
      SET episode_of_care_id = 'eb000000-0000-0000-0000-0000000000e1'
      WHERE id IN ('ec000000-0000-0000-0000-0000000000d1',
                   'ec000000-0000-0000-0000-0000000000d2',
                   'ec000000-0000-0000-0000-0000000000d4');

    -- A refill of the seeded Metformin (ed…d1) authored in the current visit —
    -- prior_prescription_id makes the original appear "before" (refill→original).
    INSERT INTO public.medication_requests
      (id, patient_id, organization_id, encounter_id, status, intent,
       medication_code_system, medication_code_code, medication_code_display,
       dosage_instruction_narrative_cipher, authored_on, prior_prescription_id,
       episode_of_care_id)
    VALUES
      ('ed000000-0000-0000-0000-0000000000e2',
       'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
       'ec000000-0000-0000-0000-0000000000d4', 'active', 'order',
       'urn:wumi:formulary', 'METF-500', 'Metformin 500mg tablet',
       authz.encrypt_phi('Refill — continue as before.'), now() - interval '4 minutes',
       'ed000000-0000-0000-0000-0000000000d1',
       'eb000000-0000-0000-0000-0000000000e1')
    ON CONFLICT (id) DO NOTHING;

    -- An order placed in an earlier visit + its result (order→result via
    -- diagnostic_reports.service_request_id). Free-text code (NULL composite) so no
    -- terminology dependency; the display carries the label.
    INSERT INTO public.service_requests
      (id, patient_id, organization_id, encounter_id, status, intent,
       code_display, priority, authored_on)
    VALUES
      ('ef000000-0000-0000-0000-0000000000e3',
       'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
       'ec000000-0000-0000-0000-0000000000d2', 'completed', 'order',
       'Lipid panel', 'routine', now() - interval '30 days')
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO public.diagnostic_reports
      (id, patient_id, organization_id, service_request_id, status, code_display,
       conclusion_cipher, effective_time, issued_at)
    VALUES
      ('df000000-0000-0000-0000-0000000000e4',
       'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
       'ef000000-0000-0000-0000-0000000000e3', 'final', 'Lipid panel — resulted',
       authz.encrypt_phi('Total cholesterol borderline; LDL within target. Recheck in 6 months.'),
       now() - interval '28 days', now() - interval '28 days')
    ON CONFLICT (id) DO NOTHING;
  END IF;
END $$;

-- Provider-asserted active problems (mirror the encounter diagnoses). Guarded on
-- public.conditions existing (…0049, a Phase-3 table) for order-safety/idempotence.
DO $$
BEGIN
  IF to_regclass('public.conditions') IS NOT NULL THEN
    INSERT INTO public.conditions
      (id, patient_id, code_system, code_code, code_display, clinical_status,
       verification_status, asserter, recorder_user_id, recorded_date, source_encounter_id, note_cipher)
    VALUES
      ('c1000000-0000-0000-0000-0000000000d1',
       'e0000000-0000-0000-0000-0000000000d1',
       'http://hl7.org/fhir/sid/icd-10', 'I10', 'Essential (primary) hypertension',
       'active', 'confirmed', 'practitioner', 'd0000000-0000-0000-0000-000000000002',
       now() - interval '120 days', 'ec000000-0000-0000-0000-0000000000d1',
       authz.encrypt_phi('Hypertension diagnosed at the routine check-up; on lifestyle management.')),
      ('c1000000-0000-0000-0000-0000000000d2',
       'e0000000-0000-0000-0000-0000000000d1',
       'http://hl7.org/fhir/sid/icd-10', 'E11.9', 'Type 2 diabetes mellitus without complications',
       'active', 'confirmed', 'practitioner', 'd0000000-0000-0000-0000-000000000002',
       now() - interval '30 days', 'ec000000-0000-0000-0000-0000000000d2',
       authz.encrypt_phi('Type 2 diabetes; controlled on metformin.'))
    ON CONFLICT (id) DO NOTHING;
  END IF;
END $$;

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 05-01 (Labs Vertical, Wave 0) — DEV LAB ORDERS (RESEARCH Assumption A5)
-- ════════════════════════════════════════════════════════════════════════════
-- WHY HERE (local + cloud-dev ONLY, NEVER prod): these are fabricated unclaimed
-- lab orders for the dev backdoor lab inbox. They live in seed.sql — the SAME
-- already-audited local-only seam every dev seed above uses. `supabase db reset`
-- (local) runs this file; `supabase db push` (the cloud-DEPLOY command) NEVER
-- executes seed.sql, so a migration deploy to wumi-health-dev/prod creates ZERO
-- rows here — by construction, not by a defeatable runtime guard (threat T-05-01
-- dev-seed-leakage; the …0057 / 02-09 precedent). The Dev Diagnostic Lab facility
-- (…fa, type='lab') + the two lab_technician/lab_admin memberships at it are seeded
-- near the top of this file (they must exist before this block's FKs resolve).
--
-- WHAT & WHY (A5 — a missing lab membership OR no orders blocks the whole
-- inbox/claim/publish path on device; UI-SPEC debug menu). 3 lab orders
-- (fulfillment_actor='lab', status='active') for the dev patient (e0…d1), linked to
-- the provider-authored visit ec…d3 (recorded_by = the Dev Doctor d0…0002 — so
-- encounters.recorded_by resolves an ordering provider for the 05-08 notification
-- fan-out test). organization_id = the ORDERING facility (Dev Clinic …c1, where the
-- doctor works); the lab stamps accepted_by_org when it CLAIMS (never the client).
-- Distinct seeded LOINC panels (…0028/…0057) so the composite-code FK validates:
--     5a…a1  CBC   58410-2  routine  — stays UNCLAIMED (Available)
--     5a…a2  CMP   24323-8  urgent   — stays UNCLAIMED (Available)
--     5a…a3  Lipid 24331-1  routine  — the pre-ACCEPTED order (guarded seam below)
--
-- NOT seeded here (by plan): panel_components (that reference table + its component
-- LOINC seed land in migration 05-06, a checked-in artifact — the …0057 precedent).
--
-- Fixed readable-UUID cohort (prefix 5a… = phase-5 lab order, distinct from the
-- Phase-4 service_request ids 5e…/ef…). Idempotent (ON CONFLICT DO NOTHING).
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent,
   code_system, code_code, code_display, reason_narrative_cipher, priority, fulfillment_actor, authored_on)
VALUES
  ('5a000000-0000-0000-0000-0000000000a1',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'ec000000-0000-0000-0000-0000000000d3', 'active', 'order',
   'http://loinc.org', '58410-2', 'CBC panel - Blood by Automated count',
   authz.encrypt_phi('Unclaimed CBC for the dev lab inbox (routine).'), 'routine', 'lab', now() - interval '3 hours'),
  ('5a000000-0000-0000-0000-0000000000a2',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'ec000000-0000-0000-0000-0000000000d3', 'active', 'order',
   'http://loinc.org', '24323-8', 'Comprehensive metabolic 2000 panel - Serum or Plasma',
   authz.encrypt_phi('Unclaimed CMP for the dev lab inbox (urgent).'), 'urgent', 'lab', now() - interval '2 hours'),
  ('5a000000-0000-0000-0000-0000000000a3',
   'e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000c1',
   'ec000000-0000-0000-0000-0000000000d3', 'active', 'order',
   'http://loinc.org', '24331-1', 'Lipid 1996 panel - Serum or Plasma',
   authz.encrypt_phi('Lab order to be pre-accepted by the Dev Diagnostic Lab (In-progress once 05-02 lands).'), 'routine', 'lab', now() - interval '6 hours')
ON CONFLICT (id) DO NOTHING;

-- ── (c) The pre-ACCEPTED order seam (D5-01 claim) — TODO(05-02) ──────────────
-- The claim columns (accepted_by / accepted_by_org / accepted_at) are ADDED by
-- migration 05-02 (a DEFAULT-safe additive ALTER — the …0061 priority/fulfillment
-- precedent); they do NOT exist at the current head (…0074). So promoting order
-- 5a…a3 to ACCEPTED (held by the dev lab_technician d0…0004 at the Dev Diagnostic
-- Lab …fa) is GUARDED on those columns existing: it is a NO-OP on a fresh reset
-- TODAY (→ 3 unclaimed lab orders exist, ≥2 as required) and AUTO-ACTIVATES on the
-- first `db reset` AFTER 05-02 lands (→ 2 Available + 1 In-progress). The UPDATE is
-- only PLANNED when the IF branch runs, so the accepted_by* column references never
-- error while the columns are absent (the plpgsql late-binding idiom the guarded
-- to_regclass blocks above use). 05-02 need not re-seed this — but if it prefers to
-- own the accepted-order seed, this block is idempotent (WHERE accepted_by IS NULL).
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'service_requests'
      AND column_name = 'accepted_by_org'
  ) THEN
    UPDATE public.service_requests
       SET accepted_by     = 'd0000000-0000-0000-0000-000000000004',   -- dev lab_technician
           accepted_by_org = '00000000-0000-0000-0000-0000000000fa',   -- Wumi Dev Diagnostic Lab
           accepted_at     = now()
     WHERE id = '5a000000-0000-0000-0000-0000000000a3'
       AND accepted_by IS NULL;
  END IF;
END $$;

-- ════════════════════════════════════════════════════════════════════════════
-- (06-03, Pharmacy Vertical) DEV PHARMACY SEED — RX-03 inbox/claim path.
-- ════════════════════════════════════════════════════════════════════════════
-- Gives the pharmacist backdoor account (pharmacist@wumihealth.dev, d0…0006 — now a
-- member of the Dev Pharmacy …fb) a REAL inbox to open on device: 2 unclaimed global
-- scripts + 1 already-accepted one. The masked pharmacy_inbox_feed rows are NOT
-- inserted here — they are MATERIALIZED automatically by the …0100 DEFINER trigger
-- trg_sync_pharmacy_inbox_feed as each script below lands, which is also what proves
-- the trigger works on a real `db reset` (asserted after seeding: feed rows >= 2).
--
-- ── ids are DERIVED from the LIVE db, never hard-coded (M-020, incident log 2026-07-14) ──
-- The dev patient's row is inserted above with `ON CONFLICT (user_id) DO NOTHING`, so
-- the literal id e0…d1 is NOT guaranteed to exist after this file runs — if a patients
-- row already existed for d0…0001 (an app flow created one), that INSERT is skipped and
-- e0…d1 is absent. Hard-coding it here would FK-fail or silently seed nothing, which is
-- exactly the stale-fixture-id trap. Every row below therefore joins
-- patients → auth.users on the login email and takes whatever patient id is really there.
--
-- Local + cloud-dev only: `db push` never runs seed.sql (the …0057 dev-leakage guard).

-- A finished visit at the Dev Clinic, recorded_by the Dev DOCTOR — the prescriber these
-- scripts are authored by. recorded_by is load-bearing beyond realism: D6-19 resolves
-- "who to notify on decline/hold" via encounters.recorded_by (medication_requests has no
-- requester column), so a NULL here would silently make the interim-clarification loop a
-- no-op on device.
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, period_end, recorded_by)
SELECT
  'ec000000-0000-0000-0000-0000000000f6', p.id, '00000000-0000-0000-0000-0000000000c1',
  'finished', 'AMB', now() - interval '3 hours', now() - interval '2 hours',
  'd0000000-0000-0000-0000-000000000002'
FROM public.patients p
JOIN auth.users u ON u.id = p.user_id
WHERE u.email = 'patient@wumihealth.dev'
ON CONFLICT (id) DO NOTHING;

-- The scripts. All intent='order' + status='active' = inbox-eligible (D-1). Real seeded
-- RXCUIs (verified present in public.codes before authoring — the composite FK
-- medication_requests_code_fk rejects an unseeded/typo'd code with 23503, so a fabricated
-- code would break `db reset` outright). Two are 'global' so ANY pharmacy sees them; one
-- is already accepted BY the Dev Pharmacy so the In-progress lane has a row too.
-- priority is mixed (routine/urgent) so the D6-04 triage ordering (stat→urgent→routine)
-- renders as something other than one flat lane on device.
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent,
   medication_code_system, medication_code_code, medication_code_display,
   dose_quantity, dose_unit, route, frequency, duration_days, dispense_quantity, refills_allowed,
   dosage_instruction_narrative_cipher,
   visibility_scope, pharmacy_display_category, priority,
   accepted_by, accepted_by_org, accepted_at, authored_on)
SELECT * FROM (
  SELECT
    'ed000000-0000-0000-0000-0000000000f1'::uuid, p.id, '00000000-0000-0000-0000-0000000000c1'::uuid,
    'ec000000-0000-0000-0000-0000000000f6'::uuid, 'active', 'order',
    'http://www.nlm.nih.gov/research/umls/rxnorm', '723', 'Amoxicillin 500mg capsule',
    500::numeric, 'mg', 'oral', 'TDS', 7, 21::numeric, 0,
    authz.encrypt_phi('Take one capsule three times daily with food. Finish the full course.'),
    'global', 'Medication', 'routine',
    NULL::uuid, NULL::uuid, NULL::timestamptz, now() - interval '2 hours'
  FROM public.patients p JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'patient@wumihealth.dev'
  UNION ALL
  SELECT
    'ed000000-0000-0000-0000-0000000000f2'::uuid, p.id, '00000000-0000-0000-0000-0000000000c1'::uuid,
    'ec000000-0000-0000-0000-0000000000f6'::uuid, 'active', 'order',
    'http://www.nlm.nih.gov/research/umls/rxnorm', '11289', 'Warfarin 5mg tablet',
    5::numeric, 'mg', 'oral', 'OD', 30, 30::numeric, 2,
    authz.encrypt_phi('Take one tablet daily in the evening. Weekly INR monitoring required.'),
    'global', 'Medication', 'urgent',
    NULL::uuid, NULL::uuid, NULL::timestamptz, now() - interval '90 minutes'
  FROM public.patients p JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'patient@wumihealth.dev'
  UNION ALL
  SELECT
    'ed000000-0000-0000-0000-0000000000f3'::uuid, p.id, '00000000-0000-0000-0000-0000000000c1'::uuid,
    'ec000000-0000-0000-0000-0000000000f6'::uuid, 'active', 'order',
    'http://www.nlm.nih.gov/research/umls/rxnorm', '36567', 'Simvastatin 20mg tablet',
    20::numeric, 'mg', 'oral', 'ON', 30, 30::numeric, 3,
    authz.encrypt_phi('Take one tablet at night.'),
    'global', 'Medication', 'routine',
    'd0000000-0000-0000-0000-000000000006'::uuid,                 -- dev pharmacist
    '00000000-0000-0000-0000-0000000000fb'::uuid,                 -- Wumi Dev Pharmacy
    now() - interval '30 minutes', now() - interval '4 hours'
  FROM public.patients p JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'patient@wumihealth.dev'
) AS s
ON CONFLICT (id) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════
-- (06-05, RX-02) SAFETY-FINDING SEED — the dev patient must produce a REAL finding of
-- EVERY kind on device, not an all-clear.
-- ════════════════════════════════════════════════════════════════════════════
-- The founder's A5 lesson (and M-007): a UI branch gated on DATA is UNVERIFIED until the data
-- that triggers it is seeded. api_check_medication_safety (06-06) and the tiered panel (06-11)
-- are pure data-driven branches — over an all-clear patient they render nothing, and "the panel
-- works" would be signed off having never displayed a single finding.
--
-- What is ALREADY here and needs nothing (verified against the live seed, not assumed):
--   • ALLERGY  — the dev patient already carries a CLINICIAN-asserted `penicillin` allergy
--     (a0…d1, seeded above at the medical-info block) and script ed…f1 is amoxicillin (723).
--     …0103 resolves amoxicillin's primary ATC to J01CA, and allergen_cross_map carries the
--     class-only row penicillin → J01CA `contraindicated`. So the allergy finding ALREADY fires
--     on the existing seed — no new row needed.
--   • The ACTIVE med list — warfarin (ed…f2, RXCUI 11289) is already active.
--
-- What is added below, one script per finding kind still missing:
--   • DDI (contraindicated, the HARD STOP)  — clarithromycin, against the ALREADY-ACCEPTED
--     simvastatin script (ed…f3). …0103 tiers simvastatin × clarithromycin `contraindicated` on
--     the danger limb (rhabdomyolysis). This is the ONLY contraindicated row in the whole curated
--     set, so without this script the hard-stop branch — the highest-consequence UI state in the
--     phase — is unreachable on device.
--   • DDI (major)                            — ciprofloxacin, against the active warfarin (CYP1A2).
--   • DUPLICATE THERAPY                      — atorvastatin, overlapping the active simvastatin at
--     ATC C10AA (both statins). Same class, different ingredient: the duplicate check must catch
--     it, and a same-INGREDIENT test would not prove that.
--   • D6-11 VAULT EXCLUSION                  — a vaulted rosuvastatin script, below.
--
-- ids DERIVED from the LIVE db (M-020) — the same discipline as the 06-03 block above.
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent,
   medication_code_system, medication_code_code, medication_code_display,
   dose_quantity, dose_unit, route, frequency, duration_days, dispense_quantity, refills_allowed,
   dosage_instruction_narrative_cipher,
   visibility_scope, priority, authored_on)
-- NOTE: pharmacy_display_category is DELIBERATELY not supplied — …0103's BEFORE trigger derives
-- it. Passing a literal here would mask a broken derivation behind a hand-written value.
SELECT * FROM (
  -- Contraindicated DDI vs the accepted simvastatin script (ed…f3).
  SELECT
    'ed000000-0000-0000-0000-0000000000f4'::uuid, p.id, '00000000-0000-0000-0000-0000000000c1'::uuid,
    'ec000000-0000-0000-0000-0000000000f6'::uuid, 'active', 'order',
    'http://www.nlm.nih.gov/research/umls/rxnorm', '21212', 'Clarithromycin 500mg tablet',
    500::numeric, 'mg', 'oral', 'BD', 7, 14::numeric, 0,
    authz.encrypt_phi('Take one tablet twice daily with food for 7 days.'),
    'global', 'urgent', now() - interval '45 minutes'
  FROM public.patients p JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'patient@wumihealth.dev'
  UNION ALL
  -- Major DDI vs the active warfarin script (ed…f2).
  SELECT
    'ed000000-0000-0000-0000-0000000000f5'::uuid, p.id, '00000000-0000-0000-0000-0000000000c1'::uuid,
    'ec000000-0000-0000-0000-0000000000f6'::uuid, 'active', 'order',
    'http://www.nlm.nih.gov/research/umls/rxnorm', '2551', 'Ciprofloxacin 500mg tablet',
    500::numeric, 'mg', 'oral', 'BD', 5, 10::numeric, 0,
    authz.encrypt_phi('Take one tablet twice daily for 5 days. Complete the course.'),
    'global', 'routine', now() - interval '25 minutes'
  FROM public.patients p JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'patient@wumihealth.dev'
  UNION ALL
  -- Duplicate therapy vs the active simvastatin (both ATC C10AA — same class, DIFFERENT ingredient).
  SELECT
    'ed000000-0000-0000-0000-0000000000f7'::uuid, p.id, '00000000-0000-0000-0000-0000000000c1'::uuid,
    'ec000000-0000-0000-0000-0000000000f6'::uuid, 'active', 'order',
    'urn:wumi:formulary', 'ATOR-20', 'Atorvastatin 20mg tablet',
    20::numeric, 'mg', 'oral', 'ON', 30, 30::numeric, 1,
    authz.encrypt_phi('Take one tablet at night.'),
    'global', 'routine', now() - interval '15 minutes'
  FROM public.patients p JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'patient@wumihealth.dev'
  UNION ALL
  -- D6-11 VAULT-EXCLUSION case: an active rosuvastatin the patient has VAULTED (below). It must be
  -- EXCLUDED from the safety union — so it must NOT raise a duplicate-therapy finding against the
  -- other statins, and the exclusion must leak nothing about its existence (D6-37: the check
  -- reports reduced `coverage`, it does not block and does not reveal what was hidden).
  SELECT
    'ed000000-0000-0000-0000-0000000000f8'::uuid, p.id, '00000000-0000-0000-0000-0000000000c1'::uuid,
    'ec000000-0000-0000-0000-0000000000f6'::uuid, 'active', 'order',
    'http://www.nlm.nih.gov/research/umls/rxnorm', '301542', 'Rosuvastatin 10mg tablet',
    10::numeric, 'mg', 'oral', 'ON', 30, 30::numeric, 0,
    authz.encrypt_phi('Take one tablet at night.'),
    'global', 'routine', now() - interval '10 days'
  FROM public.patients p JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'patient@wumihealth.dev'
) AS s
ON CONFLICT (id) DO NOTHING;

-- Vault the rosuvastatin script so the D6-11 exclusion has a real subject on device.
-- Guarded + id-derived, exactly like the …0055 vault block above.
DO $$
BEGIN
  IF to_regclass('public.vault_items') IS NOT NULL THEN
    INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
    SELECT p.id, 'medication_request', 'ed000000-0000-0000-0000-0000000000f8'::uuid
    FROM public.patients p
    JOIN auth.users u ON u.id = p.user_id
    WHERE u.email = 'patient@wumihealth.dev'
      AND EXISTS (SELECT 1 FROM public.medication_requests mr
                  WHERE mr.id = 'ed000000-0000-0000-0000-0000000000f8'::uuid)
    ON CONFLICT (patient_id, resource_type, resource_id) DO NOTHING;
  END IF;
END $$;

-- ════════════════════════════════════════════════════════════════════════════
-- Plan 07-01 (Scheduling & Atomic Booking, Wave 0) — DEV APPOINTMENT SEED
-- SCAFFOLD. **NOTHING BELOW EXECUTES YET** — every statement is commented out,
-- because none of the tables it names exists before wave 3. Each block carries
-- the plan that fills it in.
-- ════════════════════════════════════════════════════════════════════════════
--
-- ── WHY THIS LIVES IN seed.sql AND NOT IN A NEW `seed_dev.sql` ──────────────
-- `supabase/seed.sql` is the ONLY seed file the CLI runs here. There is no
-- `seed_dev.sql` in this repo and `supabase/config.toml` has NO `[db.seed]`
-- block [VERIFIED 2026-07-28 by grep, not transcribed from the plan], so the CLI
-- default `sql_paths = ['./seed.sql']` applies. A parallel seed file would be
-- SILENTLY never executed, and the failure would only surface at waves 7-9 as
-- empty debug-jump-menu screens that look exactly like an app bug. Extend this
-- file. Do not create a sibling.
--
-- ── HOW EVERY BLOCK BELOW MUST BE WRITTEN WHEN IT IS FILLED IN ─────────────
--   • DERIVE every target id from the LIVE db by joining auth.users on email
--     (`JOIN auth.users u ON u.id = p.user_id WHERE u.email = '…@wumihealth.dev'`)
--     — never hard-code an id a `db reset` invalidates (ledger M-020; the exact
--     bug that made a Phase-5 handoff render EMPTY after a reset).
--   • Wrap anything referencing a table that a LATER migration creates in the
--     `IF to_regclass('public.x') IS NOT NULL THEN` guard used above, so a
--     partial `db reset` mid-phase still seeds cleanly.
--   • `ON CONFLICT … DO NOTHING`, so a re-run is idempotent.
--   • These rows are FABRICATED dev data for local + cloud-dev ONLY, NEVER prod
--     — the same seam as every block above.
--   • A UI branch gated on DATA is UNVERIFIED until the data exists (M-007): the
--     point of each row below is that the on-device UAT can actually REACH the
--     state, in both light and dark.
--
-- ── THE ROWS THE DEBUG JUMP-MENU NEEDS ─────────────────────────────────────
--
-- 07-1x (owner: 07-07 availability substrate) ✅ FILLED IN — the three blocks below are LIVE SQL
--    at the END of this file ("PLAN 07-07 — DEV AVAILABILITY SEED"). Items 4-7 remain scaffold.
--   1. AVAILABILITY TEMPLATE — a recurring weekly template for the dev doctor
--      (doctor@wumihealth.dev, d0…0002) at the Dev Clinic: Mon-Fri 09:00-13:00
--      and 17:00-20:00, 30-minute slots, in the facility's own zone
--      (facilities.timezone, D7-27 — never date_trunc('day', now())).
--      Without this NOTHING is bookable on a device and the whole booking flow
--      renders an empty free-times list.
--
--   2. HOLIDAY / PER-DAY OVERRIDE — one `closed` override on an upcoming date
--      (so `availability_test.sql` skip 1's "a closed override yields zero free
--      slots" has a real on-device counterpart), plus one narrowed-hours
--      override on a different date (so "a date override WINS over the recurring
--      template" is visible, not only asserted).
--
--   3. DELEGATE ROW — the dev nurse (nurse@wumihealth.dev, d0…0003) as an
--      availability delegate for the dev doctor, so the D7-01 delegation branch
--      of the editor is reachable on-device; the clinic admin
--      (clinic.admin@wumihealth.dev, d0…0007) deliberately NOT a delegate, so
--      the DENY branch is reachable too.
--
-- 07-1x (owner: 07-05 booking RPC / 07-06 lifecycle) ✅ ITEMS 4 + 5 FILLED IN by plan 07-11 —
--    the LIVE SQL is at the END of this file ("PLAN 07-11 — DEV APPOINTMENT + RELATIONSHIP SEED").
--    Items 6 and 7 remain scaffold (6 is in fact already covered by the specialty backfill below).
--   4. DEPENDENT RELATIONSHIP — an ACTIVE `public.patient_relationships` row
--      making the dev patient (patient@wumihealth.dev, d0…0001) the guardian of
--      a minor dependent patient, so the D7-08 "Booking for…" proxy selector has
--      a real subject; plus an INACTIVE relationship to a second patient so the
--      refusal branch is reachable. NOTE: `public.patient_relationships` ALREADY
--      EXISTS today (Phase 2) — this block can be written as soon as the proxy
--      RPC lands; it does not wait on new DDL.
--
--   5. APPOINTMENT FIXTURES on `public.appointments` — one row per state the UI
--      renders, all for the dev doctor so the provider Schedule tab is populated
--      on first open:
--        • booked, TODAY, later today            → the realtime today-view (D7-33)
--        • booked, tomorrow                      → the patient Appointments tab
--        • arrived                               → the arrive → start/resume
--                                                  encounter hand-off (D7-20)
--        • fulfilled, in the past                → the "not reschedulable /
--                                                  not cancellable" branch
--        • cancelled                             → proves a cancelled row frees
--                                                  its window (D7-18)
--        • no-show, in the past                  → the D7-19 manual no-show state
--        • one is_overbook=true row WITH a reason → the D7-05 staff force-overbook
--                                                  render (it sits OUTSIDE the
--                                                  partial EXCLUDE predicate)
--      Every row must carry the D7-26 wall-time columns (timezone /
--      start_time_local / end_time_local) once 07-04 adds them, or the client
--      renders in the device zone and a travelling patient is five hours wrong.
--      Anchor them on a `f7000000-…` id prefix (unused elsewhere in this file).
--
-- 07-1x (owner: 07-09 specialty catalogue)
--   6. PRACTITIONER SPECIALTIES — at least two `practitioner_specialties` rows
--      for the dev doctor, drawn ONLY from the catalogue 07-09 reads out of PMDC
--      Appendix III (07-SPECIALTY-SOURCE.md). Do NOT invent a specialty or a code
--      to make the seed convenient (the Phase-4 DATA GATE / M-001) — if the row
--      you want is not in the source list, the seed is wrong, not the source.
--
-- 07-1x (owner: 07-10 server reminders / 07-15 device reminders)
--   7. REMINDER PREFERENCES — one non-default `reminder_preferences` row for the
--      dev patient (e.g. a single 6h lead instead of the D7-23 defaults of 24h
--      and 3h), so the "custom lead times are honoured" path is reachable
--      on-device and not only in pgTAP.
-- ════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════
-- PLAN 07-07 — DEV AVAILABILITY SEED (LIVE). Scaffold items 1-3 above, filled in.
-- ════════════════════════════════════════════════════════════════════════════
-- THIS IS A HARD PRECONDITION, NOT A CONVENIENCE. From 07-05 onward every booking
-- path is gated by authz.is_bookable_window, which is FALSE for every window when a
-- practitioner has published no availability. Without the rows below the dev doctor
-- is unbookable, 07-12's on-device UAT renders an empty free-times list, and 07-16's
-- E2E has nothing to tap — a failure that looks exactly like an app bug.
--
--   1. TEMPLATE   — Mon-Fri, TWO sessions a day (09:00-13:00 and 17:00-20:00), 30-min
--                   slots, at the Wumi Dev Clinic. Two sessions is deliberate: it is
--                   the case a naive "one rule per weekday" resolver silently deletes,
--                   so the seed exercises the real multi-window projection.
--   2. OVERRIDES  — one `closed` day (the holiday case: zero free slots) and one
--                   `custom` day with narrowed hours + a different slot length (the
--                   "an override BEATS the template" case), both on UPCOMING weekdays.
--   3. DELEGATE   — the dev NURSE may edit the dev doctor's times; the dev CLINIC ADMIN
--                   is deliberately NOT given a delegate row, so BOTH branches of the
--                   D7-01 authority are reachable on device: the admin passes through
--                   the availability.write permission branch instead, and any other
--                   staff account (e.g. the pharmacist) is a genuine DENY.
--
-- ── HOW THE DATES ARE CHOSEN, AND WHY THEY ARE NOT LITERALS ────────────────
-- A hard-coded "2026-08-14" rots into the past and the override silently stops being
-- demonstrable. The two override dates are computed as the next Mon-Fri on/after
-- (facility-local today + 7) and the one after it — so they are ALWAYS upcoming, always
-- land on a day the template actually covers (a `closed` override on a Sunday would
-- prove nothing, since Sunday has no template hours to suppress), and are derived from
-- the FACILITY's own calendar day (D7-27), never the server's UTC day.
--
-- M-020: the practitioner id is DERIVED by joining auth.users on the seeded email —
-- public.practitioners.id is a gen_random_uuid() default above, so a hard-coded value
-- would render this block inert after the very next `db reset`. Facility ids ARE
-- literals because THIS file inserts them with explicit stable ids.
-- Guarded by to_regclass so a partial reset mid-phase still seeds cleanly; idempotent.
-- ════════════════════════════════════════════════════════════════════════════
DO $$
DECLARE
  v_clinic  constant uuid := '00000000-0000-0000-0000-0000000000c1';
  v_prac    uuid;
  v_doc_uid uuid;
  v_nurse   uuid;
  v_zone    text;
  v_today   date;
  v_closed  date;
  v_custom  date;
BEGIN
  IF to_regclass('public.practitioner_availability') IS NULL THEN
    RETURN;
  END IF;

  SELECT p.id, p.user_id INTO v_prac, v_doc_uid
  FROM public.practitioners p
  JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'doctor@wumihealth.dev';

  IF v_prac IS NULL THEN
    RETURN;   -- the dev doctor's practitioner row is seeded above; nothing to hang availability on
  END IF;

  SELECT u.id INTO v_nurse FROM auth.users u WHERE u.email = 'nurse@wumihealth.dev';

  SELECT COALESCE(f.timezone, 'Asia/Karachi') INTO v_zone
  FROM public.facilities f WHERE f.id = v_clinic;
  v_zone  := COALESCE(v_zone, 'Asia/Karachi');
  v_today := (now() AT TIME ZONE v_zone)::date;   -- the FACILITY's calendar day, not the server's

  v_closed := v_today + 7;
  WHILE EXTRACT(DOW FROM v_closed) NOT BETWEEN 1 AND 5 LOOP
    v_closed := v_closed + 1;
  END LOOP;

  v_custom := v_closed + 1;
  WHILE EXTRACT(DOW FROM v_custom) NOT BETWEEN 1 AND 5 LOOP
    v_custom := v_custom + 1;
  END LOOP;

  -- 1. The recurring weekly template: 5 weekdays x 2 sessions = 10 rules.
  --    Stable ids of the form ab000000-…-00000000<WW><SS> so a re-run is a no-op.
  INSERT INTO public.practitioner_availability
    (id, practitioner_id, organization_id, weekday, starts_at_local, ends_at_local,
     slot_minutes, effective_from, active, created_by)
  SELECT
    ('ab000000-0000-0000-0000-00000000'
      || lpad(wd::text, 2, '0') || lpad(s.sess::text, 2, '0'))::uuid,
    v_prac, v_clinic, wd::smallint, s.starts, s.ends, 30, v_today, true, v_doc_uid
  FROM generate_series(1, 5) AS wd
  CROSS JOIN (VALUES
    (1, time '09:00', time '13:00'),
    (2, time '17:00', time '20:00')
  ) AS s(sess, starts, ends)
  ON CONFLICT DO NOTHING;

  -- 2. The two per-day overrides.
  INSERT INTO public.practitioner_availability_overrides
    (id, practitioner_id, organization_id, override_date, kind,
     starts_at_local, ends_at_local, slot_minutes, reason, created_by)
  VALUES
    ('ac000000-0000-0000-0000-000000000001', v_prac, v_clinic, v_closed, 'closed',
     NULL, NULL, NULL, 'Dev seed — public holiday (the zero-free-slots case)', v_doc_uid),
    ('ac000000-0000-0000-0000-000000000002', v_prac, v_clinic, v_custom, 'custom',
     time '10:00', time '12:00', 20,
     'Dev seed — short clinic, 20-minute slots (the override-beats-template case)', v_doc_uid)
  ON CONFLICT DO NOTHING;

  -- 3. The delegate. The clinic admin is deliberately absent — see the header.
  IF v_nurse IS NOT NULL THEN
    INSERT INTO public.availability_delegates
      (practitioner_id, delegate_user_id, granted_by, active)
    VALUES (v_prac, v_nurse, v_doc_uid, true)
    ON CONFLICT (practitioner_id, delegate_user_id) DO NOTHING;
  END IF;
END $$;

-- ════════════════════════════════════════════════════════════════════════════
-- SPECIALTY BACKFILL for the seeded practitioner (Plan 07-09, D7-10/D7-40)
-- ════════════════════════════════════════════════════════════════════════════
-- WHY A SEED AND NOT A MIGRATION: `…0118` deliberately does NOT enforce NOT NULL / at-least-one
-- on public.practitioner_specialties. There are no rows for real practitioners anywhere yet
-- (public.practitioners is provisioned lazily — `…0066` mints a self-row on first badge issue —
-- and Phase-8 staff onboarding is what fills it properly), so enforcing the join table would break
-- every existing login the moment it applied. RESEARCH LBF-10 says this in as many words. The
-- correct form is a DEV-SEED assignment for the seeded accounts, which is this block, plus the
-- onboarding capture the plan ships on the register + approve surfaces.
-- It also lives here rather than in the migration because a migration runs on CLOUD too, and dev
-- fixtures must never reach `wumi-health-dev` (`db push` never runs seed.sql — the `…0115`
-- availability-seed precedent, immediately above).
--
-- WHAT IT MAKES DEMONSTRABLE ON-DEVICE (07-UI-SPEC §3 "Booking flow — discovery"):
--   • Multi-valued is REAL, not theoretical: one doctor, TWO specialties, one of them primary.
--   • Two working ALIAS paths: typing "child specialist" finds Pediatrics, typing "family doctor"
--     or "gp" finds Family Medicine — the aliases are authored by us, so a live path that proves
--     they actually match is worth more than the seed row itself.
--   • The honest-empty case the UI-SPEC requires ("No doctors are taking appointments in
--     {Cardiology} yet") is available for free: the other 38 bookable specialties have no doctor.
--
-- M-020: the practitioner id is DERIVED by joining auth.users on the seeded email — the id is a
-- gen_random_uuid() default, so a hard-coded value would render this block inert after the very
-- next `db reset`. The specialty CODES are likewise DERIVED from the regulation's printed names
-- through authz.pmdc_specialty_code, never typed (M-001) — so a code that drifts fails loudly here
-- instead of silently seeding nothing.
-- Guarded by to_regclass so a partial reset mid-phase still seeds cleanly; idempotent.
-- ════════════════════════════════════════════════════════════════════════════
DO $$
DECLARE
  v_prac    uuid;
  v_doc_uid uuid;
  v_primary text;
  v_second  text;
  v_n       int;
BEGIN
  IF to_regclass('public.practitioner_specialties') IS NULL THEN
    RETURN;
  END IF;

  SELECT p.id, p.user_id INTO v_prac, v_doc_uid
  FROM public.practitioners p
  JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'doctor@wumihealth.dev';

  IF v_prac IS NULL THEN
    RETURN;   -- the dev doctor's practitioner row is seeded above; nothing to attach a specialty to
  END IF;

  v_primary := authz.pmdc_specialty_code('Family Medicine');
  v_second  := authz.pmdc_specialty_code('Pediatrics');

  INSERT INTO public.practitioner_specialties (practitioner_id, specialty_code, is_primary, created_by)
  VALUES (v_prac, v_primary, true,  v_doc_uid),
         (v_prac, v_second,  false, v_doc_uid)
  ON CONFLICT (practitioner_id, specialty_code) DO UPDATE
  SET is_primary = EXCLUDED.is_primary;

  -- Fail loudly rather than seed nothing: if a derived code stopped resolving, the two rows above
  -- would have raised on the FK — this catches the subtler case of a partial insert.
  SELECT count(*) INTO v_n
  FROM public.practitioner_specialties WHERE practitioner_id = v_prac;

  IF v_n < 2 THEN
    RAISE EXCEPTION 'dev seed: expected the Dev Doctor to carry 2 specialties, found %', v_n;
  END IF;
END $$;

-- ════════════════════════════════════════════════════════════════════════════
-- PLAN 07-11 — DEV APPOINTMENT + RELATIONSHIP SEED (LIVE). Scaffold items 4-5 above.
-- ════════════════════════════════════════════════════════════════════════════
-- These rows are what make the Phase-7 patient surfaces REACHABLE on a device. A UI
-- branch gated on DATA is UNVERIFIED until the data exists (M-007), so every state the
-- debug jump-menu advertises has a row here that puts it on screen.
--
-- ── WHY THE ROWS ARE INSERTED DIRECTLY AND NOT THROUGH THE RPCs ─────────────
-- `…0112` REVOKEd client DML and made every write RPC-only, but the RPCs are SECURITY
-- DEFINER wrappers around authority checks that need an `auth.uid()`. seed.sql runs as the
-- table OWNER with no session, so `api_book_appointment` would refuse every row with
-- `not_authenticated`. The owner-level INSERT below is the same seam every other clinical
-- fixture in this file uses. It still satisfies EVERY table-level guarantee — the partial
-- EXCLUDE and all four CHECKs from `…0114` — because those are constraints, not RPC logic.
--
-- ── ON-GRID IS A HARD REQUIREMENT, NOT A NICETY ────────────────────────────
-- 07-07 publishes the dev doctor Mon-Fri 09:00-13:00 and 17:00-20:00, 30-minute slots, in
-- the FACILITY's zone. Every fixed-schedule row below therefore starts on a 30-minute
-- boundary inside one of those two sessions and lasts exactly 30 minutes. An off-grid row
-- would occupy a window no free-times list ever shows, and 07-12's UAT would be booking
-- against a phantom.
--
-- ── THE ONE CLOCK-RELATIVE ROW, AND WHY IT IS HONEST ───────────────────────
-- The "Happening now" strip (UI-SPEC surface 1) is gated on an appointment whose window
-- CONTAINS the current instant. That cannot be expressed as a literal — a fixed time is
-- "now" only for the minute the seed ran. So the `arrived` row is snapped to the current
-- 30-minute boundary in the facility's zone, which is on-grid by construction. When a
-- `db reset` happens OUTSIDE published hours that window sits outside the template, and
-- the row is then marked `is_overbook` with a reason saying exactly that — which is the
-- truthful record (a clinic seeing an arrived patient off-hours is precisely what D7-05
-- exists for) and also puts the overbook marker on screen. Whether it is inside the
-- template is not GUESSED: `authz.is_bookable_window`, the same predicate the RPCs gate
-- on, is asked.
--
-- M-020: every id a `db reset` regenerates (the practitioner, the patient) is DERIVED by
-- joining `auth.users` on the seeded email. The appointment ids themselves are literals on
-- the `f7000000-…` prefix the 07-01 scaffold reserved, because the debug jump-menu
-- deep-links to them by id and a random id would make those entries dead on every reset.
-- Guarded by to_regclass so a partial reset mid-phase still seeds cleanly; idempotent.
-- ════════════════════════════════════════════════════════════════════════════
DO $$
DECLARE
  v_clinic     constant uuid := '00000000-0000-0000-0000-0000000000c1';
  v_dependent  constant uuid := 'c9000000-0000-0000-0000-000000000001';
  v_inactive   constant uuid := 'c9000000-0000-0000-0000-000000000002';
  v_prac       uuid;
  v_doc_uid    uuid;
  v_pat        uuid;
  v_pat_uid    uuid;
  v_zone       text;
  v_today      date;
  v_next       date;          -- the next weekday the template covers
  v_prev       date;          -- the most recent past weekday
  v_prev2      date;
  v_now_slot   timestamptz;   -- the current 30-minute grid boundary
  v_in_window  boolean;
BEGIN
  IF to_regclass('public.appointments') IS NULL
     OR to_regclass('public.patient_relationships') IS NULL THEN
    RETURN;
  END IF;

  SELECT p.id, p.user_id INTO v_prac, v_doc_uid
  FROM public.practitioners p
  JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'doctor@wumihealth.dev';

  SELECT p.id, p.user_id INTO v_pat, v_pat_uid
  FROM public.patients p
  JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'patient@wumihealth.dev';

  IF v_prac IS NULL OR v_pat IS NULL THEN
    RETURN;   -- both are seeded above; without them there is nothing to hang these on
  END IF;

  SELECT COALESCE(f.timezone, 'Asia/Karachi') INTO v_zone
  FROM public.facilities f WHERE f.id = v_clinic;
  v_zone  := COALESCE(v_zone, 'Asia/Karachi');
  v_today := (now() AT TIME ZONE v_zone)::date;   -- the FACILITY's day, not the server's

  -- The nearest weekday strictly AFTER today, and the two most recent before it.
  v_next := v_today + 1;
  WHILE EXTRACT(DOW FROM v_next) NOT BETWEEN 1 AND 5 LOOP
    v_next := v_next + 1;
  END LOOP;

  v_prev := v_today - 1;
  WHILE EXTRACT(DOW FROM v_prev) NOT BETWEEN 1 AND 5 LOOP
    v_prev := v_prev - 1;
  END LOOP;

  v_prev2 := v_prev - 1;
  WHILE EXTRACT(DOW FROM v_prev2) NOT BETWEEN 1 AND 5 LOOP
    v_prev2 := v_prev2 - 1;
  END LOOP;

  -- "Now", snapped DOWN to a 30-minute boundary and converted back to an instant through
  -- the facility's zone. A zone conversion both ways; never offset arithmetic.
  v_now_slot := (date_trunc('hour', (now() AT TIME ZONE v_zone))
                 + CASE WHEN EXTRACT(MINUTE FROM (now() AT TIME ZONE v_zone)) >= 30
                        THEN interval '30 minutes' ELSE interval '0 minutes' END)
                AT TIME ZONE v_zone;

  v_in_window := authz.is_bookable_window(
                   v_prac, v_clinic, v_now_slot, v_now_slot + interval '30 minutes');

  -- ── 4. THE PROXY RELATIONSHIPS (D7-08) ────────────────────────────────────
  -- ACTIVE: the dev patient is guardian of the seeded unclaimed patient, so 07-12's
  -- "Booking for…" selector has a real second option. INACTIVE: a second row the selector
  -- must NOT list — an expired relationship is not shown-and-disabled, because advertising
  -- access the patient does not have is its own defect (the DF-76 honesty rule).
  INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status)
  SELECT v_dependent, v_pat_uid, 'child', 'active'
  WHERE EXISTS (SELECT 1 FROM public.patients WHERE id = v_dependent)
    AND NOT EXISTS (
      SELECT 1 FROM public.patient_relationships
      WHERE patient_id = v_dependent AND proxy_user_id = v_pat_uid);

  INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status)
  SELECT v_inactive, v_pat_uid, 'other', 'inactive'
  WHERE EXISTS (SELECT 1 FROM public.patients WHERE id = v_inactive)
    AND NOT EXISTS (
      SELECT 1 FROM public.patient_relationships
      WHERE patient_id = v_inactive AND proxy_user_id = v_pat_uid);

  -- ── 5. THE APPOINTMENT FIXTURES ───────────────────────────────────────────
  -- `timezone` is the ONLY wall-time column named: start_time_local / end_time_local are
  -- GENERATED from it and naming either raises 428C9 (…0112's writer warning).
  --
  --   f7…01  booked, next weekday 09:00       → Upcoming rail + the detail's full rail
  --   f7…02  arrived, the CURRENT half hour   → the Happening-now strip
  --   f7…03  fulfilled, last weekday 10:00    → Past rail + the reduced "Book again" rail
  --   f7…04  cancelled by a reschedule 11:00  → Cancelled rail + the "Moved to" link row
  --   f7…05  booked, next weekday 17:30       → f7…04's replacement, carries "Moved from"
  --   f7…06  noshow, two weekdays ago 12:00   → the D7-19 state (Cancelled rail, red pill)
  --   f7…07  waitlist, no time at all         → the timeless row + its own day group
  --   f7…08  booked OVERBOOK, next weekday 12:00 → 07-12's SELF-OVERLAP warning (surface 6)
  --
  -- ── WHY f7…08 IS AN OVERBOOK, AND WHY THAT IS THE HONEST FIXTURE ──────────
  -- The self-overlap warning (D7-04) fires when the patient taps a FREE time they are
  -- already booked at. With one dev doctor those two facts normally cannot coexist: a
  -- live ordinary appointment makes its own window `taken`, so the chip never offers it.
  -- An `is_overbook` row is deliberately OUTSIDE the `…0114` partial EXCLUDE and outside
  -- api_get_available_slots' `taken` anti-join (`…0115:1257` — `AND NOT a.is_overbook`),
  -- so 12:00 keeps rendering as FREE while the patient genuinely has a live appointment
  -- then. That is not a trick: it is exactly the real-world case the warning exists for —
  -- the clinic fitted this patient in over the grid (D7-05), and the grid still shows the
  -- slot open to everyone else. Tapping 12:00 as the dev patient reaches the warning in
  -- one tap, and "Book anyway" then genuinely books, because the EXCLUDE ignores the
  -- overbook row. A second practitioner would be the other way to seed this; it was not
  -- taken because it would move `api_search_providers`' doctor_count for the seeded
  -- specialties and turn sibling assertions RED for a fixture's sake.
  INSERT INTO public.appointments
    (id, patient_id, practitioner_id, organization_id, status,
     start_time, end_time, timezone, description,
     is_overbook, overbook_reason, cancellation_reason, previous_appointment_id,
     booked_by_uid, desired_date)
  VALUES
    ('f7000000-0000-0000-0000-000000000001', v_pat, v_prac, v_clinic, 'booked',
     (v_next + time '09:00') AT TIME ZONE v_zone,
     (v_next + time '09:30') AT TIME ZONE v_zone,
     v_zone, 'Follow-up visit', false, NULL, NULL, NULL, v_pat_uid, NULL),

    ('f7000000-0000-0000-0000-000000000002', v_pat, v_prac, v_clinic, 'arrived',
     v_now_slot, v_now_slot + interval '30 minutes',
     v_zone, 'Walk-in consultation',
     NOT v_in_window,
     CASE WHEN v_in_window THEN NULL
          ELSE 'Dev seed - arrived outside published hours (the D7-05 record)' END,
     NULL, NULL, v_doc_uid, NULL),

    ('f7000000-0000-0000-0000-000000000003', v_pat, v_prac, v_clinic, 'fulfilled',
     (v_prev + time '10:00') AT TIME ZONE v_zone,
     (v_prev + time '10:30') AT TIME ZONE v_zone,
     v_zone, 'Blood pressure review', false, NULL, NULL, NULL, v_pat_uid, NULL),

    ('f7000000-0000-0000-0000-000000000004', v_pat, v_prac, v_clinic, 'cancelled',
     (v_next + time '11:00') AT TIME ZONE v_zone,
     (v_next + time '11:30') AT TIME ZONE v_zone,
     v_zone, 'Follow-up visit', false, NULL, 'rescheduled', NULL, v_pat_uid, NULL),

    ('f7000000-0000-0000-0000-000000000005', v_pat, v_prac, v_clinic, 'booked',
     (v_next + time '17:30') AT TIME ZONE v_zone,
     (v_next + time '18:00') AT TIME ZONE v_zone,
     v_zone, 'Follow-up visit', false, NULL, NULL,
     'f7000000-0000-0000-0000-000000000004', v_pat_uid, NULL),

    ('f7000000-0000-0000-0000-000000000006', v_pat, v_prac, v_clinic, 'noshow',
     (v_prev2 + time '12:00') AT TIME ZONE v_zone,
     (v_prev2 + time '12:30') AT TIME ZONE v_zone,
     v_zone, 'Routine check', false, NULL, NULL, NULL, v_doc_uid, NULL),

    ('f7000000-0000-0000-0000-000000000007', v_pat, v_prac, v_clinic, 'waitlist',
     NULL, NULL, NULL, 'Next available opening',
     false, NULL, NULL, NULL, v_pat_uid, v_next + 7),

    ('f7000000-0000-0000-0000-000000000008', v_pat, v_prac, v_clinic, 'booked',
     (v_next + time '12:00') AT TIME ZONE v_zone,
     (v_next + time '12:30') AT TIME ZONE v_zone,
     v_zone, 'Fitted in over the grid',
     true, 'Dev seed - clinic fitted the patient in (the D7-04 self-overlap fixture)',
     NULL, NULL, v_doc_uid, NULL)
  ON CONFLICT (id) DO NOTHING;
END $$;

-- ── Engine 1 · price list (dev fixture for the billing slice) ───────────────
INSERT INTO public.service_catalog
  (id, organization_id, code, display, category, unit_price, currency)
VALUES
  ('c1000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-0000000000c1',
   'CONSULT-OPD','Outpatient consultation','consultation',1500.00,'PKR'),
  ('c1000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-0000000000c1',
   'LAB-CBC','Complete blood count','lab',800.00,'PKR'),
  ('c1000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-0000000000c1',
   'LAB-HBA1C','HbA1c','lab',1200.00,'PKR'),
  ('c1000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-0000000000c1',
   'PHARM-METF500','Metformin 500mg (30 tablets)','pharmacy',350.00,'PKR'),
  ('c1000000-0000-0000-0000-000000000005','00000000-0000-0000-0000-0000000000c1',
   'PROC-ECG','Electrocardiogram','procedure',1000.00,'PKR')
ON CONFLICT (id) DO NOTHING;

-- ── Dev-only TOTP enrollment ────────────────────────────────────────────────
-- Staff roles require a second factor, so a freshly reset stack would lock every
-- seeded staff account out. These are FIXED dev secrets (never use in a hosted
-- project); scripts/dev_totp_codes.sh prints the live code for each.
INSERT INTO auth.mfa_factors (id, user_id, friendly_name, factor_type, status, secret, created_at, updated_at)
SELECT v.factor_id::uuid, u.id, 'dev-authenticator', 'totp', 'verified', v.secret, now(), now()
FROM (VALUES
  ('doctor@wumihealth.dev',         'f0000000-0000-0000-0000-000000000001', 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP'),
  ('nurse@wumihealth.dev',          'f0000000-0000-0000-0000-000000000002', 'KRSXG5CTMVRXEZLUKRSXG5CTMVRXEZLU'),
  ('clinic.admin@wumihealth.dev',   'f0000000-0000-0000-0000-000000000003', 'MFRGGZDFMZTWQ2LKMFRGGZDFMZTWQ2LK'),
  ('hospital.admin@wumihealth.dev', 'f0000000-0000-0000-0000-000000000004', 'NBSWY3DPEB3W64TMMQNBSWY3DPEB3W64'),
  ('superadmin@wumihealth.dev',     'f0000000-0000-0000-0000-000000000005', 'ONSWG4TFOQXC2LTPONSWG4TFOQXC2LTP'),
  ('lab.tech@wumihealth.dev',       'f0000000-0000-0000-0000-000000000006', 'PFSXG5DJNZSXG5DJNZSXG5DJNZSXG5DJ'),
  ('pharmacist@wumihealth.dev',     'f0000000-0000-0000-0000-000000000007', 'QFSXG5DJNZSXG5DJNZSXG5DJNZSXG5DJ')
) AS v(email, factor_id, secret)
JOIN auth.users u ON u.email = v.email
ON CONFLICT (id) DO NOTHING;
