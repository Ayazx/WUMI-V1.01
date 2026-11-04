-- Migration 014 — PostgREST API wrappers (public schema) (AUTHZ-02/06, D-37)
--
-- These public-schema wrappers are the ONLY functions Flutter calls via PostgREST. The authz schema
-- is NOT in the PostgREST db_schema exposure (config.toml [api].schemas omits it), so authz.* is
-- unreachable from the client; these thin wrappers bridge the gap via SECURITY DEFINER and expose
-- ONLY the minimal surface. Never expose internal authz helpers directly.
--
-- The pgTAP acceptance criterion "authz.* not callable via PostgREST" is provable by querying the
-- PostgREST schema list (config.toml) — authz is absent; only these public.api_* wrappers appear.
--
-- Portable standard SQL (D-02): idempotent; no secrets. Depends on migration 008 (authz.has_permission,
-- authz.current_role_at) and migration 013 (authz.record_security_event).

-- ── api_has_permission: Flutter's live permission check ─────────────────────
-- supabase.rpc('api_has_permission', {'p_permission': 'users.view', 'p_facility_id': <uuid?>})
CREATE OR REPLACE FUNCTION public.api_has_permission(
  p_permission  text,
  p_facility_id uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN authz.has_permission(p_permission, p_facility_id);
END;
$$;

REVOKE ALL ON FUNCTION public.api_has_permission(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_has_permission(text, uuid) TO authenticated;

-- ── api_get_user_role: the caller's role at a facility (cosmetic UI) ────────
CREATE OR REPLACE FUNCTION public.api_get_user_role(
  p_facility_id uuid DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN authz.current_role_at(p_facility_id);
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_user_role(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_user_role(uuid) TO authenticated;

-- ── api_record_security_event: Flutter's step-up audit write (AUTH-07) ──────
CREATE OR REPLACE FUNCTION public.api_record_security_event(
  p_event_type text,
  p_metadata   jsonb DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN authz.record_security_event(p_event_type, p_metadata, NULL);
END;
$$;

REVOKE ALL ON FUNCTION public.api_record_security_event(text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_record_security_event(text, jsonb) TO authenticated;
