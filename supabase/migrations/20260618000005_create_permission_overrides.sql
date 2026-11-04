-- Migration 005 — user_permission_overrides (deny-wins) + pdpb_consents + perm_version bump triggers
-- (AUTHZ-03/05/07, D-30/D-35)
--
-- D-30: deny-wins. effective = (role_permissions ∪ grant-overrides) ∖ deny-overrides. ONE table
--       expresses "two same-role users differ" in BOTH directions (grant extra / revoke). A deny
--       is the clean per-user suspend and ALWAYS wins (fail-safe for PHI). facility_id NULL = global.
-- D-35: pdpb_consents captures the PDPB-2023 explicit-consent checkbox + privacy-notice version +
--       timestamp at registration for EVERY actor (health data = sensitive personal data). Separate
--       table (not a profile column) keeps the schema clean for Phase 2 clinical-consent expansion.
-- A4:   perm_version in user_coarse_roles must be bumped by a TRIGGER on every role_permissions /
--       user_permission_overrides change, or the client's staleness check (D-38) can never detect a
--       stale JWT. Triggers below maintain it. T-01-12: perm_version is never client-settable.
--
-- The UNIQUE INDEX (not a table constraint) is required because a UNIQUE table constraint treats
-- two NULL facility_id values as distinct — so a user could get two conflicting global overrides for
-- the same permission. COALESCE(facility_id, <sentinel>) collapses NULLs to one logical key.
--
-- Portable standard SQL (D-02): idempotent; no secrets. Depends on migrations 003, 004.

-- ── Per-user permission overrides (deny-wins, facility-scoped) ──────────────
CREATE TABLE IF NOT EXISTS authz.user_permission_overrides (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  permission  text NOT NULL REFERENCES authz.permissions(permission) ON DELETE CASCADE,
  effect      text NOT NULL CHECK (effect IN ('grant', 'deny')),
  facility_id uuid REFERENCES public.facilities(id) ON DELETE CASCADE,  -- NULL = global override
  granted_by  uuid REFERENCES auth.users(id),
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- One logical override per (user, permission, facility) — NULLs collapse to one key via the sentinel.
CREATE UNIQUE INDEX IF NOT EXISTS uq_user_permission_overrides_scope
  ON authz.user_permission_overrides (
    user_id,
    permission,
    COALESCE(facility_id, '00000000-0000-0000-0000-000000000000'::uuid)
  );

-- Index the lookup columns the resolver reads (RESEARCH.md Pitfall 2).
CREATE INDEX IF NOT EXISTS idx_user_permission_overrides_user_id
  ON authz.user_permission_overrides (user_id);

REVOKE ALL ON authz.user_permission_overrides FROM anon, authenticated;

-- ── perm_version maintenance triggers (A4 / T-01-12) ────────────────────────
-- Bump the affected user's coarse perm_version whenever their overrides change, so the JWT
-- staleness check (D-38) fires. SECURITY DEFINER so it can write authz regardless of caller.
CREATE OR REPLACE FUNCTION authz.bump_perm_version_for_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE authz.user_coarse_roles
  SET perm_version = perm_version + 1,
      updated_at   = now()
  WHERE user_id = COALESCE(NEW.user_id, OLD.user_id);
  RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_bump_perm_version_overrides ON authz.user_permission_overrides;
CREATE TRIGGER trg_bump_perm_version_overrides
  AFTER INSERT OR UPDATE OR DELETE ON authz.user_permission_overrides
  FOR EACH ROW EXECUTE FUNCTION authz.bump_perm_version_for_user();

-- A role_permissions change affects EVERY user holding that role — bump all of them.
CREATE OR REPLACE FUNCTION authz.bump_perm_version_for_role()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE authz.user_coarse_roles
  SET perm_version = perm_version + 1,
      updated_at   = now()
  WHERE role = COALESCE(NEW.role, OLD.role);
  RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_bump_perm_version_role_permissions ON authz.role_permissions;
CREATE TRIGGER trg_bump_perm_version_role_permissions
  AFTER INSERT OR UPDATE OR DELETE ON authz.role_permissions
  FOR EACH ROW EXECUTE FUNCTION authz.bump_perm_version_for_role();

-- ── PDPB explicit-consent capture (D-35) ────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.pdpb_consents (
  id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id                uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  privacy_notice_version text NOT NULL,
  consented_at           timestamptz NOT NULL DEFAULT now(),
  ip_address             inet
);

ALTER TABLE public.pdpb_consents ENABLE ROW LEVEL SECURITY;

CREATE INDEX IF NOT EXISTS idx_pdpb_consents_user_id
  ON public.pdpb_consents (user_id);
