-- Migration 080 (Phase 5, Plan 05-06, Task 1) — OBSERVATION RESULT COLUMNS + minimal specimen
-- metadata (LAB-03, D5-08/09/10/11/12, DF-48).
--
-- Gives `public.observations` the per-row structure LAB-03 needs to store a STRUCTURED lab result
-- (not just a PDF): the ordered/report links (D5-10), the per-observation lab-confirmed reference
-- range + unit (D5-08/11, DF-48 — ranges are per-result, not a global authoritative dataset), and
-- the FHIR-aligned interpretation flag + an "overridden" marker (D5-09). These are exactly what feed
-- the Phase-3 trend graphs, so the confirmed unit + range MUST live per observation.
--
-- ── Value types are UNCHANGED (…0033) ───────────────────────────────────────────────────────────
-- observations already carries the FIVE typed value columns + the value_type discriminator
-- (quantity | string | codeable | boolean | integer) and the value_codeable composite FK + the
-- observations_value_codeable_required_when_typed CHECK (…0033:54-84). D5-07 ("support all 5 value
-- types") is a FORM/write-path concern (…0082 + the 05-09 grid) — NOT a schema change here. This
-- migration adds NO new value-type column. note_cipher (…0033:67) already exists for the C12
-- per-analyte note the …0082 upsert encrypts into.
--
-- ── Reference range + interpretation (D5-08/09/11, DF-48; the footguns checklist) ────────────────────────
-- reference_range_low/high/unit are the LAB-CONFIRMED band stored per observation (reference_ranges
-- …0050 is vitals-only and its header explicitly defers per-result lab ranges to Phase 5/DF-48). The
-- unit MUST equal value_unit for a valid compare — the …0082 auto-interpretation SHORT-CIRCUITS (no
-- auto-flag) when reference_range_unit <> value_unit (the footguns checklist: one analyte, one unit
-- convention). interpretation is the FHIR v3 ObservationInterpretation subset N/L/H/LL/HH/A (the
-- source of truth for the labNormal/labAbnormal/labCritical/pending chips); interpretation_overridden
-- records a lab's manual override so a computed value is never silently replaced.
--
-- ── Minimal specimen metadata (D5-12) — DF-65 stays deferred ─────────────────────────────────────
-- diagnostic_reports gains ONLY the minimal specimen fields D5-12 admits: collected_at (when the
-- sample was taken), specimen_type (blood/urine/serum… — operational, non-PHI), and specimen_note.
-- specimen_note is stored ENCRYPTED as specimen_note_cipher (bytea, mirroring
-- reason_narrative_cipher / conclusion_cipher) because a specimen note MAY carry clinical detail
-- (e.g. "hemolyzed; patient non-fasting; drawn left antecubital") — the conservative PHI-at-rest
-- choice (ENGINEERING.md §8). The …0082 get-or-create-report RPC encrypts p_specimen_note into it (C12).
-- NO barcode / accession / chain-of-custody columns — heavy specimen tracking is DF-65-deferred.
--
-- Depends on: migration 033 (public.observations — the value types + note_cipher, unchanged here),
-- 032 (public.diagnostic_reports), 031/061/075 (public.service_requests — the FK target for the
-- order link). No crypto/authz dependency in THIS migration (encryption happens in …0082's RPC).
-- Portable standard SQL (D-02): idempotent (ADD COLUMN IF NOT EXISTS / DROP+ADD named CHECK /
-- CREATE INDEX IF NOT EXISTS); no secrets; no PHI; applies on top of …0079.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.observations — additive result columns (the …0061/…0075 DEFAULT-safe additive idiom).
--     All nullable except interpretation_overridden (NOT NULL DEFAULT false — a fresh row is never
--     "overridden"). No backfill needed: no lab observations exist yet.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.observations
  ADD COLUMN IF NOT EXISTS service_request_id        uuid REFERENCES public.service_requests(id),    -- D5-10 order link
  ADD COLUMN IF NOT EXISTS diagnostic_report_id      uuid REFERENCES public.diagnostic_reports(id),  -- D5-10 report bundle
  ADD COLUMN IF NOT EXISTS reference_range_low       numeric,   -- D5-08 per-observation, lab-confirmed
  ADD COLUMN IF NOT EXISTS reference_range_high      numeric,
  ADD COLUMN IF NOT EXISTS reference_range_unit      text,      -- MUST equal value_unit for a valid compare (footguns)
  ADD COLUMN IF NOT EXISTS interpretation            text,      -- FHIR v3 ObservationInterpretation (CHECK below)
  ADD COLUMN IF NOT EXISTS interpretation_overridden boolean NOT NULL DEFAULT false;                 -- D5-09 override marker

-- Re-emittable named CHECK (idempotent DROP + ADD) — the closed FHIR interpretation vocabulary
-- (N normal · L low · H high · LL critically-low · HH critically-high · A abnormal). NULL = not yet
-- interpreted (the "pending" chip).
ALTER TABLE public.observations DROP CONSTRAINT IF EXISTS observations_interpretation_check;
ALTER TABLE public.observations
  ADD CONSTRAINT observations_interpretation_check
  CHECK (interpretation IS NULL OR interpretation IN ('N', 'L', 'H', 'LL', 'HH', 'A'));

CREATE INDEX IF NOT EXISTS idx_observations_diagnostic_report_id ON public.observations (diagnostic_report_id);
CREATE INDEX IF NOT EXISTS idx_observations_service_request_id   ON public.observations (service_request_id);

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.diagnostic_reports — minimal specimen metadata (D5-12 only; DF-65 heavy tracking deferred).
--     collected_at + specimen_type are operational (non-PHI); specimen_note is ENCRYPTED (may carry
--     clinical detail — mirror conclusion_cipher). No barcode/accession/custody column (DF-65).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.diagnostic_reports
  ADD COLUMN IF NOT EXISTS collected_at         timestamptz,   -- D5-12 sample collection date/time
  ADD COLUMN IF NOT EXISTS specimen_type        text,          -- D5-12 blood | urine | serum … (operational)
  ADD COLUMN IF NOT EXISTS specimen_note_cipher bytea;         -- authz.encrypt_phi(specimen_note) — D5-12/C12 (may carry clinical detail)
