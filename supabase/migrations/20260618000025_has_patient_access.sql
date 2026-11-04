-- Migration 025 — authz.has_patient_access() + authz.is_patient_self() + the deny-direct-
-- cross-actor-SELECT ALTER on patients/patient_identifiers (CONSENT-01/02/03)
--
-- ── The direct-SELECT-bypass model (review consensus #1 — Review's transaction-local gate) ──
-- A cross-actor DIRECT PostgREST SELECT on patients/patient_identifiers is DENIED — the SELECT
-- policy admits a row only for the patient themselves (authz.is_patient_self) OR when
-- current_setting('wumi.bypass_audit_lock', true) = 'true'. That flag is set ONLY inside the
-- audited public.api_get_patient_record RPC (migration …0027), AFTER it has checked consent and
-- written the READ row (PERFORM set_config('wumi.bypass_audit_lock','true', true) — `true` =
-- transaction-local, so the flag never leaks outside the RPC's own transaction). A raw
-- `supabase.from('patients').select()` by a cross-actor provider therefore returns 0 rows even
-- with an active consent grant — the ONLY way to read cross-actor PHI is the audited RPC.
--
-- ── CONSENT-02 immediacy ─────────────────────────────────────────────────────────────────────
-- has_patient_access() reads consents/break_glass_grants/patient_relationships LIVE — there is
-- no JWT-cached consent claim — so a revoke (`UPDATE consents SET status='inactive'`) removes
-- DB access on the very NEXT query. This mirrors the D-37 permission-override immediacy proof
-- from Phase 1.
--
-- ── Ordering (backend_conventions "Ordering" note — Pitfall 3: never forward-reference an
-- undefined table) ───────────────────────────────────────────────────────────────────────────
-- has_patient_access() folds branches (0) self, (1) explicit consents grant, (3) live
-- break-glass grant, (4) proxy/guardian relationship. Branch (2) — the active-encounter
-- treatment grant — references public.encounters, which does NOT exist until Plan 04. Plan 04's
-- migration …0038 does a CREATE OR REPLACE adding that branch once encounters exists. This
-- migration deliberately OMITS it (no forward reference to an undefined table).
--
-- Depends on: migration 008 (authz.has_facility_access — reused as-is), migration 020
-- (public.patients), migration 021 (public.patient_identifiers), migration 024 (public.consents
-- / break_glass_grants / patient_relationships — the tables this resolver reads). Portable
-- standard SQL (D-02): idempotent (CREATE OR REPLACE); no secrets.

-- ── authz.is_patient_self: is the caller the patient themselves? ────────────────────────────
CREATE OR REPLACE FUNCTION authz.is_patient_self(p_patient_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.patients
    WHERE id = p_patient_id
      AND user_id = (SELECT auth.uid())
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.is_patient_self(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.is_patient_self(uuid) TO authenticated;

-- ── authz.has_patient_access: the consent resolver (mirrors has_permission's shape, S1) ─────
CREATE OR REPLACE FUNCTION authz.has_patient_access(
  p_patient_id uuid,
  p_category   text DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RETURN false;
  END IF;

  -- (0) The patient themselves.
  IF (SELECT authz.is_patient_self(p_patient_id)) THEN
    RETURN true;
  END IF;

  -- (1) Explicit consents grant: target = this provider OR a facility they're a member of;
  --     scope whole/category; must be active + unexpired.
  IF EXISTS (
    SELECT 1 FROM public.consents c
    WHERE c.patient_id = p_patient_id
      AND c.status = 'active'
      AND (c.expires_at IS NULL OR c.expires_at > now())
      AND (c.scope = 'whole' OR c.category = p_category)
      AND (
        (c.grantee_type = 'provider' AND c.grantee_user_id = v_uid)
        OR (c.grantee_type = 'facility' AND (SELECT authz.has_facility_access(c.grantee_facility_id)))
      )
  ) THEN
    RETURN true;
  END IF;

  -- (2) Active-encounter treatment grant — OMITTED here (public.encounters does not exist
  --     until Plan 04). Plan 04's …0038 CREATE OR REPLACEs this function to add that branch.

  -- (3) Live break-glass grant (D2-14): short, time-boxed, already HIGH-audited at creation.
  IF EXISTS (
    SELECT 1 FROM public.break_glass_grants b
    WHERE b.patient_id = p_patient_id
      AND b.actor_user_id = v_uid
      AND b.expires_at > now()
  ) THEN
    RETURN true;
  END IF;

  -- (4) Proxy/guardian relationship (modeled now; UI later, D2-13).
  IF EXISTS (
    SELECT 1 FROM public.patient_relationships r
    WHERE r.patient_id = p_patient_id
      AND r.proxy_user_id = v_uid
      AND r.status = 'active'
  ) THEN
    RETURN true;
  END IF;

  RETURN false;
END;
$$;

REVOKE ALL ON FUNCTION authz.has_patient_access(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.has_patient_access(uuid, text) TO authenticated;

-- ── ALTER public.patients SELECT: deny-direct-cross-actor (self-or-bypass) ──────────────────
-- Replaces the self-only policy from migration …0020 with the self-or-bypass form. A
-- cross-actor provider's DIRECT SELECT gets 0 rows unless wumi.bypass_audit_lock is set for
-- this transaction (set only inside api_get_patient_record, …0027) — proven by
-- consent_rls_test.sql.
DROP POLICY IF EXISTS p_patients_select ON public.patients;
CREATE POLICY p_patients_select ON public.patients
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT auth.uid()) = user_id
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

-- ── ALTER public.patient_identifiers SELECT: same self-or-bypass form ───────────────────────
DROP POLICY IF EXISTS p_patient_identifiers_select ON public.patient_identifiers;
CREATE POLICY p_patient_identifiers_select ON public.patient_identifiers
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      EXISTS (
        SELECT 1 FROM public.patients p
        WHERE p.id = patient_identifiers.patient_id
          AND p.user_id = (SELECT auth.uid())
      )
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );
