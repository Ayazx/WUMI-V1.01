-- Migration 050 (Phase 3, Plan 03-01) — public.reference_ranges (non-PHI vital-sign
-- normal-range lookup) + the urn:wumi:allergen coded catalog. The shared, non-vertical
-- reference data every Phase-3 read slice depends on: trends (PAT-03) resolve their band
-- bounds from reference_ranges; medical-info allergy entry (PAT-05) searches the allergen
-- catalog instead of free-typing (the founder's repeated "search, not free-type" mandate).
--
-- ── Non-PHI lookup pattern (EXACT copy of …0028 code_systems/codes, lines 50–68) ────────────
-- Like public.codes, reference_ranges holds ZERO patient data — it is a shared read-only
-- catalog, so it gets the SAME shape: ENABLE ROW LEVEL SECURITY; a single SELECT policy
-- `TO authenticated USING (authz.is_active(auth.uid()))`; a table-level GRANT SELECT; and
-- deliberately NO audit trigger and NO write policy (only a migration / founder-approved seed
-- ever adds rows — never a client). This is another explicit non-PHI entry the Phase-2 D2-18
-- catalog-derived audit-trigger gate excludes: it is NOT a PHI table. Portable standard SQL
-- (D-02): idempotent (ON CONFLICT DO NOTHING); no secrets.
--
-- ── Honest caveat (D3-20, RESEARCH.md §Reference-Range Seed Data) ────────────────────────────
-- There is NO single free authoritative DB of all reference ranges — ranges are
-- age/sex/method/lab-specific and often lab-defined. These are the widely-used ADULT resting
-- norms for the common-vital seed only; labs supply per-result ranges in Phase 5 (DF-48
-- comprehensive dataset deferred). Body weight (LOINC 29463-7) is deliberately trend-only (no
-- band — trends surface change, not a normal band), so it is NOT seeded here.
--
-- ── Two FOUNDER-CONFIRM items surfaced (NOT silently chosen — RESEARCH.md flagged_items #3) ──
--   (1) SpO2 (59408-5) 95–100% is a MEDIUM-confidence, non-WHO-primary clinical norm
--       (emedicinehealth, ≥95 normal). Recorded here with source='clinical norm (MEDIUM
--       confidence — non-WHO-primary; founder-confirm)' so the provenance is honest and the
--       founder can ratify/replace it at phase close.
--   (2) BMI (39156-5) is seeded with the international WHO/CDC cut-offs as the reference band
--       (normal 18.5–24.9). WHO's LOWER Asian-population action points (overweight ≥23, obese
--       ≥27.5) are recorded in fhir_extensions as a documented FUTURE clinical-config toggle
--       ALONGSIDE — never IN PLACE OF — the international band, for the founder to decide.
--
-- ── SNOMED CT stays UNSEEDED (…0028 header STOP-and-request, DF-43) ──────────────────────────
-- The best coded source for allergen substances is SNOMED CT, which is license-gated (Pakistan
-- is not an IHTSDO Member territory as of writing → Affiliate License route, founder gate). Per
-- ENGINEERING.md §2 (no fake data) we do NOT fabricate SNOMED codes to satisfy "search not
-- free-type". Instead we register a LOCAL system URI `urn:wumi:allergen` (mirroring the local
-- `urn:wumi:formulary`, …0028 line 74) and seed a small curated catalog of common Pakistani
-- allergens; the medical-info screen's "Other / not listed" free-note fallback (a real allergy
-- with an unmatched substance) covers anything the catalog omits without inventing a code.
--
-- Depends on: migration 008 (authz.is_active), migration 028 (public.code_systems / public.codes
-- — the allergen catalog registers a code_system + codes rows there; and the four LOINC codes
-- this migration adds so the Phase-3 dev-seed observations for BMI / fasting glucose / SpO2 /
-- respiratory rate FK-validate against public.codes). No crypto / authz-write dependency.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) Add the LOINC codes the Phase-3 vital seed / reference set uses that …0028 did not seed.
--     public.observations.(code_system, code_code) is a composite FK against public.codes, so a
--     charted vital whose LOINC is absent would be REJECTED at INSERT — add them here (public,
--     free, citable LOINC component names) so the dev clinical seed (03-01 Task 2) validates.
-- ════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.codes (system, code, display) VALUES
  ('http://loinc.org', '39156-5', 'Body mass index (BMI) [Ratio]'),
  ('http://loinc.org', '1558-6',  'Fasting glucose [Mass/volume] in Serum or Plasma'),
  ('http://loinc.org', '9279-1',  'Respiratory rate'),
  ('http://loinc.org', '59408-5', 'Oxygen saturation in Arterial blood by Pulse oximetry')
ON CONFLICT (system, code) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.reference_ranges — non-PHI vital normal-range lookup (band bounds for trends).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.reference_ranges (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  loinc_code      text NOT NULL,          -- the LOINC test this range applies to (no FK — a
                                          --   reference band is meaningful even for a LOINC not
                                          --   yet in public.codes; the band, not the FK, is the
                                          --   payload)
  unit            text NOT NULL,          -- the unit the low/high are expressed in
  normal_low      numeric,                -- inclusive lower bound of the normal band (NULL ⇒ no
                                          --   lower bound, e.g. a one-sided "≤" measure)
  normal_high     numeric,                -- inclusive upper bound of the normal band
  source          text NOT NULL,          -- citable provenance of the band (honesty: some are
                                          --   MEDIUM confidence — see header)
  fhir_extensions jsonb,                  -- long-tail: alternate/population-specific action
                                          --   points recorded for a future clinical-config
                                          --   toggle (e.g. Asian-BMI) — never silently applied
  created_at      timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT reference_ranges_loinc_unit_uq UNIQUE (loinc_code, unit)
);

-- ── Non-PHI RLS: readable by any active authenticated user; NO write policy at all (…0028) ──
ALTER TABLE public.reference_ranges ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_reference_ranges_select ON public.reference_ranges;
CREATE POLICY p_reference_ranges_select ON public.reference_ranges
  FOR SELECT
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));

GRANT SELECT ON public.reference_ranges TO authenticated;
-- NO audit trigger (zero patient data — the explicit non-PHI allow-list shape, …0028 header).
-- NO write policy (only a migration / founder-approved seed adds rows, never a client).

-- ── Seed the citable adult resting norms (RESEARCH.md §Reference-Range Seed Data table) ─────
-- Sources are cited inline. Idempotent via the (loinc_code, unit) UNIQUE + ON CONFLICT.
INSERT INTO public.reference_ranges (loinc_code, unit, normal_low, normal_high, source, fhir_extensions) VALUES
  ('8480-6',  'mmHg',          90,   120,  'MedlinePlus/NIH Vital signs (medlineplus.gov/ency/article/002341.htm)', NULL),
  ('8462-4',  'mmHg',          60,   80,   'MedlinePlus/NIH Vital signs (medlineplus.gov/ency/article/002341.htm)', NULL),
  ('8867-4',  'beats/min',     60,   100,  'MedlinePlus/NIH Vital signs (medlineplus.gov/ency/article/002341.htm)', NULL),
  ('8310-5',  '°C',            36.5, 37.3, 'MedlinePlus/NIH Vital signs (medlineplus.gov/ency/article/002341.htm)', NULL),
  ('9279-1',  'breaths/min',   12,   18,   'MedlinePlus/NIH Vital signs (medlineplus.gov/ency/article/002341.htm)', NULL),
  ('59408-5', '%',             95,   100,  'clinical norm (MEDIUM confidence — non-WHO-primary; founder-confirm) — emedicinehealth good-oxygen-rate-by-age', NULL),
  ('1558-6',  'mg/dL',         70,   99,   'American Diabetes Association / NIH (non-diabetic fasting)',            NULL),
  ('39156-5', 'kg/m2',         18.5, 24.9, 'WHO / CDC adult BMI categories (cdc.gov/bmi/adult-calculator/bmi-categories.html; apps.who.int/nutrition)',
     -- FOUNDER-CONFIRM: WHO Asian-population action points recorded as a future clinical-config
     -- toggle ALONGSIDE (never in place of) the international 18.5–24.9 band above.
     jsonb_build_object(
       'asian_bmi_action_points', jsonb_build_object(
         'overweight_at', 23,
         'obese_at', 27.5,
         'status', 'future_clinical_config_toggle',
         'note', 'WHO lower Asian-population BMI action points; NOT applied as the reference band — surfaced for founder ratification at Phase-3 close.',
         'source', 'WHO Asian-BMI guidance (well-documented in the BMI literature)'
       )
     ))
ON CONFLICT (loinc_code, unit) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) urn:wumi:allergen — local coded allergen catalog (mirrors urn:wumi:formulary, …0028).
--     Common Pakistani allergens (RESEARCH.md Open-Q3). NO SNOMED fabricated (DF-43). The
--     medical-info "Other / not listed" free-note fallback covers uncatalogued substances.
--     ⚠ FOUNDER-CONFIRM: this curated seed list is flagged for founder ratification at close.
-- ════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.code_systems (system, title, version) VALUES
  ('urn:wumi:allergen', 'Wumi Health Local Allergen Catalog (curated; SNOMED unseeded pending DF-43 license)', 'v1')
ON CONFLICT (system) DO NOTHING;

-- Curated common allergens. Codes are local, human-readable slugs under the local system URI
-- (NOT SNOMED — deliberately, per the header). Grouped: drugs, foods, environmental.
INSERT INTO public.codes (system, code, display) VALUES
  -- Drug / medication allergens
  ('urn:wumi:allergen', 'penicillin',   'Penicillin'),
  ('urn:wumi:allergen', 'sulfa',        'Sulfonamides (sulfa drugs)'),
  ('urn:wumi:allergen', 'aspirin',      'Aspirin'),
  ('urn:wumi:allergen', 'nsaid',        'NSAIDs (ibuprofen/diclofenac class)'),
  ('urn:wumi:allergen', 'cephalosporin','Cephalosporins'),
  -- Food allergens
  ('urn:wumi:allergen', 'peanut',       'Peanut'),
  ('urn:wumi:allergen', 'tree-nut',     'Tree nuts (almond/walnut/cashew)'),
  ('urn:wumi:allergen', 'egg',          'Egg'),
  ('urn:wumi:allergen', 'milk',         'Cow''s milk'),
  ('urn:wumi:allergen', 'wheat-gluten', 'Wheat / gluten'),
  ('urn:wumi:allergen', 'soy',          'Soy'),
  ('urn:wumi:allergen', 'shellfish',    'Shellfish'),
  ('urn:wumi:allergen', 'fish',         'Fish'),
  ('urn:wumi:allergen', 'sesame',       'Sesame'),
  -- Environmental / other allergens
  ('urn:wumi:allergen', 'dust-mite',    'House dust mite'),
  ('urn:wumi:allergen', 'pollen',       'Pollen (grass/tree/weed)'),
  ('urn:wumi:allergen', 'mold',         'Mould'),
  ('urn:wumi:allergen', 'animal-dander','Animal dander (cat/dog)'),
  ('urn:wumi:allergen', 'latex',        'Latex'),
  ('urn:wumi:allergen', 'insect-sting', 'Insect sting (bee/wasp)')
ON CONFLICT (system, code) DO NOTHING;

-- NO 'http://snomed.info/sct' allergen rows — deliberate (see header STOP-and-request, DF-43).
