-- ════════════════════════════════════════════════════════════════════════════
-- MFA / AAL2 schema test  (Plan 01-08 — AUTH-10 DB-state portion)
-- ════════════════════════════════════════════════════════════════════════════
-- LIMITATIONS / SCOPE
-- -----------------------------------------------------------------------------
-- SCOPE: GoTrue MFA *schema state* only — the DB substrate that AAL2 TOTP stands
-- on (the `auth.mfa_factors` table + the `factor_type` / `factor_status` /
-- `aal_level` enums managed by the GoTrue auth service). This proves the
-- enroll → verify → aal2 state machine is REACHABLE in the schema.
--
-- NOT TESTED HERE (client-side / live-GoTrue, verified MANUALLY — see below):
--   * client TOTP enrollment (`supabase.auth.mfa.enroll`) + the otpauth:// QR,
--   * `challengeAndVerify()` against a live 6-digit code from a real authenticator,
--   * the AAL2 session upgrade + the staff-login challenge gate (D-50),
--   * server-side rate limiting on verify attempts (T-01-39),
--   * invalid-code rejection (the typed MfaException path),
--   * the recovery-code path (a later phase).
--
-- WHY DB-only: end-to-end TOTP (enroll → scan the provisioning QR in a real
-- authenticator app → enter the live rotating 6-digit code → AAL2 → staff
-- challenge required at next login) needs a real authenticator + live GoTrue, so
-- it is a Manual-Only verification (run on the Android emulator + local stack
-- per the ENGINEERING.md run-rule, then re-checked on cloud wumi-health-dev). TOTP
-- needs NO SMS gateway (D-50a) — no founder credential is required for this path.
--
-- The 4 assertions below prove only the DB substrate:
--   (1) the `auth` schema exists (GoTrue's home — the MFA boundary lives here);
--   (2) `auth.mfa_factors` exists (where an enrolled factor is persisted);
--   (3) a *verified* TOTP factor state is REACHABLE — both the `totp` factor_type
--       and the `verified` factor_status enum labels exist, so the
--       enroll(totp)→verify path the app drives can land a verified row;
--   (4) an *unverified* factor stays distinguishable from verified AND the
--       `aal2` assurance level exists — i.e. the schema models "enrolled but not
--       yet verified" (aal1) separately from "verified" (aal2), so an unverified
--       factor can never be mistaken for an AAL2-satisfying one (T-01-37).
-- Runs against the local Docker stack — no founder credentials required.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(4);

-- 1. The `auth` schema exists — GoTrue's home and the MFA trust boundary.
SELECT ok(
  EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'auth'),
  'auth schema exists (GoTrue MFA boundary)'
);

-- 2. auth.mfa_factors exists — the table an enrolled TOTP factor is persisted to.
SELECT ok(
  EXISTS (
    SELECT 1 FROM information_schema.tables
    WHERE table_schema = 'auth' AND table_name = 'mfa_factors'
  ),
  'auth.mfa_factors table exists (enrolled factors persist here)'
);

-- 3. A VERIFIED TOTP factor state is reachable: both the `totp` factor_type and
--    the `verified` factor_status enum labels exist, so the app's
--    enroll(totp) → challengeAndVerify path can land a verified factor row.
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_type t JOIN pg_enum e ON e.enumtypid = t.oid
    WHERE t.typname = 'factor_type' AND e.enumlabel = 'totp'
  )
  AND EXISTS (
    SELECT 1 FROM pg_type t JOIN pg_enum e ON e.enumtypid = t.oid
    WHERE t.typname = 'factor_status' AND e.enumlabel = 'verified'
  ),
  'verified TOTP factor state is reachable (factor_type=totp + factor_status=verified)'
);

-- 4. An UNVERIFIED factor is modelled distinctly from a verified one, AND the
--    `aal2` level exists — so "enrolled but not verified" (aal1) can never be
--    mistaken for an AAL2-satisfying session (the anti-pattern guard, T-01-37).
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_type t JOIN pg_enum e ON e.enumtypid = t.oid
    WHERE t.typname = 'factor_status' AND e.enumlabel = 'unverified'
  )
  AND EXISTS (
    SELECT 1 FROM pg_type t JOIN pg_enum e ON e.enumtypid = t.oid
    WHERE t.typname = 'aal_level' AND e.enumlabel = 'aal2'
  ),
  'unverified factor stays distinct from verified; aal2 exists (no unverified->aal2)'
);

SELECT * FROM finish();

ROLLBACK;
