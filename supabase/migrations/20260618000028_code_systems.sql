-- Migration 028 — code_systems + codes lookup: ValueSet/CodeSystem-shaped, seeded LOINC/
-- ICD-10/formulary (D2-10) — the (system|code|display) server-side validation target every
-- clinical table's coded columns FK against.
--
-- ── No terminology server (D2-10 pragmatic depth) ──────────────────────────────────────────
-- This is NOT a full FHIR terminology server (no $expand/$validate-code operations, no
-- hierarchy/subsumption). It is a plain relational (system, code) → display lookup, seeded with
-- a small REAL starter subset per system, that gives every clinical table's coded field genuine
-- server-side validation via a composite FK: `(x_system, x_code) REFERENCES public.codes(system,
-- code)`. A typo'd or retired code is REJECTED at INSERT time (FK violation), not silently
-- accepted as free text — this is the concrete mechanism behind "coded fields validate against
-- seeded terminologies" (Plan 04 objective). Upgrading to a real terminology server later
-- (DF-43) only adds a richer lookup source; the FK shape on every clinical table is unchanged.
--
-- ── SNOMED CT — STOP-and-request a founder license gate (RESEARCH.md Open Q2, DF-43) ───────
-- SNOMED CT is NOT a free terminology — using it in a shipping product requires a SNOMED
-- International Affiliate License (Pakistan is not an IHTSDO Member territory as of this
-- writing, so the Affiliate License route applies and may carry a fee/registration the founder
-- must complete). Per ENGINEERING.md §2.1 ("if something needs an external dependency ... STOP and
-- tell the user"), this migration registers the SNOMED CodeSystem row (system URI only, for
-- forward FK-compatibility) but seeds ZERO `codes` rows under it. Do NOT fabricate SNOMED
-- codes/displays to "make a test pass" — that would ship fake clinical terminology data.
-- ACTION REQUIRED (founder, before any real SNOMED-coded data is entered): obtain a SNOMED CT
-- Affiliate License via https://www.snomed.org/get-snomed (or the applicable national
-- Member/Affiliate route), then seed real `codes` rows under
-- 'http://snomed.info/sct' in a follow-up migration. LOINC (Regenstrief, free, requires only a
-- free login for full releases — the small starter subset below is public/citable) and ICD-10
-- (WHO, public domain) carry no such gate and are seeded now.
--
-- Depends on: nothing new (plain `public` tables, no authz/crypto dependency). Reference data
-- (non-PHI) — RLS grants SELECT to authenticated for client-side display of code+description;
-- NO audit trigger is attached (these are NOT a PHI table — they hold zero patient data, only a
-- shared read-only terminology catalog). This is the explicit non-PHI allow-list entry the
-- Task-3 D2-18 catalog-derived audit-trigger gate excludes by name. Portable standard SQL
-- (D-02): idempotent (ON CONFLICT DO NOTHING); no secrets.

CREATE TABLE public.code_systems (
  system  text PRIMARY KEY,   -- canonical FHIR CodeSystem URI, e.g. 'http://loinc.org'
  title   text NOT NULL,
  version text
);

CREATE TABLE public.codes (
  system  text NOT NULL REFERENCES public.code_systems(system),
  code    text NOT NULL,
  display text NOT NULL,
  PRIMARY KEY (system, code)
);

ALTER TABLE public.code_systems ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.codes        ENABLE ROW LEVEL SECURITY;

-- ── Reference data: readable by any active authenticated user, no write policy at all (only
--    a future migration / founder-approved seed adds rows; never a client). ──────────────────
DROP POLICY IF EXISTS p_code_systems_select ON public.code_systems;
CREATE POLICY p_code_systems_select ON public.code_systems
  FOR SELECT
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));

DROP POLICY IF EXISTS p_codes_select ON public.codes;
CREATE POLICY p_codes_select ON public.codes
  FOR SELECT
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));

GRANT SELECT ON public.code_systems TO authenticated;
GRANT SELECT ON public.codes        TO authenticated;

-- ── Seed code_systems (D2-10) — SNOMED registered but deliberately UNSEEDED (see header) ────
INSERT INTO public.code_systems (system, title, version) VALUES
  ('http://loinc.org',                      'LOINC',                                    '2.78'),
  ('http://hl7.org/fhir/sid/icd-10',        'ICD-10',                                   '2019'),
  ('urn:wumi:formulary',                    'Wumi Health Local Formulary (RxNorm-aligned naming)', 'v1'),
  ('http://snomed.info/sct',                'SNOMED CT (registered, UNSEEDED — Affiliate License required, see header)', NULL)
ON CONFLICT (system) DO NOTHING;

-- ── Seed codes: LOINC — common vitals/labs (real LOINC codes, public component names) ───────
INSERT INTO public.codes (system, code, display) VALUES
  ('http://loinc.org', '29463-7',  'Body weight'),
  ('http://loinc.org', '8302-2',   'Body height'),
  ('http://loinc.org', '8480-6',   'Systolic blood pressure'),
  ('http://loinc.org', '8462-4',   'Diastolic blood pressure'),
  ('http://loinc.org', '8867-4',   'Heart rate'),
  ('http://loinc.org', '8310-5',   'Body temperature'),
  ('http://loinc.org', '2339-0',   'Glucose [Mass/volume] in Blood'),
  ('http://loinc.org', '2160-0',   'Creatinine [Mass/volume] in Serum or Plasma'),
  ('http://loinc.org', '789-8',    'Erythrocytes [#/volume] in Blood by Automated count'),
  ('http://loinc.org', '4548-4',   'Hemoglobin A1c/Hemoglobin.total in Blood')
ON CONFLICT (system, code) DO NOTHING;

-- ── Seed codes: ICD-10 — a handful of common diagnoses (public-domain WHO codes) ────────────
INSERT INTO public.codes (system, code, display) VALUES
  ('http://hl7.org/fhir/sid/icd-10', 'E11.9',  'Type 2 diabetes mellitus without complications'),
  ('http://hl7.org/fhir/sid/icd-10', 'I10',    'Essential (primary) hypertension'),
  ('http://hl7.org/fhir/sid/icd-10', 'J45.909','Unspecified asthma, uncomplicated'),
  ('http://hl7.org/fhir/sid/icd-10', 'A09',    'Infectious gastroenteritis and colitis, unspecified'),
  ('http://hl7.org/fhir/sid/icd-10', 'R50.9',  'Fever, unspecified')
ON CONFLICT (system, code) DO NOTHING;

-- ── Seed codes: local formulary — a few common medications (RxNorm-aligned naming, D2-10) ──
INSERT INTO public.codes (system, code, display) VALUES
  ('urn:wumi:formulary', 'PARA-500',  'Paracetamol 500mg tablet'),
  ('urn:wumi:formulary', 'AMOX-250',  'Amoxicillin 250mg capsule'),
  ('urn:wumi:formulary', 'METF-500',  'Metformin 500mg tablet'),
  ('urn:wumi:formulary', 'AMLO-5',    'Amlodipine 5mg tablet'),
  ('urn:wumi:formulary', 'OMEP-20',   'Omeprazole 20mg capsule')
ON CONFLICT (system, code) DO NOTHING;

-- NO 'http://snomed.info/sct' rows in public.codes — deliberate (see header STOP-and-request).
