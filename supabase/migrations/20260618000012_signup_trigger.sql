-- Migration 012 — signup atomicity trigger (AUTH-01, D-25, D-34)
--
-- AUTH-01 / D-25 signup atomicity. The trigger is the ONLY path that writes
-- authz.user_coarse_roles at signup. The custom access-token hook (migration 9) reads this
-- table — guaranteed non-empty because this trigger fires first (both are AFTER INSERT on
-- auth.users, but the row exists before any token is minted). Without this trigger the hook
-- returns no claims and the user cannot be routed. (T-01-16 mitigation.)
--
-- D-25 three staff-registration paths, role written SERVER-SIDE (never from the client-writable
--   metadata block — authz reads only the server-controlled coarse-role table):
--     (1) single-use admin code in raw_user_meta_data->>'registration_code'
--           → authz.consume_registration_code() atomically consumes it and returns the bound
--             role; account is active immediately (the code IS the authorization).
--     (2) no code → patient/active (patient self-serve). Staff no-code self-signup is promoted to
--           a pending staff role by the admin-approval RPC (Wave A admin flow); at the DB-trigger
--           level a no-code signup defaults to patient/active per the interfaces contract.
--     (3) admin invite (auth.admin.inviteUserByEmail) → same trigger path; the invite carries the
--           code, or the admin sets the role post-invite via the approval/override RPCs.
-- D-34 split activation: status is server-controlled here (active vs pending) and gates RLS
--   deny-by-default via authz.is_active() (migration 8) in every protected USING clause.
--
-- The trigger ALSO seeds a public.profiles row so the user has a profile from signup (supports the
-- confirm-email flow where the user has no active session yet, and the AUTHZ-03 users.view proof).
-- This is why migration 012 runs AFTER migration 010 (which creates public.profiles): file-timestamp
-- ordering (…010 < …012) guarantees the table exists. consume_registration_code (migration 006) and
-- the seed (migration 011) also precede this. Every referenced object is defined before use.
--
-- Portable standard SQL (D-02): idempotent; no secrets. Depends on migrations 003, 006, 010.

-- D-25 refinement (founder, 2026-06-23): the user SELECTS a role at signup (a request/claim — the
-- authority still lives server-side). Three outcomes:
--   • code present → consume_registration_code verifies (Kind-1 email-bound / Kind-2 single-use) that the
--     selected role matches the code (and the email, for Kind 1) and returns the bound role → active.
--   • no code + a staff/"other" role selected → status='pending'; the requested role (+ "Other" reason)
--     is stored so the admin sees it and assigns the real role on approval (api_approve_staff_member).
--   • no code + patient/none → patient/active (self-serve).
-- The coarse role for a pending request is the least-privilege placeholder 'patient' — status='pending'
-- gates all access via authz.is_active(), so a forged requested_role in client metadata is harmless.
CREATE OR REPLACE FUNCTION authz.on_signup()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_role         text := 'patient';
  v_status       text := 'active';
  v_code         text;
  v_req_role     text;
  v_reason       text;
  v_req_role_set boolean;
BEGIN
  v_code     := NEW.raw_user_meta_data ->> 'registration_code';
  v_req_role := NEW.raw_user_meta_data ->> 'requested_role';
  v_reason   := NEW.raw_user_meta_data ->> 'role_request_reason';

  -- Recognized self-selectable request values (the 7 facility/clinical staff roles + 'other'). NOT an
  -- authority check — it only decides whether a no-code signup becomes a pending staff request.
  -- super_admin is deliberately excluded (invite/bootstrap only, D-25 refinement).
  v_req_role_set := v_req_role IS NOT NULL
    AND v_req_role IN ('doctor','nurse','lab_technician','lab_admin','pharmacist',
                       'clinic_admin','hospital_admin','other');

  IF v_code IS NOT NULL AND length(trim(v_code)) > 0 THEN
    -- Path 1 — code-bound. Verifies email (Kind 1) + selected role match; returns the bound role or
    -- raises (aborting the INSERT → atomicity: no user created against an invalid/mismatched code).
    SELECT authz.consume_registration_code(v_code, NEW.id, NEW.email, v_req_role) INTO v_role;
    v_status := 'active';
  ELSIF v_req_role_set THEN
    -- Path 2 — no-code staff/"other" request → pending; least-privilege placeholder role.
    v_role   := 'patient';
    v_status := 'pending';
  ELSE
    -- Path 3 — patient self-serve, active.
    v_role   := 'patient';
    v_status := 'active';
  END IF;

  -- The single atomic write of the hook's source of truth (idempotent if somehow pre-existing).
  -- requested_role/reason are stored ONLY for a pending request (admin visibility); cleared on approval.
  INSERT INTO authz.user_coarse_roles
    (user_id, role, perm_version, status, requested_role, role_request_reason)
  VALUES (
    NEW.id, v_role, 1, v_status,
    CASE WHEN v_status = 'pending' THEN v_req_role ELSE NULL END,
    CASE WHEN v_status = 'pending' THEN v_reason   ELSE NULL END
  )
  ON CONFLICT (user_id) DO NOTHING;

  -- Seed the profile row (display_name from metadata if present). Idempotent.
  INSERT INTO public.profiles (id, display_name)
  VALUES (NEW.id, NEW.raw_user_meta_data ->> 'display_name')
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION authz.on_signup();

-- The trigger function runs as its owner (SECURITY DEFINER) so it can write the authz schema;
-- supabase_auth_admin (which performs the auth.users INSERT) needs EXECUTE to fire it.
REVOKE ALL ON FUNCTION authz.on_signup() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION authz.on_signup() TO supabase_auth_admin;
