-- Migration 081 (Phase 5, Plan 05-06, Task 2) — PANEL→COMPONENT MAP + missing lipid component LOINCs
-- + a non-authoritative analyte range-prefill catalog + the C15 coded-answer value sets (LAB-03,
-- D5-06/08/11). All reference data (non-PHI): the …0050 SELECT-only shape, allow-listed in the audit gate.
--
-- ── This is a CHECKED-IN GENERATED SQL ARTIFACT — never a live network call (the …0057 precedent) ──
-- Every LOINC below is a REAL, citable Regenstrief code (loinc.org/<code>); every answer code is a REAL
-- local urn:wumi:lab-answer slug (the …0050 urn:wumi:allergen precedent). NO fabricated codes (ENGINEERING.md
-- §2; RESEARCH Pitfall 3; the SNOMED-unseeded precedent). A reviewer re-verifies any LOINC at loinc.org/<code>.
--
-- ── (0) THE GAP — missing lipid component LOINCs (RESEARCH §5 / Pitfall 3) ────────────────────────────
-- The lipid PANEL codes (24331-1 / 57698-3) are seeded (…0057) but their COMPONENT LOINCs were NOT →
-- because observations.code is a composite FK to public.codes (…0033), a lipid result would 23503-reject
-- at insert. This migration seeds the 5 real lipid component LOINCs FIRST so panel_components' FK resolves
-- and a lipid observation inserts cleanly: cholesterol 2093-3, HDL 2085-9, LDL 13457-7 (calc) + 18262-6
-- (direct), triglycerides 2571-8.
--
-- ── (1)/(2) panel_components (D5-06) ─────────────────────────────────────────────────────────────────
-- Maps each ordered panel LOINC → its component/result-line LOINCs with a canonical default_unit per
-- analyte (D5-11 — pins ONE unit convention per analyte so a trend never mixes mg/dL and mmol/L,
-- the footguns checklist) + a display_order. Composite FKs to codes validate BOTH the panel and every component.
-- A single-analyte test (TSH/ESR/CRP/HBsAg/HCV-Ab) is a self-map (panel_code = component_code) so the
-- result grid can still auto-expand it into one result line with its default_unit. BMP (51990-0) maps to
-- the electrolyte/renal/glucose subset ONLY — a Basic Metabolic Panel excludes the ALT/AST/bilirubin the
-- Comprehensive panel (24323-8) adds (kept clinically correct rather than duplicating the CMP set).
--
-- ── (3) analyte_reference_catalog (D5-08, DF-48) — PREFILL ONLY, NON-AUTHORITATIVE ───────────────────
-- A small, citable, common-adult prefill catalog (sex-aware where it matters — Hgb/Hct/ESR). There is NO
-- single authoritative reference-range dataset (…0050 header): ranges are age/sex/method/lab-specific.
-- These are widely-published adult norms offered ONLY as a prefill the lab CONFIRMS/OVERRIDES; the
-- confirmed low/high/unit is ALWAYS stored per observation (…0082). ⚠ FOUNDER-CONFIRM at phase close
-- (the …0050 precedent). loinc_code has NO FK (a prefill band is meaningful even for a not-yet-seeded code).
--
-- ── (4) analyte_value_sets (C15, D5-07 coded) ────────────────────────────────────────────────────────
-- Maps each CODED analyte LOINC → its permissible FK-valid answer codes in public.codes — the source for
-- the value_type='codeable' dropdown (05-09). Answer codes are seeded under the LOCAL urn:wumi:lab-answer
-- system (registered here — the urn:wumi:allergen precedent) with human-readable slugs; the qualitative
-- serology answers Reactive/Non-reactive are the real standard results for HBsAg (5195-3) + HCV-Ab
-- (16128-1), whose LOINCs are already seeded (…0057). We DELIBERATELY do NOT fabricate a LOINC for other
-- coded analytes (e.g. ABO group) — the table + dropdown extend the instant a real LOINC for them is
-- seeded (ENGINEERING.md §2). Composite FKs validate BOTH the analyte LOINC and every answer code.
--
-- ── (5) Audit gate ───────────────────────────────────────────────────────────────────────────────────
-- panel_components / analyte_reference_catalog / analyte_value_sets are NEW non-PHI reference tables → the
-- catalog-derived audit_trigger_gate_test.sql gains all three in BOTH allow-lists (this plan's test edit).
--
-- Depends on: migration 028 (public.code_systems / public.codes — the FK target + code_system registry),
-- 050/057 (the already-seeded panel + component LOINCs), 008 (authz.is_active — the SELECT-policy gate).
-- Portable standard SQL (D-02): idempotent (INSERT … ON CONFLICT DO NOTHING / CREATE TABLE|INDEX IF NOT
-- EXISTS); no secrets; no PHI; applies on top of …0080.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (0) Seed the MISSING lipid component LOINCs (real Regenstrief codes) — BEFORE panel_components so its
--     composite FK resolves. Closes RESEARCH Pitfall 3 (a lipid result no longer 23503-rejects).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.codes (system, code, display) VALUES
  ('http://loinc.org', '2093-3',  'Cholesterol [Mass/volume] in Serum or Plasma'),
  ('http://loinc.org', '2085-9',  'Cholesterol in HDL [Mass/volume] in Serum or Plasma'),
  ('http://loinc.org', '13457-7', 'Cholesterol in LDL [Mass/volume] in Serum or Plasma by calculation'),
  ('http://loinc.org', '18262-6', 'Cholesterol in LDL [Mass/volume] in Serum or Plasma by Direct assay'),
  ('http://loinc.org', '2571-8',  'Triglyceride [Mass/volume] in Serum or Plasma')
ON CONFLICT (system, code) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.panel_components — the panel→component map (non-PHI reference-data shape, …0050:63-93).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.panel_components (
  panel_system     text NOT NULL,   -- the ordered panel LOINC system
  panel_code       text NOT NULL,   -- the ordered panel LOINC (a self-map for a single-analyte test)
  component_system text NOT NULL,   -- a result-line LOINC system
  component_code   text NOT NULL,   -- a result-line LOINC
  default_unit     text,            -- D5-11 canonical default unit per analyte (NULL for qualitative)
  display_order    int  NOT NULL DEFAULT 0,
  PRIMARY KEY (panel_system, panel_code, component_system, component_code),
  CONSTRAINT panel_components_panel_fk
    FOREIGN KEY (panel_system, panel_code) REFERENCES public.codes (system, code),
  CONSTRAINT panel_components_component_fk
    FOREIGN KEY (component_system, component_code) REFERENCES public.codes (system, code)
);

CREATE INDEX IF NOT EXISTS idx_panel_components_panel ON public.panel_components (panel_system, panel_code);

ALTER TABLE public.panel_components ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_panel_components_select ON public.panel_components;
CREATE POLICY p_panel_components_select ON public.panel_components
  FOR SELECT
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));

GRANT SELECT ON public.panel_components TO authenticated;
-- NO write policy, NO audit trigger (non-PHI reference data — allow-listed in the audit gate).

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) Seed the panel→component map (RESEARCH §5). default_unit = the canonical clinical unit per analyte.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.panel_components (panel_system, panel_code, component_system, component_code, default_unit, display_order) VALUES
  -- CBC (58410-2) → Hgb / Hct / Platelets / WBC
  ('http://loinc.org','58410-2','http://loinc.org','718-7',  'g/dL',      1),
  ('http://loinc.org','58410-2','http://loinc.org','4544-3', '%',         2),
  ('http://loinc.org','58410-2','http://loinc.org','777-3',  '10*3/uL',   3),
  ('http://loinc.org','58410-2','http://loinc.org','6690-2', '10*3/uL',   4),
  -- CBC W Auto Differential (57021-8) → same core four
  ('http://loinc.org','57021-8','http://loinc.org','718-7',  'g/dL',      1),
  ('http://loinc.org','57021-8','http://loinc.org','4544-3', '%',         2),
  ('http://loinc.org','57021-8','http://loinc.org','777-3',  '10*3/uL',   3),
  ('http://loinc.org','57021-8','http://loinc.org','6690-2', '10*3/uL',   4),
  -- Comprehensive metabolic (24323-8) → BUN / Na / K / Glucose / ALT / AST / Bilirubin
  ('http://loinc.org','24323-8','http://loinc.org','3094-0', 'mg/dL',     1),
  ('http://loinc.org','24323-8','http://loinc.org','2951-2', 'mmol/L',    2),
  ('http://loinc.org','24323-8','http://loinc.org','2823-3', 'mmol/L',    3),
  ('http://loinc.org','24323-8','http://loinc.org','1558-6', 'mg/dL',     4),
  ('http://loinc.org','24323-8','http://loinc.org','1742-6', 'U/L',       5),
  ('http://loinc.org','24323-8','http://loinc.org','1920-8', 'U/L',       6),
  ('http://loinc.org','24323-8','http://loinc.org','1975-2', 'mg/dL',     7),
  -- Basic metabolic (51990-0) → electrolyte/renal/glucose subset ONLY (NO liver enzymes — a real BMP)
  ('http://loinc.org','51990-0','http://loinc.org','3094-0', 'mg/dL',     1),
  ('http://loinc.org','51990-0','http://loinc.org','2951-2', 'mmol/L',    2),
  ('http://loinc.org','51990-0','http://loinc.org','2823-3', 'mmol/L',    3),
  ('http://loinc.org','51990-0','http://loinc.org','1558-6', 'mg/dL',     4),
  -- Hepatic function (24325-3) → ALT / AST / Bilirubin
  ('http://loinc.org','24325-3','http://loinc.org','1742-6', 'U/L',       1),
  ('http://loinc.org','24325-3','http://loinc.org','1920-8', 'U/L',       2),
  ('http://loinc.org','24325-3','http://loinc.org','1975-2', 'mg/dL',     3),
  -- Lipid 1996 panel (24331-1) → Cholesterol / HDL / LDL(calc) / Triglycerides  [lipids now FK-valid]
  ('http://loinc.org','24331-1','http://loinc.org','2093-3', 'mg/dL',     1),
  ('http://loinc.org','24331-1','http://loinc.org','2085-9', 'mg/dL',     2),
  ('http://loinc.org','24331-1','http://loinc.org','13457-7','mg/dL',     3),
  ('http://loinc.org','24331-1','http://loinc.org','2571-8', 'mg/dL',     4),
  -- Lipid panel with direct LDL (57698-3) → uses the DIRECT-assay LDL (18262-6) instead of the calc
  ('http://loinc.org','57698-3','http://loinc.org','2093-3', 'mg/dL',     1),
  ('http://loinc.org','57698-3','http://loinc.org','2085-9', 'mg/dL',     2),
  ('http://loinc.org','57698-3','http://loinc.org','18262-6','mg/dL',     3),
  ('http://loinc.org','57698-3','http://loinc.org','2571-8', 'mg/dL',     4),
  -- Urinalysis complete / macro (24356-8 / 24357-6) → Specific gravity (dimensionless; dipstick components not fully seeded)
  ('http://loinc.org','24356-8','http://loinc.org','5811-5', NULL,        1),
  ('http://loinc.org','24357-6','http://loinc.org','5811-5', NULL,        1),
  -- Standalone single-analyte tests (self-map so the grid auto-expands them into one result line + unit)
  ('http://loinc.org','3016-3', 'http://loinc.org','3016-3', 'mIU/L',     1),   -- TSH
  ('http://loinc.org','30341-2','http://loinc.org','30341-2','mm/h',      1),   -- ESR
  ('http://loinc.org','1988-5', 'http://loinc.org','1988-5', 'mg/L',      1),   -- CRP
  ('http://loinc.org','5195-3', 'http://loinc.org','5195-3', NULL,        1),   -- HBsAg (qualitative)
  ('http://loinc.org','16128-1','http://loinc.org','16128-1',NULL,        1)    -- HCV-Ab (qualitative)
ON CONFLICT (panel_system, panel_code, component_system, component_code) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.analyte_reference_catalog — PREFILL ONLY, NON-AUTHORITATIVE (D5-08, DF-48). The lab confirms
--     / overrides; the confirmed range is always stored per observation. ⚠ FOUNDER-CONFIRM at close.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.analyte_reference_catalog (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  loinc_code   text NOT NULL,     -- the analyte LOINC (NO FK — a prefill band is meaningful even for an
                                  --   unseeded code; the …0050 reference_ranges precedent)
  unit         text NOT NULL,     -- the (canonical) unit the low/high are expressed in
  sex          text NOT NULL DEFAULT 'both' CHECK (sex IN ('both', 'male', 'female')),  -- sex-aware where it matters
  normal_low   numeric,           -- NULL ⇒ one-sided (e.g. HDL "≥40" has no upper concern)
  normal_high  numeric,           -- NULL ⇒ one-sided (e.g. cholesterol "<200" has no lower concern)
  source       text NOT NULL,     -- citable provenance — every row is LAB-CONFIRMABLE / NON-AUTHORITATIVE (DF-48)
  created_at   timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT analyte_reference_catalog_uq UNIQUE (loinc_code, unit, sex)
);

ALTER TABLE public.analyte_reference_catalog ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_analyte_reference_catalog_select ON public.analyte_reference_catalog;
CREATE POLICY p_analyte_reference_catalog_select ON public.analyte_reference_catalog
  FOR SELECT
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));

GRANT SELECT ON public.analyte_reference_catalog TO authenticated;
-- NO write policy, NO audit trigger (non-PHI reference data — allow-listed in the audit gate).

-- Common adult prefill norms (widely-published clinical laboratory references — MedlinePlus / standard
-- references). PREFILL ONLY, NON-AUTHORITATIVE (DF-48) — the lab confirms/overrides per result.
INSERT INTO public.analyte_reference_catalog (loinc_code, unit, sex, normal_low, normal_high, source) VALUES
  -- CBC (sex-aware Hgb/Hct)
  ('718-7',  'g/dL',    'male',   13.5, 17.5, 'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('718-7',  'g/dL',    'female', 12.0, 15.5, 'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('4544-3', '%',       'male',   41,   50,   'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('4544-3', '%',       'female', 36,   44,   'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('777-3',  '10*3/uL', 'both',   150,  450,  'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('6690-2', '10*3/uL', 'both',   4.5,  11.0, 'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  -- CMP / BMP chemistry
  ('3094-0', 'mg/dL',   'both',   7,    20,   'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('2951-2', 'mmol/L',  'both',   135,  145,  'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('2823-3', 'mmol/L',  'both',   3.5,  5.1,  'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('1558-6', 'mg/dL',   'both',   70,   99,   'ADA/NIH fasting glucose (non-diabetic) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('1742-6', 'U/L',     'both',   7,    56,   'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('1920-8', 'U/L',     'both',   10,   40,   'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('1975-2', 'mg/dL',   'both',   0.1,  1.2,  'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  -- Lipids (one-sided targets — NULL bound where clinically one-sided)
  ('2093-3', 'mg/dL',   'both',   NULL, 200,  'NCEP/ATP III desirable total cholesterol (<200) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('2085-9', 'mg/dL',   'both',   40,   NULL, 'NCEP/ATP III acceptable HDL (>=40; higher is protective) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('13457-7','mg/dL',   'both',   NULL, 100,  'NCEP/ATP III optimal LDL (<100) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('18262-6','mg/dL',   'both',   NULL, 100,  'NCEP/ATP III optimal LDL (<100) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('2571-8', 'mg/dL',   'both',   NULL, 150,  'NCEP/ATP III normal triglycerides (<150) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  -- Thyroid / inflammatory (sex-aware ESR)
  ('3016-3', 'mIU/L',   'both',   0.4,  4.0,  'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('30341-2','mm/h',    'male',   0,    15,   'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('30341-2','mm/h',    'female', 0,    20,   'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)'),
  ('1988-5', 'mg/L',    'both',   NULL, 5,    'common adult reference range (MedlinePlus/standard lab references) — LAB-CONFIRMABLE PREFILL, NON-AUTHORITATIVE (DF-48)')
ON CONFLICT (loinc_code, unit, sex) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) C15 — coded-answer value sets. Register the local urn:wumi:lab-answer system (…0050 allergen
--     precedent), seed the real qualitative answers, then map each coded analyte LOINC → its answers.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.code_systems (system, title, version) VALUES
  ('urn:wumi:lab-answer', 'Wumi Health Local Lab Answer-Set Catalog (qualitative result answers; used where a LOINC LA answer-list code is unavailable)', 'v1')
ON CONFLICT (system) DO NOTHING;

-- Real standard qualitative serology answers (Reactive / Non-reactive) as local answer codes.
INSERT INTO public.codes (system, code, display) VALUES
  ('urn:wumi:lab-answer', 'reactive',     'Reactive'),
  ('urn:wumi:lab-answer', 'non-reactive', 'Non-reactive')
ON CONFLICT (system, code) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.analyte_value_sets (
  loinc_system   text NOT NULL,   -- the coded analyte LOINC system
  loinc_code     text NOT NULL,   -- the coded analyte LOINC
  answer_system  text NOT NULL,   -- the permissible answer's code system
  answer_code    text NOT NULL,   -- the permissible answer code (FK-valid in public.codes)
  answer_display text NOT NULL,
  display_order  int  NOT NULL DEFAULT 0,
  PRIMARY KEY (loinc_system, loinc_code, answer_system, answer_code),
  CONSTRAINT analyte_value_sets_loinc_fk
    FOREIGN KEY (loinc_system, loinc_code) REFERENCES public.codes (system, code),
  CONSTRAINT analyte_value_sets_answer_fk
    FOREIGN KEY (answer_system, answer_code) REFERENCES public.codes (system, code)
);

CREATE INDEX IF NOT EXISTS idx_analyte_value_sets_loinc ON public.analyte_value_sets (loinc_system, loinc_code);

ALTER TABLE public.analyte_value_sets ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_analyte_value_sets_select ON public.analyte_value_sets;
CREATE POLICY p_analyte_value_sets_select ON public.analyte_value_sets
  FOR SELECT
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));

GRANT SELECT ON public.analyte_value_sets TO authenticated;
-- NO write policy, NO audit trigger (non-PHI reference data — allow-listed in the audit gate).

-- Seed the analyte→answers map: HBsAg (5195-3) + HCV-Ab (16128-1) → Reactive / Non-reactive. Both analyte
-- LOINCs are already seeded (…0057); the answer codes are the local urn:wumi:lab-answer rows above. Extends
-- to more coded analytes (ABO group, etc.) once their real LOINCs are seeded — never fabricated (ENGINEERING §2).
INSERT INTO public.analyte_value_sets (loinc_system, loinc_code, answer_system, answer_code, answer_display, display_order) VALUES
  ('http://loinc.org','5195-3', 'urn:wumi:lab-answer','reactive',     'Reactive',     1),
  ('http://loinc.org','5195-3', 'urn:wumi:lab-answer','non-reactive', 'Non-reactive', 2),
  ('http://loinc.org','16128-1','urn:wumi:lab-answer','reactive',     'Reactive',     1),
  ('http://loinc.org','16128-1','urn:wumi:lab-answer','non-reactive', 'Non-reactive', 2)
ON CONFLICT (loinc_system, loinc_code, answer_system, answer_code) DO NOTHING;
