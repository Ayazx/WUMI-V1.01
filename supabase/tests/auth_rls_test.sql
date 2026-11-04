-- ════════════════════════════════════════════════════════════════════════════
-- Phase-1 authorization pgTAP proof suite  (Plan 01-04, Gate A)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves the authz backbone (migrations 003–014) at the DATABASE level. Replaces the
-- Wave-0 placeholder skeleton (the original stub assertions) with 15 real assertions.
-- Run: `supabase test db`.  This file contains ZERO stub assertions — every test is live.
--
-- pgTAP RLS rule (ENGINEERING.md "What NOT to Use" / RESEARCH.md Pattern 10):
--   A denied SELECT/UPDATE/DELETE under RLS returns 0 ROWS SILENTLY — only INSERT raises.
--   Every deny proof below therefore asserts a ROW COUNT (results_eq ... ARRAY[0]),
--   NEVER a thrown exception. throws_ok is used ONLY for the registration-code RPC
--   (an explicit RAISE), never for an RLS denial.
--
-- JWT context per test user (Pattern 10):
--   SET LOCAL ROLE authenticated;
--   PERFORM set_config('request.jwt.claims', '{"sub":"<uuid>", ...}', true);
--   → auth.uid() inside the policies/resolver returns that sub, so RLS evaluates as
--     if that user's JWT were live. The resolver reads the user's role from
--     public.facility_memberships and account status from authz.user_coarse_roles —
--     NEVER from the JWT's user_metadata (that is the whole point of AUTHZ-05).
--
-- AUTHZ-03 SELF-ROW CAVEAT (01-03 handoff): profiles_select is
--   is_active AND ( uid = id  OR  has_permission('users.view') ).
--   A user ALWAYS sees their OWN profile row. The deny-wins proof is therefore asserted
--   on the COUNT of NON-SELF rows (admin1 sees all 3; admin2 — denied — sees only its
--   own 1) AND directly via authz.has_permission('users.view', NULL) per user.
--
-- All seeding + assertions run inside the BEGIN/ROLLBACK below — no data persists.
-- No founder credentials required — local Docker stack only.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(17);

-- ──────────────────────────────────────────────────────────────────────────────
-- Fixed UUIDs (readable a/b/c prefixes)
--   a… = users   b… = facilities   c… = registration code id (unused, code is text)
-- ──────────────────────────────────────────────────────────────────────────────
--   a0…01  admin1   hospital_admin @ HospitalA, GRANT users.view  (override)
--   a0…02  admin2   hospital_admin @ HospitalA, DENY  users.view  (override)
--   a0…03  patient  (target profile only; no memberships)
--   a0…04  doctorA  doctor @ HospitalA
--   a0…05  forged   patient coarse role, NO memberships (AUTHZ-05 forgery subject)
--   a0…06  pending  patient coarse role status='pending' (AUTH-01 split-activation)
--   a0…07  super    super_admin with a GLOBAL (NULL facility) membership
--   a0…08  clinic   clinic_admin (perm_version propagation subject)
--   b0…01  HospitalA
--   b0…02  HospitalB
-- ──────────────────────────────────────────────────────────────────────────────

-- ── Seed auth.users (the signup trigger fires AFTER INSERT → patient/active coarse
--    role + a profiles row for each). We then refine roles via memberships / coarse
--    status below. instance_id+aud+role+email satisfy GoTrue's NOT NULL columns. ──
INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES
  ('00000000-0000-0000-0000-000000000000','a0000000-0000-0000-0000-000000000001','authenticated','authenticated','admin1@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a0000000-0000-0000-0000-000000000002','authenticated','authenticated','admin2@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a0000000-0000-0000-0000-000000000003','authenticated','authenticated','patient@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a0000000-0000-0000-0000-000000000004','authenticated','authenticated','doctora@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a0000000-0000-0000-0000-000000000005','authenticated','authenticated','forged@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a0000000-0000-0000-0000-000000000006','authenticated','authenticated','pending@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a0000000-0000-0000-0000-000000000007','authenticated','authenticated','super@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a0000000-0000-0000-0000-000000000008','authenticated','authenticated','clinic@test.wumi');

-- ── Facilities (HospitalA already partly used as HQ id in seed; use fresh b… ids) ─
INSERT INTO public.facilities (id, name) VALUES
  ('b0000000-0000-0000-0000-000000000001','Hospital A'),
  ('b0000000-0000-0000-0000-000000000002','Hospital B');

-- ── Memberships define the EFFECTIVE role the resolver reads ──────────────────
-- patient also gets a HospitalB membership so the AUTHZ-04 scope test (5) proves doctorA is
-- FILTERED OUT of an EXISTING HospitalB row, not merely querying an empty set.
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a0000000-0000-0000-0000-000000000001','b0000000-0000-0000-0000-000000000001','hospital_admin'),
  ('a0000000-0000-0000-0000-000000000002','b0000000-0000-0000-0000-000000000001','hospital_admin'),
  ('a0000000-0000-0000-0000-000000000004','b0000000-0000-0000-0000-000000000001','doctor'),
  ('a0000000-0000-0000-0000-000000000003','b0000000-0000-0000-0000-000000000002','patient'),
  ('a0000000-0000-0000-0000-000000000007', NULL,                                 'super_admin'),
  ('a0000000-0000-0000-0000-000000000008','b0000000-0000-0000-0000-000000000001','clinic_admin');

-- ── Coarse-role refinements ───────────────────────────────────────────────────
-- admin1/admin2/doctorA/clinic must be ACTIVE for is_active to pass. The trigger already
-- wrote them as patient/active; set the coarse role to match the membership (cosmetic, but
-- keeps perm_version semantics correct for the clinic_admin propagation test).
UPDATE authz.user_coarse_roles SET role = 'hospital_admin' WHERE user_id IN
  ('a0000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-000000000002');
UPDATE authz.user_coarse_roles SET role = 'doctor'      WHERE user_id = 'a0000000-0000-0000-0000-000000000004';
UPDATE authz.user_coarse_roles SET role = 'super_admin' WHERE user_id = 'a0000000-0000-0000-0000-000000000007';
UPDATE authz.user_coarse_roles SET role = 'clinic_admin', perm_version = 1
  WHERE user_id = 'a0000000-0000-0000-0000-000000000008';
-- pending user: coarse status flips to pending (the DB-level activation gate, D-34).
UPDATE authz.user_coarse_roles SET status = 'pending' WHERE user_id = 'a0000000-0000-0000-0000-000000000006';

-- ── Per-user overrides over users.view (AUTHZ-03 deny-wins) ───────────────────
-- admin1 GRANT (redundant with the hospital_admin role default, but proves grant path);
-- admin2 DENY (must beat the role-default grant). Global scope (facility_id NULL).
INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id) VALUES
  ('a0000000-0000-0000-0000-000000000001','users.view','grant', NULL),
  ('a0000000-0000-0000-0000-000000000002','users.view','deny',  NULL);

-- ── A registration code for the AUTH-01 atomic single-use proof ───────────────
INSERT INTO authz.registration_codes (code, role, expires_at, status) VALUES
  ('TESTCODE-NURSE-001','nurse', now() + interval '1 day', 'active');

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) AUTHZ-03 — deny-wins, asserted on NON-SELF profile rows + the resolver
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. admin1 (role grant + grant override, no deny) sees ALL profiles in this test's
--    cohort. The signup trigger created one profiles row per auth.users insert (the 8
--    a0… users) → admin1, holding users.view, sees all 8 of them. Scoped to the test
--    cohort (id IN a0…01..08) so the assertion is robust to ANY seeded baseline rows
--    that supabase/seed.sql persists (the dev backdoor accounts) — `supabase test db`
--    runs against the reset DB, which now includes seed.sql. A bare `count(*)` would
--    couple this RLS proof to the seed-account count; scoping keeps it a pure
--    deny-wins proof. (admin1 still proves it can see EVERY non-self row it should.)
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-000000000001","role":"authenticated","app_metadata":{"role":"hospital_admin"}}', true);
SELECT results_eq(
  $$SELECT count(*)::int FROM public.profiles
      WHERE id IN (
        'a0000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-000000000002',
        'a0000000-0000-0000-0000-000000000003','a0000000-0000-0000-0000-000000000004',
        'a0000000-0000-0000-0000-000000000005','a0000000-0000-0000-0000-000000000006',
        'a0000000-0000-0000-0000-000000000007','a0000000-0000-0000-0000-000000000008')$$,
  ARRAY[8],
  '(1) AUTHZ-03 admin1 (users.view via role+grant) sees all 8 test-cohort profiles'
);

-- 2. admin2 (same role, but a DENY override) sees ONLY its own self-row (the uid=id
--    escape) → count 1. This is the deny-wins proof on NON-SELF rows: every other
--    profile is hidden because deny beats the hospital_admin role grant.
SELECT set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-000000000002","role":"authenticated","app_metadata":{"role":"hospital_admin"}}', true);
SELECT results_eq(
  'SELECT count(*)::int FROM public.profiles',
  ARRAY[1],
  '(2) AUTHZ-03 admin2 (DENY override) sees only its own self-row — deny wins on all 8 non-self rows'
);

-- 3. Resolver-level deny-wins, independent of the self-row escape:
--    has_permission(users.view) is TRUE for admin1, FALSE for admin2.
--    Called under RESET ROLE (superuser) WITH request.jwt.claims set — auth.uid() reads the
--    claims GUC regardless of DB role, and the `authenticated` role deliberately lacks USAGE on
--    the locked-down authz schema (that lock-down is itself proven by invariant (h)/test 14), so
--    the resolver cannot be (and is not) called as `authenticated` directly. This mirrors how the
--    resolver actually runs in production: inside an RLS policy, as the SECURITY DEFINER owner.
RESET ROLE;
SELECT set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  authz.has_permission('users.view', NULL),
  '(3) AUTHZ-03 resolver: admin1 has_permission(users.view) = true'
);

SELECT set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT ok(
  NOT authz.has_permission('users.view', NULL),
  '(4) AUTHZ-03 resolver: admin2 deny override beats role grant → has_permission(users.view) = false'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) AUTHZ-04 — facility scope: doctor@HospitalA sees 0 HospitalB-scoped rows
-- ══════════════════════════════════════════════════════════════════════════════

-- 5. doctorA queries facility_memberships filtered to HospitalB (where the patient holds a
--    real membership row). The membership-SELECT policy lets a user see only OWN rows OR rows
--    at a facility they staff.manage. doctorA holds neither at HospitalB → the existing
--    HospitalB row is filtered out → 0 rows (silent RLS denial, not an error).
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-000000000004","role":"authenticated","app_metadata":{"role":"doctor"}}', true);
SELECT results_eq(
  $$SELECT count(*)::int FROM public.facility_memberships
      WHERE facility_id = 'b0000000-0000-0000-0000-000000000002'$$,
  ARRAY[0],
  '(5) AUTHZ-04 doctor@HospitalA sees 0 HospitalB-scoped facility_memberships rows'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) AUTHZ-05 — user_metadata forgery has NO effect on RLS
-- ══════════════════════════════════════════════════════════════════════════════

-- 6. The forged user is a patient with NO memberships, but presents a JWT whose
--    user_metadata.role = hospital_admin. The resolver ignores user_metadata entirely
--    (it reads facility_memberships) → 0 facilities visible despite the forged claim.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-000000000005","role":"authenticated","user_metadata":{"role":"hospital_admin"},"app_metadata":{"role":"patient"}}', true);
SELECT results_eq(
  'SELECT count(*)::int FROM public.facilities',
  ARRAY[0],
  '(6) AUTHZ-05 forged user_metadata role=hospital_admin grants 0 facility rows (metadata is ignored)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) AUTH-01 — registration code atomic single-use
-- ══════════════════════════════════════════════════════════════════════════════

-- 7. First consume returns the bound role ('nurse').
RESET ROLE;
SELECT is(
  authz.consume_registration_code('TESTCODE-NURSE-001','a0000000-0000-0000-0000-000000000003','patient@test.wumi','nurse'),
  'nurse',
  '(7) AUTH-01 first consume_registration_code returns the bound role (nurse)'
);

-- 8. Second consume of the SAME code raises the generic enumeration-safe error.
SELECT throws_ok(
  $$SELECT authz.consume_registration_code('TESTCODE-NURSE-001','a0000000-0000-0000-0000-000000000003','patient@test.wumi','nurse')$$,
  'P0001',
  'invalid_registration_code',
  '(8) AUTH-01 second consume of a used code raises generic invalid_registration_code (single-use)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) AUTH-01 — pending user blocked by is_active at the DB level
-- ══════════════════════════════════════════════════════════════════════════════

-- 9. is_active() returns false for the pending user (status='pending').
SELECT ok(
  NOT authz.is_active('a0000000-0000-0000-0000-000000000006'),
  '(9) AUTH-01 is_active() = false for a status=pending coarse role'
);

-- 10. Under RLS the pending user sees 0 profiles — NOT even its own self-row, because
--     is_active leads the USING clause (pending → deny-by-default, D-34/T-01-15).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-000000000006","role":"authenticated","app_metadata":{"role":"patient","status":"pending"}}', true);
SELECT results_eq(
  'SELECT count(*)::int FROM public.profiles',
  ARRAY[0],
  '(10) AUTH-01 pending user sees 0 profiles (is_active gate blocks even the self-row) — DB-level proof'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) NEW — super_admin with a NULL-facility membership is never locked out
-- ══════════════════════════════════════════════════════════════════════════════

-- 11. super_admin's only membership is global (facility_id NULL). A facility-scoped
--     check with a concrete (non-NULL) facility still returns true (IS NOT DISTINCT
--     FROM fix: a global membership matches any facility). Run under RESET ROLE +
--     claims (see test 3 note on the locked-down authz schema).
RESET ROLE;
SELECT set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-000000000007","role":"authenticated","app_metadata":{"role":"super_admin"}}', true);
SELECT ok(
  authz.has_permission('users.view', 'b0000000-0000-0000-0000-000000000002'),
  '(11) super_admin (global NULL-facility membership) passes a facility-scoped has_permission check'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (g) NEW — role_permissions change bumps perm_version for ALL holders of that role
-- ══════════════════════════════════════════════════════════════════════════════

-- 12. clinic_admin user starts at perm_version = 1.
RESET ROLE;
SELECT is(
  (SELECT perm_version FROM authz.user_coarse_roles WHERE user_id = 'a0000000-0000-0000-0000-000000000008'),
  1,
  '(12) perm_version starts at 1 for the clinic_admin test user'
);

-- 13. Inserting a NEW role_permission for clinic_admin bumps that user's perm_version to 2
--     (the bump_perm_version_for_role trigger fires for every holder of the role).
INSERT INTO authz.role_permissions (role, permission) VALUES ('clinic_admin','audit.view');
SELECT is(
  (SELECT perm_version FROM authz.user_coarse_roles WHERE user_id = 'a0000000-0000-0000-0000-000000000008'),
  2,
  '(13) role_permissions INSERT bumps clinic_admin holder perm_version 1 → 2 (role-level propagation)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (h) NEW — authz.* not reachable via PostgREST; only public.api_* is the bridge
-- ══════════════════════════════════════════════════════════════════════════════

-- 14. has_permission lives ONLY in authz, NOT in public (PostgREST exposes public/storage/
--     graphql_public — config.toml — so authz.has_permission is unreachable via HTTP),
--     while the public.api_has_permission wrapper DOES exist (the only client bridge).
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON p.pronamespace = n.oid
    WHERE n.nspname = 'public' AND p.proname = 'has_permission'
  )
  AND EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON p.pronamespace = n.oid
    WHERE n.nspname = 'public' AND p.proname = 'api_has_permission'
  ),
  '(14) authz.has_permission is NOT in public (PostgREST-blocked); public.api_has_permission wrapper exists'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (i) NEW — facility-scoped profiles / signup-trigger atomicity (combined proof)
-- ══════════════════════════════════════════════════════════════════════════════

-- 15. Signup-trigger atomicity (the (j) invariant) proven directly: every auth.users
--     INSERT above atomically produced BOTH a user_coarse_roles row AND a profiles row
--     via authz.on_signup() — so the custom hook can never fire on a roleless user
--     (T-01-16). Assert the 8 seeded users each have exactly one coarse-role row AND
--     one profile row (8 + 8 = 16), with zero missing.
--     (Facility-scoped profiles visibility per caller is exercised by tests 1/2/5/6/10
--      above — admin1 sees all, admin2/doctorA/forged/pending are scoped down.)
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM authz.user_coarse_roles
     WHERE user_id IN (
       'a0000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-000000000002',
       'a0000000-0000-0000-0000-000000000003','a0000000-0000-0000-0000-000000000004',
       'a0000000-0000-0000-0000-000000000005','a0000000-0000-0000-0000-000000000006',
       'a0000000-0000-0000-0000-000000000007','a0000000-0000-0000-0000-000000000008'))
  +
  (SELECT count(*)::int FROM public.profiles
     WHERE id IN (
       'a0000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-000000000002',
       'a0000000-0000-0000-0000-000000000003','a0000000-0000-0000-0000-000000000004',
       'a0000000-0000-0000-0000-000000000005','a0000000-0000-0000-0000-000000000006',
       'a0000000-0000-0000-0000-000000000007','a0000000-0000-0000-0000-000000000008')),
  16,
  '(15) signup-trigger atomicity: 8 users → 8 user_coarse_roles + 8 profiles (atomic, no roleless user)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (k) AUTHZ-06 — admin authority: subset-of-own-permissions on admin_set_override
-- ══════════════════════════════════════════════════════════════════════════════
--
-- D-47: an admin may GRANT a per-user override ONLY for a permission they themselves
-- hold (subset-of-own). authz.admin_set_override raises
--   'cannot_grant_unheld_permission'  (SQLSTATE P0001, per migration 008)
-- when the caller tries to grant a permission they do not hold. admin1
-- (a0…01, hospital_admin @ HospitalA) holds users.view + staff.manage but NOT
-- billing.manage (seeded unused — migration 011). The clinic user (a0…08,
-- clinic_admin @ HospitalA) is a valid target: admin1 holds staff.manage AND shares
-- HospitalA with the target, so can_admin_user() passes — isolating the subset-of-own
-- rule as the ONLY thing under test. Called under RESET ROLE + request.jwt.claims (the
-- SECURITY DEFINER RPC reads auth.uid() from the claims GUC; the authenticated role
-- lacks USAGE on the locked-down authz schema — same pattern as tests 3/4/11).

-- 16. admin1 grants billing.manage (which it does NOT hold) to the clinic target →
--     subset-of-own violation → cannot_grant_unheld_permission (P0001). This is the
--     core AUTHZ-06 assertion (an admin cannot escalate beyond their own grants).
RESET ROLE;
SELECT set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-000000000001","role":"authenticated","app_metadata":{"role":"hospital_admin"}}', true);
SELECT throws_ok(
  $$SELECT authz.admin_set_override(
      'a0000000-0000-0000-0000-000000000008','billing.manage','grant', NULL)$$,
  'P0001',
  'cannot_grant_unheld_permission',
  '(16) AUTHZ-06 admin cannot grant a permission they do not hold (subset-of-own) — billing.manage grant rejected'
);

-- 17. admin1 grants users.view (which it DOES hold, via the hospital_admin role +
--     its grant override) to the same target → succeeds. Proves the rule is a
--     subset check, not a blanket block: a held permission is grantable.
SELECT set_config('request.jwt.claims',
  '{"sub":"a0000000-0000-0000-0000-000000000001","role":"authenticated","app_metadata":{"role":"hospital_admin"}}', true);
SELECT lives_ok(
  $$SELECT authz.admin_set_override(
      'a0000000-0000-0000-0000-000000000008','users.view','grant', NULL)$$,
  '(17) AUTHZ-06 admin CAN grant a permission they hold (users.view) — subset-of-own allows it'
);

SELECT * FROM finish();

ROLLBACK;
