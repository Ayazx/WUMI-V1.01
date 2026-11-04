-- Migration 016 — Wave-A admin/auth PostgREST API wrappers (public schema)
-- (AUTHZ-03/06, AUTH-04, D-34/D-45/D-47/D-48)
--
-- These public-schema wrappers are the ONLY functions the Flutter Wave-A UI calls via PostgREST
-- for the admin-authz + forgot-password flows. The authz schema is NOT exposed to PostgREST
-- (config.toml [api].schemas omits it), so every authz.* function is bridged here via a thin
-- SECURITY DEFINER plpgsql wrapper that exposes ONLY the minimal surface and re-checks
-- authorization at the DB (the UI is cosmetic — the RLS/RPC boundary is the real one, AUTHZ-05).
--
-- LANGUAGE plpgsql ... SECURITY DEFINER SET search_path = '' throughout (never plain-SQL: a
-- plain-SQL SECURITY DEFINER is INLINED by the planner, stripping the DEFINER context and
-- re-triggering RLS → infinite recursion; the sehatnaama landmine, ENGINEERING.md "What NOT to Use").
--
-- Depends on:
--   migration 007 — authz.record_reset_attempt
--   migration 008 — authz.admin_set_override, authz.can_admin_user
--   migration 011 — authz.permissions / role_permissions (the seeded catalog)
-- Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets; applies cleanly on a
-- fresh local stack via `supabase db reset`. Every referenced object is defined in an earlier
-- migration (…007/008/011 < …016), so nothing references an undefined function.

-- ════════════════════════════════════════════════════════════════════════════
-- api_admin_set_override — the ONLY save path for a per-user permission override
-- ════════════════════════════════════════════════════════════════════════════
-- The admin User-detail screen (UI-SPEC 7.2) calls this after the step-up re-auth gate. The DB
-- re-enforces can_admin_user() + subset-of-own (D-47) inside authz.admin_set_override regardless
-- of the UI — a forged client cannot escalate. Effect ∈ {grant, deny}; deny always wins (D-30).
CREATE OR REPLACE FUNCTION public.api_admin_set_override(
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
  PERFORM authz.admin_set_override(p_target_user_id, p_permission, p_effect, p_facility_id);
END;
$$;

REVOKE ALL ON FUNCTION public.api_admin_set_override(uuid, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_admin_set_override(uuid, text, text, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- api_admin_clear_override — RESET a per-user override back to role-inherited (D-48 follow-up)
-- ════════════════════════════════════════════════════════════════════════════
-- The User-detail 3-state control (Inherited / Granted / Denied, UI-SPEC 7.2) previously had no way
-- to return a permission to Inherited: api_admin_set_override only writes grant/deny rows, so picking
-- "Inherited" was a silent no-op (the toggle moved but nothing changed). This DELETEs the override
-- row → the effective permission falls back to the role default (deny-by-default). Re-checks
-- can_admin_user() (D-47); clearing only ever REMOVES a per-user exception (it can never confer more
-- than the role baseline), so it needs admin reach but not subset-of-own (parity with the deny path).
-- Idempotent: no matching row → no-op (still succeeds).
CREATE OR REPLACE FUNCTION public.api_admin_clear_override(
  p_target_user_id uuid,
  p_permission     text,
  p_facility_id    uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT authz.can_admin_user(p_target_user_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  DELETE FROM authz.user_permission_overrides
  WHERE  user_id   = p_target_user_id
    AND  permission = p_permission
    AND  COALESCE(facility_id,   '00000000-0000-0000-0000-000000000000'::uuid)
       = COALESCE(p_facility_id, '00000000-0000-0000-0000-000000000000'::uuid);
END;
$$;

REVOKE ALL ON FUNCTION public.api_admin_clear_override(uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_admin_clear_override(uuid, text, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- api_verify_password — non-disruptive step-up re-auth (D-39)
-- ════════════════════════════════════════════════════════════════════════════
-- The step-up gate (UI-SPEC 2.1) re-proves the CURRENT user's password before a privileged admin
-- mutation. It MUST NOT do this with a fresh signInWithPassword: re-signing-in mints a NEW session
-- at aal1, which (for an MFA-enrolled user) DOWNGRADES the live aal2 session and trips the router's
-- login MFA-challenge redirect — bouncing the admin to their dashboard and ABANDONING the in-flight
-- action (confirmed: an approve was silently dropped this way). Instead we verify the bcrypt hash
-- server-side (pgcrypto) for auth.uid(), touching no session. Returns true iff the password matches;
-- false for no session / no password credential (e.g. OAuth-only) / mismatch. The hash never leaves
-- the DB. (Step-up attempt throttling is a follow-up — see DEFERRED; the call is authenticated-only
-- and bcrypt is intrinsically slow.)
CREATE OR REPLACE FUNCTION public.api_verify_password(p_password text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid  uuid;
  v_hash text;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL OR p_password IS NULL OR p_password = '' THEN
    RETURN false;
  END IF;

  SELECT encrypted_password INTO v_hash FROM auth.users WHERE id = v_uid;
  IF v_hash IS NULL OR v_hash = '' THEN
    RETURN false;  -- no password credential (e.g. OAuth-only) → cannot password-step-up
  END IF;

  RETURN v_hash = extensions.crypt(p_password, v_hash);
END;
$$;

REVOKE ALL ON FUNCTION public.api_verify_password(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_verify_password(text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- api_approve_staff_member — approve a pending staff account AND assign its role (D-34, D-25 refine)
-- ════════════════════════════════════════════════════════════════════════════
-- The admin User-detail "Approve & assign" action (visible only for status='pending' users). Re-checks
-- can_admin_user() at the DB (admin-only, facility-scoped, D-47). Assigns p_role (the admin's confirmed
-- role — the UI defaults it to the user's requested_role), flips status→active, clears the request
-- fields, and bumps perm_version so the approved user's next session/refresh re-mints claims and routes
-- to their shell. super_admin is NEVER assignable here (invite/bootstrap only, D-25 refinement).
-- NOTE (Phase-1 scope): this assigns the COARSE ROLE (routing) only; facility-membership provisioning
-- for approved staff is a Phase-8 follow-up (DEFERRED). Phase-1 shells are placeholders, so reaching the
-- role shell is the deliverable. A no-code request has no facility, so in Phase 1 super_admin (who sees
-- all users via can_admin_user) is the approver.
DROP FUNCTION IF EXISTS public.api_approve_staff_member(uuid);
CREATE OR REPLACE FUNCTION public.api_approve_staff_member(
  p_target_user_id uuid,
  p_role           text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT authz.can_admin_user(p_target_user_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_role IS NULL OR p_role NOT IN ('doctor','nurse','lab_technician','lab_admin',
                                      'pharmacist','clinic_admin','hospital_admin') THEN
    RAISE EXCEPTION 'invalid_role' USING ERRCODE = 'P0001';
  END IF;

  UPDATE authz.user_coarse_roles
  SET    role                = p_role,
         status              = 'active',
         perm_version        = perm_version + 1,
         requested_role      = NULL,
         role_request_reason = NULL,
         updated_at          = now()
  WHERE  user_id = p_target_user_id
    AND  status  = 'pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'user_not_pending' USING ERRCODE = 'P0001';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.api_approve_staff_member(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_approve_staff_member(uuid, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- api_record_login_attempt — advisory sign-in throttle (D-44)
-- ════════════════════════════════════════════════════════════════════════════
-- The sign-in screen (UI-SPEC 1.2) calls this BEFORE signInWithPassword with the client-computed
-- SHA-256(lower(trim(email))) hash, purely to surface a friendly cooldown. This is ADVISORY
-- (Layer 1) — GoTrue's native per-IP rate limit is the HARD gate (Layer 0). Returns
-- {allowed, locked_until, backoff_ms} with the SAME shape for every email (never reveals whether
-- an account exists). Granted to anon because the sign-in screen runs before any session exists.
CREATE OR REPLACE FUNCTION public.api_record_login_attempt(
  p_email_hash text,
  p_ip         inet DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN authz.record_login_attempt(p_email_hash, p_ip);
END;
$$;

REVOKE ALL ON FUNCTION public.api_record_login_attempt(text, inet) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.api_record_login_attempt(text, inet) TO anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- api_record_reset_attempt — forgot-password throttle (D-45)
-- ════════════════════════════════════════════════════════════════════════════
-- The forgot-password screen (UI-SPEC 1.6) calls this BEFORE resetPasswordForEmail with the
-- client-computed SHA-256(lower(trim(email))) hash. Returns {allowed, locked_until, backoff_ms}
-- with the SAME shape for every email — it NEVER reveals whether an account exists (enumeration-
-- safe). Granted to anon because pre-auth users (no session yet) call it from the reset screen.
CREATE OR REPLACE FUNCTION public.api_record_reset_attempt(
  p_email_hash text,
  p_ip         inet DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN authz.record_reset_attempt(p_email_hash, p_ip);
END;
$$;

REVOKE ALL ON FUNCTION public.api_record_reset_attempt(text, inet) FROM PUBLIC;
-- anon grant: the forgot-password screen runs before any session exists.
GRANT EXECUTE ON FUNCTION public.api_record_reset_attempt(text, inet) TO anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- api_get_permission_catalog — read-only Role/Permission catalog (UI-SPEC 7.3)
-- ════════════════════════════════════════════════════════════════════════════
-- Returns the FIXED seeded catalog: every (permission, description) and every (role, permission)
-- default, as one JSONB document. Read-only reference data (no PHI, no per-user state), so it is
-- safe to expose to any authenticated user — the screen is informational ("what each role can do
-- by default"). authz.permissions / role_permissions are not PostgREST-exposed, hence this wrapper.
--
-- Shape:
--   {
--     "permissions": [ {"permission": "...", "description": "..."}, ... ],
--     "role_permissions": [ {"role": "...", "permission": "..."}, ... ]
--   }
CREATE OR REPLACE FUNCTION public.api_get_permission_catalog()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_permissions jsonb;
  v_role_perms  jsonb;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object('permission', p.permission, 'description', p.description)
           ORDER BY p.permission
         ), '[]'::jsonb)
  INTO   v_permissions
  FROM   authz.permissions p;

  SELECT COALESCE(jsonb_agg(
           jsonb_build_object('role', rp.role, 'permission', rp.permission)
           ORDER BY rp.role, rp.permission
         ), '[]'::jsonb)
  INTO   v_role_perms
  FROM   authz.role_permissions rp;

  RETURN jsonb_build_object(
    'permissions',      v_permissions,
    'role_permissions', v_role_perms
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_permission_catalog() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_permission_catalog() TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════
-- api_list_admin_users — RLS-scoped user roster for the admin Users-list (7.1/7.2)
-- ════════════════════════════════════════════════════════════════════════════
-- The admin Users-list (UI-SPEC 7.1) needs name + email + coarse role + status + the user's
-- per-permission override effects — but public.profiles holds only (id, display_name), and the
-- authoritative role/status live in authz.user_coarse_roles (not PostgREST-exposed) while the email
-- lives in auth.users. This wrapper joins them, BUT only returns rows the CALLER may administer:
-- it walks public.profiles through the SAME visibility rule the profiles_select RLS enforces —
-- super_admin sees all, a facility admin sees only users who share one of their facilities
-- (authz.can_admin_user, D-47). A non-admin (no users.view, no staff.manage) gets an empty array,
-- which is the cosmetic reflection of the RLS 0-row denial (the D-33 deny-override case, 7.1
-- permission-denied state).
--
-- Shape: a JSONB array of
--   {
--     "id": "...", "email": "...", "display_name": "...",
--     "role": "patient|doctor|...", "status": "active|pending",
--     "overrides": [ {"permission": "...", "effect": "grant|deny", "facility_id": "...|null"}, ... ]
--   }
CREATE OR REPLACE FUNCTION public.api_list_admin_users()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller uuid;
  v_result jsonb;
BEGIN
  v_caller := (SELECT auth.uid());
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  -- A caller with no admin reach over anyone gets an empty roster (deny-by-default). This is the
  -- D-33 "admin without users.view" case — the UI renders the neutral permission-denied state.
  SELECT COALESCE(jsonb_agg(u_row ORDER BY u_row->>'email'), '[]'::jsonb)
  INTO   v_result
  FROM (
    SELECT jsonb_build_object(
             'id',           ucr.user_id,
             'email',        au.email,
             'display_name', pr.display_name,
             'role',         ucr.role,
             'status',       ucr.status,
             'requested_role',      ucr.requested_role,
             'role_request_reason', ucr.role_request_reason,
             'overrides',    COALESCE((
               SELECT jsonb_agg(jsonb_build_object(
                        'permission',  o.permission,
                        'effect',      o.effect,
                        'facility_id', o.facility_id
                      ) ORDER BY o.permission)
               FROM   authz.user_permission_overrides o
               WHERE  o.user_id = ucr.user_id
             ), '[]'::jsonb)
           ) AS u_row
    FROM   authz.user_coarse_roles ucr
    JOIN   auth.users au       ON au.id = ucr.user_id
    LEFT   JOIN public.profiles pr ON pr.id = ucr.user_id
    WHERE  authz.can_admin_user(ucr.user_id)   -- super_admin → all; facility admin → own-facility
  ) scoped;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_admin_users() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_admin_users() TO authenticated;
