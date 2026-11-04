-- Migration 009 — custom access-token hook (AUTHZ-01, D-37)
--
-- Runs before every token issuance and injects the COARSE role + perm_version + status into
-- app_metadata (NEVER the client-writable metadata block — writing role there would be a
-- privilege-escalation vector; T-01-08). The claim is COSMETIC ONLY: it picks the GoRouter shell
-- and drives the
-- perm_version staleness check. The real security boundary is the live RLS + authz.has_permission()
-- resolver. "The claim gates pixels; the helper gates data." (D-37)
--
-- Reads authz.user_coarse_roles — guaranteed non-empty for any real user because the signup trigger
-- (migration 012) writes that row atomically at auth.users INSERT, before any token is minted
-- (T-01-16). Defensive: if the row is somehow absent the hook returns the event UNMODIFIED (no
-- claims) rather than failing — that degrades to a cosmetic routing miss, never an escalation.
--
-- Registered in supabase/config.toml as [auth.hook.custom_access_token].
--
-- Portable standard SQL (D-02): idempotent; no secrets. Depends on migration 003 (user_coarse_roles).

CREATE OR REPLACE FUNCTION public.custom_access_token_hook(event jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_claims   jsonb;
  v_user_id  uuid;
  v_role     text;
  v_perm_ver integer;
  v_status   text;
BEGIN
  v_user_id := (event ->> 'user_id')::uuid;
  v_claims  := event -> 'claims';

  SELECT role, perm_version, status
  INTO   v_role, v_perm_ver, v_status
  FROM   authz.user_coarse_roles
  WHERE  user_id = v_user_id;

  IF v_role IS NULL THEN
    -- No coarse-role row (should not happen post-migration-012). Return unmodified — defensive,
    -- not an escalation: the user simply lacks routing claims until the row exists.
    RETURN event;
  END IF;

  -- Inject into app_metadata (server-controlled), never the client-writable metadata block.
  v_claims := jsonb_set(v_claims, '{app_metadata,role}',         to_jsonb(v_role));
  v_claims := jsonb_set(v_claims, '{app_metadata,perm_version}', to_jsonb(v_perm_ver));
  v_claims := jsonb_set(v_claims, '{app_metadata,status}',       to_jsonb(v_status));

  RETURN jsonb_set(event, '{claims}', v_claims);
END;
$$;

-- The hook runs as supabase_auth_admin (GoTrue's role). Grant it execute + the schema/table reads
-- it needs; deny everyone else (clients must never invoke the hook directly).
GRANT USAGE  ON SCHEMA authz                       TO supabase_auth_admin;
GRANT SELECT ON authz.user_coarse_roles            TO supabase_auth_admin;
GRANT EXECUTE ON FUNCTION public.custom_access_token_hook(jsonb) TO supabase_auth_admin;
REVOKE EXECUTE ON FUNCTION public.custom_access_token_hook(jsonb) FROM PUBLIC, anon, authenticated;
