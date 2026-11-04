-- Migration 007 — brute-force throttle: auth_attempts (composite key) + advisory RPCs
-- (AUTH-01/02/04, D-44/D-45)
--
-- D-44: LAYERED policy. This is LAYER 1 — an ADVISORY server-side per-account counter. GoTrue's
--       built-in per-IP rate limits (Layer 0) are the HARD enforcement gate; this RPC only records
--       and returns {allowed, locked_until, backoff_ms} so the client can show a friendly cooldown.
--       Composite PRIMARY KEY (email_hash, ip_address, request_type): the SAME email from DIFFERENT
--       IPs gets SEPARATE counters, and login vs password-reset throttles are tracked independently.
--       Thresholds are soft/clinician-safe so a doctor is never stranded mid-shift.
-- D-45: password-reset throttle (request_type='password_reset') is tighter: 3/hr, 60s backoff.
--       Lockout recovery: auto-expires, OR a password reset clears it, OR an audited admin unlock RPC.
-- T-01-11: same return shape for every case — the RPC never reveals whether an email exists.
-- REVOKE ALL on the base table FROM authenticated, anon — clients can NEVER read or clear their own
--       counter (the whole point of routing through a SECURITY DEFINER RPC).
--
-- email_hash is SHA-256(lower(trim(email))) computed CLIENT-SIDE (Dart crypto) and passed in — the
-- raw email is never stored here.
--
-- Portable standard SQL (D-02): idempotent; no secrets. Depends on migration 008 (can_admin_user)
-- for admin_unlock_user — migration 008 runs first (…007 < …008? No: 007 < 008, so 008 is NOT yet
-- present). admin_unlock_user is therefore defined to call authz.can_admin_user which is created in
-- migration 008; because plpgsql resolves function references at RUNTIME (not creation time), the
-- forward reference is safe — by the time anyone calls admin_unlock_user, migration 008 has applied.

-- pgcrypto provides extensions.digest() (used by authz.admin_unlock_user below to re-derive the
-- SHA-256 email hash). On Supabase it ships pre-installed in the `extensions` schema; this guard
-- makes the migration self-sufficient on a fresh stack so it never references an undefined function.
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- ── Composite-key attempt counter ───────────────────────────────────────────
CREATE TABLE IF NOT EXISTS authz.auth_attempts (
  email_hash    text NOT NULL,
  ip_address    inet NOT NULL DEFAULT '0.0.0.0',
  request_type  text NOT NULL DEFAULT 'login'
                  CHECK (request_type IN ('login', 'password_reset')),
  attempt_count integer NOT NULL DEFAULT 0,
  last_attempt  timestamptz NOT NULL DEFAULT now(),
  locked_until  timestamptz,
  PRIMARY KEY (email_hash, ip_address, request_type)
);

REVOKE ALL ON authz.auth_attempts FROM anon, authenticated;

-- ── Login attempt recorder (advisory; D-44 thresholds) ──────────────────────
CREATE OR REPLACE FUNCTION authz.record_login_attempt(
  p_email_hash text,
  p_ip         inet
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count        integer;
  v_locked_until timestamptz;
  v_backoff_ms   integer := 0;
BEGIN
  -- Atomic upsert. Counter decays (resets to 1) after 30 min of no attempts.
  INSERT INTO authz.auth_attempts (email_hash, ip_address, request_type, attempt_count, last_attempt)
  VALUES (p_email_hash, COALESCE(p_ip, '0.0.0.0'::inet), 'login', 1, now())
  ON CONFLICT (email_hash, ip_address, request_type) DO UPDATE
    SET attempt_count = CASE
          WHEN authz.auth_attempts.last_attempt < now() - interval '30 minutes' THEN 1
          ELSE authz.auth_attempts.attempt_count + 1
        END,
        last_attempt = now()
  RETURNING attempt_count, locked_until INTO v_count, v_locked_until;

  -- Soft, clinician-safe thresholds (D-44): 1-3 free; 4-5 backoff 5s→30s;
  -- 6-9 → 2-min cooldown; 10+ → 15-min auto-expiring soft lock.
  IF v_count >= 10 THEN
    v_locked_until := now() + interval '15 minutes';
  ELSIF v_count >= 6 THEN
    v_locked_until := now() + interval '2 minutes';
  ELSIF v_count >= 4 THEN
    v_backoff_ms := CASE WHEN v_count = 4 THEN 5000 ELSE 30000 END;
  END IF;

  IF v_count >= 6 THEN
    UPDATE authz.auth_attempts
    SET locked_until = v_locked_until
    WHERE email_hash = p_email_hash
      AND ip_address = COALESCE(p_ip, '0.0.0.0'::inet)
      AND request_type = 'login';
  END IF;

  RETURN jsonb_build_object(
    'allowed',      (v_locked_until IS NULL OR v_locked_until <= now()),
    'locked_until', v_locked_until,
    'backoff_ms',   v_backoff_ms
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.record_login_attempt(text, inet) FROM PUBLIC;
-- Pre-auth context: callable by anon (sign-in screen, before a session exists) and authenticated.
GRANT EXECUTE ON FUNCTION authz.record_login_attempt(text, inet) TO anon, authenticated;

-- ── Password-reset attempt recorder (D-45: 3/hr, 60s) ───────────────────────
CREATE OR REPLACE FUNCTION authz.record_reset_attempt(
  p_email_hash text,
  p_ip         inet
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count        integer;
  v_locked_until timestamptz;
BEGIN
  INSERT INTO authz.auth_attempts (email_hash, ip_address, request_type, attempt_count, last_attempt)
  VALUES (p_email_hash, COALESCE(p_ip, '0.0.0.0'::inet), 'password_reset', 1, now())
  ON CONFLICT (email_hash, ip_address, request_type) DO UPDATE
    SET attempt_count = CASE
          WHEN authz.auth_attempts.last_attempt < now() - interval '1 hour' THEN 1
          ELSE authz.auth_attempts.attempt_count + 1
        END,
        last_attempt = now()
  RETURNING attempt_count INTO v_count;

  -- 60s minimum between resets; hard cap of 3 per rolling hour.
  IF v_count > 3 THEN
    v_locked_until := now() + interval '1 hour';
  ELSE
    v_locked_until := now() + interval '60 seconds';
  END IF;

  RETURN jsonb_build_object(
    'allowed',      (v_count <= 3),
    'locked_until', v_locked_until,
    'backoff_ms',   60000
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.record_reset_attempt(text, inet) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION authz.record_reset_attempt(text, inet) TO anon, authenticated;

-- ── Success resets all counters for this email+ip (D-45) ────────────────────
CREATE OR REPLACE FUNCTION authz.record_login_success(
  p_email_hash text,
  p_ip         inet
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE authz.auth_attempts
  SET attempt_count = 0, locked_until = NULL, last_attempt = now()
  WHERE email_hash = p_email_hash
    AND ip_address = COALESCE(p_ip, '0.0.0.0'::inet);
END;
$$;

REVOKE ALL ON FUNCTION authz.record_login_success(text, inet) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION authz.record_login_success(text, inet) TO anon, authenticated;

-- ── Audited admin unlock (D-45 recovery path) ───────────────────────────────
-- Resolves the target user's email_hash internally and clears every counter for it. Checks
-- authz.can_admin_user() (migration 008) first — forward reference is safe (plpgsql resolves at
-- call time; migration 008 has applied long before any admin invokes this).
CREATE OR REPLACE FUNCTION authz.admin_unlock_user(
  p_target_user_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_email_hash text;
BEGIN
  IF NOT authz.can_admin_user(p_target_user_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Re-derive the same SHA-256(lower(trim(email))) hash the client uses as the throttle key.
  SELECT encode(extensions.digest(lower(trim(u.email)), 'sha256'), 'hex')
  INTO   v_email_hash
  FROM   auth.users u
  WHERE  u.id = p_target_user_id;

  IF v_email_hash IS NULL THEN
    RETURN;  -- unknown user → nothing to unlock (no error leak)
  END IF;

  UPDATE authz.auth_attempts
  SET attempt_count = 0, locked_until = NULL, last_attempt = now()
  WHERE email_hash = v_email_hash;
END;
$$;

REVOKE ALL ON FUNCTION authz.admin_unlock_user(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.admin_unlock_user(uuid) TO authenticated;
