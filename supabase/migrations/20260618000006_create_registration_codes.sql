-- Migration 006 — registration_codes + atomic consume RPC (AUTH-01, D-25/D-26/D-27/D-45)
--
-- D-26: every code is tracked — value, bound role, issuing admin, single-use consumption
--       (used_by/used_at), expiry, status. A SECURITY DEFINER RPC validates + ATOMICALLY consumes
--       the code at signup (single-use enforced at the DB via FOR UPDATE, never on the client).
-- D-27: the code binds the ROLE ONLY, not a facility — a leaked code can only ever mint that role,
--       never a facility binding (facility membership is assigned separately, D-41).
-- D-45 / T-01-11: ENUMERATION-SAFE. Every failure mode (unknown / expired / used / revoked) raises
--       the SAME generic 'invalid_registration_code' (SQLSTATE P0001) — the error never reveals
--       whether a code exists, is expired, or was already used.
-- T-01-09: registration-code race (double-consume) is prevented by SELECT ... FOR UPDATE — the second
--       concurrent attempt blocks, then finds status<>'active' and raises the generic error.
--
-- This migration MUST precede migration 012 (signup trigger calls authz.consume_registration_code()).
-- File timestamp ordering (…006 < …012) guarantees that.
--
-- Portable standard SQL (D-02): idempotent; no secrets. Depends on migration 003 (authz.valid_roles).

-- ── Registration codes table ────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS authz.registration_codes (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code        text NOT NULL UNIQUE,                       -- random, URL-safe
  role        text NOT NULL REFERENCES authz.valid_roles(role),  -- bound role (D-27: role only)
  -- D-25 refinement (founder, 2026-06-23): two code kinds, distinguished by allowed_emails —
  --   • NULL / empty → Kind 2: any email, SINGLE-USE (consumed on first signup; the original behavior).
  --   • non-empty    → Kind 1: only these emails may use it, and it is REUSABLE (never consumed; the
  --                     UNIQUE email on auth.users still prevents a second account per listed email).
  allowed_emails text[],
  issued_by   uuid REFERENCES auth.users(id),
  used_by     uuid REFERENCES auth.users(id),
  used_at     timestamptz,
  expires_at  timestamptz NOT NULL,
  status      text NOT NULL DEFAULT 'active'
                CHECK (status IN ('active', 'used', 'expired', 'revoked')),
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_registration_codes_code
  ON authz.registration_codes (code);

REVOKE ALL ON authz.registration_codes FROM anon, authenticated;

-- ── Atomic consume / verify (D-26, FOR UPDATE; D-25 refinement 2026-06-23) ──────
-- Verifies a code against the signup email + the user's SELECTED role, and returns the bound role.
-- Raises (aborting the signup INSERT → atomicity) on any failure. Called by the signup trigger
-- (migration 12) under SECURITY DEFINER; granted to supabase_auth_admin.
--   • Kind 2 (allowed_emails NULL/empty): any email, SINGLE-USE → consumed (status='used').
--   • Kind 1 (allowed_emails non-empty): email must be in the list, REUSABLE → NOT consumed.
-- The selected role must always equal the code's bound role.
-- NOTE: GoTrue masks a trigger exception as a generic 500 to the client (it never sees these distinct
-- messages), so the register screen shows ONE combined hint; the distinct ERRCODEs aid server logs/tests.
DROP FUNCTION IF EXISTS authz.consume_registration_code(text, uuid);
CREATE OR REPLACE FUNCTION authz.consume_registration_code(
  p_code          text,
  p_user_id       uuid,
  p_email         text,
  p_selected_role text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_role    text;
  v_status  text;
  v_expires timestamptz;
  v_emails  text[];
BEGIN
  -- Lock the candidate row so a concurrent consume blocks rather than double-spends (T-01-09).
  SELECT role, status, expires_at, allowed_emails
  INTO   v_role, v_status, v_expires, v_emails
  FROM   authz.registration_codes
  WHERE  code = p_code
  FOR UPDATE;

  -- Enumeration-safe (D-45): identical generic error for unknown / expired / used / revoked.
  IF NOT FOUND OR v_status <> 'active' OR v_expires <= now() THEN
    RAISE EXCEPTION 'invalid_registration_code' USING ERRCODE = 'P0001';
  END IF;

  -- The selected role must match the code's bound role (D-25 refinement).
  IF p_selected_role IS DISTINCT FROM v_role THEN
    RAISE EXCEPTION 'registration_code_role_mismatch' USING ERRCODE = 'P0001';
  END IF;

  IF v_emails IS NOT NULL AND array_length(v_emails, 1) > 0 THEN
    -- Kind 1 — email-bound + reusable: the signup email must be listed; do NOT consume.
    IF NOT EXISTS (SELECT 1 FROM unnest(v_emails) AS e WHERE lower(e) = lower(p_email)) THEN
      RAISE EXCEPTION 'registration_code_email_mismatch' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    -- Kind 2 — any-email + single-use: atomically consume.
    UPDATE authz.registration_codes
    SET    status = 'used', used_by = p_user_id, used_at = now()
    WHERE  code = p_code;
  END IF;

  RETURN v_role;
END;
$$;

REVOKE ALL ON FUNCTION authz.consume_registration_code(text, uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION authz.consume_registration_code(text, uuid, text, text) TO supabase_auth_admin;
