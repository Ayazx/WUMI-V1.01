-- Migration 010 — per-operation RLS policies (AUTHZ-05, D-34/D-37)
--
-- RULES enforced throughout (ENGINEERING.md "What NOT to Use" + RESEARCH.md Pitfalls 1/2):
--   * SEPARATE policy per operation (SELECT/INSERT/UPDATE/DELETE) — NEVER FOR ALL. UPDATE needs both
--     USING (old row) and WITH CHECK (new row); a single FOR ALL cannot express that safely.
--   * TO authenticated on every policy (skips evaluation for anon entirely).
--   * Every read/write predicate wraps the current-user lookup as (SELECT auth.uid()) so the planner
--     caches it once per query (initPlan) — never the unwrapped per-row form (T-01-14). The literal
--     unwrapped pattern appears nowhere below, so the CI grep gate for it returns zero.
--   * Every PROTECTED table's USING clause leads with (SELECT authz.is_active((SELECT auth.uid())))
--     so a PENDING user gets 0 rows, not an RLS error (T-01-15, D-34). This is the DB-level block
--     that the cosmetic GoRouter redirect alone could not guarantee.
--   * The authz resolver is called as (SELECT authz.has_permission(...)) / has_facility_access(...).
--
-- Creates public.profiles (the user-facing identity row; the AUTHZ-03 users.view proof reads it).
--
-- Portable standard SQL (D-02): idempotent (DROP POLICY IF EXISTS before CREATE). Depends on
-- migrations 003-005 (tables) and 008 (is_active / has_permission / has_facility_access).
-- Runs BEFORE migration 012 (the signup trigger inserts into public.profiles) — file-timestamp
-- ordering …010 < …012 guarantees profiles exists before the trigger references it.

-- ── public.profiles ─────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.profiles (
  id           uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name text,
  created_at   timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

-- ── profiles policies ───────────────────────────────────────────────────────
-- SELECT: a user always sees their own row; sees others' only with users.view (AUTHZ-03 proof).
DROP POLICY IF EXISTS profiles_select ON public.profiles;
CREATE POLICY profiles_select ON public.profiles
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT auth.uid()) = id
      OR (SELECT authz.has_permission('users.view', NULL))
    )
  );

-- INSERT: a user may insert ONLY their own profile row. No is_active gate — a freshly-created user
-- may insert their profile at signup before becoming active.
DROP POLICY IF EXISTS profiles_insert ON public.profiles;
CREATE POLICY profiles_insert ON public.profiles
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT auth.uid()) = id);

-- UPDATE: a user may update only their own row (and must be active).
DROP POLICY IF EXISTS profiles_update ON public.profiles;
CREATE POLICY profiles_update ON public.profiles
  FOR UPDATE
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))) AND (SELECT auth.uid()) = id)
  WITH CHECK ((SELECT auth.uid()) = id);

-- ── facilities policies ─────────────────────────────────────────────────────
-- SELECT: an active member of the facility may see it.
DROP POLICY IF EXISTS facilities_select ON public.facilities;
CREATE POLICY facilities_select ON public.facilities
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_facility_access(id))
  );

-- ── facility_memberships policies ───────────────────────────────────────────
-- SELECT: a user sees their own memberships; a staff.manage holder sees memberships at facilities
--   they manage (facility-scoped).
DROP POLICY IF EXISTS facility_memberships_select ON public.facility_memberships;
CREATE POLICY facility_memberships_select ON public.facility_memberships
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT auth.uid()) = user_id
      OR (SELECT authz.has_permission('staff.manage', facility_id))
    )
  );

-- INSERT / UPDATE / DELETE of memberships require staff.manage at the target facility (and active).
DROP POLICY IF EXISTS facility_memberships_insert ON public.facility_memberships;
CREATE POLICY facility_memberships_insert ON public.facility_memberships
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('staff.manage', facility_id))
  );

DROP POLICY IF EXISTS facility_memberships_update ON public.facility_memberships;
CREATE POLICY facility_memberships_update ON public.facility_memberships
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('staff.manage', facility_id))
  )
  WITH CHECK (
    (SELECT authz.has_permission('staff.manage', facility_id))
  );

DROP POLICY IF EXISTS facility_memberships_delete ON public.facility_memberships;
CREATE POLICY facility_memberships_delete ON public.facility_memberships
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('staff.manage', facility_id))
  );

-- ── pdpb_consents policies ──────────────────────────────────────────────────
-- A user may read and insert only their OWN consent record. No is_active gate on INSERT — consent
-- is captured at registration, before activation (D-35).
DROP POLICY IF EXISTS pdpb_consents_select ON public.pdpb_consents;
CREATE POLICY pdpb_consents_select ON public.pdpb_consents
  FOR SELECT
  TO authenticated
  USING ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS pdpb_consents_insert ON public.pdpb_consents;
CREATE POLICY pdpb_consents_insert ON public.pdpb_consents
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT auth.uid()) = user_id);

-- ── Table-level privilege grants (the door RLS guards) ──────────────────────
-- RLS filters ROWS, but Postgres first checks the table-level privilege: the
-- `authenticated` role must hold SELECT/INSERT/UPDATE/DELETE on a table before any
-- policy is even evaluated. Hosted Supabase grants these via a platform bootstrap
-- (ALTER DEFAULT PRIVILEGES … GRANT … TO anon, authenticated), but the portability
-- mandate (D-02: applies cleanly on a FRESH local stack) means we must NOT depend on
-- that out-of-band step — a fresh `supabase db reset` leaves these roles with only
-- REFERENCES/TRIGGER/TRUNCATE, so the Flutter client (which connects as `authenticated`)
-- would hit "permission denied for table …" before RLS could run. Grant EXACTLY the
-- operations each table's policies above permit (least privilege); RLS still enforces
-- every row-level rule. `anon` is intentionally NOT granted — every policy is
-- `TO authenticated`, so anon has no reachable rows and needs no table privilege.
GRANT SELECT, INSERT, UPDATE         ON public.profiles             TO authenticated;
GRANT SELECT                         ON public.facilities           TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.facility_memberships TO authenticated;
GRANT SELECT, INSERT                 ON public.pdpb_consents        TO authenticated;
