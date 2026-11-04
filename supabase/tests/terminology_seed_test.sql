-- ════════════════════════════════════════════════════════════════════════════
-- Phase-4 Wave-0 · TERMINOLOGY SEED gate (migration …0057) — REAL assertions NOW
-- ════════════════════════════════════════════════════════════════════════════
-- Unlike the other 5 Wave-0 files, this one has NO skip() markers: the expanded
-- ICD-10 / LOINC / RxNorm / local-formulary seed EXISTS after `db reset` (…0057),
-- so every assertion here is real + green this plan. It proves:
--   (a) the row-count floors per system (ICD-10 ≥ 35, LOINC ≥ 30, formulary ≥ 30,
--       RxNorm ≥ 80) — the D4-16/20/24 seed sizes;
--   (b) the RxNorm code_system is registered + representative new codes exist;
--   (c) the composite-code FK ACCEPTS a seeded code and REJECTS an unseeded one
--       (the mechanism that makes coded pickers reject typos — RESEARCH Pitfall 2);
--   (d) the free-text fallback (no code + a free value) is the honest uncatalogued
--       path (already the api_search_codes "Other / not listed" pattern).
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(13);

-- ── (a) Row-count floors (the …0057 seed sizes) ─────────────────────────────
SELECT cmp_ok(
  (SELECT count(*)::int FROM public.codes WHERE system = 'http://hl7.org/fhir/sid/icd-10'),
  '>=', 35, '(1) ICD-10 codes seeded >= 35 (D4-16 diagnosis subset)');
SELECT cmp_ok(
  (SELECT count(*)::int FROM public.codes WHERE system = 'http://loinc.org'),
  '>=', 30, '(2) LOINC codes seeded >= 30 (D4-20 lab subset: panels + components)');
SELECT cmp_ok(
  (SELECT count(*)::int FROM public.codes WHERE system = 'urn:wumi:formulary'),
  '>=', 30, '(3) Local formulary generics seeded >= 30 (D4-24 curated generic layer)');
SELECT cmp_ok(
  (SELECT count(*)::int FROM public.codes WHERE system = 'http://www.nlm.nih.gov/research/umls/rxnorm'),
  '>=', 80, '(4) RxNorm ingredient codes seeded >= 80 (D4-24 authoritative generic base)');

-- ── (b) RxNorm code_system registered + representative real codes exist ──────
SELECT ok(
  EXISTS (SELECT 1 FROM public.code_systems WHERE system = 'http://www.nlm.nih.gov/research/umls/rxnorm'),
  '(5) the RxNorm code_system is registered (…0057)');
SELECT ok(
  EXISTS (SELECT 1 FROM public.codes WHERE system = 'http://hl7.org/fhir/sid/icd-10' AND code = 'A90'),
  '(6) ICD-10 A90 (dengue fever) is seeded — a PK-endemic diagnosis');
SELECT ok(
  EXISTS (SELECT 1 FROM public.codes WHERE system = 'http://hl7.org/fhir/sid/icd-10' AND code = 'B18.2'),
  '(7) ICD-10 B18.2 (chronic hepatitis C) is seeded');
SELECT ok(
  EXISTS (SELECT 1 FROM public.codes WHERE system = 'http://loinc.org' AND code = '58410-2'),
  '(8) LOINC 58410-2 (CBC panel — Order/Panel) is seeded');
SELECT ok(
  EXISTS (SELECT 1 FROM public.codes WHERE system = 'http://www.nlm.nih.gov/research/umls/rxnorm' AND code = '6809'),
  '(9) RxNorm 6809 (metformin, ingredient) is seeded');

-- ── (c/d) Composite-code FK: good accepted · bad rejected · free-text allowed ─
-- Minimal fixture: a patient row (superuser insert; RLS is bypassed but the FK +
-- CHECK constraints STILL apply). organization_id is nullable → omitted.
INSERT INTO public.patients (id, app_id, given_name, family_name)
  VALUES ('f0000000-0000-0000-0000-0000000000f1', authz.issue_app_id(), 'Term', 'SeedTest');

SELECT lives_ok(
  $$INSERT INTO public.observations (patient_id, status, code_system, code_code, value_type, value_quantity)
    VALUES ('f0000000-0000-0000-0000-0000000000f1', 'final', 'http://loinc.org', '718-7', 'quantity', 13)$$,
  '(10) a SEEDED LOINC code (718-7 Hemoglobin) is ACCEPTED by the composite-code FK');

SELECT throws_ok(
  $$INSERT INTO public.observations (patient_id, status, code_system, code_code, value_type, value_quantity)
    VALUES ('f0000000-0000-0000-0000-0000000000f1', 'final', 'http://loinc.org', 'NOT-A-REAL-LOINC-999', 'quantity', 1)$$,
  '23503', NULL,
  '(11) an UNSEEDED code is REJECTED by the composite-code FK (23503) — no typo slips through');

SELECT lives_ok(
  $$INSERT INTO public.observations (patient_id, status, value_type, value_string)
    VALUES ('f0000000-0000-0000-0000-0000000000f1', 'final', 'string', 'free-text finding, no coded value')$$,
  '(12) the FREE-TEXT fallback (no code + a free value) is allowed — the honest uncatalogued path');

-- The already-seeded baseline (…0028) is untouched: I10 (hypertension) still present.
SELECT ok(
  EXISTS (SELECT 1 FROM public.codes WHERE system = 'http://hl7.org/fhir/sid/icd-10' AND code = 'I10'),
  '(13) the pre-existing …0028 seed is preserved (ICD-10 I10 still present)');

SELECT * FROM finish();

ROLLBACK;
