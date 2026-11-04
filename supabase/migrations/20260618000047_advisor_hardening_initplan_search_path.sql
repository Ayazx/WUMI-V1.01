-- Migration 047 — Advisor hardening: initPlan-wrap current_setting() in the clinical SELECT
-- policies + pin authz.audit_block's search_path (Phase-2 DF-19 cloud advisor pass)
--
-- ── Why this migration exists ──────────────────────────────────────────────────────────────
-- The Phase-2 cloud pass (DF-19) ran the Supabase database linter on wumi-health-dev — the one
-- check the local close-pass could not perform (get_advisors only targets a registered cloud
-- project). It surfaced two narrow deviations from THIS project's OWN hard rules (ENGINEERING.md
-- "What NOT to Use" / "Six Hard Parts §1"), both semantics-preserving to fix:
--
--   1. auth_rls_initplan (WARN ×11) — the 11 clinical SELECT policies wrap auth.uid() and
--      authz.is_active() in (SELECT …) correctly, but left the break-glass bypass predicate
--      `current_setting('wumi.bypass_audit_lock', true) = 'true'` UN-wrapped, so the planner
--      re-evaluates that GUC per row instead of once (initPlan). The project rule is: every
--      auth.<fn>()/current_setting() reference inside a policy MUST be wrapped in a scalar
--      sub-select so it is cached once per query. Phase-1's profiles policy already obeys this;
--      Phase 2 introduced the un-wrapped GUC uniformly across the clinical tables.
--      SCOPE NOTE (code-review IN-01): the INSERT/UPDATE/DELETE policies on these tables were
--      already fully initPlan-wrapped in 0029–0037 (every is_active/has_permission/has_patient_access
--      call is `(SELECT …)`), and only the SELECT policies' break-glass bypass GUC was left
--      un-wrapped — so this migration deliberately scopes to the 11 SELECT policies; the write
--      policies need no change.
--
--   2. function_search_path_mutable (WARN ×1) — authz.audit_block() (migration 018, the
--      append-only immutability trigger) is the lone authz function without `SET search_path`.
--      Every other authz function pins `SET search_path = ''`; this one was missed. Its body is
--      a bare RAISE with no schema-resolved reference, so the practical risk is nil, but we pin
--      it for consistency with the codebase's standard and to clear the advisor WARN.
--
-- ── Semantics are UNCHANGED ────────────────────────────────────────────────────────────────
-- `(SELECT current_setting('wumi.bypass_audit_lock', true))` returns exactly the same value as
-- the bare call — the GUC is transaction-local and constant within a single query (it is set
-- ONLY inside api_get_patient_record, before the audited READ, then reset to false before the
-- RPC returns — AUDIT-02). Wrapping it changes the query PLAN (evaluate-once), never the RESULT.
-- The self-access and bypass branches behave identically; the audited-cross-actor-read boundary
-- is preserved. Proven by the unchanged pgTAP suite (194/194) + the affected Patrol E2E.
--
-- ── Forward-only (append-only migration history) ───────────────────────────────────────────
-- Migrations 018/025/029–037 are already applied on local AND cloud, so they are NOT rewritten
-- in place (that would diverge the file history from the applied cloud state). This migration
-- re-creates the affected policies/function to their hardened form — a fresh `supabase db reset`
-- applies the originals then this migration re-wraps them; cloud gets the same via `db push`.
--
-- Depends on: migration 018 (authz.audit_block), migration 025 (the self-or-bypass
-- p_patients_select / p_patient_identifiers_select), migrations 029–037 (clinical tables).
-- Portable standard SQL (D-02): idempotent (DROP POLICY IF EXISTS / CREATE OR REPLACE); no secrets.

-- ── 1. authz.audit_block — pin search_path (unchanged body; still SECURITY INVOKER) ─────────
CREATE OR REPLACE FUNCTION authz.audit_block()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'audit_log is append-only' USING ERRCODE = 'P0001';
END;
$$;

-- ── 2. Clinical SELECT policies — initPlan-wrap the break-glass bypass GUC ──────────────────
-- Each policy below is its EXACT current definition (migrations 025 / 029–037) with the single
-- change `current_setting('wumi.bypass_audit_lock', true)`
--   → `(SELECT current_setting('wumi.bypass_audit_lock', true))`.

-- public.patients (live def: migration 025 — self-or-bypass on user_id)
DROP POLICY IF EXISTS p_patients_select ON public.patients;
CREATE POLICY p_patients_select ON public.patients
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT auth.uid()) = user_id
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- public.patient_identifiers (live def: migration 025 — self-via-parent-or-bypass)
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
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- public.practitioners (self / staff.view / bypass)
DROP POLICY IF EXISTS p_practitioners_select ON public.practitioners;
CREATE POLICY p_practitioners_select ON public.practitioners
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      user_id = (SELECT auth.uid())
      OR (SELECT authz.has_permission('staff.view', NULL))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- public.encounters (self-or-bypass)
DROP POLICY IF EXISTS p_encounters_select ON public.encounters;
CREATE POLICY p_encounters_select ON public.encounters
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- public.service_requests (self-or-bypass)
DROP POLICY IF EXISTS p_service_requests_select ON public.service_requests;
CREATE POLICY p_service_requests_select ON public.service_requests
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- public.diagnostic_reports (self-or-bypass)
DROP POLICY IF EXISTS p_diagnostic_reports_select ON public.diagnostic_reports;
CREATE POLICY p_diagnostic_reports_select ON public.diagnostic_reports
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- public.observations (self-or-bypass)
DROP POLICY IF EXISTS p_observations_select ON public.observations;
CREATE POLICY p_observations_select ON public.observations
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- public.medication_requests (self-or-bypass)
DROP POLICY IF EXISTS p_medication_requests_select ON public.medication_requests;
CREATE POLICY p_medication_requests_select ON public.medication_requests
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- public.medication_dispenses (self-or-bypass)
DROP POLICY IF EXISTS p_medication_dispenses_select ON public.medication_dispenses;
CREATE POLICY p_medication_dispenses_select ON public.medication_dispenses
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- public.provenance (self-or-bypass)
DROP POLICY IF EXISTS p_provenance_select ON public.provenance;
CREATE POLICY p_provenance_select ON public.provenance
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- public.appointments (self-or-bypass)
DROP POLICY IF EXISTS p_appointments_select ON public.appointments;
CREATE POLICY p_appointments_select ON public.appointments
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );
