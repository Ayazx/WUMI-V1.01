-- ════════════════════════════════════════════════════════════════════════════
-- Phase-6 Pharmacy Vertical — RX-02 CURATED REFERENCE LAYER (…0103) · Plan 06-05.
-- ════════════════════════════════════════════════════════════════════════════
-- ⚠ WHAT THIS FILE CAN AND CANNOT DO — read before trusting a green run.
--
-- Under D6-40 there is NO clinician in the loop at build time (the sign-off is DF-80, a hard
-- PRE-PRODUCTION gate). These assertions are therefore the ONLY automated safety net that runs —
-- and they are STRUCTURALLY INCAPABLE of testing the two things that actually matter:
--   • COMPLETENESS — a high-severity pair that was never curated is SILENT. No query can miss it,
--     because there is nothing to query. This suite passing does NOT mean the set is complete.
--   • CLINICAL TRUTH — no assertion can establish that `severity='major'` is the RIGHT tier, or
--     that a class expansion is the right breadth. Those are D6-41/D6-42 judgments, authored by
--     us, and only a Pharm-D can check them (DF-80).
-- What they CAN do, and do: prove every row is SOURCED, prove no RXCUI/ATC key is a typo or a
-- swap (review H5's named failure), prove both SHAPES are storable (M3), prove the row-count and
-- tier-distribution bounds D6-41 requires, and prove the D6-47 category suppression holds.
-- **A green run here is a floor, not a certificate.** (06-CURATED-DDI-REVIEW.md is the packet.)
--
-- Model: lab_inbox_rls_test.sql / audit_trigger_gate_test.sql (catalog-derived, table-driven).
-- Run: `supabase test db supabase/tests/rx02_reference_layer_test.sql`
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(25);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) The 4 tables exist with the non-PHI reference shape (Shared Pattern G).
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. All four tables exist.
SELECT is(
  (SELECT count(*)::int FROM information_schema.tables
   WHERE table_schema = 'public'
     AND table_name IN ('rxnorm_atc_class', 'formulary_ingredients',
                        'drug_interactions', 'allergen_cross_map')),
  4,
  '(1) all 4 RX-02 reference tables exist');

-- 2. Every one has RLS enabled.
SELECT is(
  (SELECT count(*)::int FROM pg_class c
   JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relname IN ('rxnorm_atc_class', 'formulary_ingredients',
                       'drug_interactions', 'allergen_cross_map')
     AND c.relrowsecurity),
  4,
  '(2) all 4 reference tables have RLS enabled');

-- 3. Every one has exactly one SELECT policy and NO write policy — reference data is
--    migration-seeded only (threat T-06-12: a client write to the safety table).
SELECT is(
  (SELECT COALESCE(array_agg(DISTINCT p.cmd::text ORDER BY p.cmd::text), ARRAY[]::text[])
   FROM pg_policies p
   WHERE p.schemaname = 'public'
     AND p.tablename IN ('rxnorm_atc_class', 'formulary_ingredients',
                         'drug_interactions', 'allergen_cross_map')),
  ARRAY['SELECT'],
  '(3) the 4 reference tables carry SELECT policies ONLY — no INSERT/UPDATE/DELETE policy exists');

-- 4. None carries the audit trigger (non-PHI ⇒ allow-listed in the catalog gate instead).
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_trigger trg
    JOIN pg_proc pr ON trg.tgfoid = pr.oid
    JOIN pg_namespace pn ON pr.pronamespace = pn.oid
    WHERE trg.tgrelid IN ('public.rxnorm_atc_class'::regclass,
                          'public.formulary_ingredients'::regclass,
                          'public.drug_interactions'::regclass,
                          'public.allergen_cross_map'::regclass)
      AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
  ),
  '(4) no RX-02 reference table carries authz.audit_row() (non-PHI — allow-listed in the audit gate)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) M3 — allergen_cross_map accepts a CLASS-ONLY row. This is the whole point of the
--     M3 correction: the old PK(allergen_code, member_rxcui) made member_rxcui NOT NULL and
--     made the shape …0104 needs UNINSERTABLE.
-- ══════════════════════════════════════════════════════════════════════════════

-- 5. Surrogate id PK (not the composite that forced member_rxcui NOT NULL).
SELECT is(
  (SELECT array_agg(a.attname::text ORDER BY a.attname)
   FROM pg_index i
   JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY(i.indkey)
   WHERE i.indrelid = 'public.allergen_cross_map'::regclass AND i.indisprimary),
  ARRAY['id'],
  '(5) M3: allergen_cross_map PK is the surrogate id — NOT (allergen_code, member_rxcui)');

-- 6. A CLASS-ONLY row (member_atc set, member_rxcui NULL) INSERTS. Under the pre-M3 shape this
--    raised a NOT NULL violation.
SELECT lives_ok($$
  INSERT INTO public.allergen_cross_map
    (allergen_code, member_rxcui, member_atc, cross_reactivity, severity, mechanism, management, source)
  VALUES ('penicillin', NULL, 'J01ZZ_TEST', false, 'major', 'm3 class-only probe', 'probe', 'probe')
$$, '(6) M3: a CLASS-ONLY row (member_atc set, member_rxcui NULL) inserts successfully');

-- 7. An INGREDIENT row also inserts (both shapes are storable).
SELECT lives_ok($$
  INSERT INTO public.allergen_cross_map
    (allergen_code, member_rxcui, member_atc, cross_reactivity, severity, mechanism, management, source)
  VALUES ('penicillin', '2231', NULL, false, 'major', 'm3 ingredient probe', 'probe', 'probe')
$$, '(7) M3: an INGREDIENT row (member_rxcui set, member_atc NULL) inserts successfully');

-- 8. The exactly-one-of CHECK is REAL: BOTH set is rejected …
SELECT throws_ok($$
  INSERT INTO public.allergen_cross_map
    (allergen_code, member_rxcui, member_atc, cross_reactivity, severity, mechanism, management, source)
  VALUES ('penicillin', '723', 'J01CA', false, 'major', 'probe', 'probe', 'probe')
$$, '23514',
  NULL, '(8) M3: exactly-one-of CHECK rejects a row with BOTH member_rxcui and member_atc set');

-- 9. … and NEITHER set is rejected.
SELECT throws_ok($$
  INSERT INTO public.allergen_cross_map
    (allergen_code, member_rxcui, member_atc, cross_reactivity, severity, mechanism, management, source)
  VALUES ('penicillin', NULL, NULL, false, 'major', 'probe', 'probe', 'probe')
$$, '23514',
  NULL, '(9) M3: exactly-one-of CHECK rejects a row with NEITHER member_rxcui nor member_atc set');

DELETE FROM public.allergen_cross_map WHERE source = 'probe';

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) THE H5 TRUTH GATE — sourced, typo-free, both-shape-valid.
--     These are TABLE-DRIVEN: they quantify over EVERY seeded row, so a future addition is
--     covered automatically. A hand-picked sample would not be a gate.
-- ══════════════════════════════════════════════════════════════════════════════

-- 10. EVERY drug_interactions row carries a non-empty source (D6-07 / ENGINEERING.md §2).
SELECT is(
  (SELECT count(*)::int FROM public.drug_interactions
   WHERE source IS NULL OR length(trim(source)) = 0),
  0,
  '(10) H5: EVERY drug_interactions row carries a non-empty source locator');

-- 11. EVERY drug_interactions row carries a mechanism AND a management action line (D6-45:
--     the pharmacist cannot change the script, so "what to do instead" IS the actionable part).
SELECT is(
  (SELECT count(*)::int FROM public.drug_interactions
   WHERE length(trim(mechanism)) = 0 OR length(trim(management)) = 0),
  0,
  '(11) D6-45: EVERY drug_interactions row carries a mechanism AND a management action line');

-- 12. ⚠ THE NAMED H5 FAILURE — the swapped/typo RXCUI. EVERY ingredient RXCUI referenced by
--     drug_interactions resolves in public.codes under the RxNorm system. (The composite FK
--     enforces this at INSERT; this is the explicit, readable drift guard for future rows —
--     the …0081 C13/C15 precedent.)
SELECT is(
  (SELECT count(*)::int FROM public.drug_interactions di
   WHERE (di.ingredient_a_rxcui IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM public.codes c WHERE c.code = di.ingredient_a_rxcui
              AND c.system = 'http://www.nlm.nih.gov/research/umls/rxnorm'))
      OR (di.ingredient_b_rxcui IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM public.codes c WHERE c.code = di.ingredient_b_rxcui
              AND c.system = 'http://www.nlm.nih.gov/research/umls/rxnorm'))),
  0,
  '(12) H5: NO drug_interactions row references an RXCUI absent from public.codes (no swapped/typo id)');

-- 13. The same guard for allergen_cross_map members.
SELECT is(
  (SELECT count(*)::int FROM public.allergen_cross_map acm
   WHERE acm.member_rxcui IS NOT NULL AND NOT EXISTS (
     SELECT 1 FROM public.codes c WHERE c.code = acm.member_rxcui
       AND c.system = 'http://www.nlm.nih.gov/research/umls/rxnorm')),
  0,
  '(13) H5: NO allergen_cross_map row references an RXCUI absent from public.codes');

-- 14. … and for the allergen slugs themselves.
SELECT is(
  (SELECT count(*)::int FROM public.allergen_cross_map acm
   WHERE NOT EXISTS (SELECT 1 FROM public.codes c
                     WHERE c.code = acm.allergen_code AND c.system = 'urn:wumi:allergen')),
  0,
  '(14) H5: EVERY allergen_cross_map slug resolves in the urn:wumi:allergen catalog (…0050)');

-- 15. ⚠ THE CLASS-RULE LIMB of the same failure — an ATC class rule naming a class NO seeded
--     ingredient is primary in would be silently DEAD: it can never fire, and no row-count or
--     source check would notice. (…0104 resolves class rules over is_primary rows ONLY — see
--     the …0103 header — so this asserts against exactly the set the compute will use.)
SELECT is(
  (SELECT count(*)::int FROM public.drug_interactions di
   WHERE (di.atc_class_a IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM public.rxnorm_atc_class r
            WHERE r.atc_code = di.atc_class_a AND r.is_primary))
      OR (di.atc_class_b IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM public.rxnorm_atc_class r
            WHERE r.atc_code = di.atc_class_b AND r.is_primary))),
  0,
  '(15) H5: EVERY drug_interactions class rule names an ATC class some seeded ingredient is PRIMARY in (no dead rule)');

-- 16. Same for allergen_cross_map class rows (excluding none — every class row must be live).
SELECT is(
  (SELECT count(*)::int FROM public.allergen_cross_map acm
   WHERE acm.member_atc IS NOT NULL AND NOT EXISTS (
     SELECT 1 FROM public.rxnorm_atc_class r WHERE r.atc_code = acm.member_atc AND r.is_primary)),
  0,
  '(16) H5: EVERY allergen_cross_map class row names an ATC class some seeded ingredient is PRIMARY in');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) D6-41 — the tier distribution. `contraindicated` is the DANGER limb only and is
--     expected to be a HANDFUL of rows, NOT a tier.
-- ══════════════════════════════════════════════════════════════════════════════

-- 17. Row count is bounded: high-severity-first, not exhaustive/noisy.
SELECT ok(
  (SELECT count(*) FROM public.drug_interactions) BETWEEN 30 AND 150,
  '(17) drug_interactions row count is bounded (30..150) — curated high-severity-first, not exhaustive');

-- 18. D6-41: `contraindicated` is a small ABSOLUTE number (≤10) …
SELECT ok(
  (SELECT count(*) FROM public.drug_interactions WHERE severity = 'contraindicated') <= 10,
  '(18) D6-41: `contraindicated` is a HANDFUL (≤10 rows), not a tier');

-- 19. … AND a small minority of the set (<10%). Two independent bounds: a set that grew 10× could
--     satisfy the absolute bound while `contraindicated` quietly became a tier.
SELECT ok(
  (SELECT count(*) FILTER (WHERE severity = 'contraindicated')::numeric
          / NULLIF(count(*), 0) FROM public.drug_interactions) < 0.10,
  '(19) D6-41: `contraindicated` is a small MINORITY of the curated set (<10%)');

-- 20. ⚠ THE F5 REGRESSION GUARD — the proof case that a tier label must never be imported.
--     The Curry guide tiers PPI × rifampin "Contraindicated" while the same row says the
--     implications "may not be serious or life-threatening"; importing that label would block
--     routine PPI dispensing. Neither drug pairs as contraindicated on the EFFICACY-LOSS limb.
--     (Rifampin is not in the …0057 formulary, so this asserts the invariant the moment it is:
--      NO PPI is contraindicated with ANY antibacterial on an efficacy-loss basis.)
SELECT is(
  (SELECT count(*)::int FROM public.drug_interactions di
   WHERE di.severity = 'contraindicated'
     AND (
       EXISTS (SELECT 1 FROM public.rxnorm_atc_class r
               WHERE r.rxcui = di.ingredient_a_rxcui AND r.atc_code = 'A02BC' AND r.is_primary)
       OR EXISTS (SELECT 1 FROM public.rxnorm_atc_class r
                  WHERE r.rxcui = di.ingredient_b_rxcui AND r.atc_code = 'A02BC' AND r.is_primary)
     )),
  0,
  '(20) D6-41/F5: NO proton-pump inhibitor (ATC A02BC) is tiered `contraindicated` — the tier-label-import regression guard');

-- 21. The one genuine `contraindicated` row IS the danger limb — simvastatin × clarithromycin
--     (rhabdomyolysis), and its mechanism says so. Asserting the CONTENT, not just the count:
--     a count-only check passes just as happily on the WRONG contraindicated row.
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.drug_interactions
    WHERE severity = 'contraindicated'
      AND ((ingredient_a_rxcui = '36567' AND ingredient_b_rxcui = '21212')
        OR (ingredient_a_rxcui = '21212' AND ingredient_b_rxcui = '36567'))
      AND mechanism ILIKE '%rhabdomyolysis%'
      AND length(trim(source)) > 0
  ),
  '(21) D6-41: simvastatin × clarithromycin is `contraindicated` on the DANGER limb (mechanism names rhabdomyolysis)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) Combination products + the D6-47 category suppression.
-- ══════════════════════════════════════════════════════════════════════════════

-- 22. EVERY combination product resolves to ALL its ingredients (RESEARCH Pitfall 1 — a
--     combination that resolved to one ingredient would silently skip the other's interactions).
--     Table-driven over the two seeded combinations.
SELECT is(
  (SELECT COALESCE(array_agg(x.formulary_code ORDER BY x.formulary_code), ARRAY[]::text[])
   FROM (SELECT fi.formulary_code
         FROM public.formulary_ingredients fi
         WHERE fi.formulary_code IN ('COAMOX-625', 'COTRIM-960')
         GROUP BY fi.formulary_code
         HAVING count(*) >= 2) x),
  ARRAY['COAMOX-625', 'COTRIM-960'],
  '(22) Pitfall 1: every seeded COMBINATION product resolves to ≥2 formulary_ingredients rows');

-- 23. D6-47 — a SENSITIVE ATC level-1 class suppresses to the neutral 'Medication'. Proven by
--     CALLING the real derivation, not by reading the table: the leak D6-47 names is a property
--     of the function, not of the data. (L = Antineoplastic = cancer. No L drug is in today's
--     formulary, so this probes the guard directly with a synthetic row — the guard must hold
--     for the formulary's GROWTH, which is the only reason it exists.)
-- (the probe rows are plain statements, not a CTE: a data-modifying WITH cannot nest inside the
--  subquery of a SELECT is(...). Everything is inside this file's BEGIN/ROLLBACK, so nothing persists.)
INSERT INTO public.codes (system, code, display)
VALUES ('http://www.nlm.nih.gov/research/umls/rxnorm', '_D647_PROBE', 'D6-47 probe drug');

INSERT INTO public.rxnorm_atc_class
  (rxcui, atc_code, atc_level, atc_name, is_primary, display_category, is_sensitive)
VALUES ('_D647_PROBE', 'L', 1, 'Antineoplastic and immunomodulating agents', true,
        'Antineoplastic / immunomodulating', true);

SELECT is(
  authz.pharmacy_display_category_for(
    'http://www.nlm.nih.gov/research/umls/rxnorm', '_D647_PROBE'),
  'Medication',
  '(23) D6-47: a SENSITIVE level-1 class (L = Antineoplastic = cancer) SUPPRESSES to the neutral ''Medication''');

-- Prove assertion 23 DISCRIMINATES rather than merely agreeing with the default: with is_sensitive
-- flipped OFF, the SAME probe returns the real category. Without this, 23 would pass identically if
-- the suppression logic were deleted entirely (every unmapped drug returns 'Medication' anyway) —
-- a guard that cannot go red is not a guard (M-001/M-025).
UPDATE public.rxnorm_atc_class SET is_sensitive = false WHERE rxcui = '_D647_PROBE';
SELECT is(
  authz.pharmacy_display_category_for(
    'http://www.nlm.nih.gov/research/umls/rxnorm', '_D647_PROBE'),
  'Antineoplastic / immunomodulating',
  '(23b) D6-47 control: with is_sensitive=false the SAME probe returns the real category — proving 23 tests the suppression, not the default');
DELETE FROM public.rxnorm_atc_class WHERE rxcui = '_D647_PROBE';
DELETE FROM public.codes WHERE code = '_D647_PROBE';

-- 24. … while a benign class still shows a useful category for triage, and an unmapped/free-text
--     drug degrades to 'Medication' rather than to NULL or a leak. Three branches, one assertion:
--     amoxicillin (RxNorm → J), COAMOX-625 (formulary → resolves via formulary_ingredients),
--     free-text (no code → the safe default).
SELECT is(
  ARRAY[
    authz.pharmacy_display_category_for('http://www.nlm.nih.gov/research/umls/rxnorm', '723'),
    authz.pharmacy_display_category_for('urn:wumi:formulary', 'COAMOX-625'),
    authz.pharmacy_display_category_for('urn:wumi:formulary', 'ORS-STD'),
    authz.pharmacy_display_category_for(NULL, NULL)
  ],
  ARRAY['Anti-infective', 'Anti-infective', 'Medication', 'Medication'],
  '(24) D6-28: a benign class resolves coarsely (amoxicillin/COAMOX → Anti-infective); an unmapped product (ORS-STD) and free text degrade to ''Medication''');

SELECT * FROM finish();

ROLLBACK;
