-- Migration 013 — security_events audit table + record_security_event RPC (AUTH-07)
--
-- AUTH-07 step-up audit. Every re-auth / step-up event (Vault unlock, biometric, MFA, vault access)
-- is recorded here. Written ONLY via authz.record_security_event() (SECURITY DEFINER); the public
-- wrapper public.api_record_security_event() (migration 014) is what Flutter calls.
--
-- REVOKE ALL on the base table FROM authenticated, anon — clients can neither read nor write it
-- directly (write-only via the RPC; reads are an admin/audit concern handled later).
--
-- The actor (user_id) is captured server-side from (SELECT auth.uid()) inside the RPC — never
-- trusted from a client-supplied id.
--
-- Portable standard SQL (D-02): idempotent; no secrets. Depends on migration 003 (authz schema).

CREATE TABLE IF NOT EXISTS authz.security_events (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  event_type text NOT NULL CHECK (event_type IN (
               'step_up_requested', 'step_up_granted', 'step_up_denied',
               'biometric_unlock', 'biometric_failure', 'mfa_enrolled',
               'mfa_challenge_passed', 'mfa_challenge_failed',
               'vault_accessed', 'vault_locked')),
  metadata   jsonb,
  ip_address inet,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_security_events_user_id
  ON authz.security_events (user_id);

REVOKE ALL ON authz.security_events FROM anon, authenticated;

-- ── record_security_event: the only writer of security_events ───────────────
CREATE OR REPLACE FUNCTION authz.record_security_event(
  p_event_type text,
  p_metadata   jsonb DEFAULT NULL,
  p_ip         inet  DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
  v_id      uuid;
BEGIN
  v_user_id := (SELECT auth.uid());
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- The CHECK constraint validates event_type; an invalid type raises and is not recorded.
  INSERT INTO authz.security_events (user_id, event_type, metadata, ip_address)
  VALUES (v_user_id, p_event_type, p_metadata, p_ip)
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION authz.record_security_event(text, jsonb, inet) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.record_security_event(text, jsonb, inet) TO authenticated;
