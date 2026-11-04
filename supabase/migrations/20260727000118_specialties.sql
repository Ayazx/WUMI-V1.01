-- Migration 118 (Phase 7, Plan 07-09) — THE SPECIALTY CATALOGUE + THE THREE DISCOVERY PATHS.
-- public.specialties · public.practitioner_specialties · the PMDC Appendix III seed ·
-- public.api_set_practitioner_specialties · public.api_search_providers (D7-09 / D7-10 / D7-40).
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- ⚠ READ THIS BEFORE ADDING, EDITING OR REMOVING A SINGLE SEEDED ROW.
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- The project forbids inventing codes (the Phase-4 DATA GATE; ledger M-001 records four fabricated
-- DailyMed setids caught mid-phase, INSIDE the artifact whose thesis was "every row carries an exact
-- source locator"). This catalogue is therefore READ OUT OF an official regulation, and the reading
-- is written down in the Phase-7 specialty source record (D7-40; an internal record, not part of this repository).
--
-- ── THE SOURCE (one document, one appendix) ───────────────────────────────────────────────────
--   *The Pakistan Medical and Dental Council (Postgraduate Education) Regulations, 2023*
--   — Islamabad, 23rd June 2023, made under Section 47(2) of the PM&DC Act, 2022 —
--   **APPENDIX – III [See regulation 14(5)]**, "List of clinical and basic subjects approved for
--   postgraduate studies by PM&DC".
--   URL: https://pmdc.pk/Documents/law/Approved%20PG%20regulations%202023.pdf
--   Extracted with `pdftotext -layout` (Appendix III at ~line 1392 of the text output); the source
--   is a TWO-COLUMN layout, so wrapped entries were rejoined — every rejoin is marked in
--   07-SPECIALTY-SOURCE.md §1a/§1b.
--
-- ── HOW A FABRICATED ROW IS MADE IMPOSSIBLE, MECHANICALLY (not attentionally) ─────────────────
-- M-001's own lesson is that the fix which works is MECHANICAL, never "be careful". Four gates:
--
--   (a) **Nothing here hand-authors a CODE.** The seed VALUES list below carries ONLY the three
--       things a human can read off the page — the list (`clinical`/`basic`), the printed ORDINAL,
--       and the PRINTED NAME VERBATIM (footnote marks included). `code`, `display`, `is_bookable`,
--       `sort_order` and `source` are all DERIVED from those three by the functions in section (1).
--       A typo in a code is therefore not expressible: there is no code to type.
--   (b) **`source` is NOT NULL and CHECK-constrained to cite the document.** A row whose `source`
--       neither contains the PMDC regulations path nor is exactly the admin extensibility marker
--       `'PMDC approval'` (Appendix III item 40, see (d)) cannot be inserted at all.
--   (c) **The seed asserts its own SHAPE and RAISEs.** Section (5) recounts what actually landed and
--       fails the migration unless it matches the source's own printed counts: 39 clinical + 19
--       basic ordinals → 57 distinct rows (the source prints "Public Health" TWICE, as basic #13 and
--       basic #19). A dropped, duplicated or invented row makes `db reset` fail loudly. It is not a
--       comment claiming a count — it is the count, measured, on every run.
--   (d) **Appendix III item 40 is NOT a row.** The clinical list ends with *"Any new specialty
--       Program that is approved by PMDC"* and the basic list with *"Any other specialty that is
--       duly approved by PMDC."* Those are EXTENSIBILITY CLAUSES, not specialties. Seeding a literal
--       "Any new specialty Program" row would be exactly the fabrication this file exists to
--       prevent. They are implemented as the admin add-a-specialty path: a future row carrying
--       `source = 'PMDC approval'`, which is why the (b) CHECK admits that one exact string.
--
-- ── WHAT IS *NOT* SOURCED, SAID PLAINLY: THE ALIASES ──────────────────────────────────────────
-- `specialties.aliases` is **AUTHORED BY THIS PROJECT, not read out of PMDC.** Appendix III is a
-- POSTGRADUATE TRAINING list — it is organised around what PMDC accredits training for, not around
-- how a patient searches for a doctor. Nobody types "Otorhinolaryngology". The aliases in section
-- (4b) are ordinary Pakistani patient-facing terms written by the implementer so specialty-first
-- discovery works on the first keystroke; they carry NO regulatory authority and are explicitly
-- correctable by the founder later (07-UI-SPEC "Open items" #7 — *"Seed sensible aliases now …
-- founder corrects later; this must not block the phase"*). They are a SEARCH CONVENIENCE ONLY:
-- nothing clinical, and no gate, ever reads them. `display` — the regulated name — is always what
-- is stored, matched against, and shown as the row's title.
--
-- ── DF-98: `snomed_code` IS RESERVED AND STAYS NULL ───────────────────────────────────────────
-- FHIR's specialty value set `c80-practice-codes` draws ENTIRELY from SNOMED CT and its own
-- copyright text requires an Affiliate licence; Pakistan is NOT a SNOMED International member
-- (checked against the 53-member list), so non-member territory fees apply. The binding is
-- `Preferred`, NOT `Required`, so a project-owned CodeSystem is FHIR-conformant. The column exists
-- from day one and is left NULL on every row, so adopting SNOMED later is a DATA MIGRATION, never a
-- re-architecture (the "architect for 100% up front, no v2" rule). Do NOT populate it by hand — a
-- SNOMED code typed from memory is the M-001 failure with a different label.
--
-- ── BOOKABILITY: A FLAG, NOT A FILTER ON THE LIST (07-SPECIALTY-SOURCE §3.3) ──────────────────
-- BOTH lists are seeded in full, because a practitioner record may legitimately carry a basic
-- subject (an Anatomy professor is a real doctor). What patients may DISCOVER is narrowed by
-- `is_bookable`, derived as: every §1a CLINICAL subject → TRUE; every §1b BASIC subject → FALSE,
-- EXCEPT `Clinical Oncology`, which PMDC prints in the basic list despite being a clinical
-- discipline (07-SPECIALTY-SOURCE §1b quirk 2 — seeded where PMDC puts it, flagged for what it is).
-- ⚠ **The one question that discriminates (M-017): is this gate ever FALSE?** A gate that is TRUE
-- for every row is not a gate. It is measured in BOTH directions by
-- `supabase/tests/specialty_discovery_test.sql`, against the live seed, on a named clinical subject
-- AND a named basic-science one — never by confirming the column exists.
--
-- ── AN HONEST GAP, RECORDED RATHER THAN PAPERED OVER ──────────────────────────────────────────
-- Appendix III has **no Endocrinology / Diabetology entry**, although diabetes care is one of the
-- commonest reasons a Pakistani patient seeks a specialist. That absence is the SOURCE's, and it is
-- left alone: inventing the row is precisely the prohibited act. The correct remedy is the (d)
-- admin path once PMDC approves it, or a founder decision to add it with an explicit non-PMDC
-- `source`. Recorded here so the gap is visible rather than silently discovered later.
--
-- ── AUDIT POSTURE (the D2-18 catalog-derived gate) ────────────────────────────────────────────
-- Both new tables are ALLOW-LISTED in `supabase/tests/audit_trigger_gate_test.sql` in the SAME edit
-- that creates them, with the written non-PHI rationale that file demands, and neither carries
-- `authz.audit_row()`:
--   • `public.specialties` — non-PHI REFERENCE data (zero patient data): the …0050
--     reference_ranges / …0081 panel_components / …0103 rx02 shape — SELECT-only RLS, no client
--     write policy, no write GRANT, written ONLY by this migration's seed.
--   • `public.practitioner_specialties` — a practitioner's professional attribute, not patient PHI
--     (there is no patient_id column and no clinical content). It is the `availability_delegates`
--     (…0115) precedent exactly: writes are RPC-ONLY (SELECT-only client grant), the writing RPC
--     emits its OWN explicit authz.audit_log row naming the actor, the table and the payload — so a
--     row trigger would duplicate that with no new actor information — AND its PK is COMPOSITE
--     `(practitioner_id, specialty_code)` with no single-column `id`, while `authz.audit_row()`
--     reads `COALESCE(NEW.id, OLD.id)`, so the trigger is not merely unnecessary, it is not
--     applicable.
-- Allow-listing adds NO assertion (the 05-02 / 05-03 / 07-07 precedent), so that file's `plan(19)`
-- is UNCHANGED.
--
-- Depends on: …0029 (public.practitioners), …0010 (public.facilities), …0003/…0008 (authz roles +
-- has_permission/is_active/can_admin_user), …0018 (authz.audit_log), …0115 (public.
-- practitioner_availability + authz.facility_zone). Portable standard SQL (D-02): idempotent
-- (CREATE TABLE IF NOT EXISTS / DROP-then-ADD on every constraint and policy / CREATE OR REPLACE);
-- no secrets; no local-only settings.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) THE DERIVATION FUNCTIONS — why no code, display or source is ever hand-typed.
--
--     Both are IMMUTABLE and pure (no catalogue reads, no auth), so they are safe in an index or a
--     generated column and the planner may inline them freely. They are NOT SECURITY DEFINER, so
--     the project's "a DEFINER function must be plpgsql, never plain SQL, or the planner inlines it
--     and strips the definer context" rule does not apply here — that rule is about definer-rights
--     inlining, and there is no definer context to strip.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- authz.pmdc_specialty_display — the PRINTED name → the stored display name.
--   • strips the source's own footnote marks `*` / `**` (07-SPECIALTY-SOURCE §1a: *"the signs are
--     the source's training-level footnotes, NOT part of the name"*),
--   • normalises whitespace around a `/` separator (the source prints "School /Children Health"
--     with a stray leading space — a typesetting artifact, not a name),
--   • collapses whitespace runs and trims.
-- The VERBATIM printed form, footnote marks and all, survives inside `source` — nothing is lost.
CREATE OR REPLACE FUNCTION authz.pmdc_specialty_display(p_printed text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT btrim(
           regexp_replace(
             regexp_replace(replace(p_printed, '*', ''), '\s*/\s*', '/', 'g'),
             '\s+', ' ', 'g'));
$$;

COMMENT ON FUNCTION authz.pmdc_specialty_display(text) IS
  'PMDC Appendix III printed name -> stored display: strips the source''s own footnote marks (*/**), '
  'normalises whitespace around "/" and collapses runs. The verbatim printed form is retained in '
  'specialties.source, so this is a rendering step, never a loss of provenance.';

-- authz.pmdc_specialty_code — the PRINTED name → the CodeSystem code. Deterministic slug:
--   lower-case → '&' becomes the word 'and' → every other non-alphanumeric run becomes a single
--   '-' → trim '-'. Applied to the DISPLAY (marks already stripped) so a footnote mark can never
--   leak into a code.
-- plpgsql (not plain SQL) purely so it can RAISE: a name that slugs to the empty string — possible
-- for a fully non-ASCII name a future admin might add — must fail LOUDLY rather than silently
-- produce a blank primary key.
CREATE OR REPLACE FUNCTION authz.pmdc_specialty_code(p_printed text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_code text;
BEGIN
  v_code := btrim(
              regexp_replace(
                regexp_replace(
                  lower(replace(authz.pmdc_specialty_display(p_printed), '&', ' and ')),
                  '[^a-z0-9]+', '-', 'g'),
                '(^-+)|(-+$)', '', 'g'));

  IF v_code IS NULL OR v_code = '' THEN
    RAISE EXCEPTION 'specialty_code_underivable: %', p_printed USING ERRCODE = 'P0001';
  END IF;

  RETURN v_code;
END;
$$;

COMMENT ON FUNCTION authz.pmdc_specialty_code(text) IS
  'PMDC Appendix III printed name -> the project CodeSystem code (deterministic slug). The reason '
  'no specialty code is hand-authored anywhere in this migration (M-001): there is no code to type. '
  'RAISEs rather than returning a blank key when a name slugs to nothing.';

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.specialties — the controlled list (D7-10).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.specialties (
  code        text PRIMARY KEY,
  display     text NOT NULL,
  system      text NOT NULL,
  snomed_code text,                                   -- DF-98: reserved, stays NULL. See header.
  is_bookable boolean NOT NULL DEFAULT false,
  aliases     text[] NOT NULL DEFAULT ARRAY[]::text[],
  source      text NOT NULL,
  sort_order  integer NOT NULL DEFAULT 0,
  active      boolean NOT NULL DEFAULT true,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

-- DROP-then-ADD on every constraint (the `…0100` idiom): a bare ADD against an already-present
-- constraint silently fails to re-scope it, so a re-run could leave a stale definition in place.

-- The code is a slug, always. Rejects a blank, an upper-case, a space, a leading/trailing dash —
-- i.e. anything authz.pmdc_specialty_code could not have produced.
ALTER TABLE public.specialties DROP CONSTRAINT IF EXISTS specialties_code_chk;
ALTER TABLE public.specialties
  ADD CONSTRAINT specialties_code_chk CHECK (code ~ '^[a-z0-9]+(-[a-z0-9]+)*$');

ALTER TABLE public.specialties DROP CONSTRAINT IF EXISTS specialties_display_chk;
ALTER TABLE public.specialties
  ADD CONSTRAINT specialties_display_chk
  CHECK (display = btrim(display) AND length(display) > 0);

-- ⚠ THE PROVENANCE GATE (M-001 / the …0103 `source text NOT NULL` pattern, hardened).
-- `source` must be non-blank AND must either cite the PMDC regulations document or be the exact
-- Appendix-III-item-40 admin extensibility marker. An uncited row is not insertable.
ALTER TABLE public.specialties DROP CONSTRAINT IF EXISTS specialties_source_chk;
ALTER TABLE public.specialties
  ADD CONSTRAINT specialties_source_chk CHECK (
    length(btrim(source)) > 0
    AND (
      position('pmdc.pk/Documents/law/Approved' in source) > 0
      OR source = 'PMDC approval'
    )
  );

-- The project CodeSystem URI is the ONLY system this table speaks (SNOMED would arrive in
-- snomed_code, never here — see DF-98 in the header).
ALTER TABLE public.specialties DROP CONSTRAINT IF EXISTS specialties_system_chk;
ALTER TABLE public.specialties
  ADD CONSTRAINT specialties_system_chk
  CHECK (system = 'https://wumihealth.pk/fhir/CodeSystem/pmdc-specialty');

-- Aliases are a lower-cased search convenience (see the header). Constrained so a mixed-case or
-- blank alias cannot enter and quietly fail to match the lower-cased query path — a silent
-- miss-forever, since nothing else would ever notice.
-- Expressed through an IMMUTABLE helper because PostgreSQL forbids a subquery (and therefore
-- `unnest`) directly inside a CHECK — `cannot use subquery in check constraint (0A000)`.
CREATE OR REPLACE FUNCTION authz.specialty_aliases_normalised(p_aliases text[])
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT p_aliases IS NULL
      OR NOT EXISTS (
           SELECT 1 FROM unnest(p_aliases) a
           WHERE a IS NULL OR a <> lower(btrim(a)) OR length(btrim(a)) = 0
         );
$$;

COMMENT ON FUNCTION authz.specialty_aliases_normalised(text[]) IS
  'CHECK helper for public.specialties.aliases: every alias must be non-blank and already '
  'lower-cased/trimmed, because the discovery query folds case on both sides. A subquery cannot '
  'live inside a CHECK, so the unnest lives here.';

ALTER TABLE public.specialties DROP CONSTRAINT IF EXISTS specialties_aliases_chk;
ALTER TABLE public.specialties
  ADD CONSTRAINT specialties_aliases_chk
  CHECK (authz.specialty_aliases_normalised(aliases));

CREATE INDEX IF NOT EXISTS idx_specialties_bookable
  ON public.specialties (is_bookable, active, sort_order);

CREATE INDEX IF NOT EXISTS idx_specialties_aliases
  ON public.specialties USING gin (aliases);

COMMENT ON TABLE public.specialties IS
  'D7-10/D7-40 — the controlled specialty list, READ OUT OF PMDC (Postgraduate Education) '
  'Regulations 2023, Appendix III (see the migration header and 07-SPECIALTY-SOURCE.md). Non-PHI '
  'reference data: SELECT-only for clients, no write policy, no write GRANT, seeded by this '
  'migration alone. Every row carries its own source locator; no code is hand-authored.';

COMMENT ON COLUMN public.specialties.code IS
  'The project CodeSystem code, DERIVED from the printed name by authz.pmdc_specialty_code — never '
  'typed. Stable: it is a pure function of the regulation''s own wording.';

COMMENT ON COLUMN public.specialties.snomed_code IS
  'DF-98 — RESERVED and deliberately NULL on every row. Pakistan is not a SNOMED International '
  'member, so FHIR''s SNOMED-sourced c80-practice-codes would put a paid Affiliate licence on the '
  'critical path; the binding is Preferred, not Required. Populating this later is a data '
  'migration, not a re-architecture. Do NOT hand-author a SNOMED code here.';

COMMENT ON COLUMN public.specialties.is_bookable IS
  'Whether patients may DISCOVER and book this specialty. TRUE for every Appendix III §1a clinical '
  'subject plus Clinical Oncology (which PMDC prints in the basic list); FALSE for the basic-science '
  'subjects — nobody books an "Anatomy" appointment, but a practitioner record may carry one. '
  'Measured in BOTH directions by specialty_discovery_test.sql (M-017: a gate that is TRUE for '
  'every row is not a gate).';

COMMENT ON COLUMN public.specialties.aliases IS
  'Patient-facing search synonyms AUTHORED BY THIS PROJECT — NOT from PMDC, which lists training '
  'subjects, not what patients say. Lower-cased, search-only, carries no clinical or regulatory '
  'authority, correctable by the founder (07-UI-SPEC open item 7). `display` is always the title.';

COMMENT ON COLUMN public.specialties.source IS
  'The exact source locator for THIS row: the PMDC regulations URL + the appendix, list and printed '
  'ordinal(s), plus the VERBATIM printed name including its footnote marks. CHECK-constrained so an '
  'uncited row cannot be inserted (M-001 / the …0103 pattern).';

ALTER TABLE public.specialties ENABLE ROW LEVEL SECURITY;

-- SELECT-only for signed-in users; NO insert/update/delete policy exists (the …0050
-- reference_ranges shape). The catalogue is seeded by migration, never by a client.
DROP POLICY IF EXISTS p_specialties_select ON public.specialties;
CREATE POLICY p_specialties_select ON public.specialties
  FOR SELECT
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));

-- ⚠ Supabase's `ALTER DEFAULT PRIVILEGES … TO anon, authenticated` fires on CREATE TABLE, so an
-- explicit REVOKE is the only thing that actually closes the write door (the …0115 finding). A
-- policy alone would not: with no INSERT policy the write is denied, but leaving the GRANT in place
-- means the wall depends on one mechanism instead of two.
REVOKE ALL ON public.specialties FROM anon, authenticated;
GRANT SELECT ON public.specialties TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.specialties TO service_role;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.practitioner_specialties — the multi-valued join (D7-10).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.practitioner_specialties (
  practitioner_id uuid    NOT NULL REFERENCES public.practitioners(id) ON DELETE CASCADE,
  specialty_code  text    NOT NULL REFERENCES public.specialties(code),
  is_primary      boolean NOT NULL DEFAULT false,
  created_by      uuid REFERENCES auth.users(id),
  created_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (practitioner_id, specialty_code)
);

-- At most ONE primary specialty per practitioner. A partial UNIQUE index rather than a trigger, so
-- "the primary is unambiguous" is a property of the data, not of whoever wrote the last RPC.
CREATE UNIQUE INDEX IF NOT EXISTS idx_practitioner_specialties_one_primary
  ON public.practitioner_specialties (practitioner_id) WHERE is_primary;

CREATE INDEX IF NOT EXISTS idx_practitioner_specialties_by_code
  ON public.practitioner_specialties (specialty_code);

COMMENT ON TABLE public.practitioner_specialties IS
  'D7-10 — a practitioner''s specialties (MULTI-VALUED by design: "Cardiology + Internal Medicine" '
  'is one doctor, not two records). Non-PHI: no patient_id, no clinical content. RPC-only writes '
  '(SELECT-only client grant + public.api_set_practitioner_specialties, which writes its own '
  'authz.audit_log row). Deliberately NOT audit-triggered — see the migration header.';

COMMENT ON COLUMN public.practitioner_specialties.is_primary IS
  'The one specialty shown first in discovery. Enforced single by a partial UNIQUE index, not by '
  'convention.';

ALTER TABLE public.practitioner_specialties ENABLE ROW LEVEL SECURITY;

-- SELECT for any active signed-in user: a doctor''s specialty is directory information (it is what
-- specialty-first discovery is FOR), and it carries nothing about any patient.
DROP POLICY IF EXISTS p_practitioner_specialties_select ON public.practitioner_specialties;
CREATE POLICY p_practitioner_specialties_select ON public.practitioner_specialties
  FOR SELECT
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));

-- NO client INSERT/UPDATE/DELETE policy and NO write GRANT — the RPC in (6) is the ONLY writer.
-- Both doors are shut, and both are proven shut behaviourally in specialty_discovery_test.sql
-- (M-003: test the BYPASS, not the mechanics of the allowed path).
REVOKE ALL ON public.practitioner_specialties FROM anon, authenticated;
GRANT SELECT ON public.practitioner_specialties TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.practitioner_specialties TO service_role;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (4a) THE SEED — Appendix III, transcribed.
--
--      The VALUES list below is the ONLY hand-entered material in this file, and it contains only
--      what a human can read off the page: the list, the printed ordinal, and the printed name
--      VERBATIM (footnote marks included, wrapped entries rejoined per 07-SPECIALTY-SOURCE §1a/§1b).
--      Everything else is derived. `ON CONFLICT (code) DO UPDATE` keeps the migration idempotent
--      and lets a re-run repair a drifted display/source without losing assignments.
--
--      The GROUP BY on the derived code is what DEDUPES "Public Health" — printed as basic #13 AND
--      basic #19 (07-SPECIALTY-SOURCE §1b quirk 1). It is a MECHANISM, not a manual deletion: both
--      ordinals survive in the row''s own `source`, so the dedup is auditable rather than looking
--      like a transcription slip, and a future duplicate anywhere in the source folds the same way.
-- ════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.specialties (code, display, system, snomed_code, is_bookable, source, sort_order, active)
SELECT
  d.code,
  min(d.display),
  'https://wumihealth.pk/fhir/CodeSystem/pmdc-specialty',
  NULL,                                            -- DF-98: reserved, never populated here.
  bool_or(d.subject_list = 'clinical' OR d.display = 'Clinical Oncology'),
  'PMDC (Postgraduate Education) Regulations, 2023 — Appendix III [See regulation 14(5)], '
    || string_agg(DISTINCT d.subject_list || ' subjects #' || d.ordinal::text, ' + '
                  ORDER BY d.subject_list || ' subjects #' || d.ordinal::text)
    || ', printed verbatim as "' || min(d.printed) || '" · '
    || 'https://pmdc.pk/Documents/law/Approved%20PG%20regulations%202023.pdf',
  min(CASE WHEN d.subject_list = 'clinical' THEN d.ordinal ELSE 1000 + d.ordinal END),
  true
FROM (
  SELECT
    v.subject_list,
    v.ordinal,
    v.printed,
    authz.pmdc_specialty_code(v.printed)    AS code,
    authz.pmdc_specialty_display(v.printed) AS display
  FROM (VALUES
    -- ── §1a CLINICAL SUBJECTS — 39 entries, verbatim (item 40 is the extensibility clause) ─────
    ('clinical',  1, 'Anesthesia'),
    ('clinical',  2, 'Accident & Emergency'),
    ('clinical',  3, 'Cardiac Surgery*'),
    ('clinical',  4, 'Cardiology'),
    ('clinical',  5, 'Clinical Chemical Pathology**'),
    ('clinical',  6, 'Clinical Hematology**'),
    ('clinical',  7, 'Clinical Histopathology**'),
    ('clinical',  8, 'Clinical Pharmacology & Therapeutics'),
    ('clinical',  9, 'Dermatology'),
    ('clinical', 10, 'Diagnostic Radiology/Radiology'),
    ('clinical', 11, 'Family Dentistry'),
    ('clinical', 12, 'Family Medicine'),
    ('clinical', 13, 'Gastroenterology*'),
    ('clinical', 14, 'General Surgery*'),
    ('clinical', 15, 'Medicine*'),
    ('clinical', 16, 'Nephrology*'),
    ('clinical', 17, 'Neurology*'),
    ('clinical', 18, 'Neurosurgery*'),
    ('clinical', 19, 'Nuclear Medicine'),
    ('clinical', 20, 'Obstetrics and Gynecology'),
    ('clinical', 21, 'Operative Dentistry*'),
    ('clinical', 22, 'Ophthalmology'),
    ('clinical', 23, 'Oral/Oral & Maxillofacial Surgery*'),
    ('clinical', 24, 'Orthodontics*'),
    ('clinical', 25, 'Orthopedic Surgery*'),
    ('clinical', 26, 'Otorhinolaryngology (ENT)'),
    ('clinical', 27, 'Pain Medicine'),
    ('clinical', 28, 'Pediatrics'),
    ('clinical', 29, 'Pediatric Surgery*'),
    ('clinical', 30, 'Periodontology'),
    ('clinical', 31, 'Physical Medicine & Rehabilitation'),
    ('clinical', 32, 'Plastic Surgery*'),
    ('clinical', 33, 'Prosthodontics*'),
    ('clinical', 34, 'Psychiatry'),
    ('clinical', 35, 'Pulmonology*'),
    ('clinical', 36, 'Radiotherapy*'),
    ('clinical', 37, 'Rheumatology*'),
    ('clinical', 38, 'Thoracic Surgery*'),
    ('clinical', 39, 'Urology*'),
    -- ── §1b BASIC SUBJECTS — 19 numbered entries, verbatim. #13 and #19 are BOTH "Public
    --    Health": transcribed as printed and deduped by the GROUP BY above, so the duplication
    --    is recorded rather than silently corrected. ──────────────────────────────────────────
    ('basic',  1, 'Anatomy'),
    ('basic',  2, 'Biochemistry'),
    ('basic',  3, 'Chemical Pathology'),
    ('basic',  4, 'Clinical Oncology'),
    ('basic',  5, 'Community Medicine'),
    ('basic',  6, 'Forensic Medicine/Medical Jurisprudence'),
    ('basic',  7, 'Hematology'),
    ('basic',  8, 'Histopathology'),
    ('basic',  9, 'Microbiology'),
    ('basic', 10, 'Medical Education/Health Professions Education'),
    ('basic', 11, 'Occupational/Industrial Health'),
    ('basic', 12, 'School /Children Health'),
    ('basic', 13, 'Public Health'),
    ('basic', 14, 'Diet & Nutrition'),
    ('basic', 15, 'Dental & Oral Health'),
    ('basic', 16, 'Dental Public Health/Community Dentistry'),
    ('basic', 17, 'Pharmacology'),
    ('basic', 18, 'Physiology'),
    ('basic', 19, 'Public Health')
  ) AS v(subject_list, ordinal, printed)
) d
GROUP BY d.code
ON CONFLICT (code) DO UPDATE
SET display     = EXCLUDED.display,
    system      = EXCLUDED.system,
    is_bookable = EXCLUDED.is_bookable,
    source      = EXCLUDED.source,
    sort_order  = EXCLUDED.sort_order,
    updated_at  = now();

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (4b) THE ALIASES — AUTHORED BY THIS PROJECT, NOT BY PMDC. See the header.
--
--      Ordinary Pakistani patient-facing terms, so specialty-first discovery works on the first
--      keystroke ("child specialist" finds Pediatrics; "ENT" finds Otorhinolaryngology). Written by
--      the implementer, carrying no regulatory authority, correctable by the founder later
--      (07-UI-SPEC open item 7). Keyed by the DERIVED code so an alias can never attach to a code
--      that does not exist — a typo'd key simply matches no row and is caught by the (5) gate,
--      which counts how many aliased rows actually landed.
--
--      Only `is_bookable` specialties are aliased: aliases exist for patient SEARCH, and a patient
--      never searches for Anatomy.
-- ════════════════════════════════════════════════════════════════════════════════════════════
UPDATE public.specialties s
SET    aliases = a.terms, updated_at = now()
FROM (VALUES
  ('Pediatrics',                          ARRAY['child specialist','children doctor','baby doctor','kids doctor']),
  ('Pediatric Surgery',                   ARRAY['child surgeon','children surgeon']),
  ('Otorhinolaryngology (ENT)',           ARRAY['ent','ent specialist','ear nose throat','ear specialist','throat specialist']),
  ('Dermatology',                         ARRAY['skin specialist','skin doctor','skin']),
  ('Cardiology',                          ARRAY['heart specialist','heart doctor','cardiologist']),
  ('Cardiac Surgery',                     ARRAY['heart surgeon','bypass surgery']),
  ('Obstetrics and Gynecology',           ARRAY['gynecologist','lady doctor','women doctor','pregnancy','maternity','gynae']),
  ('Ophthalmology',                       ARRAY['eye specialist','eye doctor','eye']),
  ('Orthopedic Surgery',                  ARRAY['bone specialist','orthopedic','joint specialist','fracture']),
  ('Psychiatry',                          ARRAY['mental health specialist','psychiatrist','mental health']),
  ('Neurology',                           ARRAY['nerve specialist','brain doctor','neurologist']),
  ('Neurosurgery',                        ARRAY['brain surgeon','spine surgeon']),
  ('Nephrology',                          ARRAY['kidney specialist','dialysis','nephrologist']),
  ('Gastroenterology',                    ARRAY['stomach specialist','digestive specialist','liver specialist','gastro']),
  ('Pulmonology',                         ARRAY['chest specialist','lung specialist','asthma']),
  ('Urology',                             ARRAY['urologist','urine specialist','prostate']),
  ('General Surgery',                     ARRAY['surgeon','general surgeon','operation']),
  ('Medicine',                            ARRAY['physician','general physician','internal medicine','medical specialist']),
  ('Family Medicine',                     ARRAY['family doctor','general practitioner','gp','family physician']),
  ('Accident & Emergency',                ARRAY['emergency','casualty','accident and emergency','a and e']),
  ('Diagnostic Radiology/Radiology',      ARRAY['radiologist','x ray','ultrasound','scan','mri','ct scan']),
  ('Radiotherapy',                        ARRAY['radiation treatment','radiation oncology','cancer radiation']),
  ('Clinical Oncology',                   ARRAY['cancer specialist','oncologist','cancer','chemotherapy']),
  ('Rheumatology',                        ARRAY['arthritis specialist','joint pain specialist','rheumatologist']),
  ('Physical Medicine & Rehabilitation',  ARRAY['physiotherapy','physio','rehabilitation','physical therapy']),
  ('Pain Medicine',                       ARRAY['pain specialist','pain management']),
  ('Plastic Surgery',                     ARRAY['cosmetic surgery','plastic surgeon','burn surgery']),
  ('Thoracic Surgery',                    ARRAY['chest surgeon','lung surgeon']),
  ('Nuclear Medicine',                    ARRAY['nuclear scan','pet scan','thyroid scan']),
  ('Clinical Hematology',                 ARRAY['blood specialist','hematologist','anemia','thalassemia']),
  ('Clinical Chemical Pathology',         ARRAY['pathologist','lab specialist']),
  ('Clinical Histopathology',             ARRAY['biopsy specialist','histopathologist']),
  ('Clinical Pharmacology & Therapeutics', ARRAY['drug specialist','medication specialist']),
  ('Family Dentistry',                    ARRAY['dentist','dental','teeth','tooth doctor']),
  ('Operative Dentistry',                 ARRAY['dentist','tooth filling','cavity','root canal']),
  ('Orthodontics',                        ARRAY['braces','teeth straightening','orthodontist']),
  ('Prosthodontics',                      ARRAY['dentures','false teeth','dental implant']),
  ('Periodontology',                      ARRAY['gum specialist','gum disease','bleeding gums']),
  ('Oral/Oral & Maxillofacial Surgery',   ARRAY['dental surgeon','jaw surgery','tooth extraction','oral surgeon'])
) AS a(printed, terms)
WHERE s.code = authz.pmdc_specialty_code(a.printed);

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (5) THE SEED-INTEGRITY GATE — the counts are MEASURED here, not asserted in a comment.
--
--     `db reset` FAILS LOUDLY if the catalogue does not match the source's own printed shape. This
--     is what makes "no fabricated row" a property of the build rather than a promise: adding an
--     invented row, dropping a real one, or breaking the Public Health dedup all turn the migration
--     RED on the very next run. The numbers below come from the source document's own numbering
--     (39 clinical ordinals + 19 basic ordinals, of which basic #13 and #19 are the same subject).
-- ════════════════════════════════════════════════════════════════════════════════════════════
DO $$
DECLARE
  v_total      int;
  v_clinical   int;
  v_basic      int;
  v_public_hl  int;
  v_uncited    int;
  v_snomed     int;
  v_bookable   int;
  v_unbookable int;
  v_aliased    int;
BEGIN
  SELECT count(*) INTO v_total FROM public.specialties;

  SELECT count(*) INTO v_clinical
  FROM public.specialties WHERE position('clinical subjects #' in source) > 0;

  SELECT count(*) INTO v_basic
  FROM public.specialties WHERE position('basic subjects #' in source) > 0;

  SELECT count(*) INTO v_public_hl
  FROM public.specialties WHERE display = 'Public Health';

  SELECT count(*) INTO v_uncited
  FROM public.specialties
  WHERE position('pmdc.pk/Documents/law/Approved' in source) = 0 AND source <> 'PMDC approval';

  SELECT count(*) INTO v_snomed FROM public.specialties WHERE snomed_code IS NOT NULL;

  SELECT count(*) FILTER (WHERE is_bookable),
         count(*) FILTER (WHERE NOT is_bookable),
         count(*) FILTER (WHERE cardinality(aliases) > 0)
  INTO   v_bookable, v_unbookable, v_aliased
  FROM   public.specialties;

  -- 39 clinical + 19 basic ordinals, "Public Health" printed twice => 57 distinct rows.
  IF v_total <> 57 THEN
    RAISE EXCEPTION 'specialty_seed_shape: expected 57 distinct specialties, found %', v_total;
  END IF;

  IF v_clinical <> 39 THEN
    RAISE EXCEPTION 'specialty_seed_shape: expected 39 clinical-sourced rows, found %', v_clinical;
  END IF;

  -- 19 printed basic ordinals collapse to 18 distinct rows (the Public Health dedup).
  IF v_basic <> 18 THEN
    RAISE EXCEPTION 'specialty_seed_shape: expected 18 distinct basic-sourced rows, found %', v_basic;
  END IF;

  IF v_public_hl <> 1 THEN
    RAISE EXCEPTION 'specialty_seed_shape: "Public Health" must appear exactly once, found %', v_public_hl;
  END IF;

  IF v_uncited <> 0 THEN
    RAISE EXCEPTION 'specialty_seed_provenance: % row(s) carry no PMDC source locator (M-001)', v_uncited;
  END IF;

  -- DF-98: the column exists and stays empty until a licence exists.
  IF v_snomed <> 0 THEN
    RAISE EXCEPTION 'specialty_seed_snomed: snomed_code must be NULL on every row (DF-98), found % populated', v_snomed;
  END IF;

  -- M-017 in the migration itself: a gate TRUE for everything (or FALSE for everything) is not a
  -- gate. 39 clinical + Clinical Oncology = 40 bookable; the other 17 basic subjects are not.
  IF v_bookable <> 40 OR v_unbookable <> 17 THEN
    RAISE EXCEPTION 'specialty_seed_bookability: expected 40 bookable / 17 not, found % / %',
      v_bookable, v_unbookable;
  END IF;

  -- Every aliased key must have matched a real row: 39 alias entries are written in (4b).
  IF v_aliased <> 39 THEN
    RAISE EXCEPTION 'specialty_seed_aliases: expected 39 aliased rows, found % (a mis-keyed alias entry matches nothing)', v_aliased;
  END IF;

  IF EXISTS (SELECT 1 FROM public.specialties WHERE NOT is_bookable AND cardinality(aliases) > 0) THEN
    RAISE EXCEPTION 'specialty_seed_aliases: aliases are a patient-search convenience and belong only on bookable specialties';
  END IF;
END $$;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (6) public.api_set_practitioner_specialties — THE ONLY WRITER of practitioner_specialties.
--
--     Authority, and why it has two addressing modes:
--       • SELF  (p_practitioner_id NULL and p_for_user_id NULL) — an active doctor sets their own
--         specialties. If the caller has no practitioners row yet, one is created for them. That is
--         not new architecture: `…0066:154` (api_get_my_provider_badge) already resolves-or-creates
--         the caller's OWN practitioner self-row, and this follows that shipped idiom exactly. It
--         NEVER touches another practitioner's row.
--       • BY PRACTITIONER  (p_practitioner_id set) — the row must exist; authority is self OR an
--         admin (below).
--       • BY USER  (p_for_user_id set) — the admin approve-with-role path, which is the ONLY point
--         in the product where a doctor's specialties can be recorded at onboarding: at signup there
--         is no session and no practitioners row, so the doctor's declaration travels as signup
--         metadata and the approving admin commits it here. Requires `staff.manage` AND
--         authz.can_admin_user(target) — the same pair api_approve_staff_member itself enforces —
--         and the target must be a doctor. Resolves-or-creates the TARGET's practitioner row.
--
--     ⚠ M-003 — what ELSE can write this table? Nothing. `public.practitioner_specialties` has no
--     client INSERT/UPDATE/DELETE policy AND no write GRANT to anon/authenticated (section 3), so
--     this DEFINER function is the sole path. Both doors are proven shut behaviourally, and the
--     cross-doctor elevation (T-07-28) is proven refused, in specialty_discovery_test.sql.
--
--     Writes ONE authz.audit_log row naming the actor, the table and the resulting payload.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_set_practitioner_specialties(
  p_practitioner_id uuid,
  p_codes           text[],
  p_primary         text DEFAULT NULL,
  p_for_user_id     uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_target_uid uuid;
  v_prac       uuid;
  v_codes      text[];
  v_unknown    text[];
  v_is_self    boolean := false;
  v_is_admin   boolean := false;
  v_created    boolean := false;
  v_rows       jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_practitioner_id IS NOT NULL AND p_for_user_id IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;

  -- Specialty is MANDATORY for a doctor (D7-10): an empty or all-blank set is a refusal, never a
  -- silent "clear everything". Deduplicated and trimmed here so the caller cannot smuggle a
  -- duplicate through the primary-key check as two different strings.
  SELECT COALESCE(array_agg(DISTINCT btrim(c)), ARRAY[]::text[])
  INTO   v_codes
  FROM   unnest(COALESCE(p_codes, ARRAY[]::text[])) c
  WHERE  c IS NOT NULL AND btrim(c) <> '';

  IF cardinality(v_codes) = 0 THEN
    RAISE EXCEPTION 'specialties_required' USING ERRCODE = 'P0001';
  END IF;

  -- Every code must resolve in the catalogue. Reported as a NAMED set rather than a bare FK
  -- violation, so a client that sent a stale/invented code is told exactly which one (and cannot
  -- create one by sending it — see the (2) write posture).
  SELECT COALESCE(array_agg(c ORDER BY c), ARRAY[]::text[])
  INTO   v_unknown
  FROM   unnest(v_codes) c
  WHERE  NOT EXISTS (SELECT 1 FROM public.specialties s WHERE s.code = c AND s.active);

  IF cardinality(v_unknown) > 0 THEN
    RAISE EXCEPTION 'unknown_specialty_code: %', array_to_string(v_unknown, ', ')
      USING ERRCODE = 'P0001';
  END IF;

  IF p_primary IS NOT NULL AND NOT (btrim(p_primary) = ANY (v_codes)) THEN
    RAISE EXCEPTION 'primary_not_in_set' USING ERRCODE = 'P0001';
  END IF;

  -- ── Resolve the target and the authority ───────────────────────────────────────────────────
  IF p_practitioner_id IS NOT NULL THEN
    SELECT pr.id, pr.user_id INTO v_prac, v_target_uid
    FROM public.practitioners pr WHERE pr.id = p_practitioner_id;

    IF v_prac IS NULL THEN
      RAISE EXCEPTION 'practitioner_not_found' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    v_target_uid := COALESCE(p_for_user_id, v_uid);
    SELECT pr.id INTO v_prac
    FROM public.practitioners pr WHERE pr.user_id = v_target_uid;
  END IF;

  v_is_self := (v_target_uid = v_uid);

  IF NOT v_is_self THEN
    -- The admin branch: BOTH the capability and the reach over this specific user, which is the
    -- exact pair api_approve_staff_member enforces. `can_admin_user` is what keeps a clinic admin
    -- from editing another facility's doctor (M-017 — the branch is measured, not assumed, in
    -- specialty_discovery_test.sql).
    v_is_admin := (SELECT authz.has_permission('staff.manage', NULL))
                  AND (SELECT authz.can_admin_user(v_target_uid));

    IF NOT v_is_admin THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- The target must actually be a doctor — specialties are a doctor attribute (D7-10), and this
  -- also stops the self branch minting a practitioner row for a patient account.
  IF NOT EXISTS (
    SELECT 1 FROM authz.user_coarse_roles ucr
    WHERE ucr.user_id = v_target_uid
      AND ucr.role = 'doctor'
      AND ucr.status IN ('active', 'pending')
  ) THEN
    RAISE EXCEPTION 'target_not_doctor' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve-or-create the practitioner row (the `…0066:154` shipped idiom). Only reached for the
  -- caller themselves or for a target an admin has already been proven to command.
  IF v_prac IS NULL THEN
    INSERT INTO public.practitioners (user_id)
    VALUES (v_target_uid)
    ON CONFLICT (user_id) DO UPDATE SET updated_at = now()
    RETURNING id INTO v_prac;
    v_created := true;
  END IF;

  -- ── The write: replace the whole set, so "these are my specialties" means exactly that ──────
  DELETE FROM public.practitioner_specialties ps
  WHERE ps.practitioner_id = v_prac AND NOT (ps.specialty_code = ANY (v_codes));

  INSERT INTO public.practitioner_specialties (practitioner_id, specialty_code, is_primary, created_by)
  SELECT v_prac, c, (p_primary IS NOT NULL AND btrim(p_primary) = c), v_uid
  FROM   unnest(v_codes) c
  ON CONFLICT (practitioner_id, specialty_code) DO UPDATE
  SET    is_primary = EXCLUDED.is_primary;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'code',       ps.specialty_code,
           'display',    s.display,
           'is_primary', ps.is_primary
         ) ORDER BY ps.is_primary DESC, s.display), '[]'::jsonb)
  INTO   v_rows
  FROM   public.practitioner_specialties ps
  JOIN   public.specialties s ON s.code = ps.specialty_code
  WHERE  ps.practitioner_id = v_prac;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'practitioner_specialties',
    v_prac,
    'UPDATE',
    jsonb_build_object(
      'practitioner_id',      v_prac,
      'target_user_id',       v_target_uid,
      'via',                  CASE WHEN v_is_self THEN 'self' ELSE 'admin' END,
      'practitioner_created', v_created,
      'specialties',          v_rows
    )
  );

  RETURN jsonb_build_object(
    'practitioner_id',      v_prac,
    'practitioner_created', v_created,
    'specialties',          v_rows
  );
END;
$$;

COMMENT ON FUNCTION public.api_set_practitioner_specialties(uuid, text[], text, uuid) IS
  'D7-10 — the ONLY writer of public.practitioner_specialties. Replaces the practitioner''s whole '
  'specialty set (specialty is mandatory: an empty set is refused). Addressing: p_practitioner_id, '
  'or p_for_user_id for the admin approve-with-role path, or neither for self. Authority is self OR '
  'staff.manage + can_admin_user(target); the target must be a doctor. Resolves-or-creates the '
  'target practitioner row (the …0066 self-row idiom). Writes one authz.audit_log row.';

REVOKE ALL ON FUNCTION public.api_set_practitioner_specialties(uuid, text[], text, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_practitioner_specialties(uuid, text[], text, uuid)
  TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (7) authz.provider_search_rate_limit — the …0045 enumeration budget, for the directory search.
--     Bookkeeping, not PHI: no audit trigger, and `authz` is not PostgREST-exposed on top of the
--     explicit REVOKE (the audit gate scans the `public` schema only, so no allow-list entry is
--     needed for an authz table).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS authz.provider_search_rate_limit (
  user_id      uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  window_start timestamptz NOT NULL DEFAULT now(),
  call_count   integer NOT NULL DEFAULT 0
);

REVOKE ALL ON authz.provider_search_rate_limit FROM anon, authenticated;

COMMENT ON TABLE authz.provider_search_rate_limit IS
  'Per-caller rolling-hour budget for public.api_search_providers — the …0045 '
  'grantee_search_rate_limit shape. Written ONLY by that DEFINER RPC; clients have no path to it.';

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (7b) authz.practitioner_takes_appointments — the ONE definition of "publishes hours here".
--
--      SECURITY DEFINER for the same measured reason `…0115` gives for authz.facility_zone:
--      `p_practitioner_availability_select` (`…0115:482`) admits only someone who may EDIT the
--      template or who has facility access, and A PATIENT BROWSING FOR A DOCTOR IS NEITHER — an
--      invoker-rights version would see zero rows for the most common caller of discovery and
--      report every doctor as "not taking appointments". plpgsql, never plain SQL: the planner
--      inlines a plain-SQL definer function, stripping the definer context and re-triggering RLS in
--      the caller's context (the project's standing rule for definer helpers).
--
--      ⚠ The effective date is the FACILITY's own calendar day (D7-27), resolved through
--      authz.facility_zone — never the session's UTC day, which is the shipped `…0072` defect: for
--      a Pakistani clinic between 00:00 and 05:00 local, the server's date is YESTERDAY, so a rule
--      starting today would read as not-yet-effective.
--
--      It answers "does this doctor publish hours here", NOT "is a slot free" — see the
--      api_search_providers header for why the stronger claim is deliberately not made.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.practitioner_takes_appointments(
  p_practitioner_id uuid,
  p_organization_id uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_found boolean;
BEGIN
  IF p_practitioner_id IS NULL THEN
    RETURN false;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.practitioner_availability pa
    WHERE pa.practitioner_id = p_practitioner_id
      AND pa.active
      AND (p_organization_id IS NULL OR pa.organization_id = p_organization_id)
      AND pa.effective_from
            <= (now() AT TIME ZONE authz.facility_zone(pa.organization_id))::date
      AND (pa.effective_to IS NULL
           OR pa.effective_to
                >= (now() AT TIME ZONE authz.facility_zone(pa.organization_id))::date)
  ) INTO v_found;

  RETURN v_found;
END;
$$;

COMMENT ON FUNCTION authz.practitioner_takes_appointments(uuid, uuid) IS
  'D7-09 — TRUE iff the practitioner has an ACTIVE, currently-effective availability rule (at '
  'p_organization_id, or anywhere when NULL), evaluated against the FACILITY''s calendar date '
  '(D7-27). The single definition of the discovery "taking appointments" flag, so the specialty, '
  'provider and facility branches can never disagree. DEFINER-internal: no client EXECUTE.';

REVOKE ALL ON FUNCTION authz.practitioner_takes_appointments(uuid, uuid)
  FROM PUBLIC, anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (8) public.api_search_providers — THE THREE DISCOVERY PATHS (D7-09).
--
--     Modes, all three of which the booking flow's step 1 offers:
--       'specialty' — the patient's natural mental model and the UI default. Returns BOOKABLE
--                     specialties only. With p_specialty_code set it narrows to that specialty's
--                     doctors, which is the "tap a specialty -> see its doctors" step.
--       'provider'  — search a doctor by name.
--       'facility'  — browse clinics that actually have doctors taking appointments.
--
--     ── Enumeration resistance, copied from `…0045` (T-07-26) ───────────────────────────────
--       1. Only ACTIVE `doctor`-role accounts with a practitioners row are reachable. Patients are
--          never searchable, so this cannot become a patient-existence oracle.
--       2. LIKE metacharacters in the query are ESCAPED, so '%%%' cannot enumerate the directory.
--       3. Provider-name queries require >= 3 characters. Specialty and facility browsing with an
--          empty query IS legitimate (a public directory of clinics and a published specialty list),
--          which is why only the provider branch carries the minimum.
--       4. LIMIT 20 per branch; 120 calls / rolling hour / caller, charged BEFORE any matching work
--          so a rejected or too-short query still consumes budget.
--
--     ── The projection carries NON-PHI LABELS ONLY (T-07-26) ────────────────────────────────
--     Name, specialty displays, clinic name/type, and a boolean. NEVER email, phone, CNIC, badge
--     token, or anything clinical. `profiles.display_name` is the same string `…0045` already
--     discloses to any signed-in user. Proven by an assertion that the seeded doctor's own email
--     string appears NOWHERE in the returned payload, not by reading this comment.
--
--     ── What `taking_appointments` MEANS, exactly (deliberately not over-claimed) ────────────
--     TRUE iff the doctor has at least one ACTIVE, currently-effective `practitioner_availability`
--     rule (evaluated against the FACILITY's own calendar date — D7-27, via authz.facility_zone —
--     never the server's UTC day, which is the shipped `…0072` defect). It means "this doctor
--     publishes hours here", NOT "a free slot exists": free/busy is a per-day compute owned by
--     public.api_get_available_slots, and running it per candidate across a 14-day horizon inside a
--     type-ahead search would be an unbounded cost. The booking flow's time step (step 2) is where
--     the real free times come from. Calling this flag "next free" would be a claim the query does
--     not make.
--
--     No audit row is written: nothing here crosses a PHI boundary and a per-keystroke search would
--     flood authz.audit_log — the same reasoning, stated the same way, as `…0045:44` and
--     `…0115` api_get_available_slots. The rate-limit table is the forensic signal.
--
--     RETURNs a jsonb ARRAY always — never null, never an object — so the client has no empty-vs-
--     error ambiguity (`…0045:184`).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_search_providers(
  p_query           text,
  p_mode            text,
  p_organization_id uuid DEFAULT NULL,
  p_specialty_code  text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
-- Deliberately VOLATILE (the `…0045` api_search_consent_grantees stance, which is also not marked
-- STABLE): the rate-limit upsert below is a WRITE, and `supabase db lint` rejects an INSERT inside a
-- non-volatile function outright — "INSERT is not allowed in a non volatile function" (0A000).
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_calls  integer;
  v_q      text;
  v_like   text;
  v_result jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF p_mode IS NULL OR p_mode NOT IN ('specialty', 'provider', 'facility') THEN
    RAISE EXCEPTION 'invalid_mode' USING ERRCODE = 'P0001';
  END IF;

  -- Charged BEFORE any matching work (the …0045 stance): an enumerator cannot probe for free.
  -- Atomic under concurrency — ON CONFLICT on the PK, never count-then-insert.
  INSERT INTO authz.provider_search_rate_limit AS rl (user_id, window_start, call_count)
  VALUES (v_uid, now(), 1)
  ON CONFLICT (user_id) DO UPDATE
  SET window_start = CASE WHEN now() - rl.window_start > interval '1 hour'
                          THEN now() ELSE rl.window_start END,
      call_count   = CASE WHEN now() - rl.window_start > interval '1 hour'
                          THEN 1 ELSE rl.call_count + 1 END
  RETURNING call_count INTO v_calls;

  IF v_calls > 120 THEN
    RAISE EXCEPTION 'rate_limited' USING ERRCODE = 'P0001';
  END IF;

  -- Normalise before comparing (real-world text): trim + fold case. Both sides of every comparison
  -- below go through lower(), and stored aliases are constrained lower-case, so matching never
  -- depends on how the patient capitalised what they typed.
  v_q := lower(btrim(COALESCE(p_query, '')));
  -- Escape LIKE metacharacters so a wildcard-laden "query" cannot bypass the minimum-length rule
  -- and walk the directory (`…0045:120`).
  v_like := '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%';

  -- ══════════════════════════════════════════════════════════════════════════════════════════
  -- specialty mode — BOOKABLE specialties only, with how many doctors are taking appointments.
  -- With no query the list is ordered by that count first: a genuinely useful "common specialties"
  -- prompt list derived from live data, rather than a hand-picked "popular" set nobody sourced.
  -- ══════════════════════════════════════════════════════════════════════════════════════════
  IF p_mode = 'specialty' THEN
    SELECT COALESCE(jsonb_agg(sub.obj ORDER BY sub.doctor_count DESC, sub.display), '[]'::jsonb)
    INTO v_result
    FROM (
      SELECT
        s.display,
        d.doctor_count,
        jsonb_build_object(
          'type',                'specialty',
          'code',                s.code,
          'display',             s.display,
          -- The alias that actually matched the query, so the row can say "also called {…}"
          -- honestly; else the first seeded alias as a general hint; else null.
          'alias_hint',          COALESCE(
                                   (SELECT a FROM unnest(s.aliases) a
                                     WHERE v_q <> '' AND position(v_q in a) > 0
                                     ORDER BY length(a) LIMIT 1),
                                   (SELECT a FROM unnest(s.aliases) a ORDER BY length(a) LIMIT 1)
                                 ),
          'doctor_count',        d.doctor_count
        ) AS obj
      FROM public.specialties s
      CROSS JOIN LATERAL (
        SELECT count(DISTINCT pr.id)::int AS doctor_count
        FROM public.practitioner_specialties ps
        JOIN public.practitioners pr        ON pr.id = ps.practitioner_id AND pr.active
        JOIN authz.user_coarse_roles ucr    ON ucr.user_id = pr.user_id
                                           AND ucr.role = 'doctor' AND ucr.status = 'active'
        WHERE ps.specialty_code = s.code
          AND authz.practitioner_takes_appointments(pr.id, p_organization_id)
      ) d
      WHERE s.is_bookable            -- the D7-10 gate: a basic-science subject never surfaces here
        AND s.active
        AND (
          v_q = ''
          OR lower(s.display) LIKE v_like ESCAPE '\'
          OR EXISTS (SELECT 1 FROM unnest(s.aliases) a WHERE a LIKE v_like ESCAPE '\')
        )
      -- Rank BEFORE truncating: a LIMIT applied ahead of the ordering would take an arbitrary 20
      -- and only then sort them, which is exactly how a "most useful first" list becomes a lie.
      ORDER BY d.doctor_count DESC, s.display
      LIMIT 20
    ) sub;

  -- ══════════════════════════════════════════════════════════════════════════════════════════
  -- provider mode — doctors by name, optionally narrowed to one specialty and/or one facility.
  -- ══════════════════════════════════════════════════════════════════════════════════════════
  ELSIF p_mode = 'provider' THEN
    -- The 3-character minimum applies to a NAME search only. A specialty-narrowed browse (the
    -- "tap Pediatrics -> list its doctors" step) legitimately carries no query at all.
    IF v_q <> '' AND length(v_q) < 3 THEN
      RAISE EXCEPTION 'query_too_short' USING ERRCODE = 'P0001';
    END IF;

    SELECT COALESCE(jsonb_agg(sub.obj ORDER BY sub.label), '[]'::jsonb)
    INTO v_result
    FROM (
      SELECT
        p.display_name AS label,
        jsonb_build_object(
          'type',                'provider',
          'practitioner_id',     pr.id,
          'label',               p.display_name,
          'specialties',         COALESCE((
                                   SELECT jsonb_agg(s2.display ORDER BY ps2.is_primary DESC, s2.display)
                                   FROM public.practitioner_specialties ps2
                                   JOIN public.specialties s2 ON s2.code = ps2.specialty_code
                                   WHERE ps2.practitioner_id = pr.id
                                 ), '[]'::jsonb),
          'organizations',       COALESCE((
                                   SELECT jsonb_agg(DISTINCT jsonb_build_object(
                                            'id',   f.id,
                                            'name', f.name,
                                            'type', f.type))
                                   FROM public.practitioner_availability pa
                                   JOIN public.facilities f ON f.id = pa.organization_id
                                   WHERE pa.practitioner_id = pr.id
                                     AND pa.active
                                     AND (p_organization_id IS NULL OR pa.organization_id = p_organization_id)
                                 ), '[]'::jsonb),
          'taking_appointments', authz.practitioner_takes_appointments(pr.id, p_organization_id)
        ) AS obj
      FROM public.practitioners pr
      JOIN public.profiles p           ON p.id = pr.user_id
      JOIN authz.user_coarse_roles ucr ON ucr.user_id = pr.user_id
                                      AND ucr.role = 'doctor' AND ucr.status = 'active'
      WHERE pr.active
        AND p.display_name IS NOT NULL          -- a nameless row is not directory-resolvable
        AND (v_q = '' OR lower(p.display_name) LIKE v_like ESCAPE '\')
        AND (p_specialty_code IS NULL OR EXISTS (
              SELECT 1 FROM public.practitioner_specialties ps
              WHERE ps.practitioner_id = pr.id AND ps.specialty_code = p_specialty_code))
        AND (p_organization_id IS NULL OR EXISTS (
              SELECT 1 FROM public.practitioner_availability pa
              WHERE pa.practitioner_id = pr.id
                AND pa.organization_id = p_organization_id
                AND pa.active))
      ORDER BY p.display_name
      LIMIT 20
    ) sub;

  -- ══════════════════════════════════════════════════════════════════════════════════════════
  -- facility mode — active clinics, with how many doctors are taking appointments there. Browsing
  -- with an empty query is legitimate (a small, public-directory-ish set — the `…0045:37` stance).
  -- ══════════════════════════════════════════════════════════════════════════════════════════
  ELSE
    SELECT COALESCE(jsonb_agg(sub.obj ORDER BY sub.doctor_count DESC, sub.label), '[]'::jsonb)
    INTO v_result
    FROM (
      SELECT
        f.name AS label,
        d.doctor_count,
        jsonb_build_object(
          'type',         'facility',
          'id',           f.id,
          'label',        f.name,
          'sublabel',     f.type,
          'doctor_count', d.doctor_count
        ) AS obj
      FROM public.facilities f
      CROSS JOIN LATERAL (
        SELECT count(DISTINCT pr.id)::int AS doctor_count
        FROM public.practitioners pr
        JOIN authz.user_coarse_roles ucr ON ucr.user_id = pr.user_id
                                        AND ucr.role = 'doctor' AND ucr.status = 'active'
        WHERE pr.active
          AND authz.practitioner_takes_appointments(pr.id, f.id)
          AND (p_specialty_code IS NULL OR EXISTS (
                SELECT 1 FROM public.practitioner_specialties ps
                WHERE ps.practitioner_id = pr.id AND ps.specialty_code = p_specialty_code))
      ) d
      WHERE f.status = 'active'
        AND (v_q = '' OR lower(f.name) LIKE v_like ESCAPE '\')
      ORDER BY d.doctor_count DESC, f.name
      LIMIT 20
    ) sub;
  END IF;

  RETURN COALESCE(v_result, '[]'::jsonb);
END;
$$;

COMMENT ON FUNCTION public.api_search_providers(text, text, uuid, text) IS
  'APPT-01 / D7-09 — the three discovery paths (specialty-first, provider-first, facility-first) '
  'behind the booking flow''s step 1. Only is_bookable specialties surface to patients. '
  'Enumeration-resistant on the `…0045` shape: escaped LIKE metacharacters, a 3-char minimum on '
  'name search, LIMIT 20 per branch, 120 calls/hour/caller. Projects NON-PHI labels only — never '
  'email, phone or CNIC. Always returns a jsonb ARRAY.';

REVOKE ALL ON FUNCTION public.api_search_providers(text, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_search_providers(text, text, uuid, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (9) public.api_list_admin_users — ADDITIVE: surface what a doctor declared, and what is recorded.
--
--     `…0016` is append-only (D-02), so the roster RPC is re-declared here with TWO NEW KEYS and
--     everything else byte-identical to the shipped definition:
--       • `requested_specialties` — what the DOCTOR DECLARED AT SIGN-UP, carried in the same
--         `auth.users.raw_user_meta_data` envelope that already carries `requested_role`. ⚠ It is
--         CLIENT-SUPPLIED and therefore a CLAIM, never authority — exactly like requested_role. The
--         admin confirms it at approval; nothing downstream reads it. It is coerced defensively
--         (jsonb_typeof check) so a malformed or hostile metadata value cannot break the roster for
--         every admin. It is read from raw_user_meta_data rather than user_coarse_roles precisely
--         because api_approve_staff_member CLEARS the request columns on approval, and the admin
--         should still be able to see what was asked for afterwards.
--       • `specialties` — what is actually RECORDED in public.practitioner_specialties today. The
--         claim and the fact, side by side, so an admin can tell them apart.
--     Additive keys only: existing clients that read `role`/`status`/`overrides` are unaffected.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_list_admin_users()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_caller uuid;
  v_result jsonb;
BEGIN
  v_caller := (SELECT auth.uid());
  IF v_caller IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(u_row ORDER BY u_row->>'email'), '[]'::jsonb)
  INTO   v_result
  FROM (
    SELECT jsonb_build_object(
             'id',           ucr.user_id,
             'email',        au.email,
             'display_name', pr.display_name,
             'role',         ucr.role,
             'status',       ucr.status,
             'requested_role',      ucr.requested_role,
             'role_request_reason', ucr.role_request_reason,
             -- CLIENT-SUPPLIED CLAIM (see the section header). Only an actual jsonb array is
             -- passed through; anything else becomes an empty array rather than a broken roster.
             'requested_specialties', CASE
               WHEN jsonb_typeof(au.raw_user_meta_data -> 'requested_specialties') = 'array'
                 THEN au.raw_user_meta_data -> 'requested_specialties'
               ELSE '[]'::jsonb
             END,
             -- The RECORDED fact.
             'specialties', COALESCE((
               SELECT jsonb_agg(jsonb_build_object(
                        'code',       ps.specialty_code,
                        'display',    s.display,
                        'is_primary', ps.is_primary
                      ) ORDER BY ps.is_primary DESC, s.display)
               FROM   public.practitioner_specialties ps
               JOIN   public.specialties s     ON s.code = ps.specialty_code
               JOIN   public.practitioners prc ON prc.id = ps.practitioner_id
               WHERE  prc.user_id = ucr.user_id
             ), '[]'::jsonb),
             'overrides',    COALESCE((
               SELECT jsonb_agg(jsonb_build_object(
                        'permission',  o.permission,
                        'effect',      o.effect,
                        'facility_id', o.facility_id
                      ) ORDER BY o.permission)
               FROM   authz.user_permission_overrides o
               WHERE  o.user_id = ucr.user_id
             ), '[]'::jsonb)
           ) AS u_row
    FROM   authz.user_coarse_roles ucr
    JOIN   auth.users au       ON au.id = ucr.user_id
    LEFT   JOIN public.profiles pr ON pr.id = ucr.user_id
    WHERE  authz.can_admin_user(ucr.user_id)   -- super_admin → all; facility admin → own-facility
  ) scoped;

  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_admin_users() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_admin_users() TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (10) public.api_list_specialties — the ONBOARDING PICKER's source of truth.
--
--      ⚠ WHY THIS IS GRANTED TO `anon`, deliberately and narrowly.
--      Specialty is captured on the DOCTOR REGISTRATION screen, and with email confirmation ON
--      there is no session at sign-up AT ALL — `auth.uid()` is NULL and `p_specialties_select`
--      (which gates on authz.is_active) admits nothing. A picker that cannot read the catalogue
--      would leave exactly two options: ship a hand-maintained copy of the list inside the Flutter
--      app (a second, drifting, unsourced catalogue — the precise failure D7-40 exists to prevent),
--      or drop the capture. Neither is acceptable, so the catalogue is readable pre-auth.
--
--      What that actually discloses: 57 rows of a PUBLISHED GOVERNMENT REGULATION. No patient
--      data, no user data, no facility data, nothing enumerable — the same list any citizen can
--      download from pmdc.pk. This is a NARROW RPC rather than a table GRANT to anon on purpose:
--      it projects code/display/aliases/is_bookable/sort_order and NOTHING else, so a column added
--      to public.specialties later is not silently exposed to anonymous callers (M-048 — a new
--      column is exactly the kind of delta that voids a prior review).
--
--      p_bookable_only exists for the PATIENT-facing prompt list; the ONBOARDING picker passes
--      false, because a doctor may legitimately hold a basic-science subject (an Anatomy
--      professor is a real doctor) — bookability governs DISCOVERY, not who may hold a specialty.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_list_specialties(p_bookable_only boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_result jsonb;
BEGIN
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'code',        s.code,
           'display',     s.display,
           'aliases',     to_jsonb(s.aliases),
           'is_bookable', s.is_bookable,
           'sort_order',  s.sort_order
         ) ORDER BY s.display), '[]'::jsonb)
  INTO   v_result
  FROM   public.specialties s
  WHERE  s.active
    AND (NOT COALESCE(p_bookable_only, false) OR s.is_bookable);

  RETURN v_result;
END;
$$;

COMMENT ON FUNCTION public.api_list_specialties(boolean) IS
  'D7-10 — the specialty picker''s catalogue, ordered by display name. Granted to anon BECAUSE the '
  'doctor-registration capture runs before any session exists; it discloses only a published PMDC '
  'regulation''s list (code/display/aliases/is_bookable/sort_order) and never the provenance '
  'string or any user, patient or facility data. p_bookable_only=false for onboarding (a doctor '
  'may hold a basic-science subject); true for patient-facing prompts.';

REVOKE ALL ON FUNCTION public.api_list_specialties(boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.api_list_specialties(boolean) TO anon, authenticated;
