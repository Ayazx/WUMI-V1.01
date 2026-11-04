-- Migration 008 — authz SECURITY DEFINER resolver helpers (AUTHZ-02/03/04/05/06/07, D-30/D-32/D-47)
--
-- authz schema is NOT in PostgREST db_schema exposure. Flutter calls public.api_has_permission()
-- and the other public.api_* wrappers (migration 014), NEVER these functions directly.
--
-- EVERY function here is LANGUAGE plpgsql ... SECURITY DEFINER SET search_path = '' — never the
-- plain-SQL function language (the sehatnaama landmine: a plain-SQL SECURITY DEFINER helper is
-- INLINED by the planner, stripping the DEFINER context and re-triggering RLS → infinite recursion).
-- The plpgsql function boundary prevents inlining. (ENGINEERING.md "What NOT to Use"; T-01-07.)
--
-- D-32: authz.has_permission() is the single resolver; RLS calls it as (select authz.has_permission(...))
--       so the planner caches it once per query (initPlan), not per row.
-- D-30: deny-wins — effective = (role_permissions ∪ grant-overrides) ∖ deny-overrides.
-- super_admin fix: a global membership has facility_id IS NULL. When a facility-scoped check passes
--       p_facility_id <> NULL, the membership match uses IS NOT DISTINCT FROM (NULL=NULL true) OR
--       "facility_id IS NULL" (global grants any facility) so a global super_admin is never locked out.
-- Precedence: a facility-scoped membership wins over a global one (ORDER BY facility_id NULLS LAST).
-- Absence of a permission returns false, never null.
--
-- Portable standard SQL (D-02): idempotent; no secrets. Depends on migrations 003, 004, 005.

-- ── is_active: account-status gate for every protected RLS USING clause ──────
-- Returns false for pending/suspended users AND for a missing row (fail-closed). A pending user
-- querying a facility-scoped table therefore gets 0 rows, not an error (D-34).
CREATE OR REPLACE FUNCTION authz.is_active(p_user_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_status text;
BEGIN
  SELECT status INTO v_status
  FROM   authz.user_coarse_roles
  WHERE  user_id = p_user_id;

  RETURN COALESCE(v_status, 'pending') = 'active';
END;
$$;

REVOKE ALL ON FUNCTION authz.is_active(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION authz.is_active(uuid) TO authenticated;

-- ── has_permission: the single live resolver (deny-wins, facility-scoped) ────
CREATE OR REPLACE FUNCTION authz.has_permission(
  p_permission  text,
  p_facility_id uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id       uuid;
  v_role          text;
  v_has_role_perm boolean;
  v_has_grant     boolean;
  v_has_deny      boolean;
BEGIN
  v_user_id := (SELECT auth.uid());
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  -- Resolve the effective role for this check.
  --   * A GLOBAL check (p_facility_id IS NULL — e.g. profiles_select's users.view) must consider
  --     ALL of the caller's memberships, so a facility-scoped admin (membership at HospitalA) still
  --     resolves a role on a global permission question. Without this, no facility-scoped admin could
  --     ever pass a NULL-facility check and profiles_select would deny every hospital_admin.
  --   * A SCOPED check (p_facility_id = X) prefers the membership at X; a global membership
  --     (facility_id IS NULL = super_admin) still matches any facility (the super_admin fix), and the
  --     scoped match takes precedence via the ORDER BY.
  SELECT fm.role
  INTO   v_role
  FROM   public.facility_memberships fm
  WHERE  fm.user_id = v_user_id
    AND  (p_facility_id IS NULL                              -- global check → any membership
          OR fm.facility_id IS NOT DISTINCT FROM p_facility_id  -- scoped match (incl. NULL=NULL)
          OR fm.facility_id IS NULL)                          -- global membership → any facility
  ORDER BY (fm.facility_id IS NOT DISTINCT FROM p_facility_id) DESC,  -- prefer the scoped match
           fm.facility_id NULLS LAST
  LIMIT 1;

  IF v_role IS NULL THEN
    RETURN false;  -- not a member anywhere relevant → no permission
  END IF;

  -- Role-default permission.
  SELECT EXISTS (
    SELECT 1 FROM authz.role_permissions
    WHERE role = v_role AND permission = p_permission
  ) INTO v_has_role_perm;

  -- Per-user GRANT override (global or this facility).
  SELECT EXISTS (
    SELECT 1 FROM authz.user_permission_overrides
    WHERE user_id = v_user_id
      AND permission = p_permission
      AND effect = 'grant'
      AND (facility_id IS NULL OR facility_id IS NOT DISTINCT FROM p_facility_id)
  ) INTO v_has_grant;

  -- Per-user DENY override (global or this facility) — deny WINS (D-30, PHI fail-safe).
  SELECT EXISTS (
    SELECT 1 FROM authz.user_permission_overrides
    WHERE user_id = v_user_id
      AND permission = p_permission
      AND effect = 'deny'
      AND (facility_id IS NULL OR facility_id IS NOT DISTINCT FROM p_facility_id)
  ) INTO v_has_deny;

  RETURN (v_has_role_perm OR v_has_grant) AND NOT v_has_deny;
END;
$$;

REVOKE ALL ON FUNCTION authz.has_permission(text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION authz.has_permission(text, uuid) TO authenticated;

-- ── has_facility_access: is the caller a member of this facility? ───────────
-- A global membership (facility_id IS NULL) grants access to any facility (super_admin).
CREATE OR REPLACE FUNCTION authz.has_facility_access(p_facility_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
BEGIN
  v_user_id := (SELECT auth.uid());
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = v_user_id
      AND (p_facility_id IS NULL                              -- global check → any membership
           OR fm.facility_id IS NOT DISTINCT FROM p_facility_id
           OR fm.facility_id IS NULL)                          -- global membership → any facility
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.has_facility_access(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION authz.has_facility_access(uuid) TO authenticated;

-- ── current_role_at: the caller's role at a given facility ──────────────────
CREATE OR REPLACE FUNCTION authz.current_role_at(p_facility_id uuid)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
  v_role    text;
BEGIN
  v_user_id := (SELECT auth.uid());
  IF v_user_id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT fm.role
  INTO   v_role
  FROM   public.facility_memberships fm
  WHERE  fm.user_id = v_user_id
    AND  (p_facility_id IS NULL                              -- global query → any membership
          OR fm.facility_id IS NOT DISTINCT FROM p_facility_id
          OR fm.facility_id IS NULL)                          -- global membership → any facility
  ORDER BY (fm.facility_id IS NOT DISTINCT FROM p_facility_id) DESC,
           fm.facility_id NULLS LAST
  LIMIT 1;

  RETURN v_role;
END;
$$;

REVOKE ALL ON FUNCTION authz.current_role_at(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION authz.current_role_at(uuid) TO authenticated;

-- ── can_admin_user: authz-on-authz gate (D-47) ─────────────────────────────
-- True if the caller is a super_admin (global), OR holds staff.manage AND shares a facility with
-- the target (NO cross-facility admin — a facility-admin only ever targets own-facility users).
CREATE OR REPLACE FUNCTION authz.can_admin_user(p_target_user_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
BEGIN
  v_user_id := (SELECT auth.uid());
  IF v_user_id IS NULL OR p_target_user_id IS NULL THEN
    RETURN false;
  END IF;

  -- super_admin (a global super_admin membership) may admin anyone.
  IF EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = v_user_id
      AND fm.role = 'super_admin'
  ) THEN
    RETURN true;
  END IF;

  -- Otherwise: caller must hold staff.manage AND share at least one facility with the target.
  RETURN authz.has_permission('staff.manage', NULL)
     AND EXISTS (
       SELECT 1
       FROM   public.facility_memberships caller_fm
       JOIN   public.facility_memberships target_fm
              ON caller_fm.facility_id = target_fm.facility_id
       WHERE  caller_fm.user_id = v_user_id
         AND  target_fm.user_id = p_target_user_id
         AND  caller_fm.facility_id IS NOT NULL   -- a real shared facility, not two globals
     );
END;
$$;

REVOKE ALL ON FUNCTION authz.can_admin_user(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION authz.can_admin_user(uuid) TO authenticated;

-- ── admin_set_override: subset-of-own grant / fail-safe deny (D-47) ─────────
-- Grant requires the caller to HOLD the permission themselves (subset-of-own, D-47). Deny does NOT
-- require holding it (deny is a PHI fail-safe — an admin may always revoke). Upserts via the
-- UNIQUE INDEX conflict target from migration 005.
CREATE OR REPLACE FUNCTION authz.admin_set_override(
  p_target_user_id uuid,
  p_permission     text,
  p_effect         text,
  p_facility_id    uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_effect NOT IN ('grant', 'deny') THEN
    RAISE EXCEPTION 'invalid_effect' USING ERRCODE = 'P0001';
  END IF;

  IF NOT authz.can_admin_user(p_target_user_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Subset-of-own: a grant may only confer a permission the caller themselves holds.
  IF p_effect = 'grant' AND NOT authz.has_permission(p_permission, p_facility_id) THEN
    RAISE EXCEPTION 'cannot_grant_unheld_permission' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.user_permission_overrides (user_id, permission, effect, facility_id, granted_by)
  VALUES (p_target_user_id, p_permission, p_effect, p_facility_id, (SELECT auth.uid()))
  ON CONFLICT (user_id, permission, COALESCE(facility_id, '00000000-0000-0000-0000-000000000000'::uuid))
  DO UPDATE SET effect = EXCLUDED.effect, granted_by = EXCLUDED.granted_by, created_at = now();
END;
$$;

REVOKE ALL ON FUNCTION authz.admin_set_override(uuid, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.admin_set_override(uuid, text, text, uuid) TO authenticated;
