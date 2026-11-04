-- Migration 015 — public.api_get_perm_version wrapper (AUTHZ-07, D-38)
--
-- The client-side perm_version staleness check (D-37/D-38) needs a CHEAP live read of the caller's
-- current perm_version to compare against the (possibly stale) value baked into its access-token JWT.
-- authz.user_coarse_roles is the source of truth for that integer (migration 003, A5) and is bumped by
-- the override/role triggers (migration 005). But authz is NOT exposed to PostgREST (config.toml
-- [api].schemas omits it), so the client cannot read that table directly — exactly as designed.
--
-- This thin public-schema SECURITY DEFINER wrapper bridges the gap with the SAME pattern as the other
-- public.api_* wrappers (migration 014): it returns ONLY the caller's own perm_version (keyed on
-- (SELECT auth.uid()) — never a client-supplied id), so it leaks nothing about other users and cannot
-- be used to enumerate. On mismatch the client calls auth.refreshSession() ONCE (D-38) which re-runs
-- the custom hook and re-stamps the JWT — no Realtime, no forced re-login.
--
-- Returns the integer perm_version, or NULL if the caller has no coarse-role row (defensive; the
-- signup trigger guarantees a row for every real user, so NULL only occurs pre-signup-trigger).
--
-- Portable standard SQL (D-02): idempotent; no secrets. Depends on migration 003
-- (authz.user_coarse_roles).

CREATE OR REPLACE FUNCTION public.api_get_perm_version()
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_perm_version integer;
BEGIN
  SELECT perm_version
  INTO   v_perm_version
  FROM   authz.user_coarse_roles
  WHERE  user_id = (SELECT auth.uid());

  RETURN v_perm_version;  -- NULL when no row (pre-signup-trigger); client treats as "no refresh"
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_perm_version() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_perm_version() TO authenticated;
