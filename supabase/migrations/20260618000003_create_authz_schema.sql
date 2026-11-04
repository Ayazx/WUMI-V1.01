-- Migration 003 — authz schema + 9-role model + permissions catalog + role_permissions + user_coarse_roles
-- Phase 1 (AUTHZ-01/02, AUTH-01) — the authorization backbone. ENGINEERING.md §3, §6 "Six Hard Parts" #1.
--
-- D-31: permissions are resource.action strings in a seeded lookup TABLE (NOT a Postgres enum) —
--       enum adds need a non-transactional ALTER TYPE ADD VALUE per capability across 12 phases;
--       a lookup table is additive, FK-enforced, and queryable by the admin UI.
-- D-42: exactly 9 role values — the strict canonical set listed in the INSERT below and nothing
--       else. Seniority (e.g. a senior nurse, a lab administrator) is the role value on the
--       membership row plus permission overrides, never a 10th or 15th role.
-- D-37: the authz schema holds the real security boundary. It is NOT exposed to PostgREST
--       (config.toml [api].schemas = ["public","storage","graphql_public"] — authz absent).
--       Flutter reaches authz only via public.api_* wrappers (migration 14).
-- A5:   authz.user_coarse_roles is the custom-access-token hook's single source of truth for
--       (role, perm_version, status) — the signup trigger (migration 12) is the only path that
--       writes it at signup, so the hook can never fire on a user with no coarse_roles row.
--
-- Portable standard SQL (D-02): idempotent (IF NOT EXISTS); no project refs / secrets; applies
-- cleanly on a fresh local stack via `supabase db reset`. Every referenced object is defined
-- before use (a named prior-build defect was a migration referencing an undefined function).

-- ── The non-API authorization schema ────────────────────────────────────────
CREATE SCHEMA IF NOT EXISTS authz;

-- ── Valid roles (D-42: exactly these 9, table not enum) ─────────────────────
CREATE TABLE IF NOT EXISTS authz.valid_roles (
  role text PRIMARY KEY
);

INSERT INTO authz.valid_roles (role) VALUES
  ('patient'),
  ('doctor'),
  ('nurse'),
  ('lab_technician'),
  ('lab_admin'),
  ('pharmacist'),
  ('clinic_admin'),
  ('hospital_admin'),
  ('super_admin')
ON CONFLICT (role) DO NOTHING;

-- ── Permissions catalog (D-31: resource.action lookup table) ────────────────
CREATE TABLE IF NOT EXISTS authz.permissions (
  permission  text PRIMARY KEY,
  description text
);

-- ── Role → permission defaults (FK into both catalogs) ──────────────────────
CREATE TABLE IF NOT EXISTS authz.role_permissions (
  role       text NOT NULL REFERENCES authz.valid_roles(role) ON DELETE CASCADE,
  permission text NOT NULL REFERENCES authz.permissions(permission) ON DELETE CASCADE,
  PRIMARY KEY (role, permission)
);

-- ── Coarse role per user — the custom-access-token hook's source of truth ────
-- One row per user. status='pending' for no-code staff self-signup (D-34) awaiting
-- admin approval; 'active' otherwise. perm_version is bumped by triggers (migration 5)
-- on any role_permissions / user_permission_overrides change touching this user, so the
-- client's perm_version staleness check (D-38) can detect a stale JWT.
CREATE TABLE IF NOT EXISTS authz.user_coarse_roles (
  user_id      uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  role         text NOT NULL REFERENCES authz.valid_roles(role),
  perm_version integer NOT NULL DEFAULT 1,
  status       text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'pending')),
  -- D-25 refinement (founder, 2026-06-23): the no-code "request staff access" path stores the role the
  -- user ASKED for + (for "Other") their explanation, so the admin sees them on the approval screen and
  -- assigns the real role on approval. requested_role is plain text (NOT FK'd) because it may be 'other'
  -- (not a valid_role). Both are NULL once the account is active.
  requested_role      text,
  role_request_reason text,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now()
);

-- ── Lock the schema down (deny-by-default) ──────────────────────────────────
-- No client (anon/authenticated) may touch authz tables or functions directly; access is only
-- ever via SECURITY DEFINER helpers (migration 8) called from RLS, or via public.api_* wrappers.
REVOKE ALL ON ALL TABLES    IN SCHEMA authz FROM anon, authenticated;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA authz FROM anon, authenticated;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA authz FROM anon, authenticated;

-- The custom-access-token hook (migration 9) runs as supabase_auth_admin and must read
-- user_coarse_roles. Grant the minimum: USAGE on the schema + SELECT on that one table.
GRANT USAGE ON SCHEMA authz TO supabase_auth_admin;
GRANT SELECT ON authz.user_coarse_roles TO supabase_auth_admin;
