-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 125 (Phase 7 · plan 07-16 close) — initPlan-wrap the three Phase-7 availability
-- SELECT policies, closing the last `auth_rls_initplan` advisories on this database.
--
-- ── WHY ─────────────────────────────────────────────────────────────────────────────────────
-- Migration `…0047` established the house form for this project after the Supabase performance
-- advisor flagged the clinical SELECT policies: an un-wrapped `current_setting()` in a policy
-- predicate is re-evaluated PER ROW, because the planner cannot prove it is constant. Wrapping it
-- in a scalar sub-select turns it into an InitPlan evaluated ONCE per query.
--
-- Phase 7 added three new tables in `…0115` whose SELECT policies carry the same audited-RPC
-- bypass clause, and they were written in the BARE form — so the phase silently re-introduced the
-- exact class `…0047` had hardened away. Measured on cloud `wumi-health-dev` after the …0124 push:
--   get_advisors(performance) -> 3 x auth_rls_initplan, WARN, on
--     public.practitioner_availability            / p_practitioner_availability_select
--     public.practitioner_availability_overrides  / p_availability_overrides_select
--     public.availability_delegates               / p_availability_delegates_select
--
-- The scope was taken from the CATALOG, not from the migration files (M-038): `pg_policies`
-- reports 17 WRAPPED and exactly 3 BARE. A repo grep finds 18 "bare" occurrences, but 15 of those
-- are SUPERSEDED definitions in `…0025`/`…0029`–`…0037` that `…0047` already re-created in the
-- wrapped form — a migration file is not the live definition of a policy.
--
-- ── SEMANTICS ARE UNCHANGED (same argument as `…0047`) ───────────────────────────────────────
-- `(SELECT current_setting('wumi.bypass_audit_lock', true))` returns exactly the same value as the
-- bare call: the GUC is transaction-local and constant within a single query. It is set ONLY
-- inside the audited-read RPCs, before the read, and reset before they return. The `true` second
-- argument keeps the call NULL-safe when the GUC was never set, so an unset GUC still compares
-- `IS NOT true` and the clause contributes nothing — identical to today's behaviour.
--
-- Each policy below is its EXACT current definition from `…0115` with the single change
--   `current_setting('wumi.bypass_audit_lock', true)`
--     -> `(SELECT current_setting('wumi.bypass_audit_lock', true))`.
-- No predicate is widened, narrowed, added or removed. The write policies are deliberately NOT
-- touched: they carry no bypass clause, which is why the advisor flags only the three SELECTs.
--
-- Depends on: `…0115` (the three tables + their policies). Portable standard SQL (D-02):
-- idempotent (DROP ... IF EXISTS + CREATE), no secrets, no local-only settings, no PHI.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ── public.practitioner_availability (live def: migration 115) ───────────────────────────────
DROP POLICY IF EXISTS p_practitioner_availability_select ON public.practitioner_availability;
CREATE POLICY p_practitioner_availability_select ON public.practitioner_availability
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.can_edit_availability(practitioner_id))
      OR (SELECT authz.has_facility_access(organization_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- ── public.practitioner_availability_overrides (live def: migration 115) ─────────────────────
DROP POLICY IF EXISTS p_availability_overrides_select ON public.practitioner_availability_overrides;
CREATE POLICY p_availability_overrides_select ON public.practitioner_availability_overrides
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.can_edit_availability(practitioner_id))
      OR (SELECT authz.has_facility_access(organization_id))
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- ── public.availability_delegates (live def: migration 115) ──────────────────────────────────
--    Note the middle limb is `delegate_user_id = (SELECT auth.uid())`, NOT the facility helper —
--    a delegate may see their OWN row but never one they do not hold. Reproduced verbatim.
DROP POLICY IF EXISTS p_availability_delegates_select ON public.availability_delegates;
CREATE POLICY p_availability_delegates_select ON public.availability_delegates
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.can_edit_availability(practitioner_id))
      OR delegate_user_id = (SELECT auth.uid())
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- POST-ASSERT. Reads the CATALOG, not this file's own success — a migration that "applied" while
-- a policy kept the bare form is a silent no-op that would only resurface as a WARN months later.
--
-- IT CAN GO RED, AND THAT WAS MEASURED BEFORE THIS FILE WAS APPLIED ANYWHERE (M-025/M-042: a claim
-- inside a guard that the guard does not itself check is worthless). Run against cloud
-- `wumi-health-dev` while all three policies still held the BARE form, the block below raised:
--   ERROR: P0001: migration 125 FAILED: 3 policy/policies still evaluate current_setting() per
--   row: practitioner_availability.p_practitioner_availability_select,
--   practitioner_availability_overrides.p_availability_overrides_select,
--   availability_delegates.p_availability_delegates_select.
-- i.e. it named the exact three targets rather than passing vacuously.
-- ════════════════════════════════════════════════════════════════════════════════════════════
DO $$
DECLARE
  v_bare   int;
  v_names  text;
BEGIN
  SELECT count(*), coalesce(string_agg(tablename||'.'||policyname, ', '), '(none)')
    INTO v_bare, v_names
  FROM pg_policies
  WHERE schemaname = 'public'
    AND qual LIKE '%wumi.bypass_audit_lock%'
    AND qual !~ 'SELECT current_setting\(''wumi\.bypass_audit_lock';

  IF v_bare > 0 THEN
    RAISE EXCEPTION
      'migration 125 FAILED: % policy/policies still evaluate current_setting() per row: %. '
      'The auth_rls_initplan advisory this migration exists to close is still live.',
      v_bare, v_names
      USING ERRCODE = 'P0001';
  END IF;

  -- Positive half: prove the three targets are PRESENT and wrapped, so a typo that dropped a
  -- policy without recreating it cannot pass as "zero bare policies".
  SELECT count(*) INTO v_bare
  FROM pg_policies
  WHERE schemaname = 'public'
    AND policyname IN ('p_practitioner_availability_select',
                       'p_availability_overrides_select',
                       'p_availability_delegates_select')
    AND qual ~ 'SELECT current_setting\(''wumi\.bypass_audit_lock';

  IF v_bare <> 3 THEN
    RAISE EXCEPTION
      'migration 125 FAILED: expected 3 wrapped availability SELECT policies, found %.', v_bare
      USING ERRCODE = 'P0001';
  END IF;

  RAISE NOTICE 'migration 125: 3 availability SELECT policies initPlan-wrapped; 0 bare remain.';
END $$;
