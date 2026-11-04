-- Migration: 002 — enable RLS on outbox_entries (deny-by-default) — ENGINEERING.md §3/§5/§11
--
-- Discovered during Plan 06 cloud provisioning: the Supabase security advisor flagged
-- `rls_disabled_in_public` (ERROR, EXTERNAL-facing) on public.outbox_entries. ENGINEERING.md
-- mandates RLS on every table from day one and explicitly lists the prior build's
-- "RLS hole" as a defect not to repeat. The Plan-03 migration created the table without
-- RLS, leaving it readable/writable by anyone holding the anon key via PostgREST.
--
-- This migration closes that gap with a DENY-BY-DEFAULT posture:
--   - RLS is enabled with NO permissive policy, so anon/authenticated clients get zero
--     access (fail-closed). Writes/reads fail loudly until a scoped policy exists.
--   - Scoped access policies (per-user / per-facility, consent-aware) are added when the
--     auth + RBAC system lands in a later phase — that is where outbox_entries gains its
--     real access model. Enabling RLS now makes that requirement explicit.
--   - service_role (server-side / trusted) bypasses RLS as designed.
--
-- Portable standard SQL; idempotent (ENABLE ROW LEVEL SECURITY is safe to re-run on a
-- table that already has it enabled).

ALTER TABLE outbox_entries ENABLE ROW LEVEL SECURITY;
