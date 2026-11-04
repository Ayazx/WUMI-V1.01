-- Migration 023 — claim-safe signup trigger (D2-01 integration point, consensus #3 deadlock fix)
--
-- ── What changed vs. …012 (nothing behavioral — this is a documentation-locking REPLACE) ───
-- This CREATE OR REPLACE reissues `authz.on_signup()` with EXACTLY the same body as migration
-- …012 authored it: it does NOT, and never did in this repo, INSERT INTO public.patients. The
-- 02-02-PLAN.md <interfaces> section anticipated the deadlock-prone design PATTERNS.md
-- originally sketched (a signup-time `INSERT INTO public.patients` keyed on `user_id`) and
-- pre-emptively fixed it (consensus #3 / Review H1) — that pre-emptive fix was ALREADY the
-- shape …012 shipped in Plan 1, so no code change is needed here. This migration exists to
-- (a) make the invariant an explicit, permanent, testable contract at this file position (the
-- plan's own numbering expects a claim-safe trigger file at …0023, and identity_test.sql
-- below asserts against it), and (b) document the seam for the two RPCs that DO create/link a
-- patients row, neither of which exists until later plans.
--
-- ── The seam, explicitly ────────────────────────────────────────────────────────────────────
--   • A NET-NEW patient's `patients` row is created by `public.api_save_patient_identity`
--     at the Save-Identity step (Plan 05) — an upsert-create keyed on `auth.uid()`.
--   • An EXISTING unclaimed record (provider-created, `user_id IS NULL`) is LINKED by
--     `public.api_claim_with_code` (Plan 09) — `UPDATE public.patients SET user_id =
--     auth.uid() WHERE id = <matched> AND user_id IS NULL`.
--   • Because signup provisions NOTHING in `public.patients`, the claim UPDATE's own
--     `WHERE user_id IS NULL` guard can never be defeated by a signup-created dummy row
--     already holding `user_id` — the exact deadlock the prior design would have hit
--     (consensus #3 / Review H1). Both creation paths are SECURITY DEFINER RPCs, so
--     `patients.user_id` UNIQUE is preserved and neither path can double-create a row for
--     the same `auth.users.id`.
--
-- Preserves EVERY existing behavior from …012 verbatim: the three role/status paths (code-bound
-- active / no-code staff-request pending / patient self-serve active), the
-- `authz.user_coarse_roles` atomic write, the `public.profiles` seed, `SECURITY DEFINER`,
-- `SET search_path = ''`, and the `REVOKE … / GRANT EXECUTE … TO supabase_auth_admin` tail.
--
-- Depends on: migration 012 (the function being reissued), migrations 020/021 (the tables this
-- header documents the seam against, though the function body itself does not reference them —
-- by design, since it inserts into neither). Portable standard SQL (D-02): idempotent (CREATE
-- OR REPLACE); no secrets.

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

  -- ── DELIBERATELY NO public.patients WRITE (consensus #3 / Review H1 deadlock fix) ─────────
  -- See the migration header above: the patients row is created at Save-Identity (Plan 05) or
  -- linked at claim (Plan 09), never here. This is the whole point of migration …0023.

  RETURN NEW;
END;
$$;

-- Trigger + grants unchanged from …012 (CREATE OR REPLACE above already updated the function
-- body in place; re-issuing the trigger/grant statements is a documented no-op safety net in
-- case a future manual DB operation ever dropped them).
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION authz.on_signup();

REVOKE ALL ON FUNCTION authz.on_signup() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION authz.on_signup() TO supabase_auth_admin;
