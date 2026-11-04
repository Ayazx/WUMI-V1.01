-- Migration 103 (Phase 6, Plan 06-05) — RX-02 CURATED REFERENCE LAYER.
-- The 4 non-PHI RxNorm-ingredient-keyed reference tables the …0104 safety compute reads
-- (rxnorm_atc_class · formulary_ingredients · drug_interactions · allergen_cross_map), their
-- curated seeds, and the coarse pharmacy_display_category refinement (D6-28/D6-47).
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- ⚠ READ THIS BEFORE CHANGING A SINGLE SEEDED ROW.
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- This is the phase's load-bearing SAFETY artifact. A missing high-severity pair is SILENT: the
-- pgTAP suite goes green, the …0105 dispense gate never blocks, and the harm is clinical. The
-- machine-checkable gates here test PRESENCE (a non-empty source, a row-count bound) and the
-- ABSENCE OF TYPOS (every RXCUI FK-resolves) — they can NEVER test COMPLETENESS or CLINICAL TRUTH
-- (review finding H5). Under D6-40 there is no clinician in the loop at build time, so RESEARCH
-- RIGOR IS THE COMPENSATING CONTROL, and the named clinical sign-off is a hard PRE-PRODUCTION gate
-- (DF-80): THIS TABLE MUST NOT REACH PRODUCTION UNSIGNED. The ready-to-hand-over review packet is
-- the Phase-6 curated DDI review packet (an internal record, not part of this repository).
--
-- ── PROVENANCE: the clinical judgment here is OURS, not inherited ──────────────────────────────
-- An earlier framing of D6-40 argued that anchoring on the ONC High-Priority DDI list made
-- building-before-review defensible "because the clinical judgment is INHERITED from the JAMIA
-- panel, not invented". **That rationale was FALSIFIED and is RETRACTED** (evidence:
-- `06-DDI-CURATION-SOURCE.md` §0–§2; root cause: incident M-004, 2026-07-16):
--   • The ONC list is **15 class-based RULES, not pairs**; 14/15 are class-level on ≥1 side and the
--     QT/TCA classes are DELIBERATELY un-enumerated. Published expansions of the SAME list span
--     **360 → 1,150 pairs (3.2×)** on one policy choice. The anchor alone determines NO rows.
--   • **Phansalkar Table 2 carries NO severity column.** Every tier below is re-derived by us.
-- ⇒ **The expansion AND the tiers — exactly the two things a clinician must judge — are AUTHORED
--   HERE.** Nothing in this file may be read as carrying a published panel's endorsement.
--
-- ── LICENSING (DF-81) — why nothing is copied ─────────────────────────────────────────────────
-- Phansalkar 2012 (PMC3422823) is **BMJ-copyright, paywalled, and NOT in the PMC Open Access
-- Subset** (`idIsNotOpenAccess`) — free-to-read ≠ free-to-embed. **Table 2 is NOT copied.** It is
-- cited as *rationale* only, and every row below is RE-DERIVED from public-domain substrate
-- (MED-RT via RxClass + RxNorm) or from FDA-approved labeling, each with an exact locator. Ismail
-- et al. 2018 (CC BY 4.0) is usable for Pakistani co-prescription FREQUENCY only — its tiers are
-- third-party Micromedex content its licence cannot reach — and **no tier here comes from it**.
-- ⚠ **NEW, NOT COVERED BY 06-DDI-CURATION-SOURCE §4's licensing table: the WHO ATC/DDD index.**
-- ATC is load-bearing for this whole file (the keying scheme, the class rules, the display
-- category). The WHO Collaborating Centre asserts copyright over the ATC/DDD index and requires a
-- licence for some commercial re-use. We consume ATC **via NLM's public RxClass API** and store
-- only short codes + their official names. This is an OPEN licensing question that the research
-- pass never evaluated — folded into **DF-81** for the same legal determination.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- 🔒 D6-42 — THE CLASS-EXPANSION POLICY (founder-locked; STATED + VERSIONED, verbatim).
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- Because the ONC list is class RULES rather than pairs, **the expansion — not the source list —
-- is what sets the alert surface**, so it IS the clinical decision and cannot be left implicit.
-- A reviewer widens or narrows it as a named, explicit choice. **POLICY VERSION: rx02-expansion-v1
-- (2026-07-17).** Its three named components:
--
--   (a) QT × QT — ⚠ **THE D6-42 FALLBACK IS TAKEN. COVERAGE IS NARROWER THAN LOCKED. NOT SILENT.**
--       D6-42 locks the expansion to **CredibleMeds List 1 (known TdP risk) ONLY**, never the
--       possible/conditional-risk lists (QT×QT is combinatorial: +m agents ⇒ ~m²/2 pairs — the
--       exact choice that swung published expansions 360 → 1,150). **List 1 was NOT USED**, because
--       DF-81's live risk materialised: crediblemeds.org gates the list behind registration
--       (probed 2026-07-17: /drugsearch → HTTP 307 → login) and its free-with-registration terms
--       were **never tested for a COMMERCIAL embed**. We will not accept those terms on the
--       company's behalf, so D6-42's own written fallback applies: fall back to label-derived QT
--       pairs and **record the narrower coverage honestly** (the D6-33/D6-36 pattern).
--       **THE SUBSTITUTE MEMBERSHIP RULE ACTUALLY USED:** an ingredient is QT-expandable iff **its
--       OWN FDA-approved labeling carries an explicit torsade-de-pointes warning** in the BOXED
--       WARNING / CONTRAINDICATIONS / WARNINGS-AND-PRECAUTIONS sections — determined by machine
--       grep over the DailyMed SPL sections on 2026-07-17, NOT by recall. The 8 members inside our
--       94 seeded ingredients, ENUMERATED so a reviewer can act on them:
--         azithromycin 18631 · clarithromycin 21212 · fluoxetine 4493 · hydroxychloroquine 5521 ·
--         levofloxacin 82122 · ondansetron 26225 · sertraline 36437 · co-trimoxazole 10831
--       Expansion = full pairwise over those 8, MINUS pairs sharing an ATC level-4 class (those are
--       duplicate therapy, which the …0104 duplicate check owns, not a DDI) = 26 rows, all
--       `moderate` (additive QT ⇒ ECG/electrolyte monitoring per the labels' own management text;
--       no label prohibits any of these combinations outright).
--       ⚠ **This set is NOT CredibleMeds List 1 and is not claimed to be.** It differs in BOTH
--       directions: it OMITS List-1 drugs whose label under-warns, and it INCLUDES drugs List 1
--       classes as only possible/conditional risk. **It is the single largest and least-specific
--       block in this file and is the #1 item for the DF-80 reviewer** (06-CURATED-DDI-REVIEW.md
--       §"What to review").
--
--   (b) CYP3A4 / CYP1A2 inhibitor + inducer classes — **MED-RT, consumed via NLM RxClass**
--       (`rxclass/class/byRxcui` with `relaSource=MEDRT`), queried **2026-07-17**; RxNav
--       apiVersion **3.1.354**, RxNorm release **06-Jul-2026**. ⚠ **HONEST GAP: RxNav does not
--       expose the underlying MED-RT release identifier through the API**, so the release is pinned
--       by QUERY DATE + apiVersion, not by a MED-RT version string. **Role relationship used:
--       `has_moa`** (membership) and **`ci_moa` / `ci_chemclass`** (candidate contraindications).
--       Class ids, named explicitly:
--         N0000182141 Cytochrome P450 3A4 Inhibitors   → members in our 94: clarithromycin, fluconazole
--         N0000185506 Cytochrome P450 3A4 Inducers     → members in our 94: NONE
--         N0000182138 Cytochrome P450 1A2 Inhibitors   → members in our 94: ciprofloxacin
--         N0000191266 Cytochrome P450 1A2 Inducers     → members in our 94: NONE
--       ⚠ **MED-RT relations are a CANDIDATE GENERATOR, NEVER AN AUTHORITY** — see the
--       "never import a relation" note below. Each candidate was adjudicated by hand.
--
--   (c) TCAs (the enumeration ONC declines to publish) — **ATC N06AA "Non-selective monoamine
--       reuptake inhibitors"**, resolved via RxClass on 2026-07-17. Inside our 94 this enumerates
--       to exactly ONE member: **amitriptyline 704**. Recorded so the choice is explicit rather
--       than incidental: the TCA class rule is, today, a single-drug rule.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- 🔒 D6-41 — NEVER IMPORT A TIER LABEL. And (learned here) NEVER IMPORT A RELATION EITHER.
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- D6-41 requires every severity to be re-derived per row from **mechanism + consequence**, because
-- a source's "contraindicated" may encode EFFICACY LOSS rather than DANGER (the Curry-guide PPI ×
-- rifampin proof: tiered Contraindicated while the same row says the implications "may not be
-- serious or life-threatening" — a naive import would block routine PPI dispensing).
-- **Curating against MED-RT produced three FRESH, in-our-own-data proofs that the rule generalises
-- from LABELS to RELATIONS** (each caught by reading the source, and each recorded in
-- 06-CURATED-DDI-REVIEW.md §5 as a rejected candidate):
--   1. `amlodipine ci_pe → "Decreased Blood Pressure" (N0000178477)` expands over our 94 to **13
--      antihypertensives**. Mechanically imported, MED-RT would assert amlodipine is
--      "contraindicated with" every BP-lowering drug — i.e. it would hard-stop **dual
--      antihypertensive therapy, which is standard of care**. `ci_pe` is a drug–PHYSIOLOGY
--      contraindication ("do not give to a patient who ALREADY has low BP"), **not** drug–drug.
--      ⇒ **`ci_pe` is NOT USED for any row in this file.**
--   2. `cefuroxime ci_moa → beta-Lactamase Inhibitors` expands to **clavulanate** — i.e. it would
--      flag co-amoxiclav, a standard product we ourselves dispense (COAMOX-625). ⇒ rejected.
--   3. `clarithromycin ci_chemclass → Ranitidine` is the ranitidine-bismuth-citrate/porphyria
--      context collapsed into a bare drug pair. ⇒ rejected.
-- **The sharpest case — one MED-RT class rule, THREE different correct answers.** MED-RT asserts
-- `clarithromycin ci_moa → HMG-CoA Reductase Inhibitors (N0000000121)`, which expands over our 94
-- to rosuvastatin + simvastatin + atorvastatin. The FDA labels disagree with the class, per drug:
--   • simvastatin  × clarithromycin → **contraindicated** (label §4 lists strong CYP3A4 inhibitors
--     as a contraindication; consequence = rhabdomyolysis ⇒ the DANGER limb)
--   • atorvastatin × clarithromycin → **major** (label §7.1: "do not exceed 20 mg" — a DOSE CAP,
--     explicitly not a prohibition)
--   • rosuvastatin × clarithromycin → **NOT SEEDED** (rosuvastatin is not CYP3A4-metabolised; the
--     class rule does not reach it by this mechanism)
-- ⇒ **They are seeded as three INGREDIENT-PAIR rows, never as one class rule.** An over-broad class
-- rule causes alert fatigue, which F6 shows is as harmful as a missing pair (DDI alert override
-- rates consistently exceed 90%; only 0.5% of overrides are judged inappropriate).
-- Also per D6-41: `contraindicated` is the **DANGER limb ONLY** (life-threatening, or safety not
-- guaranteed even with monitoring) — never the "renders the other drug ineffective" limb — and is a
-- **handful of rows, not a tier**; `minor` is **DATA-ONLY, never rendered** (06-11 / UI-SPEC).
--
-- ── The FDA-label method (the per-pair evidence locator) ───────────────────────────────────────
-- For every pair MED-RT does not carry, the evidence is the **FDA-approved labeling of the OBJECT
-- drug**, fetched from DailyMed on 2026-07-17 and machine-checked: the SPL's 34066-1 BOXED /
-- 34070-3 CONTRAINDICATIONS / 34073-7 DRUG INTERACTIONS / 43685-7 WARNINGS-AND-PRECAUTIONS
-- sections were extracted and grepped for the precipitant. **`source` is a CITATION, never a copy**
-- — the `mechanism`/`management` columns are OUR OWN prose, never label text.
-- ⚠ **The label method has the identical trap, and it fired:** the theophylline label's **Table III
-- is a list of drugs documented NOT to interact with theophylline**. A naive "the DDI section names
-- X ⇒ seed a pair" rule would have seeded ~12 FALSE interactions (amoxicillin, atenolol,
-- azithromycin, metronidazole, metoprolol, omeprazole, ranitidine, co-trimoxazole, prednisolone,
-- albuterol …) from a table whose entire purpose is to DENY them. Only Table II's rows are seeded.
--
-- ── SEED SCOPE ────────────────────────────────────────────────────────────────────────────────
-- The **94** RxNorm ingredient RXCUIs seeded by …0057:153-260 bound the curation (the plan says
-- "~90"; the real count is 94 — counted, not carried forward). A pair is seedable only if BOTH
-- sides fall inside those 94, because …0104 can only ever see coded rows the formulary can express.
--
-- ── The …0057 discipline: this migration performs NO network I/O ───────────────────────────────
-- Every RXCUI→ATC row below is the committed OUTPUT of a ONE-OFF authoring-time query to NLM
-- RxClass (`rxclass/class/byRxcui.json?rxcui=<RXCUI>`) on 2026-07-17. Re-verify any row without
-- trusting this file: https://rxnav.nlm.nih.gov/REST/rxclass/class/byRxcui.json?rxcui=<RXCUI>
-- Re-verify any label citation at: https://dailymed.nlm.nih.gov/dailymed/drugInfo.cfm?setid=<SETID>
--
-- Non-PHI reference data (Shared Pattern G — the …0081:66-91 / …0050:63-93 shape): RLS SELECT-only,
-- GRANT SELECT to authenticated, **NO write policy** (migration-seeded only), **NO audit trigger**
-- (allow-listed in the catalog-derived audit gate — audit_trigger_gate_test.sql).
-- Depends on: …0028/…0057 (public.codes — the composite FK target), …0099 (pharmacy_display_category,
-- medication_requests claim columns), …0100 (the pharmacy_inbox_feed sync trigger this re-syncs).
-- Portable standard SQL (D-02): idempotent (IF NOT EXISTS / ON CONFLICT DO NOTHING); no secrets.

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.rxnorm_atc_class — RxNorm ingredient → ATC class (the keying spine).
--     One row per (rxcui, atc_code). RxClass returns EVERY ATC an ingredient appears in — across
--     topical, ophthalmic, vaginal, nasal and fixed-combination products — so an ingredient carries
--     up to 10 classes and its level-1 letter is NOT determined by the data alone (aspirin spans
--     A/B/C/M/N/R; ibuprofen carries C01EB, which is IV ibuprofen for neonatal PDA closure).
--     `is_primary` therefore names the ONE class describing the ingredient's principal SYSTEMIC use
--     in the Wumi formulary. It is CURATION CONTENT (reviewable under DF-80) chosen by this
--     DOCUMENTED, VERSIONED rule (**policy version: rx02-primary-atc-v1, 2026-07-17**):
--       from the ingredient's ATC set, drop (a) non-systemic routes (D*/S* and M02AA topical, G02CC
--       vaginal, R01BA/R02AX nasal-throat, A01AD local-oral) and (b) fixed-combination classes
--       (they describe a COMBINATION, not the ingredient's own use); take the single survivor;
--       where >1 survives the choice is hand-curated and listed in 06-CURATED-DDI-REVIEW.md §6.
--     Exactly one row per ingredient is is_primary at level 4, and one at level 1.
--     `display_category` + `is_sensitive` are populated on LEVEL-1 rows ONLY — they drive (5).
-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- ⚠ public.codes is PRIMARY KEY (system, code) — there is NO unique constraint on `code` alone,
--   so every FK to it MUST be COMPOSITE (the …0081:74-77 panel_components idiom). These tables are
--   RxNorm-only by construction, so the system column is DEFAULTed + CHECK-pinned rather than
--   supplied per row; the composite FK then does the real work of rejecting a typo'd RXCUI at
--   INSERT (23503), which is what makes a fabricated code impossible to commit.
CREATE TABLE IF NOT EXISTS public.rxnorm_atc_class (
  rxcui            text NOT NULL,   -- an RxNorm INGREDIENT rxcui seeded in …0057
  rxcui_system     text NOT NULL DEFAULT 'http://www.nlm.nih.gov/research/umls/rxnorm',
  atc_code         text NOT NULL,   -- WHO ATC code (level 1 = 1 char, level 4 = 5 chars)
  atc_level        int  NOT NULL CHECK (atc_level BETWEEN 1 AND 5),
  atc_name         text NOT NULL,   -- the official ATC class name
  is_primary       bool NOT NULL DEFAULT false,  -- the ingredient's principal systemic class
  display_category text,            -- level-1 rows only: the coarse pharmacy-facing label (D6-28)
  is_sensitive     bool,            -- level-1 rows only: D6-47 — the class itself reveals a
                                    -- stigmatised condition ⇒ suppress to 'Medication'
  PRIMARY KEY (rxcui, atc_code),
  CONSTRAINT rxnorm_atc_class_system_chk
    CHECK (rxcui_system = 'http://www.nlm.nih.gov/research/umls/rxnorm'),
  CONSTRAINT rxnorm_atc_class_code_fk
    FOREIGN KEY (rxcui_system, rxcui) REFERENCES public.codes (system, code)
    DEFERRABLE INITIALLY DEFERRED,
  -- display_category/is_sensitive are a LEVEL-1 concept: present together on level-1 rows,
  -- absent together elsewhere. Enforced so a future editor cannot half-populate them.
  CONSTRAINT rxnorm_atc_class_display_level_chk CHECK (
    (atc_level = 1 AND display_category IS NOT NULL AND is_sensitive IS NOT NULL)
    OR (atc_level <> 1 AND display_category IS NULL AND is_sensitive IS NULL)
  )
);

CREATE INDEX IF NOT EXISTS idx_rxnorm_atc_class_atc     ON public.rxnorm_atc_class (atc_code);
CREATE INDEX IF NOT EXISTS idx_rxnorm_atc_class_primary ON public.rxnorm_atc_class (rxcui, atc_level) WHERE is_primary;

ALTER TABLE public.rxnorm_atc_class ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS p_rxnorm_atc_class_select ON public.rxnorm_atc_class;
CREATE POLICY p_rxnorm_atc_class_select ON public.rxnorm_atc_class
  FOR SELECT TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));
GRANT SELECT ON public.rxnorm_atc_class TO authenticated;
-- NO write policy, NO audit trigger (non-PHI reference data).

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.formulary_ingredients — urn:wumi:formulary product → its ingredient RXCUI(s).
--     A COMBINATION product yields ≥2 rows (COAMOX-625 → amoxicillin + clavulanate), which is what
--     lets …0104 check EVERY ingredient of a dispensed combination (RESEARCH Pitfall 1).
-- ════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.formulary_ingredients (
  formulary_code    text NOT NULL,   -- a urn:wumi:formulary code seeded in …0028/…0057
  formulary_system  text NOT NULL DEFAULT 'urn:wumi:formulary',
  ingredient_rxcui  text NOT NULL,   -- an RxNorm ingredient rxcui seeded in …0057
  ingredient_system text NOT NULL DEFAULT 'http://www.nlm.nih.gov/research/umls/rxnorm',
  PRIMARY KEY (formulary_code, ingredient_rxcui),
  CONSTRAINT formulary_ingredients_formulary_system_chk
    CHECK (formulary_system = 'urn:wumi:formulary'),
  CONSTRAINT formulary_ingredients_ingredient_system_chk
    CHECK (ingredient_system = 'http://www.nlm.nih.gov/research/umls/rxnorm'),
  CONSTRAINT formulary_ingredients_product_fk
    FOREIGN KEY (formulary_system, formulary_code)
    REFERENCES public.codes (system, code) DEFERRABLE INITIALLY DEFERRED,
  CONSTRAINT formulary_ingredients_ingredient_fk
    FOREIGN KEY (ingredient_system, ingredient_rxcui)
    REFERENCES public.codes (system, code) DEFERRABLE INITIALLY DEFERRED
);

CREATE INDEX IF NOT EXISTS idx_formulary_ingredients_rxcui ON public.formulary_ingredients (ingredient_rxcui);

ALTER TABLE public.formulary_ingredients ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS p_formulary_ingredients_select ON public.formulary_ingredients;
CREATE POLICY p_formulary_ingredients_select ON public.formulary_ingredients
  FOR SELECT TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));
GRANT SELECT ON public.formulary_ingredients TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.drug_interactions — THE curated set. Every row is either an INGREDIENT pair
--     (ingredient_a_rxcui + ingredient_b_rxcui) or a CLASS pair (atc_class_a + atc_class_b),
--     never a mix and never both — the exactly-one-shape CHECK enforces it.
--     `source` is NOT NULL: every row carries an exact, re-checkable locator.
--     ⚠ The tier in `severity` is OURS (D6-41), re-derived from `mechanism` + consequence. It is
--     NOT imported from any source's own label, and no source below assigns it.
-- ════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.drug_interactions (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  ingredient_a_rxcui text,
  ingredient_b_rxcui text,
  -- The composite-FK partners. MATCH SIMPLE (the default) means the FK is satisfied whenever the
  -- rxcui half is NULL — which is exactly right: a CLASS-pair row has no ingredient to check, and
  -- an INGREDIENT-pair row gets the full composite check. So a typo'd RXCUI is rejected at INSERT.
  ingredient_a_system text NOT NULL DEFAULT 'http://www.nlm.nih.gov/research/umls/rxnorm',
  ingredient_b_system text NOT NULL DEFAULT 'http://www.nlm.nih.gov/research/umls/rxnorm',
  atc_class_a        text,
  atc_class_b        text,
  severity           text NOT NULL CHECK (severity IN ('contraindicated', 'major', 'moderate', 'minor')),
  mechanism          text NOT NULL,   -- OUR prose: why the interaction happens
  management         text NOT NULL,   -- OUR prose: what the pharmacist should do instead (D6-45 action line)
  source             text NOT NULL,   -- the exact locator (SPL setid + section, or MED-RT relation)
  CONSTRAINT drug_interactions_source_nonempty_chk CHECK (length(trim(source)) > 0),
  -- Exactly ONE shape: an ingredient pair XOR a class pair.
  CONSTRAINT drug_interactions_shape_chk CHECK (
    (ingredient_a_rxcui IS NOT NULL AND ingredient_b_rxcui IS NOT NULL
       AND atc_class_a IS NULL AND atc_class_b IS NULL)
    OR
    (atc_class_a IS NOT NULL AND atc_class_b IS NOT NULL
       AND ingredient_a_rxcui IS NULL AND ingredient_b_rxcui IS NULL)
  ),
  -- A drug does not interact with itself; nor does a class with itself.
  -- ⚠ NOT `a IS DISTINCT FROM b`: the unused half of a row is (NULL, NULL), and
  -- `NULL IS DISTINCT FROM NULL` is FALSE — so that phrasing rejects EVERY row of BOTH shapes.
  -- (It did: the first `db reset` failed 23514 on statement 35.) Compare only when both are
  -- present; the shape CHECK above already guarantees both-or-neither.
  CONSTRAINT drug_interactions_distinct_chk CHECK (
    (ingredient_a_rxcui IS NULL OR ingredient_b_rxcui IS NULL
       OR ingredient_a_rxcui <> ingredient_b_rxcui)
    AND (atc_class_a IS NULL OR atc_class_b IS NULL
       OR atc_class_a <> atc_class_b)
  ),
  CONSTRAINT drug_interactions_a_system_chk
    CHECK (ingredient_a_system = 'http://www.nlm.nih.gov/research/umls/rxnorm'),
  CONSTRAINT drug_interactions_b_system_chk
    CHECK (ingredient_b_system = 'http://www.nlm.nih.gov/research/umls/rxnorm'),
  CONSTRAINT drug_interactions_a_fk FOREIGN KEY (ingredient_a_system, ingredient_a_rxcui)
    REFERENCES public.codes (system, code) DEFERRABLE INITIALLY DEFERRED,
  CONSTRAINT drug_interactions_b_fk FOREIGN KEY (ingredient_b_system, ingredient_b_rxcui)
    REFERENCES public.codes (system, code) DEFERRABLE INITIALLY DEFERRED
);

-- Dedupe: one row per unordered pair. The expression indexes normalise (a,b) vs (b,a) so a
-- re-run — or a future editor adding the mirror image — cannot double-seed. The COMPUTE
-- (…0104) is responsible for firing in BOTH orientations; the DATA is stored once.
CREATE UNIQUE INDEX IF NOT EXISTS uq_drug_interactions_ingredient_pair
  ON public.drug_interactions (
    LEAST(ingredient_a_rxcui, ingredient_b_rxcui),
    GREATEST(ingredient_a_rxcui, ingredient_b_rxcui))
  WHERE ingredient_a_rxcui IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_drug_interactions_class_pair
  ON public.drug_interactions (
    LEAST(atc_class_a, atc_class_b),
    GREATEST(atc_class_a, atc_class_b))
  WHERE atc_class_a IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_drug_interactions_a ON public.drug_interactions (ingredient_a_rxcui);
CREATE INDEX IF NOT EXISTS idx_drug_interactions_b ON public.drug_interactions (ingredient_b_rxcui);
CREATE INDEX IF NOT EXISTS idx_drug_interactions_class_a ON public.drug_interactions (atc_class_a);
CREATE INDEX IF NOT EXISTS idx_drug_interactions_class_b ON public.drug_interactions (atc_class_b);

ALTER TABLE public.drug_interactions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS p_drug_interactions_select ON public.drug_interactions;
CREATE POLICY p_drug_interactions_select ON public.drug_interactions
  FOR SELECT TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));
GRANT SELECT ON public.drug_interactions TO authenticated;

COMMENT ON TABLE public.drug_interactions IS
  'Curated RX-02 interaction reference (D6-40/41/42). Every row carries an exact source locator; '
  'the SEVERITY and the CLASS EXPANSION are authored by Wumi Health, NOT inherited from any '
  'published panel. Sign-off is a PRE-PRODUCTION gate (DF-80) — this table must not reach prod '
  'unsigned. Review packet: the Phase-6 curated DDI review packet (internal record).';

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.allergen_cross_map — urn:wumi:allergen slug → member ingredient RXCUI or member ATC
--     class. **M3 CORRECTION (review finding):** a PK of (allergen_code, member_rxcui) would make
--     member_rxcui NOT NULL and forbid the CLASS-ONLY rows (member_atc set, member_rxcui NULL) that
--     …0104 requires. So: surrogate id + an exactly-one-of CHECK + partial unique indexes.
--     `severity` gives every allergy/cross-reactivity finding a defined tier (M3).
-- ════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.allergen_cross_map (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  allergen_code    text NOT NULL,   -- a urn:wumi:allergen slug seeded in …0050
  allergen_system  text NOT NULL DEFAULT 'urn:wumi:allergen',
  member_rxcui     text,            -- EITHER a specific ingredient …
  member_system    text NOT NULL DEFAULT 'http://www.nlm.nih.gov/research/umls/rxnorm',
  member_atc       text,            -- … OR a whole ATC class (the class-only row M3 restores)
  cross_reactivity bool NOT NULL DEFAULT false,  -- true = a DIFFERENT class that may cross-react
  severity         text NOT NULL CHECK (severity IN ('contraindicated', 'major', 'moderate', 'minor')),
  mechanism        text NOT NULL,
  management       text NOT NULL,
  source           text NOT NULL,
  CONSTRAINT allergen_cross_map_source_nonempty_chk CHECK (length(trim(source)) > 0),
  -- M3: EXACTLY ONE of (member_rxcui, member_atc) — so a class-only row is insertable.
  CONSTRAINT allergen_cross_map_exactly_one_chk CHECK (
    (member_rxcui IS NOT NULL AND member_atc IS NULL)
    OR (member_rxcui IS NULL AND member_atc IS NOT NULL)
  ),
  CONSTRAINT allergen_cross_map_allergen_system_chk CHECK (allergen_system = 'urn:wumi:allergen'),
  CONSTRAINT allergen_cross_map_member_system_chk
    CHECK (member_system = 'http://www.nlm.nih.gov/research/umls/rxnorm'),
  CONSTRAINT allergen_cross_map_allergen_fk FOREIGN KEY (allergen_system, allergen_code)
    REFERENCES public.codes (system, code) DEFERRABLE INITIALLY DEFERRED,
  -- MATCH SIMPLE: satisfied when member_rxcui IS NULL (a class-only row — M3), fully enforced
  -- when it is set.
  CONSTRAINT allergen_cross_map_member_fk FOREIGN KEY (member_system, member_rxcui)
    REFERENCES public.codes (system, code) DEFERRABLE INITIALLY DEFERRED
);

-- Dedupe WITHOUT forcing member_rxcui NOT NULL (the whole point of M3).
CREATE UNIQUE INDEX IF NOT EXISTS uq_allergen_cross_map_rxcui
  ON public.allergen_cross_map (allergen_code, member_rxcui) WHERE member_rxcui IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_allergen_cross_map_atc
  ON public.allergen_cross_map (allergen_code, member_atc) WHERE member_atc IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_allergen_cross_map_member ON public.allergen_cross_map (member_rxcui);

ALTER TABLE public.allergen_cross_map ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS p_allergen_cross_map_select ON public.allergen_cross_map;
CREATE POLICY p_allergen_cross_map_select ON public.allergen_cross_map
  FOR SELECT TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));
GRANT SELECT ON public.allergen_cross_map TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (5) SEED rxnorm_atc_class — the committed OUTPUT of the 2026-07-17 RxClass authoring queries.
--     94 ingredients; every level-4 class RxClass returned, plus a derived level-1 row per distinct
--     first letter. Exactly one is_primary row per ingredient at each of level 4 and level 1.
--     Re-verify any row: https://rxnav.nlm.nih.gov/REST/rxclass/class/byRxcui.json?rxcui=<RXCUI>
-- ════════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.rxnorm_atc_class
  (rxcui, atc_code, atc_level, atc_name, is_primary, display_category, is_sensitive) VALUES
  ('161', 'N02AC', 4, 'Diphenylpropylamine derivatives', false, NULL, NULL),  -- Acetaminophen (paracetamol)
  ('161', 'N02AJ', 4, 'Opioids in combination with non-opioid analgesics', false, NULL, NULL),  -- Acetaminophen (paracetamol)
  ('161', 'N02BE', 4, 'Anilides', true, NULL, NULL),  -- Acetaminophen (paracetamol)
  ('161', 'R01BA', 4, 'Sympathomimetics', false, NULL, NULL),  -- Acetaminophen (paracetamol)
  ('161', 'R05CA', 4, 'Expectorants', false, NULL, NULL),  -- Acetaminophen (paracetamol)
  ('281', 'D06BB', 4, 'Antivirals', false, NULL, NULL),  -- Acyclovir
  ('281', 'D07CA', 4, 'Corticosteroids, weak, combinations with antibiotics', false, NULL, NULL),  -- Acyclovir
  ('281', 'J05AB', 4, 'Nucleosides and nucleotides excl. reverse transcriptase inhibitors', true, NULL, NULL),  -- Acyclovir
  ('281', 'S01AD', 4, 'Antivirals', false, NULL, NULL),  -- Acyclovir
  ('435', 'R03AC', 4, 'Selective beta-2-adrenoreceptor agonists', true, NULL, NULL),  -- Albuterol (salbutamol)
  ('435', 'R03AK', 4, 'Adrenergics in combination with corticosteroids or other drugs, excl. anticholinergics', false, NULL, NULL),  -- Albuterol (salbutamol)
  ('435', 'R03AL', 4, 'Adrenergics in combination with anticholinergics incl. triple combinations with corticosteroids', false, NULL, NULL),  -- Albuterol (salbutamol)
  ('435', 'R03CC', 4, 'Selective beta-2-adrenoreceptor agonists', false, NULL, NULL),  -- Albuterol (salbutamol)
  ('704', 'N06AA', 4, 'Non-selective monoamine reuptake inhibitors', true, NULL, NULL),  -- Amitriptyline
  ('704', 'N06CA', 4, 'Antidepressants in combination with psycholeptics', false, NULL, NULL),  -- Amitriptyline
  ('17767', 'C08CA', 4, 'Dihydropyridine derivatives', true, NULL, NULL),  -- Amlodipine
  ('17767', 'C09BB', 4, 'ACE inhibitors and calcium channel blockers', false, NULL, NULL),  -- Amlodipine
  ('17767', 'C09DB', 4, 'Angiotensin II receptor blockers (ARBs) and calcium channel blockers', false, NULL, NULL),  -- Amlodipine
  ('17767', 'C09DX', 4, 'Angiotensin II receptor blockers (ARBs), other combinations', false, NULL, NULL),  -- Amlodipine
  ('17767', 'C09XA', 4, 'Renin-inhibitors', false, NULL, NULL),  -- Amlodipine
  ('17767', 'C10BX', 4, 'Lipid modifying agents in combination with other drugs', false, NULL, NULL),  -- Amlodipine
  ('723', 'A02BD', 4, 'Combinations for eradication of Helicobacter pylori', false, NULL, NULL),  -- Amoxicillin
  ('723', 'J01CA', 4, 'Penicillins with extended spectrum', true, NULL, NULL),  -- Amoxicillin
  ('723', 'J01CR', 4, 'Combinations of penicillins, incl. beta-lactamase inhibitors', false, NULL, NULL),  -- Amoxicillin
  ('733', 'J01CA', 4, 'Penicillins with extended spectrum', true, NULL, NULL),  -- Ampicillin
  ('733', 'J01CR', 4, 'Combinations of penicillins, incl. beta-lactamase inhibitors', false, NULL, NULL),  -- Ampicillin
  ('733', 'S01AA', 4, 'Antibiotics', false, NULL, NULL),  -- Ampicillin
  ('18343', 'P01BE', 4, 'Artemisinin and derivatives, plain', true, NULL, NULL),  -- Artemether
  ('18343', 'P01BF', 4, 'Artemisinin and derivatives, combinations', false, NULL, NULL),  -- Artemether
  ('18346', 'P01BE', 4, 'Artemisinin and derivatives, plain', true, NULL, NULL),  -- Artesunate
  ('1191', 'A01AD', 4, 'Other agents for local oral treatment', false, NULL, NULL),  -- Aspirin
  ('1191', 'B01AC', 4, 'Platelet aggregation inhibitors excl. heparin', true, NULL, NULL),  -- Aspirin
  ('1191', 'C10BX', 4, 'Lipid modifying agents in combination with other drugs', false, NULL, NULL),  -- Aspirin
  ('1191', 'M03BA', 4, 'Carbamic acid esters', false, NULL, NULL),  -- Aspirin
  ('1191', 'M03BC', 4, 'Ethers, chemically close to antihistamines', false, NULL, NULL),  -- Aspirin
  ('1191', 'N02AC', 4, 'Diphenylpropylamine derivatives', false, NULL, NULL),  -- Aspirin
  ('1191', 'N02AJ', 4, 'Opioids in combination with non-opioid analgesics', false, NULL, NULL),  -- Aspirin
  ('1191', 'N02BA', 4, 'Salicylic acid and derivatives', false, NULL, NULL),  -- Aspirin
  ('1191', 'N02BE', 4, 'Anilides', false, NULL, NULL),  -- Aspirin
  ('1191', 'R01BA', 4, 'Sympathomimetics', false, NULL, NULL),  -- Aspirin
  ('1202', 'C07AB', 4, 'Beta blocking agents, selective', true, NULL, NULL),  -- Atenolol
  ('1202', 'C07BB', 4, 'Beta blocking agents, selective, and thiazides', false, NULL, NULL),  -- Atenolol
  ('1202', 'C07CB', 4, 'Beta blocking agents, selective, and other diuretics', false, NULL, NULL),  -- Atenolol
  ('1202', 'C07FB', 4, 'Beta blocking agents and calcium channel blockers', false, NULL, NULL),  -- Atenolol
  ('83367', 'C10AA', 4, 'HMG CoA reductase inhibitors', true, NULL, NULL),  -- Atorvastatin
  ('83367', 'C10BA', 4, 'Combinations of various lipid modifying agents', false, NULL, NULL),  -- Atorvastatin
  ('83367', 'C10BX', 4, 'Lipid modifying agents in combination with other drugs', false, NULL, NULL),  -- Atorvastatin
  ('18631', 'J01FA', 4, 'Macrolides', true, NULL, NULL),  -- Azithromycin
  ('18631', 'S01AA', 4, 'Antibiotics', false, NULL, NULL),  -- Azithromycin
  ('1514', 'A07EA', 4, 'Corticosteroids acting locally', false, NULL, NULL),  -- Betamethasone
  ('1514', 'C05AA', 4, 'Corticosteroids', false, NULL, NULL),  -- Betamethasone
  ('1514', 'D05AX', 4, 'Other antipsoriatics for topical use', false, NULL, NULL),  -- Betamethasone
  ('1514', 'D07AC', 4, 'Corticosteroids, potent (group III)', false, NULL, NULL),  -- Betamethasone
  ('1514', 'D07BC', 4, 'Corticosteroids, potent, combinations with antiseptics', false, NULL, NULL),  -- Betamethasone
  ('1514', 'D07XC', 4, 'Corticosteroids, potent, other combinations', false, NULL, NULL),  -- Betamethasone
  ('1514', 'H02AB', 4, 'Glucocorticoids', true, NULL, NULL),  -- Betamethasone
  ('1514', 'R01AD', 4, 'Corticosteroids', false, NULL, NULL),  -- Betamethasone
  ('1514', 'R03BA', 4, 'Glucocorticoids', false, NULL, NULL),  -- Betamethasone
  ('1514', 'S01BA', 4, 'Corticosteroids, plain', false, NULL, NULL),  -- Betamethasone
  ('1514', 'S01CB', 4, 'Corticosteroids/antiinfectives/mydriatics in combination', false, NULL, NULL),  -- Betamethasone
  ('1514', 'S02BA', 4, 'Corticosteroids', false, NULL, NULL),  -- Betamethasone
  ('1514', 'S03BA', 4, 'Corticosteroids', false, NULL, NULL),  -- Betamethasone
  ('19484', 'C07AB', 4, 'Beta blocking agents, selective', true, NULL, NULL),  -- Bisoprolol
  ('19484', 'C07BB', 4, 'Beta blocking agents, selective, and thiazides', false, NULL, NULL),  -- Bisoprolol
  ('19831', 'A07EA', 4, 'Corticosteroids acting locally', false, NULL, NULL),  -- Budesonide
  ('19831', 'D07AC', 4, 'Corticosteroids, potent (group III)', false, NULL, NULL),  -- Budesonide
  ('19831', 'R01AD', 4, 'Corticosteroids', false, NULL, NULL),  -- Budesonide
  ('19831', 'R03AK', 4, 'Adrenergics in combination with corticosteroids or other drugs, excl. anticholinergics', false, NULL, NULL),  -- Budesonide
  ('19831', 'R03AL', 4, 'Adrenergics in combination with anticholinergics incl. triple combinations with corticosteroids', false, NULL, NULL),  -- Budesonide
  ('19831', 'R03BA', 4, 'Glucocorticoids', true, NULL, NULL),  -- Budesonide
  ('1897', 'A02AC', 4, 'Calcium compounds', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A02AD', 4, 'Combinations and complexes of aluminium, calcium and magnesium compounds', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A02AF', 4, 'Antacids with antiflatulents', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A02AH', 4, 'Antacids with sodium bicarbonate', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A02BA', 4, 'H2-receptor antagonists', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A06AC', 4, 'Bulk-forming laxatives', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A11EX', 4, 'Vitamin B-complex, other combinations', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A11GB', 4, 'Ascorbic acid (vitamin C), combinations', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A11JB', 4, 'Vitamins with minerals', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A11JC', 4, 'Vitamins, other combinations', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A12AA', 4, 'Calcium', true, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A12AX', 4, 'Calcium, combinations with vitamin D and/or other drugs', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A12CC', 4, 'Magnesium', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A12CD', 4, 'Fluoride', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'A14AA', 4, 'Androstan derivatives', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'B01AC', 4, 'Platelet aggregation inhibitors excl. heparin', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'B03AE', 4, 'Iron in other combinations', false, NULL, NULL),  -- Calcium carbonate
  ('1897', 'B03BB', 4, 'Folic acid and derivatives', false, NULL, NULL),  -- Calcium carbonate
  ('20352', 'C07AG', 4, 'Alpha and beta blocking agents', true, NULL, NULL),  -- Carvedilol
  ('25033', 'J01DD', 4, 'Third-generation cephalosporins', true, NULL, NULL),  -- Cefixime
  ('2193', 'J01DD', 4, 'Third-generation cephalosporins', true, NULL, NULL),  -- Ceftriaxone
  ('2194', 'J01DC', 4, 'Second-generation cephalosporins', true, NULL, NULL),  -- Cefuroxime
  ('2194', 'S01AA', 4, 'Antibiotics', false, NULL, NULL),  -- Cefuroxime
  ('2231', 'J01DB', 4, 'First-generation cephalosporins', true, NULL, NULL),  -- Cephalexin
  ('2239', 'J01DB', 4, 'First-generation cephalosporins', true, NULL, NULL),  -- Cephradine
  ('20610', 'R01BA', 4, 'Sympathomimetics', false, NULL, NULL),  -- Cetirizine
  ('20610', 'R06AE', 4, 'Piperazine derivatives', true, NULL, NULL),  -- Cetirizine
  ('20610', 'S01GX', 4, 'Other antiallergics', false, NULL, NULL),  -- Cetirizine
  ('2393', 'P01BA', 4, 'Aminoquinolines', true, NULL, NULL),  -- Chloroquine
  ('2393', 'P01BB', 4, 'Biguanides', false, NULL, NULL),  -- Chloroquine
  ('2400', 'N02BA', 4, 'Salicylic acid and derivatives', false, NULL, NULL),  -- Chlorpheniramine
  ('2400', 'N02BE', 4, 'Anilides', false, NULL, NULL),  -- Chlorpheniramine
  ('2400', 'R01BA', 4, 'Sympathomimetics', false, NULL, NULL),  -- Chlorpheniramine
  ('2400', 'R05DA', 4, 'Opium alkaloids and derivatives', false, NULL, NULL),  -- Chlorpheniramine
  ('2400', 'R05DB', 4, 'Other cough suppressants', false, NULL, NULL),  -- Chlorpheniramine
  ('2400', 'R06AB', 4, 'Substituted alkylamines', true, NULL, NULL),  -- Chlorpheniramine
  ('2418', 'A01AA', 4, 'Caries prophylactic agents', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'A11AA', 4, 'Multivitamins with minerals', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'A11CB', 4, 'Vitamin A and D in combination', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'A11CC', 4, 'Vitamin D and analogues', true, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'A11JA', 4, 'Combinations of vitamins', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'A11JB', 4, 'Vitamins with minerals', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'A11JC', 4, 'Vitamins, other combinations', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'A12AX', 4, 'Calcium, combinations with vitamin D and/or other drugs', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'B03AE', 4, 'Iron in other combinations', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'B03BB', 4, 'Folic acid and derivatives', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'M01AX', 4, 'Other antiinflammatory and antirheumatic agents, non-steroids', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'M05BB', 4, 'Bisphosphonates, combinations', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2418', 'V06DC', 4, 'Carbohydrates', false, NULL, NULL),  -- Cholecalciferol (vitamin D3)
  ('2551', 'J01MA', 4, 'Fluoroquinolones', true, NULL, NULL),  -- Ciprofloxacin
  ('2551', 'S01AE', 4, 'Fluoroquinolones', false, NULL, NULL),  -- Ciprofloxacin
  ('2551', 'S02AA', 4, 'Antiinfectives', false, NULL, NULL),  -- Ciprofloxacin
  ('2551', 'S02CA', 4, 'Corticosteroids and antiinfectives in combination', false, NULL, NULL),  -- Ciprofloxacin
  ('2551', 'S03AA', 4, 'Antiinfectives', false, NULL, NULL),  -- Ciprofloxacin
  ('21212', 'A02BD', 4, 'Combinations for eradication of Helicobacter pylori', false, NULL, NULL),  -- Clarithromycin
  ('21212', 'J01FA', 4, 'Macrolides', true, NULL, NULL),  -- Clarithromycin
  ('48203', 'J01CR', 4, 'Combinations of penicillins, incl. beta-lactamase inhibitors', true, NULL, NULL),  -- Clavulanate
  ('32968', 'B01AC', 4, 'Platelet aggregation inhibitors excl. heparin', true, NULL, NULL),  -- Clopidogrel
  ('3264', 'A01AC', 4, 'Corticosteroids for local oral treatment', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'C05AA', 4, 'Corticosteroids', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'D07AB', 4, 'Corticosteroids, moderately potent (group II)', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'D07XB', 4, 'Corticosteroids, moderately potent, other combinations', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'D10AA', 4, 'Corticosteroids, combinations for treatment of acne', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'H02AB', 4, 'Glucocorticoids', true, NULL, NULL),  -- Dexamethasone
  ('3264', 'R01AD', 4, 'Corticosteroids', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'S01BA', 4, 'Corticosteroids, plain', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'S01CA', 4, 'Corticosteroids and antiinfectives in combination', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'S01CB', 4, 'Corticosteroids/antiinfectives/mydriatics in combination', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'S02BA', 4, 'Corticosteroids', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'S02CA', 4, 'Corticosteroids and antiinfectives in combination', false, NULL, NULL),  -- Dexamethasone
  ('3264', 'S03BA', 4, 'Corticosteroids', false, NULL, NULL),  -- Dexamethasone
  ('3322', 'N05BA', 4, 'Benzodiazepine derivatives', true, NULL, NULL),  -- Diazepam
  ('3355', 'D11AX', 4, 'Other dermatologicals', false, NULL, NULL),  -- Diclofenac
  ('3355', 'M01AB', 4, 'Acetic acid derivatives and related substances', true, NULL, NULL),  -- Diclofenac
  ('3355', 'M02AA', 4, 'Antiinflammatory preparations, non-steroids for topical use', false, NULL, NULL),  -- Diclofenac
  ('3355', 'S01BC', 4, 'Antiinflammatory agents, non-steroids', false, NULL, NULL),  -- Diclofenac
  ('3498', 'D04AA', 4, 'Antihistamines for topical use', false, NULL, NULL),  -- Diphenhydramine
  ('3498', 'M01AE', 4, 'Propionic acid derivatives', false, NULL, NULL),  -- Diphenhydramine
  ('3498', 'N02BA', 4, 'Salicylic acid and derivatives', false, NULL, NULL),  -- Diphenhydramine
  ('3498', 'N02BE', 4, 'Anilides', false, NULL, NULL),  -- Diphenhydramine
  ('3498', 'R01BA', 4, 'Sympathomimetics', false, NULL, NULL),  -- Diphenhydramine
  ('3498', 'R05DA', 4, 'Opium alkaloids and derivatives', false, NULL, NULL),  -- Diphenhydramine
  ('3498', 'R06AA', 4, 'Aminoalkyl ethers', true, NULL, NULL),  -- Diphenhydramine
  ('3626', 'A03FA', 4, 'Propulsives', true, NULL, NULL),  -- Domperidone
  ('3626', 'N02BE', 4, 'Anilides', false, NULL, NULL),  -- Domperidone
  ('3640', 'A01AB', 4, 'Antiinfectives and antiseptics for local oral treatment', false, NULL, NULL),  -- Doxycycline
  ('3640', 'J01AA', 4, 'Tetracyclines', true, NULL, NULL),  -- Doxycycline
  ('3827', 'C09AA', 4, 'ACE inhibitors, plain', true, NULL, NULL),  -- Enalapril
  ('3827', 'C09BA', 4, 'ACE inhibitors and diuretics', false, NULL, NULL),  -- Enalapril
  ('283742', 'A02BC', 4, 'Proton pump inhibitors', true, NULL, NULL),  -- Esomeprazole
  ('283742', 'M01AE', 4, 'Propionic acid derivatives', false, NULL, NULL),  -- Esomeprazole
  ('24947', 'B03AA', 4, 'Iron bivalent, oral preparations', true, NULL, NULL),  -- Ferrous sulfate
  ('24947', 'B03AD', 4, 'Iron in combination with folic acid', false, NULL, NULL),  -- Ferrous sulfate
  ('24947', 'B03AE', 4, 'Iron in other combinations', false, NULL, NULL),  -- Ferrous sulfate
  ('87636', 'R01BA', 4, 'Sympathomimetics', false, NULL, NULL),  -- Fexofenadine
  ('87636', 'R06AX', 4, 'Other antihistamines for systemic use', true, NULL, NULL),  -- Fexofenadine
  ('4450', 'D01AC', 4, 'Imidazole and triazole derivatives', false, NULL, NULL),  -- Fluconazole
  ('4450', 'J02AC', 4, 'Triazole and tetrazole derivatives', true, NULL, NULL),  -- Fluconazole
  ('4493', 'N06AB', 4, 'Selective serotonin reuptake inhibitors', true, NULL, NULL),  -- Fluoxetine
  ('4493', 'N06CA', 4, 'Antidepressants in combination with psycholeptics', false, NULL, NULL),  -- Fluoxetine
  ('4511', 'A07FA', 4, 'Antidiarrheal microorganisms', false, NULL, NULL),  -- Folic acid
  ('4511', 'A11AA', 4, 'Multivitamins with minerals', false, NULL, NULL),  -- Folic acid
  ('4511', 'A11EB', 4, 'Vitamin B-complex with vitamin C', false, NULL, NULL),  -- Folic acid
  ('4511', 'A11EX', 4, 'Vitamin B-complex, other combinations', false, NULL, NULL),  -- Folic acid
  ('4511', 'A11JA', 4, 'Combinations of vitamins', false, NULL, NULL),  -- Folic acid
  ('4511', 'A11JB', 4, 'Vitamins with minerals', false, NULL, NULL),  -- Folic acid
  ('4511', 'A11JC', 4, 'Vitamins, other combinations', false, NULL, NULL),  -- Folic acid
  ('4511', 'B03AD', 4, 'Iron in combination with folic acid', false, NULL, NULL),  -- Folic acid
  ('4511', 'B03AE', 4, 'Iron in other combinations', false, NULL, NULL),  -- Folic acid
  ('4511', 'B03BB', 4, 'Folic acid and derivatives', true, NULL, NULL),  -- Folic acid
  ('4511', 'V04CX', 4, 'Other diagnostic agents', false, NULL, NULL),  -- Folic acid
  ('4603', 'C03CA', 4, 'Sulfonamides, plain', true, NULL, NULL),  -- Furosemide
  ('4603', 'C03CB', 4, 'Sulfonamides and potassium in combination', false, NULL, NULL),  -- Furosemide
  ('4603', 'C03EB', 4, 'High-ceiling diuretics and potassium-sparing agents', false, NULL, NULL),  -- Furosemide
  ('25480', 'N02BF', 4, 'Gabapentinoids', true, NULL, NULL),  -- Gabapentin
  ('1596450', 'D06AX', 4, 'Other antibiotics for topical use', false, NULL, NULL),  -- Gentamicin
  ('1596450', 'J01GB', 4, 'Other aminoglycosides', true, NULL, NULL),  -- Gentamicin
  ('1596450', 'S01AA', 4, 'Antibiotics', false, NULL, NULL),  -- Gentamicin
  ('1596450', 'S02AA', 4, 'Antiinfectives', false, NULL, NULL),  -- Gentamicin
  ('1596450', 'S03AA', 4, 'Antiinfectives', false, NULL, NULL),  -- Gentamicin
  ('4816', 'A10BB', 4, 'Sulfonylureas', true, NULL, NULL),  -- Gliclazide
  ('25789', 'A10BB', 4, 'Sulfonylureas', true, NULL, NULL),  -- Glimepiride
  ('25789', 'A10BD', 4, 'Combinations of oral blood glucose lowering drugs', false, NULL, NULL),  -- Glimepiride
  ('4815', 'A10BB', 4, 'Sulfonylureas', true, NULL, NULL),  -- Glyburide (glibenclamide)
  ('5487', 'C02LA', 4, 'Rauwolfia alkaloids and diuretics in combination', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C02LB', 4, 'Methyldopa and diuretics in combination', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C02LF', 4, 'Guanidine derivatives and diuretics', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C02LG', 4, 'Hydrazinophthalazine derivatives and diuretics', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C03AA', 4, 'Thiazides, plain', true, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C03EA', 4, 'Low-ceiling diuretics and potassium-sparing agents', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C07BA', 4, 'Beta blocking agents, non-selective, and thiazides', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C07BB', 4, 'Beta blocking agents, selective, and thiazides', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C07BG', 4, 'Alpha and beta blocking agents and thiazides', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C09BA', 4, 'ACE inhibitors and diuretics', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C09DA', 4, 'Angiotensin II receptor blockers (ARBs) and diuretics', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C09DX', 4, 'Angiotensin II receptor blockers (ARBs), other combinations', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5487', 'C09XA', 4, 'Renin-inhibitors', false, NULL, NULL),  -- Hydrochlorothiazide
  ('5492', 'A01AC', 4, 'Corticosteroids for local oral treatment', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'A07EA', 4, 'Corticosteroids acting locally', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'C05AA', 4, 'Corticosteroids', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D01AC', 4, 'Imidazole and triazole derivatives', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D07AA', 4, 'Corticosteroids, weak (group I)', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D07AB', 4, 'Corticosteroids, moderately potent (group II)', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D07AC', 4, 'Corticosteroids, potent (group III)', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D07BA', 4, 'Corticosteroids, weak, combinations with antiseptics', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D07BB', 4, 'Corticosteroids, moderately potent, combinations with antiseptics', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D07CA', 4, 'Corticosteroids, weak, combinations with antibiotics', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D07XA', 4, 'Corticosteroids, weak, other combinations', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D08AH', 4, 'Quinoline derivatives', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D10AA', 4, 'Corticosteroids, combinations for treatment of acne', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'D11AC', 4, 'Medicated shampoos', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'G02CX', 4, 'Other gynecologicals', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'H02AB', 4, 'Glucocorticoids', true, NULL, NULL),  -- Hydrocortisone
  ('5492', 'S01BA', 4, 'Corticosteroids, plain', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'S01CA', 4, 'Corticosteroids and antiinfectives in combination', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'S01CB', 4, 'Corticosteroids/antiinfectives/mydriatics in combination', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'S02BA', 4, 'Corticosteroids', false, NULL, NULL),  -- Hydrocortisone
  ('5492', 'S02CA', 4, 'Corticosteroids and antiinfectives in combination', false, NULL, NULL),  -- Hydrocortisone
  ('5521', 'P01BA', 4, 'Aminoquinolines', true, NULL, NULL),  -- Hydroxychloroquine
  ('5640', 'C01EB', 4, 'Other cardiac preparations', false, NULL, NULL),  -- Ibuprofen
  ('5640', 'G02CC', 4, 'Antiinflammatory products for vaginal administration', false, NULL, NULL),  -- Ibuprofen
  ('5640', 'M01AE', 4, 'Propionic acid derivatives', true, NULL, NULL),  -- Ibuprofen
  ('5640', 'M02AA', 4, 'Antiinflammatory preparations, non-steroids for topical use', false, NULL, NULL),  -- Ibuprofen
  ('5640', 'N02AJ', 4, 'Opioids in combination with non-opioid analgesics', false, NULL, NULL),  -- Ibuprofen
  ('5640', 'N02BE', 4, 'Anilides', false, NULL, NULL),  -- Ibuprofen
  ('5640', 'R01BA', 4, 'Sympathomimetics', false, NULL, NULL),  -- Ibuprofen
  ('5640', 'R02AX', 4, 'Other throat preparations', false, NULL, NULL),  -- Ibuprofen
  ('274783', 'A10AE', 4, 'Insulins and analogues for injection, long-acting', true, NULL, NULL),  -- Insulin glargine
  ('253182', 'A10AB', 4, 'Insulins and analogues for injection, fast-acting', true, NULL, NULL),  -- Insulin, regular, human
  ('253182', 'A10AC', 4, 'Insulins and analogues for injection, intermediate-acting', false, NULL, NULL),  -- Insulin, regular, human
  ('253182', 'A10AD', 4, 'Insulins and analogues for injection, intermediate- or long-acting combined with fast-acting', false, NULL, NULL),  -- Insulin, regular, human
  ('253182', 'A10AE', 4, 'Insulins and analogues for injection, long-acting', false, NULL, NULL),  -- Insulin, regular, human
  ('253182', 'A10AF', 4, 'Insulins and analogues for inhalation', false, NULL, NULL),  -- Insulin, regular, human
  ('7213', 'R01AX', 4, 'Other nasal preparations', false, NULL, NULL),  -- Ipratropium
  ('7213', 'R03AL', 4, 'Adrenergics in combination with anticholinergics incl. triple combinations with corticosteroids', false, NULL, NULL),  -- Ipratropium
  ('7213', 'R03BB', 4, 'Anticholinergics', true, NULL, NULL),  -- Ipratropium
  ('82122', 'J01MA', 4, 'Fluoroquinolones', true, NULL, NULL),  -- Levofloxacin
  ('82122', 'S01AE', 4, 'Fluoroquinolones', false, NULL, NULL),  -- Levofloxacin
  ('10582', 'H03AA', 4, 'Thyroid hormones', true, NULL, NULL),  -- Levothyroxine
  ('29046', 'C09AA', 4, 'ACE inhibitors, plain', true, NULL, NULL),  -- Lisinopril
  ('29046', 'C09BA', 4, 'ACE inhibitors and diuretics', false, NULL, NULL),  -- Lisinopril
  ('6468', 'A07DA', 4, 'Antipropulsives', true, NULL, NULL),  -- Loperamide
  ('28889', 'R01BA', 4, 'Sympathomimetics', false, NULL, NULL),  -- Loratadine
  ('28889', 'R06AX', 4, 'Other antihistamines for systemic use', true, NULL, NULL),  -- Loratadine
  ('52175', 'C09CA', 4, 'Angiotensin II receptor blockers (ARBs), plain', true, NULL, NULL),  -- Losartan
  ('52175', 'C09DA', 4, 'Angiotensin II receptor blockers (ARBs) and diuretics', false, NULL, NULL),  -- Losartan
  ('6693', 'M01AG', 4, 'Fenamates', true, NULL, NULL),  -- Mefenamic acid
  ('6809', 'A10BA', 4, 'Biguanides', true, NULL, NULL),  -- Metformin
  ('6809', 'A10BB', 4, 'Sulfonylureas', false, NULL, NULL),  -- Metformin
  ('6809', 'A10BD', 4, 'Combinations of oral blood glucose lowering drugs', false, NULL, NULL),  -- Metformin
  ('6918', 'C07AB', 4, 'Beta blocking agents, selective', true, NULL, NULL),  -- Metoprolol
  ('6918', 'C07BB', 4, 'Beta blocking agents, selective, and thiazides', false, NULL, NULL),  -- Metoprolol
  ('6918', 'C07FB', 4, 'Beta blocking agents and calcium channel blockers', false, NULL, NULL),  -- Metoprolol
  ('6922', 'A01AB', 4, 'Antiinfectives and antiseptics for local oral treatment', false, NULL, NULL),  -- Metronidazole
  ('6922', 'A02BD', 4, 'Combinations for eradication of Helicobacter pylori', false, NULL, NULL),  -- Metronidazole
  ('6922', 'D06BX', 4, 'Other chemotherapeutics', false, NULL, NULL),  -- Metronidazole
  ('6922', 'G01AF', 4, 'Imidazole derivatives', false, NULL, NULL),  -- Metronidazole
  ('6922', 'J01RA', 4, 'Combinations of antibacterials', false, NULL, NULL),  -- Metronidazole
  ('6922', 'J01XD', 4, 'Imidazole derivatives', true, NULL, NULL),  -- Metronidazole
  ('6922', 'P01AB', 4, 'Nitroimidazole derivatives', false, NULL, NULL),  -- Metronidazole
  ('88249', 'R03DC', 4, 'Leukotriene receptor antagonists', true, NULL, NULL),  -- Montelukast
  ('7258', 'G02CC', 4, 'Antiinflammatory products for vaginal administration', false, NULL, NULL),  -- Naproxen
  ('7258', 'M01AE', 4, 'Propionic acid derivatives', true, NULL, NULL),  -- Naproxen
  ('7258', 'M02AA', 4, 'Antiinflammatory preparations, non-steroids for topical use', false, NULL, NULL),  -- Naproxen
  ('7258', 'N02CC', 4, 'Selective serotonin (5HT1) agonists', false, NULL, NULL),  -- Naproxen
  ('7258', 'R01BA', 4, 'Sympathomimetics', false, NULL, NULL),  -- Naproxen
  ('7454', 'J01XE', 4, 'Nitrofuran derivatives', true, NULL, NULL),  -- Nitrofurantoin
  ('7646', 'A02BC', 4, 'Proton pump inhibitors', true, NULL, NULL),  -- Omeprazole
  ('7646', 'A02BD', 4, 'Combinations for eradication of Helicobacter pylori', false, NULL, NULL),  -- Omeprazole
  ('7646', 'B01AC', 4, 'Platelet aggregation inhibitors excl. heparin', false, NULL, NULL),  -- Omeprazole
  ('26225', 'A04AA', 4, 'Serotonin (5HT3) antagonists', true, NULL, NULL),  -- Ondansetron
  ('40790', 'A02BC', 4, 'Proton pump inhibitors', true, NULL, NULL),  -- Pantoprazole
  ('33738', 'A10BD', 4, 'Combinations of oral blood glucose lowering drugs', false, NULL, NULL),  -- Pioglitazone
  ('33738', 'A10BG', 4, 'Thiazolidinediones', true, NULL, NULL),  -- Pioglitazone
  ('8638', 'A01AC', 4, 'Corticosteroids for local oral treatment', false, NULL, NULL),  -- Prednisolone
  ('8638', 'A07EA', 4, 'Corticosteroids acting locally', false, NULL, NULL),  -- Prednisolone
  ('8638', 'C05AA', 4, 'Corticosteroids', false, NULL, NULL),  -- Prednisolone
  ('8638', 'D07AA', 4, 'Corticosteroids, weak (group I)', false, NULL, NULL),  -- Prednisolone
  ('8638', 'D07XA', 4, 'Corticosteroids, weak, other combinations', false, NULL, NULL),  -- Prednisolone
  ('8638', 'H02AB', 4, 'Glucocorticoids', true, NULL, NULL),  -- Prednisolone
  ('8638', 'R01AD', 4, 'Corticosteroids', false, NULL, NULL),  -- Prednisolone
  ('8638', 'S01BA', 4, 'Corticosteroids, plain', false, NULL, NULL),  -- Prednisolone
  ('8638', 'S01CA', 4, 'Corticosteroids and antiinfectives in combination', false, NULL, NULL),  -- Prednisolone
  ('8638', 'S01CB', 4, 'Corticosteroids/antiinfectives/mydriatics in combination', false, NULL, NULL),  -- Prednisolone
  ('8638', 'S02BA', 4, 'Corticosteroids', false, NULL, NULL),  -- Prednisolone
  ('8638', 'S03BA', 4, 'Corticosteroids', false, NULL, NULL),  -- Prednisolone
  ('187832', 'N02BF', 4, 'Gabapentinoids', true, NULL, NULL),  -- Pregabalin
  ('114979', 'A02BC', 4, 'Proton pump inhibitors', true, NULL, NULL),  -- Rabeprazole
  ('35296', 'C09AA', 4, 'ACE inhibitors, plain', true, NULL, NULL),  -- Ramipril
  ('35296', 'C09BB', 4, 'ACE inhibitors and calcium channel blockers', false, NULL, NULL),  -- Ramipril
  ('9143', 'A02BA', 4, 'H2-receptor antagonists', true, NULL, NULL),  -- Ranitidine
  ('301542', 'C10AA', 4, 'HMG CoA reductase inhibitors', true, NULL, NULL),  -- Rosuvastatin
  ('301542', 'C10BA', 4, 'Combinations of various lipid modifying agents', false, NULL, NULL),  -- Rosuvastatin
  ('36117', 'R03AC', 4, 'Selective beta-2-adrenoreceptor agonists', true, NULL, NULL),  -- Salmeterol
  ('36117', 'R03AK', 4, 'Adrenergics in combination with corticosteroids or other drugs, excl. anticholinergics', false, NULL, NULL),  -- Salmeterol
  ('36437', 'N06AB', 4, 'Selective serotonin reuptake inhibitors', true, NULL, NULL),  -- Sertraline
  ('36567', 'A10BH', 4, 'Dipeptidyl peptidase 4 (DPP-4) inhibitors', false, NULL, NULL),  -- Simvastatin
  ('36567', 'C10AA', 4, 'HMG CoA reductase inhibitors', true, NULL, NULL),  -- Simvastatin
  ('36567', 'C10BA', 4, 'Combinations of various lipid modifying agents', false, NULL, NULL),  -- Simvastatin
  ('593411', 'A10BD', 4, 'Combinations of oral blood glucose lowering drugs', false, NULL, NULL),  -- Sitagliptin
  ('593411', 'A10BH', 4, 'Dipeptidyl peptidase 4 (DPP-4) inhibitors', true, NULL, NULL),  -- Sitagliptin
  ('9997', 'C03DA', 4, 'Aldosterone antagonists', true, NULL, NULL),  -- Spironolactone
  ('9997', 'C03EA', 4, 'Low-ceiling diuretics and potassium-sparing agents', false, NULL, NULL),  -- Spironolactone
  ('9997', 'C03EB', 4, 'High-ceiling diuretics and potassium-sparing agents', false, NULL, NULL),  -- Spironolactone
  ('10180', 'J01EC', 4, 'Intermediate-acting sulfonamides', true, NULL, NULL),  -- Sulfamethoxazole
  ('10180', 'J01EE', 4, 'Combinations of sulfonamides and trimethoprim, incl. derivatives', false, NULL, NULL),  -- Sulfamethoxazole
  ('10831', 'J01EA', 4, 'Trimethoprim and derivatives', false, NULL, NULL),  -- Sulfamethoxazole / trimethoprim (co-trimoxazole)
  ('10831', 'J01EC', 4, 'Intermediate-acting sulfonamides', false, NULL, NULL),  -- Sulfamethoxazole / trimethoprim (co-trimoxazole)
  ('10831', 'J01EE', 4, 'Combinations of sulfonamides and trimethoprim, incl. derivatives', true, NULL, NULL),  -- Sulfamethoxazole / trimethoprim (co-trimoxazole)
  ('73494', 'C09CA', 4, 'Angiotensin II receptor blockers (ARBs), plain', true, NULL, NULL),  -- Telmisartan
  ('73494', 'C09DA', 4, 'Angiotensin II receptor blockers (ARBs) and diuretics', false, NULL, NULL),  -- Telmisartan
  ('73494', 'C09DB', 4, 'Angiotensin II receptor blockers (ARBs) and calcium channel blockers', false, NULL, NULL),  -- Telmisartan
  ('10438', 'R03DA', 4, 'Xanthines', true, NULL, NULL),  -- Theophylline
  ('10689', 'N02AJ', 4, 'Opioids in combination with non-opioid analgesics', false, NULL, NULL),  -- Tramadol
  ('10689', 'N02AX', 4, 'Other opioids', true, NULL, NULL),  -- Tramadol
  ('10829', 'J01EA', 4, 'Trimethoprim and derivatives', true, NULL, NULL),  -- Trimethoprim
  ('10829', 'J01EE', 4, 'Combinations of sulfonamides and trimethoprim, incl. derivatives', false, NULL, NULL),  -- Trimethoprim
  ('10829', 'S01AA', 4, 'Antibiotics', false, NULL, NULL),  -- Trimethoprim
  ('69749', 'C09CA', 4, 'Angiotensin II receptor blockers (ARBs), plain', true, NULL, NULL),  -- Valsartan
  ('69749', 'C09DA', 4, 'Angiotensin II receptor blockers (ARBs) and diuretics', false, NULL, NULL),  -- Valsartan
  ('69749', 'C09DB', 4, 'Angiotensin II receptor blockers (ARBs) and calcium channel blockers', false, NULL, NULL),  -- Valsartan
  ('69749', 'C09DX', 4, 'Angiotensin II receptor blockers (ARBs), other combinations', false, NULL, NULL),  -- Valsartan
  ('11289', 'B01AA', 4, 'Vitamin K antagonists', true, NULL, NULL),  -- Warfarin
  ('39954', 'A11EC', 4, 'Vitamin B-complex with minerals', false, NULL, NULL),  -- Zinc sulfate
  ('39954', 'A12CB', 4, 'Zinc', true, NULL, NULL),  -- Zinc sulfate
  ('39954', 'B03AE', 4, 'Iron in other combinations', false, NULL, NULL),  -- Zinc sulfate
  ('39954', 'B05BB', 4, 'Solutions affecting the electrolyte balance', false, NULL, NULL),  -- Zinc sulfate
  ('39954', 'B05XA', 4, 'Electrolyte solutions', false, NULL, NULL),  -- Zinc sulfate
  ('39954', 'S01GA', 4, 'Sympathomimetics used as decongestants', false, NULL, NULL),  -- Zinc sulfate
  ('161', 'N', 1, 'Nervous system', true, 'Nervous system', false),  -- Acetaminophen (paracetamol)
  ('161', 'R', 1, 'Respiratory system', false, 'Respiratory', false),  -- Acetaminophen (paracetamol)
  ('281', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Acyclovir
  ('281', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Acyclovir
  ('281', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Acyclovir
  ('435', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Albuterol (salbutamol)
  ('704', 'N', 1, 'Nervous system', true, 'Nervous system', false),  -- Amitriptyline
  ('17767', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Amlodipine
  ('723', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Amoxicillin
  ('723', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Amoxicillin
  ('733', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Ampicillin
  ('733', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Ampicillin
  ('18343', 'P', 1, 'Antiparasitic products, insecticides and repellents', true, 'Antiparasitic', false),  -- Artemether
  ('18346', 'P', 1, 'Antiparasitic products, insecticides and repellents', true, 'Antiparasitic', false),  -- Artesunate
  ('1191', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Aspirin
  ('1191', 'B', 1, 'Blood and blood forming organs', true, 'Blood / clotting', false),  -- Aspirin
  ('1191', 'C', 1, 'Cardiovascular system', false, 'Cardiovascular', false),  -- Aspirin
  ('1191', 'M', 1, 'Musculo-skeletal system', false, 'Musculoskeletal', false),  -- Aspirin
  ('1191', 'N', 1, 'Nervous system', false, 'Nervous system', false),  -- Aspirin
  ('1191', 'R', 1, 'Respiratory system', false, 'Respiratory', false),  -- Aspirin
  ('1202', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Atenolol
  ('83367', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Atorvastatin
  ('18631', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Azithromycin
  ('18631', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Azithromycin
  ('1514', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Betamethasone
  ('1514', 'C', 1, 'Cardiovascular system', false, 'Cardiovascular', false),  -- Betamethasone
  ('1514', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Betamethasone
  ('1514', 'H', 1, 'Systemic hormonal preparations, excl. sex hormones and insulins', true, 'Hormonal', false),  -- Betamethasone
  ('1514', 'R', 1, 'Respiratory system', false, 'Respiratory', false),  -- Betamethasone
  ('1514', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Betamethasone
  ('19484', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Bisoprolol
  ('19831', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Budesonide
  ('19831', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Budesonide
  ('19831', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Budesonide
  ('1897', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Calcium carbonate
  ('1897', 'B', 1, 'Blood and blood forming organs', false, 'Blood / clotting', false),  -- Calcium carbonate
  ('20352', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Carvedilol
  ('25033', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Cefixime
  ('2193', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Ceftriaxone
  ('2194', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Cefuroxime
  ('2194', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Cefuroxime
  ('2231', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Cephalexin
  ('2239', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Cephradine
  ('20610', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Cetirizine
  ('20610', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Cetirizine
  ('2393', 'P', 1, 'Antiparasitic products, insecticides and repellents', true, 'Antiparasitic', false),  -- Chloroquine
  ('2400', 'N', 1, 'Nervous system', false, 'Nervous system', false),  -- Chlorpheniramine
  ('2400', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Chlorpheniramine
  ('2418', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Cholecalciferol (vitamin D3)
  ('2418', 'B', 1, 'Blood and blood forming organs', false, 'Blood / clotting', false),  -- Cholecalciferol (vitamin D3)
  ('2418', 'M', 1, 'Musculo-skeletal system', false, 'Musculoskeletal', false),  -- Cholecalciferol (vitamin D3)
  ('2418', 'V', 1, 'Various', false, 'Other', false),  -- Cholecalciferol (vitamin D3)
  ('2551', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Ciprofloxacin
  ('2551', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Ciprofloxacin
  ('21212', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Clarithromycin
  ('21212', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Clarithromycin
  ('48203', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Clavulanate
  ('32968', 'B', 1, 'Blood and blood forming organs', true, 'Blood / clotting', false),  -- Clopidogrel
  ('3264', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Dexamethasone
  ('3264', 'C', 1, 'Cardiovascular system', false, 'Cardiovascular', false),  -- Dexamethasone
  ('3264', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Dexamethasone
  ('3264', 'H', 1, 'Systemic hormonal preparations, excl. sex hormones and insulins', true, 'Hormonal', false),  -- Dexamethasone
  ('3264', 'R', 1, 'Respiratory system', false, 'Respiratory', false),  -- Dexamethasone
  ('3264', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Dexamethasone
  ('3322', 'N', 1, 'Nervous system', true, 'Nervous system', false),  -- Diazepam
  ('3355', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Diclofenac
  ('3355', 'M', 1, 'Musculo-skeletal system', true, 'Musculoskeletal', false),  -- Diclofenac
  ('3355', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Diclofenac
  ('3498', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Diphenhydramine
  ('3498', 'M', 1, 'Musculo-skeletal system', false, 'Musculoskeletal', false),  -- Diphenhydramine
  ('3498', 'N', 1, 'Nervous system', false, 'Nervous system', false),  -- Diphenhydramine
  ('3498', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Diphenhydramine
  ('3626', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Domperidone
  ('3626', 'N', 1, 'Nervous system', false, 'Nervous system', false),  -- Domperidone
  ('3640', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Doxycycline
  ('3640', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Doxycycline
  ('3827', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Enalapril
  ('283742', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Esomeprazole
  ('283742', 'M', 1, 'Musculo-skeletal system', false, 'Musculoskeletal', false),  -- Esomeprazole
  ('24947', 'B', 1, 'Blood and blood forming organs', true, 'Blood / clotting', false),  -- Ferrous sulfate
  ('87636', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Fexofenadine
  ('4450', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Fluconazole
  ('4450', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Fluconazole
  ('4493', 'N', 1, 'Nervous system', true, 'Nervous system', false),  -- Fluoxetine
  ('4511', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Folic acid
  ('4511', 'B', 1, 'Blood and blood forming organs', true, 'Blood / clotting', false),  -- Folic acid
  ('4511', 'V', 1, 'Various', false, 'Other', false),  -- Folic acid
  ('4603', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Furosemide
  ('25480', 'N', 1, 'Nervous system', true, 'Nervous system', false),  -- Gabapentin
  ('1596450', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Gentamicin
  ('1596450', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Gentamicin
  ('1596450', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Gentamicin
  ('4816', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Gliclazide
  ('25789', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Glimepiride
  ('4815', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Glyburide (glibenclamide)
  ('5487', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Hydrochlorothiazide
  ('5492', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Hydrocortisone
  ('5492', 'C', 1, 'Cardiovascular system', false, 'Cardiovascular', false),  -- Hydrocortisone
  ('5492', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Hydrocortisone
  ('5492', 'G', 1, 'Genito-urinary system and sex hormones', false, 'Genito-urinary', true),  -- Hydrocortisone
  ('5492', 'H', 1, 'Systemic hormonal preparations, excl. sex hormones and insulins', true, 'Hormonal', false),  -- Hydrocortisone
  ('5492', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Hydrocortisone
  ('5521', 'P', 1, 'Antiparasitic products, insecticides and repellents', true, 'Antiparasitic', false),  -- Hydroxychloroquine
  ('5640', 'C', 1, 'Cardiovascular system', false, 'Cardiovascular', false),  -- Ibuprofen
  ('5640', 'G', 1, 'Genito-urinary system and sex hormones', false, 'Genito-urinary', true),  -- Ibuprofen
  ('5640', 'M', 1, 'Musculo-skeletal system', true, 'Musculoskeletal', false),  -- Ibuprofen
  ('5640', 'N', 1, 'Nervous system', false, 'Nervous system', false),  -- Ibuprofen
  ('5640', 'R', 1, 'Respiratory system', false, 'Respiratory', false),  -- Ibuprofen
  ('274783', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Insulin glargine
  ('253182', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Insulin, regular, human
  ('7213', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Ipratropium
  ('82122', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Levofloxacin
  ('82122', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Levofloxacin
  ('10582', 'H', 1, 'Systemic hormonal preparations, excl. sex hormones and insulins', true, 'Hormonal', false),  -- Levothyroxine
  ('29046', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Lisinopril
  ('6468', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Loperamide
  ('28889', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Loratadine
  ('52175', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Losartan
  ('6693', 'M', 1, 'Musculo-skeletal system', true, 'Musculoskeletal', false),  -- Mefenamic acid
  ('6809', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Metformin
  ('6918', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Metoprolol
  ('6922', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Metronidazole
  ('6922', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Metronidazole
  ('6922', 'G', 1, 'Genito-urinary system and sex hormones', false, 'Genito-urinary', true),  -- Metronidazole
  ('6922', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Metronidazole
  ('6922', 'P', 1, 'Antiparasitic products, insecticides and repellents', false, 'Antiparasitic', false),  -- Metronidazole
  ('88249', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Montelukast
  ('7258', 'G', 1, 'Genito-urinary system and sex hormones', false, 'Genito-urinary', true),  -- Naproxen
  ('7258', 'M', 1, 'Musculo-skeletal system', true, 'Musculoskeletal', false),  -- Naproxen
  ('7258', 'N', 1, 'Nervous system', false, 'Nervous system', false),  -- Naproxen
  ('7258', 'R', 1, 'Respiratory system', false, 'Respiratory', false),  -- Naproxen
  ('7454', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Nitrofurantoin
  ('7646', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Omeprazole
  ('7646', 'B', 1, 'Blood and blood forming organs', false, 'Blood / clotting', false),  -- Omeprazole
  ('26225', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Ondansetron
  ('40790', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Pantoprazole
  ('33738', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Pioglitazone
  ('8638', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Prednisolone
  ('8638', 'C', 1, 'Cardiovascular system', false, 'Cardiovascular', false),  -- Prednisolone
  ('8638', 'D', 1, 'Dermatologicals', false, 'Skin', false),  -- Prednisolone
  ('8638', 'H', 1, 'Systemic hormonal preparations, excl. sex hormones and insulins', true, 'Hormonal', false),  -- Prednisolone
  ('8638', 'R', 1, 'Respiratory system', false, 'Respiratory', false),  -- Prednisolone
  ('8638', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Prednisolone
  ('187832', 'N', 1, 'Nervous system', true, 'Nervous system', false),  -- Pregabalin
  ('114979', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Rabeprazole
  ('35296', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Ramipril
  ('9143', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Ranitidine
  ('301542', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Rosuvastatin
  ('36117', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Salmeterol
  ('36437', 'N', 1, 'Nervous system', true, 'Nervous system', false),  -- Sertraline
  ('36567', 'A', 1, 'Alimentary tract and metabolism', false, 'Gastro / metabolic', false),  -- Simvastatin
  ('36567', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Simvastatin
  ('593411', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Sitagliptin
  ('9997', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Spironolactone
  ('10180', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Sulfamethoxazole
  ('10831', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Sulfamethoxazole / trimethoprim (co-trimoxazole)
  ('73494', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Telmisartan
  ('10438', 'R', 1, 'Respiratory system', true, 'Respiratory', false),  -- Theophylline
  ('10689', 'N', 1, 'Nervous system', true, 'Nervous system', false),  -- Tramadol
  ('10829', 'J', 1, 'Antiinfectives for systemic use', true, 'Anti-infective', false),  -- Trimethoprim
  ('10829', 'S', 1, 'Sensory organs', false, 'Sensory', false),  -- Trimethoprim
  ('69749', 'C', 1, 'Cardiovascular system', true, 'Cardiovascular', false),  -- Valsartan
  ('11289', 'B', 1, 'Blood and blood forming organs', true, 'Blood / clotting', false),  -- Warfarin
  ('39954', 'A', 1, 'Alimentary tract and metabolism', true, 'Gastro / metabolic', false),  -- Zinc sulfate
  ('39954', 'B', 1, 'Blood and blood forming organs', false, 'Blood / clotting', false),  -- Zinc sulfate
  ('39954', 'S', 1, 'Sensory organs', false, 'Sensory', false)  -- Zinc sulfate
ON CONFLICT (rxcui, atc_code) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (6) SEED formulary_ingredients — every urn:wumi:formulary product → its ingredient RXCUI(s).
--     COMBINATION products yield ≥2 rows, which is what lets …0104 check every ingredient of a
--     dispensed combination (RESEARCH Pitfall 1): COAMOX-625 → amoxicillin + clavulanate;
--     COTRIM-960 → sulfamethoxazole + trimethoprim.
-- ════════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.formulary_ingredients (formulary_code, ingredient_rxcui) VALUES
  ('PARA-500', '161'),
  ('PARA-650', '161'),
  ('AMOX-250', '723'),
  ('METF-500', '6809'),
  ('METF-850', '6809'),
  ('AMLO-5', '17767'),
  ('AMLO-10', '17767'),
  ('OMEP-20', '7646'),
  ('IBUP-400', '5640'),
  ('DICLO-50', '3355'),
  ('ASP-75', '1191'),
  ('MEFA-500', '6693'),
  ('COAMOX-625', '723'),
  ('COAMOX-625', '48203'),
  ('AZITH-500', '18631'),
  ('CIPRO-500', '2551'),
  ('CEFIX-400', '25033'),
  ('CEPHRA-500', '2239'),
  ('METRO-400', '6922'),
  ('COTRIM-960', '10180'),
  ('COTRIM-960', '10829'),
  ('GLIM-2', '25789'),
  ('GLICL-80', '4816'),
  ('LOSA-50', '52175'),
  ('ATEN-50', '1202'),
  ('BISO-5', '19484'),
  ('HCTZ-25', '5487'),
  ('FURO-40', '4603'),
  ('ATOR-20', '83367'),
  ('ROSU-10', '301542'),
  ('ESOM-40', '283742'),
  ('PANT-40', '40790'),
  ('SALB-INH', '435'),
  ('MONT-10', '88249'),
  ('CETI-10', '20610'),
  ('PRED-5', '8638'),
  ('LEVO-100', '10582'),
  ('FOLIC-5', '4511'),
  ('FESO-200', '24947'),
  ('ZINC-20', '39954')
ON CONFLICT (formulary_code, ingredient_rxcui) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (7) SEED drug_interactions — THE curated set.
--     Every row's `source` is an exact, re-checkable locator. Every `severity` is OURS, re-derived
--     from mechanism + consequence (D6-41) — never imported from a source's own tier label.
--     `management` is the D6-45 action line: what the pharmacist should DO, given they cannot
--     change the script themselves.
-- ════════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.drug_interactions
  (ingredient_a_rxcui, ingredient_b_rxcui, atc_class_a, atc_class_b,
   severity, mechanism, management, source) VALUES
  ('11289', '1191', NULL, NULL,
   'major',
   'Additive bleeding risk: warfarin depresses vitamin-K-dependent clotting factors while the co-drug independently impairs haemostasis.',
   'Dispensable only with the prescriber''s awareness. Confirm the combination is intended, counsel on bleeding signs (gum/nose bleeding, black stool, bruising), and confirm an INR check is scheduled.',
   'FDA-approved labeling for warfarin sodium, 7.3 Drugs that Increase Bleeding Risk (Table 3). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '32968', NULL, NULL,
   'major',
   'Additive bleeding risk: warfarin depresses vitamin-K-dependent clotting factors while clopidogrel independently blocks platelet aggregation. Two different limbs of haemostasis are impaired at once.',
   'Dispensable only with the prescriber''s awareness -- this combination is sometimes deliberate. Confirm it is intended, counsel on bleeding signs (gum/nose bleeding, black stool, bruising), and confirm an INR check is scheduled.',
   'INDEPENDENTLY CORROBORATED BY BOTH LABELS. FDA-approved labeling for warfarin sodium, 7.3 Drugs that Increase Bleeding Risk (Table 3), DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; AND FDA-approved labeling for clopidogrel bisulfate, 7.4-7.6, DailyMed SPL setid db1161c9-6efd-4361-a766-6a37c241ccee. Sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '3355', NULL, NULL,
   'major',
   'Additive bleeding risk: warfarin depresses vitamin-K-dependent clotting factors while the co-drug independently impairs haemostasis. NSAIDs additionally cause direct gastric mucosal injury and inhibit platelet function, so the bleed risk is more than additive.',
   'Dispensable only with the prescriber''s awareness. Confirm the combination is intended, counsel on bleeding signs (gum/nose bleeding, black stool, bruising), and confirm an INR check is scheduled.',
   'FDA-approved labeling for warfarin sodium, 7.3 Drugs that Increase Bleeding Risk (Table 3). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '5640', NULL, NULL,
   'major',
   'Additive bleeding risk: warfarin depresses vitamin-K-dependent clotting factors while the co-drug independently impairs haemostasis. NSAIDs additionally cause direct gastric mucosal injury and inhibit platelet function, so the bleed risk is more than additive.',
   'Dispensable only with the prescriber''s awareness. Confirm the combination is intended, counsel on bleeding signs (gum/nose bleeding, black stool, bruising), and confirm an INR check is scheduled.',
   'FDA-approved labeling for warfarin sodium, 7.3 Drugs that Increase Bleeding Risk (Table 3). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '6693', NULL, NULL,
   'major',
   'Additive bleeding risk: warfarin depresses vitamin-K-dependent clotting factors while the co-drug independently impairs haemostasis. NSAIDs additionally cause direct gastric mucosal injury and inhibit platelet function, so the bleed risk is more than additive.',
   'Dispensable only with the prescriber''s awareness. Confirm the combination is intended, counsel on bleeding signs (gum/nose bleeding, black stool, bruising), and confirm an INR check is scheduled.',
   'FDA-approved labeling for warfarin sodium, 7.3 Drugs that Increase Bleeding Risk (Table 3). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '7258', NULL, NULL,
   'major',
   'Additive bleeding risk: warfarin depresses vitamin-K-dependent clotting factors while the co-drug independently impairs haemostasis. NSAIDs additionally cause direct gastric mucosal injury and inhibit platelet function, so the bleed risk is more than additive.',
   'Dispensable only with the prescriber''s awareness. Confirm the combination is intended, counsel on bleeding signs (gum/nose bleeding, black stool, bruising), and confirm an INR check is scheduled.',
   'FDA-approved labeling for warfarin sodium, 7.3 Drugs that Increase Bleeding Risk (Table 3). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '4493', NULL, NULL,
   'major',
   'Additive bleeding risk: warfarin depresses vitamin-K-dependent clotting factors while the co-drug independently impairs haemostasis. SSRIs deplete platelet serotonin, impairing platelet aggregation.',
   'Dispensable only with the prescriber''s awareness. Confirm the combination is intended, counsel on bleeding signs (gum/nose bleeding, black stool, bruising), and confirm an INR check is scheduled.',
   'FDA-approved labeling for warfarin sodium, 7.3 Drugs that Increase Bleeding Risk (Table 3). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '36437', NULL, NULL,
   'major',
   'Additive bleeding risk: warfarin depresses vitamin-K-dependent clotting factors while the co-drug independently impairs haemostasis. SSRIs deplete platelet serotonin, impairing platelet aggregation.',
   'Dispensable only with the prescriber''s awareness. Confirm the combination is intended, counsel on bleeding signs (gum/nose bleeding, black stool, bruising), and confirm an INR check is scheduled.',
   'FDA-approved labeling for warfarin sodium, 7.3 Drugs that Increase Bleeding Risk (Table 3). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '10831', NULL, NULL,
   'major',
   'The co-drug inhibits CYP2C9, reducing warfarin clearance and raising INR toward bleeding. Antibacterials additionally suppress gut flora that synthesise vitamin K, compounding the effect.',
   'Dispensable, but confirm the prescriber intends the combination and that an INR check is booked within roughly 3-5 days of starting; counsel on bleeding signs.',
   'FDA-approved labeling for warfarin sodium, 7.1 Drugs that Alter Warfarin Metabolism (Table 2: CYP450). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '10180', NULL, NULL,
   'major',
   'The co-drug inhibits CYP2C9, reducing warfarin clearance and raising INR toward bleeding. Antibacterials additionally suppress gut flora that synthesise vitamin K, compounding the effect.',
   'Dispensable, but confirm the prescriber intends the combination and that an INR check is booked within roughly 3-5 days of starting; counsel on bleeding signs.',
   'FDA-approved labeling for warfarin sodium, 7.1 Drugs that Alter Warfarin Metabolism (Table 2: CYP450). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '4450', NULL, NULL,
   'major',
   'The co-drug inhibits CYP2C9 and CYP3A4, reducing warfarin clearance and raising INR toward bleeding. Antibacterials additionally suppress gut flora that synthesise vitamin K, compounding the effect.',
   'Dispensable, but confirm the prescriber intends the combination and that an INR check is booked within roughly 3-5 days of starting; counsel on bleeding signs.',
   'FDA-approved labeling for warfarin sodium, 7.1 Drugs that Alter Warfarin Metabolism (Table 2: CYP450). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '6922', NULL, NULL,
   'major',
   'The co-drug inhibits CYP2C9, reducing warfarin clearance and raising INR toward bleeding. Antibacterials additionally suppress gut flora that synthesise vitamin K, compounding the effect.',
   'Dispensable, but confirm the prescriber intends the combination and that an INR check is booked within roughly 3-5 days of starting; counsel on bleeding signs.',
   'FDA-approved labeling for warfarin sodium, 7.1 Drugs that Alter Warfarin Metabolism (Table 2: CYP450). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '2551', NULL, NULL,
   'major',
   'The co-drug inhibits CYP1A2, reducing warfarin clearance and raising INR toward bleeding. Antibacterials additionally suppress gut flora that synthesise vitamin K, compounding the effect.',
   'Dispensable, but confirm the prescriber intends the combination and that an INR check is booked within roughly 3-5 days of starting; counsel on bleeding signs.',
   'FDA-approved labeling for warfarin sodium, 7.1 Drugs that Alter Warfarin Metabolism (Table 2: CYP450). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('11289', '21212', NULL, NULL,
   'major',
   'The co-drug inhibits CYP3A4, reducing warfarin clearance and raising INR toward bleeding. Antibacterials additionally suppress gut flora that synthesise vitamin K, compounding the effect.',
   'Dispensable, but confirm the prescriber intends the combination and that an INR check is booked within roughly 3-5 days of starting; counsel on bleeding signs.',
   'FDA-approved labeling for warfarin sodium, 7.1 Drugs that Alter Warfarin Metabolism (Table 2: CYP450). DailyMed SPL setid 558b7a0d-5490-4c1b-802e-3ab3f1efe760; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('36567', '21212', NULL, NULL,
   'contraindicated',
   'Simvastatin is a CYP3A4 substrate with a narrow safety margin; clarithromycin is a STRONG CYP3A4 inhibitor. Co-administration raises simvastatin exposure several-fold, and the consequence is rhabdomyolysis -- muscle breakdown causing acute kidney injury and death. This is the DANGER limb (D6-41): the harm is life-threatening and is not made safe by monitoring, which is why the label makes it an outright contraindication rather than a dose cap.',
   'Do NOT dispense together. Suspend simvastatin for the duration of the clarithromycin course (the label''s own instruction), or ask the prescriber for azithromycin -- a macrolide that is NOT a CYP3A4 inhibitor -- or for a non-CYP3A4 statin such as rosuvastatin.',
   'FDA-approved labeling for simvastatin, 4 CONTRAINDICATIONS + 7.1 Myopathy/Rhabdomyolysis. DailyMed SPL setid 5257271e-5c07-4996-e063-6394a90a4424; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('36567', '4450', NULL, NULL,
   'major',
   'Fluconazole inhibits CYP3A4, raising simvastatin exposure and myopathy risk. Deliberately tiered MAJOR, not contraindicated: the simvastatin label confines the contraindication to STRONG CYP3A4 inhibitors and its azole examples are itraconazole, ketoconazole, posaconazole and voriconazole -- fluconazole is NOT among them (it is a moderate inhibitor). Tiering this contraindicated would be importing a class label past what the source supports (D6-41).',
   'Dispensable with the prescriber''s awareness for a short antifungal course. Counsel on muscle pain, tenderness or weakness and dark urine; advise stopping simvastatin and contacting the prescriber if they occur.',
   'FDA-approved labeling for simvastatin, 4 CONTRAINDICATIONS + 7.1 Myopathy/Rhabdomyolysis. DailyMed SPL setid 5257271e-5c07-4996-e063-6394a90a4424; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('83367', '21212', NULL, NULL,
   'major',
   'Atorvastatin is a CYP3A4 substrate; clarithromycin inhibits CYP3A4 and raises atorvastatin exposure and myopathy risk. Deliberately tiered MAJOR, not contraindicated: unlike simvastatin, the atorvastatin label sets a DOSE CAP rather than a prohibition, which presupposes the combination may proceed.',
   'Dispensable only if the atorvastatin dose is 20 mg or less -- the label''s explicit cap. If the script exceeds 20 mg, contact the prescriber before dispensing. Counsel on muscle pain and dark urine.',
   'FDA-approved labeling for atorvastatin calcium, 7.1 Drug Interactions (Table 2). DailyMed SPL setid 56a9e58f-567e-30cc-e063-6294a90a290f; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('32968', '7646', NULL, NULL,
   'major',
   'Clopidogrel is a prodrug requiring CYP2C19 activation. Omeprazole inhibits CYP2C19, cutting the active metabolite and measurably reducing platelet inhibition -- i.e. it blunts the protection the clopidogrel was prescribed for.',
   'The label says avoid. Pantoprazole is the actionable alternative -- the same label states pantoprazole had less effect on clopidogrel''s antiplatelet activity. Contact the prescriber to switch the PPI; do not simply omit the PPI.',
   'FDA-approved labeling for clopidogrel bisulfate, 5.1 CYP2C19 Inhibitors + 7.1 Drug Interactions. DailyMed SPL setid db1161c9-6efd-4361-a766-6a37c241ccee; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('32968', '283742', NULL, NULL,
   'major',
   'Clopidogrel is a prodrug requiring CYP2C19 activation. Esomeprazole inhibits CYP2C19, cutting the active metabolite and measurably reducing platelet inhibition -- i.e. it blunts the protection the clopidogrel was prescribed for.',
   'The label says avoid. Pantoprazole is the actionable alternative -- the same label states pantoprazole had less effect on clopidogrel''s antiplatelet activity. Contact the prescriber to switch the PPI; do not simply omit the PPI.',
   'FDA-approved labeling for clopidogrel bisulfate, 5.1 CYP2C19 Inhibitors + 7.1 Drug Interactions. DailyMed SPL setid db1161c9-6efd-4361-a766-6a37c241ccee; sections extracted and verified 2026-07-17. Cited, not copied.'),
  -- (warfarin x clopidogrel is seeded ONCE, above, at ('11289','32968'). It was originally
  --  authored twice -- once from each drug's own label -- and the uq_drug_interactions_ingredient_pair
  --  index silently swallowed the second via ON CONFLICT DO NOTHING. Caught by COUNTING the seeded
  --  rows against the generator's own claim (67 vs 66 -- M-014). Removed deliberately rather than
  --  left to the index; the surviving row's `source` now cites BOTH labels, which is the useful
  --  part: the pair is independently corroborated. Storing one row is correct -- ...0104 is what
  --  fires in both orientations.)
  ('32968', '1191', NULL, NULL,
   'moderate',
   'Additive antiplatelet effect and increased bleeding risk. Deliberately tiered MODERATE, not major: dual antiplatelet therapy (clopidogrel + low-dose aspirin) is STANDARD OF CARE after stenting or acute coronary syndrome, so this combination is usually intentional. Gating it would train click-through on the most frequent pairing in a cardiology-heavy formulary.',
   'Normally intentional -- dispense. Counsel on bleeding signs and on taking it with food.',
   'FDA-approved labeling for clopidogrel bisulfate, 7.4-7.6 (NSAIDs / warfarin / SSRIs-SNRIs). DailyMed SPL setid db1161c9-6efd-4361-a766-6a37c241ccee; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('10438', '2551', NULL, NULL,
   'major',
   'Ciprofloxacin inhibits CYP1A2, the main route of theophylline clearance; the label quantifies roughly a 40% rise in serum theophylline. Theophylline has a narrow therapeutic index and its toxicity is seizures and arrhythmia.',
   'Contact the prescriber before dispensing -- a theophylline dose reduction or a different antibiotic is usually needed. Counsel on nausea, tremor, palpitations and insomnia as early toxicity signs.',
   'FDA-approved labeling for theophylline, Drug Interactions, Table II (drugs that DO interact). DailyMed SPL setid 25eabefa-518b-4030-9b72-01ac8b3deba9; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('10438', '21212', NULL, NULL,
   'major',
   'Clarithromycin reduces theophylline clearance; the label quantifies roughly a 25% rise in serum theophylline, which has a narrow therapeutic index (toxicity = seizures, arrhythmia). Note azithromycin is deliberately NOT flagged: the same label lists it among drugs documented NOT to interact.',
   'Contact the prescriber before dispensing. Azithromycin is the label-supported alternative macrolide. Counsel on nausea, tremor and palpitations.',
   'FDA-approved labeling for theophylline, Drug Interactions, Table II (drugs that DO interact). DailyMed SPL setid 25eabefa-518b-4030-9b72-01ac8b3deba9; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'C09AA', 'C09CA',
   'major',
   'Dual blockade of the renin-angiotensin system. The label reports increased hypotension, hyperkalemia and changes in renal function including ACUTE RENAL FAILURE versus monotherapy (VA NEPHRON-D was stopped early for exactly this).',
   'Contact the prescriber before dispensing -- combined ACE-inhibitor + ARB is rarely intended and is usually a duplication across two prescribers. If deliberate, confirm potassium and creatinine monitoring is booked.',
   'FDA-approved labeling for lisinopril, 7.4 Dual Blockade of the Renin-Angiotensin System (RAS). DailyMed SPL setid 560513ef-4d2c-8ca0-e063-6394a90a674a; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'C09AA', 'C03DA',
   'major',
   'Both raise serum potassium: the ACE inhibitor reduces aldosterone, and spironolactone blocks the aldosterone receptor directly. The consequence is hyperkalemia, which is asymptomatic until it causes a fatal arrhythmia -- which is what makes it dangerous rather than merely undesirable.',
   'Frequently intentional in heart failure -- dispense, but confirm a potassium check is booked within roughly one week. Counsel to avoid potassium-containing salt substitutes.',
   'FDA-approved labeling for lisinopril, 7.1 Diuretics / potassium-sparing agents + 5.5 Hyperkalemia. DailyMed SPL setid 560513ef-4d2c-8ca0-e063-6394a90a674a; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'C09CA', 'C03DA',
   'major',
   'Both raise serum potassium: the ARB reduces aldosterone, and spironolactone blocks the aldosterone receptor directly. The consequence is hyperkalemia, which is asymptomatic until it causes a fatal arrhythmia -- which is what makes it dangerous rather than merely undesirable.',
   'Frequently intentional in heart failure -- dispense, but confirm a potassium check is booked within roughly one week. Counsel to avoid potassium-containing salt substitutes.',
   'FDA-approved labeling for spironolactone, 7.1 Agents Increasing Serum Potassium. DailyMed SPL setid 56050192-c499-64bd-e063-6294a90acbeb; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'M01AB', 'C09AA',
   'moderate',
   'NSAIDs inhibit renal prostaglandins, blunting the ACE inhibitor''s antihypertensive effect and impairing the kidney''s ability to defend glomerular filtration. Risk rises sharply if a diuretic is also on board (the ''triple whammy'').',
   'Dispensable for short courses in a well-hydrated patient. Counsel to keep the course short, stay hydrated, and stop if unwell or dehydrated. Prefer paracetamol for simple analgesia.',
   'FDA-approved labeling for lisinopril, 7.3 Non-Steroidal Anti-Inflammatory Agents. DailyMed SPL setid 560513ef-4d2c-8ca0-e063-6394a90a674a; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'M01AB', 'C09CA',
   'moderate',
   'NSAIDs inhibit renal prostaglandins, blunting the ARB''s antihypertensive effect and impairing the kidney''s ability to defend glomerular filtration. Risk rises sharply if a diuretic is also on board (the ''triple whammy'').',
   'Dispensable for short courses in a well-hydrated patient. Counsel to keep the course short, stay hydrated, and stop if unwell or dehydrated. Prefer paracetamol for simple analgesia.',
   'FDA-approved labeling for lisinopril, 7.3 Non-Steroidal Anti-Inflammatory Agents. DailyMed SPL setid 560513ef-4d2c-8ca0-e063-6394a90a674a; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'M01AB', 'C03DA',
   'moderate',
   'NSAIDs raise serum potassium and blunt spironolactone''s diuretic and antihypertensive effect; combined with an aldosterone antagonist this compounds hyperkalemia risk.',
   'Dispensable for a short course. Counsel to avoid prolonged use and to keep the potassium check that is due.',
   'FDA-approved labeling for spironolactone, 7.1 Agents Increasing Serum Potassium. DailyMed SPL setid 56050192-c499-64bd-e063-6294a90acbeb; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'M01AE', 'C09AA',
   'moderate',
   'NSAIDs inhibit renal prostaglandins, blunting the ACE inhibitor''s antihypertensive effect and impairing the kidney''s ability to defend glomerular filtration. Risk rises sharply if a diuretic is also on board (the ''triple whammy'').',
   'Dispensable for short courses in a well-hydrated patient. Counsel to keep the course short, stay hydrated, and stop if unwell or dehydrated. Prefer paracetamol for simple analgesia.',
   'FDA-approved labeling for lisinopril, 7.3 Non-Steroidal Anti-Inflammatory Agents. DailyMed SPL setid 560513ef-4d2c-8ca0-e063-6394a90a674a; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'M01AE', 'C09CA',
   'moderate',
   'NSAIDs inhibit renal prostaglandins, blunting the ARB''s antihypertensive effect and impairing the kidney''s ability to defend glomerular filtration. Risk rises sharply if a diuretic is also on board (the ''triple whammy'').',
   'Dispensable for short courses in a well-hydrated patient. Counsel to keep the course short, stay hydrated, and stop if unwell or dehydrated. Prefer paracetamol for simple analgesia.',
   'FDA-approved labeling for lisinopril, 7.3 Non-Steroidal Anti-Inflammatory Agents. DailyMed SPL setid 560513ef-4d2c-8ca0-e063-6394a90a674a; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'M01AE', 'C03DA',
   'moderate',
   'NSAIDs raise serum potassium and blunt spironolactone''s diuretic and antihypertensive effect; combined with an aldosterone antagonist this compounds hyperkalemia risk.',
   'Dispensable for a short course. Counsel to avoid prolonged use and to keep the potassium check that is due.',
   'FDA-approved labeling for spironolactone, 7.1 Agents Increasing Serum Potassium. DailyMed SPL setid 56050192-c499-64bd-e063-6294a90acbeb; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'M01AG', 'C09AA',
   'moderate',
   'NSAIDs inhibit renal prostaglandins, blunting the ACE inhibitor''s antihypertensive effect and impairing the kidney''s ability to defend glomerular filtration. Risk rises sharply if a diuretic is also on board (the ''triple whammy'').',
   'Dispensable for short courses in a well-hydrated patient. Counsel to keep the course short, stay hydrated, and stop if unwell or dehydrated. Prefer paracetamol for simple analgesia.',
   'FDA-approved labeling for lisinopril, 7.3 Non-Steroidal Anti-Inflammatory Agents. DailyMed SPL setid 560513ef-4d2c-8ca0-e063-6394a90a674a; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'M01AG', 'C09CA',
   'moderate',
   'NSAIDs inhibit renal prostaglandins, blunting the ARB''s antihypertensive effect and impairing the kidney''s ability to defend glomerular filtration. Risk rises sharply if a diuretic is also on board (the ''triple whammy'').',
   'Dispensable for short courses in a well-hydrated patient. Counsel to keep the course short, stay hydrated, and stop if unwell or dehydrated. Prefer paracetamol for simple analgesia.',
   'FDA-approved labeling for lisinopril, 7.3 Non-Steroidal Anti-Inflammatory Agents. DailyMed SPL setid 560513ef-4d2c-8ca0-e063-6394a90a674a; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'M01AG', 'C03DA',
   'moderate',
   'NSAIDs raise serum potassium and blunt spironolactone''s diuretic and antihypertensive effect; combined with an aldosterone antagonist this compounds hyperkalemia risk.',
   'Dispensable for a short course. Counsel to avoid prolonged use and to keep the potassium check that is due.',
   'FDA-approved labeling for spironolactone, 7.1 Agents Increasing Serum Potassium. DailyMed SPL setid 56050192-c499-64bd-e063-6294a90acbeb; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('9997', '10831', NULL, NULL,
   'major',
   'Trimethoprim (the co-formulated half of co-trimoxazole) blocks the epithelial sodium channel in the distal nephron -- pharmacologically an amiloride-like effect -- adding to spironolactone''s aldosterone blockade. Hyperkalemia here is well documented and can be fatal in older patients.',
   'Contact the prescriber before dispensing in an older patient or anyone with reduced renal function; a different antibiotic is usually available. If dispensed, confirm a potassium check within a few days.',
   'FDA-approved labeling for spironolactone, 7.1 Agents Increasing Serum Potassium. DailyMed SPL setid 56050192-c499-64bd-e063-6294a90acbeb; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('9997', '10829', NULL, NULL,
   'major',
   'Trimethoprim blocks the distal-nephron epithelial sodium channel (an amiloride-like effect), adding to spironolactone''s aldosterone blockade and causing hyperkalemia.',
   'Contact the prescriber before dispensing in an older patient or anyone with reduced renal function. If dispensed, confirm a potassium check within a few days.',
   'FDA-approved labeling for spironolactone, 7.1 Agents Increasing Serum Potassium. DailyMed SPL setid 56050192-c499-64bd-e063-6294a90acbeb; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'N02AX', 'N06AB',
   'major',
   'Tramadol inhibits serotonin reuptake in addition to its opioid action; combined with an SSRI this can precipitate serotonin syndrome -- agitation, fever, rigidity, clonus -- which is potentially life-threatening. Tramadol also lowers the seizure threshold, which SSRIs compound.',
   'Contact the prescriber before dispensing -- paracetamol or an NSAID is usually a safe substitute for the tramadol. If dispensed, counsel the patient to seek urgent care for agitation, shivering, muscle twitching, sweating or fever in the first days.',
   'FDA-approved labeling for sertraline hydrochloride, 5.2 Serotonin Syndrome (names tramadol). DailyMed SPL setid 56442b06-c135-a035-e063-6394a90a171b; sections extracted and verified 2026-07-17. Cited, not copied. CORROBORATED BY FDA-approved labeling for tramadol hydrochloride, 7 Serotonergic Drugs (names SSRIs). DailyMed SPL setid 54d74939-301b-e603-e063-6394a90a3b03; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'N02AX', 'N06AA',
   'major',
   'Tramadol inhibits serotonin and noradrenaline reuptake; tricyclic antidepressants do the same. The combination risks serotonin syndrome and both lower the seizure threshold. (D6-42(c): inside the Wumi formulary the TCA class N06AA enumerates to amitriptyline only.)',
   'Contact the prescriber before dispensing; paracetamol or an NSAID is usually a safe substitute. Counsel on agitation, shivering, muscle twitching, sweating or fever.',
   'FDA-approved labeling for sertraline hydrochloride, 5.2 Serotonin Syndrome (names tramadol). DailyMed SPL setid 56442b06-c135-a035-e063-6394a90a171b; sections extracted and verified 2026-07-17. Cited, not copied. CORROBORATED BY FDA-approved labeling for tramadol hydrochloride, 7 Serotonergic Drugs (names SSRIs). DailyMed SPL setid 54d74939-301b-e603-e063-6394a90a3b03; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'A04AA', 'N06AB',
   'moderate',
   'Ondansetron blocks 5-HT3 receptors while the SSRI raises synaptic serotonin; serotonin syndrome has been reported with the combination. The absolute risk is low, which is why this is moderate rather than major.',
   'Dispense. Counsel the patient to seek care for agitation, shivering, muscle twitching or fever, particularly in the first days.',
   'FDA-approved labeling for ondansetron, 7.1 Serotonergic Drugs + 5.2 Serotonin Syndrome. DailyMed SPL setid 561dce26-92fa-e00b-e063-6294a90a1ab2; sections extracted and verified 2026-07-17. Cited, not copied.'),
  (NULL, NULL, 'A04AA', 'N02AX',
   'moderate',
   'Ondansetron blocks 5-HT3 receptors while tramadol inhibits serotonin reuptake; serotonin syndrome has been reported. Ondansetron may also blunt tramadol''s analgesic effect.',
   'Dispense. Counsel on serotonin-syndrome signs, and tell the patient to report if the tramadol seems not to be working.',
   'FDA-approved labeling for ondansetron, 7.1 Serotonergic Drugs + 5.2 Serotonin Syndrome. DailyMed SPL setid 561dce26-92fa-e00b-e063-6294a90a1ab2; sections extracted and verified 2026-07-17. Cited, not copied.'),
  ('18631', '4493', NULL, NULL,
   'moderate',
   'Both azithromycin and fluoxetine prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('18631', '5521', NULL, NULL,
   'moderate',
   'Both azithromycin and hydroxychloroquine prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('18631', '82122', NULL, NULL,
   'moderate',
   'Both azithromycin and levofloxacin prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('18631', '26225', NULL, NULL,
   'moderate',
   'Both azithromycin and ondansetron prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('18631', '36437', NULL, NULL,
   'moderate',
   'Both azithromycin and sertraline prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('18631', '10831', NULL, NULL,
   'moderate',
   'Both azithromycin and co-trimoxazole prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('21212', '4493', NULL, NULL,
   'moderate',
   'Both clarithromycin and fluoxetine prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('21212', '5521', NULL, NULL,
   'moderate',
   'Both clarithromycin and hydroxychloroquine prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('21212', '82122', NULL, NULL,
   'moderate',
   'Both clarithromycin and levofloxacin prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('21212', '26225', NULL, NULL,
   'moderate',
   'Both clarithromycin and ondansetron prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('21212', '36437', NULL, NULL,
   'moderate',
   'Both clarithromycin and sertraline prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('21212', '10831', NULL, NULL,
   'moderate',
   'Both clarithromycin and co-trimoxazole prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('4493', '5521', NULL, NULL,
   'moderate',
   'Both fluoxetine and hydroxychloroquine prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('4493', '82122', NULL, NULL,
   'moderate',
   'Both fluoxetine and levofloxacin prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('4493', '26225', NULL, NULL,
   'moderate',
   'Both fluoxetine and ondansetron prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('4493', '10831', NULL, NULL,
   'moderate',
   'Both fluoxetine and co-trimoxazole prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('5521', '82122', NULL, NULL,
   'moderate',
   'Both hydroxychloroquine and levofloxacin prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('5521', '26225', NULL, NULL,
   'moderate',
   'Both hydroxychloroquine and ondansetron prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('5521', '36437', NULL, NULL,
   'moderate',
   'Both hydroxychloroquine and sertraline prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('5521', '10831', NULL, NULL,
   'moderate',
   'Both hydroxychloroquine and co-trimoxazole prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('82122', '26225', NULL, NULL,
   'moderate',
   'Both levofloxacin and ondansetron prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('82122', '36437', NULL, NULL,
   'moderate',
   'Both levofloxacin and sertraline prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('82122', '10831', NULL, NULL,
   'moderate',
   'Both levofloxacin and co-trimoxazole prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('26225', '36437', NULL, NULL,
   'moderate',
   'Both ondansetron and sertraline prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('26225', '10831', NULL, NULL,
   'moderate',
   'Both ondansetron and co-trimoxazole prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.'),
  ('36437', '10831', NULL, NULL,
   'moderate',
   'Both sertraline and co-trimoxazole prolong the QT interval; the effect is additive and the consequence is torsade de pointes. Risk is amplified by hypokalemia, hypomagnesaemia, bradycardia, older age and pre-existing QT prolongation.',
   'Dispense, but check whether the patient is also on a diuretic or has been vomiting or had diarrhoea (all lower potassium). Counsel to seek urgent care for fainting, palpitations or seizures. Flag to the prescriber if the patient has known heart disease or a family history of sudden death.',
   'Label-derived additive-QT expansion (D6-42 FALLBACK, policy rx02-expansion-v1): both members carry an explicit torsade-de-pointes warning in their own FDA-approved labeling (BOXED / CONTRAINDICATIONS / WARNINGS AND PRECAUTIONS), determined by machine extraction of the DailyMed SPL sections on 2026-07-17. NOT CredibleMeds List 1 -- that list is registration-gated and its commercial-embed terms are untested (DF-81), so D6-42''s own written fallback applies and the coverage is narrower. See ...0103 header (a) and 06-CURATED-DDI-REVIEW.md.')
ON CONFLICT DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (8) SEED allergen_cross_map — urn:wumi:allergen slug → member ingredient OR member ATC class.
--     Both shapes are exercised: CLASS-only rows (member_atc set, member_rxcui NULL — the M3 fix)
--     for the beta-lactam / NSAID classes, and INGREDIENT rows for the sulfonamide antibacterials
--     and aspirin, which have no single ATC class that means what the allergen slug means.
-- ════════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.allergen_cross_map
  (allergen_code, member_rxcui, member_atc, cross_reactivity, severity, mechanism, management, source)
VALUES
  ('penicillin', NULL, 'J01CA', false, 'contraindicated',
   'Direct re-exposure to the penicillin class in a patient with a recorded penicillin allergy. The danger limb: a genuine IgE-mediated penicillin allergy can cause anaphylaxis, which is life-threatening and is not made safe by monitoring.',
   'Do NOT dispense. Contact the prescriber for a non-beta-lactam alternative (for example azithromycin or co-trimoxazole, per the indication).',
   'Wumi Health curation, 2026-07-17: the penicillin class is resolved through ATC (J01CA extended-spectrum penicillins; J01CR penicillin + beta-lactamase-inhibitor combinations), keyed via NLM RxClass on 2026-07-17. A recorded penicillin allergy plus a penicillin-class drug is a direct same-class re-exposure.'),
  ('penicillin', NULL, 'J01CR', false, 'contraindicated',
   'Direct re-exposure to the penicillin class in a patient with a recorded penicillin allergy. The danger limb: a genuine IgE-mediated penicillin allergy can cause anaphylaxis, which is life-threatening and is not made safe by monitoring.',
   'Do NOT dispense. Contact the prescriber for a non-beta-lactam alternative (for example azithromycin or co-trimoxazole, per the indication).',
   'Wumi Health curation, 2026-07-17: the penicillin class is resolved through ATC (J01CA extended-spectrum penicillins; J01CR penicillin + beta-lactamase-inhibitor combinations), keyed via NLM RxClass on 2026-07-17. A recorded penicillin allergy plus a penicillin-class drug is a direct same-class re-exposure.'),
  ('penicillin', NULL, 'J01DB', true, 'major',
   'Cephalosporins share the beta-lactam ring with penicillins. Cross-reactivity is PARTIAL and driven mainly by shared R1 side chains rather than the ring itself; it is far less common than the class-wide avoidance folklore suggests, and is concentrated in first-generation agents.',
   'Contact the prescriber before dispensing. Ask what the recorded penicillin reaction actually was: a rash years ago is a very different risk from anaphylaxis. Do not dispense without that check.',
   'Wumi Health curation, 2026-07-17: penicillin/cephalosporin cross-reactivity is PARTIAL and side-chain-dependent, not class-wide -- which is why this is tiered major (a judgement call for the DF-80 reviewer), NOT contraindicated. Cephalosporin classes resolved via ATC J01DB/J01DC/J01DD (RxClass, 2026-07-17).'),
  ('penicillin', NULL, 'J01DC', true, 'major',
   'Cephalosporins share the beta-lactam ring with penicillins. Cross-reactivity is PARTIAL and driven mainly by shared R1 side chains rather than the ring itself; it is far less common than the class-wide avoidance folklore suggests, and is concentrated in first-generation agents.',
   'Contact the prescriber before dispensing. Ask what the recorded penicillin reaction actually was: a rash years ago is a very different risk from anaphylaxis. Do not dispense without that check.',
   'Wumi Health curation, 2026-07-17: penicillin/cephalosporin cross-reactivity is PARTIAL and side-chain-dependent, not class-wide -- which is why this is tiered major (a judgement call for the DF-80 reviewer), NOT contraindicated. Cephalosporin classes resolved via ATC J01DB/J01DC/J01DD (RxClass, 2026-07-17).'),
  ('penicillin', NULL, 'J01DD', true, 'major',
   'Cephalosporins share the beta-lactam ring with penicillins. Cross-reactivity is PARTIAL and driven mainly by shared R1 side chains rather than the ring itself; it is far less common than the class-wide avoidance folklore suggests, and is concentrated in first-generation agents.',
   'Contact the prescriber before dispensing. Ask what the recorded penicillin reaction actually was: a rash years ago is a very different risk from anaphylaxis. Do not dispense without that check.',
   'Wumi Health curation, 2026-07-17: penicillin/cephalosporin cross-reactivity is PARTIAL and side-chain-dependent, not class-wide -- which is why this is tiered major (a judgement call for the DF-80 reviewer), NOT contraindicated. Cephalosporin classes resolved via ATC J01DB/J01DC/J01DD (RxClass, 2026-07-17).'),
  ('cephalosporin', NULL, 'J01DB', false, 'contraindicated',
   'Direct re-exposure to the cephalosporin class in a patient with a recorded cephalosporin allergy. The danger limb: anaphylaxis.',
   'Do NOT dispense. Contact the prescriber for a non-beta-lactam alternative.',
   'Wumi Health curation, 2026-07-17: the cephalosporin class is resolved through ATC (J01DB/J01DC/J01DD first/second/third-generation cephalosporins), keyed via NLM RxClass on 2026-07-17. A recorded cephalosporin allergy plus a cephalosporin-class drug is a direct same-class re-exposure.'),
  ('cephalosporin', NULL, 'J01DC', false, 'contraindicated',
   'Direct re-exposure to the cephalosporin class in a patient with a recorded cephalosporin allergy. The danger limb: anaphylaxis.',
   'Do NOT dispense. Contact the prescriber for a non-beta-lactam alternative.',
   'Wumi Health curation, 2026-07-17: the cephalosporin class is resolved through ATC (J01DB/J01DC/J01DD first/second/third-generation cephalosporins), keyed via NLM RxClass on 2026-07-17. A recorded cephalosporin allergy plus a cephalosporin-class drug is a direct same-class re-exposure.'),
  ('cephalosporin', NULL, 'J01DD', false, 'contraindicated',
   'Direct re-exposure to the cephalosporin class in a patient with a recorded cephalosporin allergy. The danger limb: anaphylaxis.',
   'Do NOT dispense. Contact the prescriber for a non-beta-lactam alternative.',
   'Wumi Health curation, 2026-07-17: the cephalosporin class is resolved through ATC (J01DB/J01DC/J01DD first/second/third-generation cephalosporins), keyed via NLM RxClass on 2026-07-17. A recorded cephalosporin allergy plus a cephalosporin-class drug is a direct same-class re-exposure.'),
  ('cephalosporin', NULL, 'J01CA', true, 'major',
   'Penicillins share the beta-lactam ring with cephalosporins. Cross-reactivity is PARTIAL and side-chain-driven rather than class-wide.',
   'Contact the prescriber before dispensing. Establish what the recorded reaction was.',
   'Wumi Health curation, 2026-07-17: penicillin/cephalosporin cross-reactivity is PARTIAL and side-chain-dependent, not class-wide -- which is why this is tiered major (a judgement call for the DF-80 reviewer), NOT contraindicated. Cephalosporin classes resolved via ATC J01DB/J01DC/J01DD (RxClass, 2026-07-17).'),
  ('cephalosporin', NULL, 'J01CR', true, 'major',
   'Penicillins share the beta-lactam ring with cephalosporins. Cross-reactivity is PARTIAL and side-chain-driven rather than class-wide.',
   'Contact the prescriber before dispensing. Establish what the recorded reaction was.',
   'Wumi Health curation, 2026-07-17: penicillin/cephalosporin cross-reactivity is PARTIAL and side-chain-dependent, not class-wide -- which is why this is tiered major (a judgement call for the DF-80 reviewer), NOT contraindicated. Cephalosporin classes resolved via ATC J01DB/J01DC/J01DD (RxClass, 2026-07-17).'),
  ('sulfa', '10180', NULL, false, 'contraindicated',
   'Direct re-exposure to a sulfonamide antibacterial (sulfamethoxazole) in a patient with a recorded sulfa allergy. The danger limb: sulfonamide hypersensitivity includes Stevens-Johnson syndrome and toxic epidermal necrolysis, which are life-threatening.',
   'Do NOT dispense. Contact the prescriber for a non-sulfonamide alternative.',
   'Wumi Health curation, 2026-07-17: sulfonamide ANTIBACTERIALS are resolved as the specific ingredients rather than by ATC class, because ''sulfa allergy'' means the sulfonamide antibacterials -- it does NOT extend to non-antibacterial sulfonamides (furosemide, hydrochlorothiazide), which do not carry the arylamine group responsible. Seeding this as a class rule would falsely block routine diuretics.'),
  ('sulfa', '10829', NULL, false, 'contraindicated',
   'Direct re-exposure to a sulfonamide antibacterial (trimethoprim) in a patient with a recorded sulfa allergy. The danger limb: sulfonamide hypersensitivity includes Stevens-Johnson syndrome and toxic epidermal necrolysis, which are life-threatening.',
   'Do NOT dispense. Contact the prescriber for a non-sulfonamide alternative.',
   'Wumi Health curation, 2026-07-17: sulfonamide ANTIBACTERIALS are resolved as the specific ingredients rather than by ATC class, because ''sulfa allergy'' means the sulfonamide antibacterials -- it does NOT extend to non-antibacterial sulfonamides (furosemide, hydrochlorothiazide), which do not carry the arylamine group responsible. Seeding this as a class rule would falsely block routine diuretics.'),
  ('sulfa', '10831', NULL, false, 'contraindicated',
   'Direct re-exposure to a sulfonamide antibacterial (co-trimoxazole) in a patient with a recorded sulfa allergy. The danger limb: sulfonamide hypersensitivity includes Stevens-Johnson syndrome and toxic epidermal necrolysis, which are life-threatening.',
   'Do NOT dispense. Contact the prescriber for a non-sulfonamide alternative.',
   'Wumi Health curation, 2026-07-17: sulfonamide ANTIBACTERIALS are resolved as the specific ingredients rather than by ATC class, because ''sulfa allergy'' means the sulfonamide antibacterials -- it does NOT extend to non-antibacterial sulfonamides (furosemide, hydrochlorothiazide), which do not carry the arylamine group responsible. Seeding this as a class rule would falsely block routine diuretics.'),
  ('nsaid', NULL, 'M01AB', false, 'contraindicated',
   'Direct re-exposure to the NSAID class in a patient with a recorded NSAID allergy. The danger limb: NSAID hypersensitivity ranges from urticaria/angioedema to bronchospasm and anaphylaxis.',
   'Do NOT dispense. Contact the prescriber; paracetamol is normally tolerated by patients with NSAID hypersensitivity and is the usual substitute.',
   'Wumi Health curation, 2026-07-17: the NSAID class is resolved through ATC M01AB/M01AE/M01AG (RxClass, 2026-07-17). Aspirin is deliberately NOT in these classes -- its primary ATC is B01AC (antiplatelet) at the 75 mg strength this formulary stocks -- so it is carried as a separate cross-reactivity row.'),
  ('nsaid', NULL, 'M01AE', false, 'contraindicated',
   'Direct re-exposure to the NSAID class in a patient with a recorded NSAID allergy. The danger limb: NSAID hypersensitivity ranges from urticaria/angioedema to bronchospasm and anaphylaxis.',
   'Do NOT dispense. Contact the prescriber; paracetamol is normally tolerated by patients with NSAID hypersensitivity and is the usual substitute.',
   'Wumi Health curation, 2026-07-17: the NSAID class is resolved through ATC M01AB/M01AE/M01AG (RxClass, 2026-07-17). Aspirin is deliberately NOT in these classes -- its primary ATC is B01AC (antiplatelet) at the 75 mg strength this formulary stocks -- so it is carried as a separate cross-reactivity row.'),
  ('nsaid', NULL, 'M01AG', false, 'contraindicated',
   'Direct re-exposure to the NSAID class in a patient with a recorded NSAID allergy. The danger limb: NSAID hypersensitivity ranges from urticaria/angioedema to bronchospasm and anaphylaxis.',
   'Do NOT dispense. Contact the prescriber; paracetamol is normally tolerated by patients with NSAID hypersensitivity and is the usual substitute.',
   'Wumi Health curation, 2026-07-17: the NSAID class is resolved through ATC M01AB/M01AE/M01AG (RxClass, 2026-07-17). Aspirin is deliberately NOT in these classes -- its primary ATC is B01AC (antiplatelet) at the 75 mg strength this formulary stocks -- so it is carried as a separate cross-reactivity row.'),
  ('nsaid', '1191', NULL, true, 'major',
   'Aspirin is a COX inhibitor like the other NSAIDs, so it cross-reacts with NSAID hypersensitivity through the same COX-1 mechanism (this is the basis of aspirin-exacerbated respiratory disease). It sits outside ATC M01A because at the 75 mg strength stocked here its class is antiplatelet (B01AC), so it needs its own row.',
   'Contact the prescriber before dispensing. If the aspirin is for cardiac protection the decision may still be to proceed -- that is the prescriber''s call, not an automatic block.',
   'Wumi Health curation, 2026-07-17: the NSAID class is resolved through ATC M01AB/M01AE/M01AG (RxClass, 2026-07-17). Aspirin is deliberately NOT in these classes -- its primary ATC is B01AC (antiplatelet) at the 75 mg strength this formulary stocks -- so it is carried as a separate cross-reactivity row.'),
  ('aspirin', '1191', NULL, false, 'contraindicated',
   'Direct re-exposure to aspirin in a patient with a recorded aspirin allergy. The danger limb: bronchospasm and anaphylaxis.',
   'Do NOT dispense. Contact the prescriber.',
   'Wumi Health curation, 2026-07-17: the NSAID class is resolved through ATC M01AB/M01AE/M01AG (RxClass, 2026-07-17). Aspirin is deliberately NOT in these classes -- its primary ATC is B01AC (antiplatelet) at the 75 mg strength this formulary stocks -- so it is carried as a separate cross-reactivity row.'),
  ('aspirin', NULL, 'M01AB', true, 'major',
   'Other NSAIDs cross-react with aspirin hypersensitivity through the shared COX-1 mechanism (aspirin-exacerbated respiratory disease). Cross-reactivity is common enough to warn on but is not universal.',
   'Contact the prescriber before dispensing. Paracetamol is normally tolerated and is the usual substitute.',
   'Wumi Health curation, 2026-07-17: the NSAID class is resolved through ATC M01AB/M01AE/M01AG (RxClass, 2026-07-17). Aspirin is deliberately NOT in these classes -- its primary ATC is B01AC (antiplatelet) at the 75 mg strength this formulary stocks -- so it is carried as a separate cross-reactivity row.'),
  ('aspirin', NULL, 'M01AE', true, 'major',
   'Other NSAIDs cross-react with aspirin hypersensitivity through the shared COX-1 mechanism (aspirin-exacerbated respiratory disease). Cross-reactivity is common enough to warn on but is not universal.',
   'Contact the prescriber before dispensing. Paracetamol is normally tolerated and is the usual substitute.',
   'Wumi Health curation, 2026-07-17: the NSAID class is resolved through ATC M01AB/M01AE/M01AG (RxClass, 2026-07-17). Aspirin is deliberately NOT in these classes -- its primary ATC is B01AC (antiplatelet) at the 75 mg strength this formulary stocks -- so it is carried as a separate cross-reactivity row.'),
  ('aspirin', NULL, 'M01AG', true, 'major',
   'Other NSAIDs cross-react with aspirin hypersensitivity through the shared COX-1 mechanism (aspirin-exacerbated respiratory disease). Cross-reactivity is common enough to warn on but is not universal.',
   'Contact the prescriber before dispensing. Paracetamol is normally tolerated and is the usual substitute.',
   'Wumi Health curation, 2026-07-17: the NSAID class is resolved through ATC M01AB/M01AE/M01AG (RxClass, 2026-07-17). Aspirin is deliberately NOT in these classes -- its primary ATC is B01AC (antiplatelet) at the 75 mg strength this formulary stocks -- so it is carried as a separate cross-reactivity row.')
ON CONFLICT DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (9) pharmacy_display_category — refine the …0099 blunt 'Medication' default from ATC level 1.
--
--     …0099 shipped the column with a deliberately blunt `DEFAULT 'Medication'` and left the
--     refinement to this plan. The category is what a pre-consent audience of EVERY targeted
--     pharmacy sees BEFORE any claim or audited read, so it must stay COARSE and non-revealing:
--     never medication_code_display, never a level-4 class.
--
--     🔒 D6-47 (founder, 2026-07-17) — A COARSE CLASS THAT ITSELF REVEALS A STIGMATISED CONDITION
--        SUPPRESSES TO 'Medication'. D6-28 masks the drug name *because the drug reveals the
--        condition*; a category of "Antiretroviral"/"Antipsychotic"/"Antineoplastic" would leak the
--        same fact and defeat the mask on exactly the three conditions D6-28 names.
--        ⚠ A LOAD-BEARING PROPERTY OF CHOOSING LEVEL 1 (recorded so nobody "improves" it later):
--        at ATC level 1 the leak mostly cannot form. D6-47's own examples dissolve —
--          • antiretroviral → "J = Antiinfectives for systemic use" (does NOT reveal HIV; it is the
--            same bucket as amoxicillin), and
--          • antipsychotic  → "N = Nervous system" (does NOT reveal psychiatric illness; it is the
--            same bucket as paracetamol and tramadol),
--        but ONE group still self-reveals at level 1 and is therefore suppressed:
--          • antineoplastic → "L = Antineoplastic and immunomodulating agents" = cancer. SUPPRESSED.
--        "G = Genito-urinary system and sex hormones" is ALSO suppressed as a conservative call.
--        ⇒ **Refining this category to ATC level 2 or 3 would RE-CREATE the D6-47 leak wholesale.**
--        Do not do it without re-deriving the whole suppression list.
--        The list is DATA (rxnorm_atc_class.is_sensitive on level-1 rows), not code, so the DF-80
--        reviewer can extend it without a migration edit. Today's formulary contains no L drug —
--        the suppression is a guard for the formulary's growth, and it FAILS SAFE.
--
--     Resolution order for a medication_request:
--       (a) an RxNorm ingredient code   → its is_primary level-1 row;
--       (b) a urn:wumi:formulary code   → resolve via formulary_ingredients to the FIRST
--           ingredient (alphabetical by rxcui, so the result is deterministic across re-runs),
--           then that ingredient's is_primary level-1 row;
--       (c) anything else (free text, an unmapped code, ORS-STD) → 'Medication'.
--     Every branch COALESCEs to 'Medication', so an unresolved drug degrades to the safe default
--     rather than to NULL or to a leak. NOT NULL on the column is therefore never at risk.
-- ════════════════════════════════════════════════════════════════════════════════════════════════

CREATE OR REPLACE FUNCTION authz.pharmacy_display_category_for(
  p_code_system text,
  p_code        text
) RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rxcui    text;
  v_category text;
BEGIN
  IF p_code IS NULL OR btrim(p_code) = '' OR p_code_system IS NULL THEN
    RETURN 'Medication';
  END IF;

  IF p_code_system = 'http://www.nlm.nih.gov/research/umls/rxnorm' THEN
    v_rxcui := p_code;
  ELSIF p_code_system = 'urn:wumi:formulary' THEN
    -- ORDER BY makes the choice deterministic for a combination product; a product with no
    -- mapped ingredient (ORS-STD) simply leaves v_rxcui NULL and falls through to 'Medication'.
    SELECT fi.ingredient_rxcui INTO v_rxcui
    FROM public.formulary_ingredients fi
    WHERE fi.formulary_code = p_code
    ORDER BY fi.ingredient_rxcui
    LIMIT 1;
  ELSE
    RETURN 'Medication';
  END IF;

  IF v_rxcui IS NULL THEN
    RETURN 'Medication';
  END IF;

  -- D6-47: a sensitive level-1 class collapses to the neutral default.
  SELECT CASE WHEN rac.is_sensitive THEN 'Medication' ELSE rac.display_category END
    INTO v_category
  FROM public.rxnorm_atc_class rac
  WHERE rac.rxcui = v_rxcui
    AND rac.atc_level = 1
    AND rac.is_primary
  LIMIT 1;

  RETURN COALESCE(v_category, 'Medication');
END;
$$;

REVOKE ALL ON FUNCTION authz.pharmacy_display_category_for(text, text) FROM PUBLIC, anon;

COMMENT ON FUNCTION authz.pharmacy_display_category_for(text, text) IS
  'D6-28/D6-47: the COARSE, non-revealing drug class a pharmacy may see PRE-claim. Resolves the '
  'ATC level-1 group of the drug''s primary class and suppresses groups that would themselves '
  'reveal a stigmatised condition (rxnorm_atc_class.is_sensitive). Always COALESCEs to '
  '''Medication''. NEVER return medication_code_display or a level-2+ class from here.';

-- ── The BEFORE trigger: stamp the category on every new/changed script ────────────────────────
-- BEFORE (not AFTER) so the value is written in the same row write — no second UPDATE, and the
-- …0100 AFTER feed-sync trigger therefore sees the REFINED value on its first pass.
CREATE OR REPLACE FUNCTION authz.set_pharmacy_display_category()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  NEW.pharmacy_display_category := authz.pharmacy_display_category_for(
    NEW.medication_code_system, NEW.medication_code_code);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_medication_requests_display_category ON public.medication_requests;
CREATE TRIGGER trg_medication_requests_display_category
  BEFORE INSERT OR UPDATE OF medication_code_system, medication_code_code
  ON public.medication_requests
  FOR EACH ROW
  EXECUTE FUNCTION authz.set_pharmacy_display_category();

-- ── Backfill existing scripts ────────────────────────────────────────────────────────────────
UPDATE public.medication_requests mr
SET pharmacy_display_category = authz.pharmacy_display_category_for(
      mr.medication_code_system, mr.medication_code_code)
WHERE mr.pharmacy_display_category IS DISTINCT FROM
      authz.pharmacy_display_category_for(mr.medication_code_system, mr.medication_code_code);

-- ── Re-sync the masked feed ──────────────────────────────────────────────────────────────────
-- …0100's feed trigger copies pharmacy_display_category into pharmacy_inbox_feed on each write.
-- The backfill above is an UPDATE of a column that trigger does not watch, so pre-existing feed
-- rows would keep the stale blunt 'Medication'. Re-sync them here — a one-time, idempotent
-- projection catch-up. (Feed rows exist only for scripts already in the inbox, so this touches
-- nothing else.)
UPDATE public.pharmacy_inbox_feed f
SET pharmacy_display_category = mr.pharmacy_display_category,
    updated_at                = now()
FROM public.medication_requests mr
WHERE f.medication_request_id = mr.id
  AND f.pharmacy_display_category IS DISTINCT FROM mr.pharmacy_display_category;
