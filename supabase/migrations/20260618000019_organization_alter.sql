-- Migration 019 — facilities → FHIR Organization graduation (D2-09)
--
-- D-43 said the Phase-1 `public.facilities` stub graduates to a full FHIR Organization in
-- Phase 2. This migration performs that graduation as an IN-PLACE ALTER (RESEARCH.md
-- "Runtime State"): the table KEEPS its name (`public.facilities`) and its `id` so
-- `public.facility_memberships.facility_id` (the D-41 terminal-grain FK) and every Phase-1
-- seed row survive untouched. The CANONICAL FHIR resource name is now "Organization" — this
-- header documents that naming decision explicitly (planner choice: renaming the table would
-- force a cascading FK rename across facility_memberships + every future migration/seed for
-- zero behavioral gain, so we keep the physical name and treat "Organization" as the logical
-- FHIR-alignment label).
--
-- New columns map to FHIR Organization fields (CONTEXT.md D2-07 "typed columns + fhir_extensions"
-- pattern, same as the patients/patient_identifiers tables added right after this one):
--   identifier_system / identifier_value — Organization.identifier (e.g. a facility license /
--     PMDC registration number system+value pair; NULL until Phase-8 facility management wires it).
--   type            — Organization.type (e.g. 'hospital' | 'clinic' | 'lab' | 'pharmacy'); free text
--                      for now (no terminology server, D2-10 pragmatic depth) — CHECK left open since
--                      the exact type vocabulary is a Phase-8 facility-management decision, not this
--                      plan's.
--   status          — Organization.active maps to a status text CHECKed to active/inactive (D2-07
--                      status-as-lookup pattern), defaulting every existing + new row to 'active' so
--                      no Phase-1 seed silently becomes invisible.
--   contact/address — Organization.contact / Organization.address, stored as jsonb (long-tail
--                      shape, no fixed schema yet — Phase-8 populates real values).
--   fhir_extensions — the standard D2-07 long-tail/export-round-trip escape hatch.
--
-- Depends on: migration 004 (public.facilities). Portable standard SQL (D-02): idempotent
-- (IF NOT EXISTS on every ADD COLUMN); no secrets.

ALTER TABLE public.facilities
  ADD COLUMN IF NOT EXISTS identifier_system text,
  ADD COLUMN IF NOT EXISTS identifier_value  text,
  ADD COLUMN IF NOT EXISTS type              text,
  ADD COLUMN IF NOT EXISTS status            text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'inactive')),
  ADD COLUMN IF NOT EXISTS contact           jsonb,
  ADD COLUMN IF NOT EXISTS address           jsonb,
  ADD COLUMN IF NOT EXISTS fhir_extensions   jsonb;

-- ── FK hardening confirmation ────────────────────────────────────────────────────────────
-- public.facility_memberships.facility_id already REFERENCES public.facilities(id)
-- ON DELETE CASCADE (migration 004) — a facility deletion cascades its memberships, which is
-- the correct behavior for a hard-deleted Organization (soft-delete via `status='inactive'`
-- is the expected operational path; ON DELETE CASCADE only fires on an actual DELETE, which
-- Phase-8 facility management is not expected to expose for a facility with any history).
-- No FK change needed here — this migration only confirms the existing constraint is sound
-- and does not touch it (D-41: facility_memberships stays the terminal grain, no reshape).
