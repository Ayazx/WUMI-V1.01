-- Migration 049 (Phase 3, Plan 03-02) — public.allergy_intolerances + public.conditions
-- (FHIR AllergyIntolerance / Condition, patient- OR clinician-asserted) — the PAT-05 integrity
-- discriminator lands here.
--
-- ── Why these two tables (D3-14/D3-15, PAT-02/PAT-05) ───────────────────────────────────────
-- Phase 3 lets a patient record their OWN allergies / self-reported conditions / blood group as
-- structured, coded facts (search-not-free-type against public.codes), separate from and never
-- mixed with clinician-authored facts. FHIR AllergyIntolerance/Condition already carry an
-- `asserter` (Patient|Practitioner) + `verificationStatus` — so PAT-05 ("a patient cannot forge
-- or erase a clinician-authored fact") falls straight out of the model: the patient-write RLS is
-- gated on `asserter='patient'`, and NO policy admits a client write to an `asserter='practitioner'`
-- row (the clinician write path — permission + has_patient_access — is added in Phase 4).
--
-- ── Uniform clinical-table template (EXACT copy of …0033 observation, lines 91–144) ─────────
-- Each new PHI table follows the repo's uniform shape: patient_id FK ON DELETE CASCADE; typed
-- FHIR columns; an encrypted free-text `note_cipher` (D2-17, written via authz.encrypt_phi, read
-- only inside a DEFINER RPC via authz.decrypt_phi); a composite `(code_system, code_code)` FK to
-- public.codes (the "search, not free-type" mechanism — a typo'd/retired code is REJECTED at
-- INSERT); ENABLE ROW LEVEL SECURITY; a self-or-bypass SELECT policy (owner sees own rows; a
-- cross-actor read goes through the audited RPC that sets wumi.bypass_audit_lock); a table-level
-- GRANT; an AFTER INSERT/UPDATE/DELETE `authz.audit_row()` trigger (every PHI write is audited,
-- actor captured server-side from auth.uid()); idx on patient_id + every FK.
--
-- ── The ONE delta vs every other clinical table — the PAT-05 patient-write policies ──────────
-- Unlike encounters/observations/etc. (which have NO patient write policy — clinician-authored,
-- REC-03), these two tables DO give the patient a write path, but ONLY to their own
-- self-asserted rows: INSERT/UPDATE/DELETE each `WITH CHECK/USING (is_patient_self(patient_id)
-- AND asserter='patient')`. There is deliberately NO patient policy for asserter='practitioner'
-- rows → a clinician-recorded allergy is READ-ONLY to the patient (an UPDATE/DELETE silently
-- affects 0 rows — the RLS deny is the integrity guarantee, PAT-05 / T-03-05).
--
-- ── Blood group is an asserted coded FACT ROW, not a patients column (RESEARCH.md A5, D3-13) ──
-- Blood group is modelled as a `public.conditions` row under a local `urn:wumi:clinical-fact`
-- code system (e.g. code 'blood-group', display carries the ABO/Rh value), so it carries an
-- `asserter` and is hospital-settable-then-revertible later (Phase 8). It is deliberately NOT a
-- `patients.blood_group` column — a column has no asserter and breaks the Phase-8 hospital-set +
-- revert-to-patient-value path. The catalog code is seeded below (idempotent) so the fact row
-- FK-validates. (Documented for the founder in 03-02-SUMMARY.md.)
--
-- ── Vault seam (fix-everywhere, added by Plan 03-10 …0055 — NOT here) ────────────────────────
-- allergy_intolerances + conditions are vaultable: Plan 03-10 appends
-- `AND NOT authz.is_vault_blocked('allergy'|'condition', <table>.id, patient_id)` to each
-- self-or-bypass SELECT policy below (the shared 7-table deny). This migration leaves the plain
-- self-or-bypass policy — do NOT hard-code Vault logic here (a partial rollout is a hole; the
-- single shared helper lands atomically in …0055).
--
-- Depends on: migration 020 (public.patients), migration 018 (authz.audit_row), migration 017
-- (authz.encrypt_phi / decrypt_phi — narrative column), migration 025 (authz.is_active /
-- is_patient_self), migration 028 (public.code_systems / public.codes — composite FK targets),
-- migration 030 (public.encounters — source_encounter_id FK target), migration …0050 (the
-- urn:wumi:allergen catalog the allergy rows are coded against; applies BEFORE this file's seed
-- guard fires in seed.sql, and independently of this DDL). Portable standard SQL (D-02):
-- idempotent (IF NOT EXISTS / ON CONFLICT DO NOTHING / DROP POLICY IF EXISTS); no secrets.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (0) Register the local clinical-fact code system + the blood-group code (RESEARCH.md A5).
--     Blood group is a coded asserted fact, not a patients column — the code must exist so the
--     conditions row FK-validates. Local URI (mirrors urn:wumi:formulary / urn:wumi:allergen,
--     …0028) — NOT SNOMED (DF-43 license gate; no fabricated codes, ENGINEERING.md §2).
-- ════════════════════════════════════════════════════════════════════════════════════════════
INSERT INTO public.code_systems (system, title, version) VALUES
  ('urn:wumi:clinical-fact', 'Wumi Health Local Clinical-Fact Catalog (patient-assertable facts; e.g. blood group)', 'v1')
ON CONFLICT (system) DO NOTHING;

INSERT INTO public.codes (system, code, display) VALUES
  ('urn:wumi:clinical-fact', 'blood-group', 'Blood group (ABO/Rh)')
ON CONFLICT (system, code) DO NOTHING;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.allergy_intolerances — FHIR AllergyIntolerance (patient- OR clinician-asserted).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.allergy_intolerances (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id           uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  -- coded substance/allergen (system|code|display), FK-validated against public.codes
  code_system          text,
  code_code            text,
  code_display         text,
  clinical_status      text CHECK (clinical_status IN ('active', 'inactive', 'resolved')),
  verification_status  text NOT NULL DEFAULT 'unconfirmed'
                         CHECK (verification_status IN (
                           'unconfirmed', 'presumed', 'confirmed', 'refuted', 'entered-in-error'
                         )),
  asserter             text NOT NULL CHECK (asserter IN ('patient', 'practitioner')),  -- PAT-05 discriminator
  recorder_user_id     uuid REFERENCES auth.users(id),
  recorded_date        timestamptz NOT NULL DEFAULT now(),
  source_encounter_id  uuid REFERENCES public.encounters(id),   -- link-to-source-visit (D3-16 drill-down)
  note_cipher          bytea,                                    -- authz.encrypt_phi(note) — free-text (D2-17)
  fhir_extensions      jsonb,
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT allergy_intolerances_code_fk
    FOREIGN KEY (code_system, code_code)
    REFERENCES public.codes (system, code)
);

CREATE INDEX IF NOT EXISTS idx_allergy_intolerances_patient_id
  ON public.allergy_intolerances (patient_id);
CREATE INDEX IF NOT EXISTS idx_allergy_intolerances_source_encounter_id
  ON public.allergy_intolerances (source_encounter_id);
-- NO GIN on fhir_extensions — not queried yet (REC default, deliberate).

ALTER TABLE public.allergy_intolerances ENABLE ROW LEVEL SECURITY;

-- ── SELECT: self-or-bypass (owner sees own; a cross-actor read goes through the audited RPC that
--    sets wumi.bypass_audit_lock). The Vault deny predicate is appended in …0055 (fix-everywhere). ─
DROP POLICY IF EXISTS p_allergy_intolerances_select ON public.allergy_intolerances;
CREATE POLICY p_allergy_intolerances_select ON public.allergy_intolerances
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      -- initPlan-wrapped current_setting (matches the …0047 advisor-hardening of all clinical
      -- SELECT policies — evaluated once per query, not per row; keeps the cloud advisor clean).
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

-- ── PATIENT write (the PAT-05 delta): the patient may INSERT/UPDATE/DELETE ONLY their own
--    self-asserted rows. NO policy admits a client write to an asserter='practitioner' row →
--    clinician facts are read-only to the patient. (Clinician write = Phase 4.) ────────────────
DROP POLICY IF EXISTS p_allergy_intolerances_patient_insert ON public.allergy_intolerances;
CREATE POLICY p_allergy_intolerances_patient_insert ON public.allergy_intolerances
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_patient_self(patient_id))
    AND asserter = 'patient'
  );

DROP POLICY IF EXISTS p_allergy_intolerances_patient_update ON public.allergy_intolerances;
CREATE POLICY p_allergy_intolerances_patient_update ON public.allergy_intolerances
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_patient_self(patient_id))
    AND asserter = 'patient'
  )
  WITH CHECK (
    (SELECT authz.is_patient_self(patient_id))
    AND asserter = 'patient'
  );

DROP POLICY IF EXISTS p_allergy_intolerances_patient_delete ON public.allergy_intolerances;
CREATE POLICY p_allergy_intolerances_patient_delete ON public.allergy_intolerances
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_patient_self(patient_id))
    AND asserter = 'patient'
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.allergy_intolerances TO authenticated;

CREATE TRIGGER allergy_intolerances_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.allergy_intolerances
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.conditions — FHIR Condition (self-reported / clinician-diagnosed), same asserter
--     shape (RESEARCH.md A4). Adds onset_* columns; ICD-10 is the typical code system, but the
--     composite FK admits any seeded code system (incl. urn:wumi:clinical-fact for blood group).
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.conditions (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id           uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  -- coded condition (ICD-10 typically; system|code|display), FK-validated against public.codes
  code_system          text,
  code_code            text,
  code_display         text,
  clinical_status      text CHECK (clinical_status IN (
                         'active', 'recurrence', 'relapse', 'inactive', 'remission', 'resolved'
                       )),
  verification_status  text NOT NULL DEFAULT 'unconfirmed'
                         CHECK (verification_status IN (
                           'unconfirmed', 'provisional', 'differential', 'confirmed', 'refuted', 'entered-in-error'
                         )),
  asserter             text NOT NULL CHECK (asserter IN ('patient', 'practitioner')),  -- PAT-05 discriminator
  recorder_user_id     uuid REFERENCES auth.users(id),
  recorded_date        timestamptz NOT NULL DEFAULT now(),
  onset_date           timestamptz,   -- FHIR Condition.onset[x] (dateTime shape — the common case)
  abatement_date       timestamptz,   -- FHIR Condition.abatement[x] (resolved-on, when known)
  source_encounter_id  uuid REFERENCES public.encounters(id),   -- link-to-source-visit (D3-16 drill-down)
  note_cipher          bytea,                                    -- authz.encrypt_phi(note) — free-text (D2-17)
  fhir_extensions      jsonb,
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT conditions_code_fk
    FOREIGN KEY (code_system, code_code)
    REFERENCES public.codes (system, code)
);

CREATE INDEX IF NOT EXISTS idx_conditions_patient_id
  ON public.conditions (patient_id);
CREATE INDEX IF NOT EXISTS idx_conditions_source_encounter_id
  ON public.conditions (source_encounter_id);

ALTER TABLE public.conditions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_conditions_select ON public.conditions;
CREATE POLICY p_conditions_select ON public.conditions
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      -- initPlan-wrapped current_setting (matches the …0047 advisor-hardening of all clinical
      -- SELECT policies — evaluated once per query, not per row; keeps the cloud advisor clean).
      OR (SELECT current_setting('wumi.bypass_audit_lock', true)) = 'true'
    )
  );

DROP POLICY IF EXISTS p_conditions_patient_insert ON public.conditions;
CREATE POLICY p_conditions_patient_insert ON public.conditions
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_patient_self(patient_id))
    AND asserter = 'patient'
  );

DROP POLICY IF EXISTS p_conditions_patient_update ON public.conditions;
CREATE POLICY p_conditions_patient_update ON public.conditions
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_patient_self(patient_id))
    AND asserter = 'patient'
  )
  WITH CHECK (
    (SELECT authz.is_patient_self(patient_id))
    AND asserter = 'patient'
  );

DROP POLICY IF EXISTS p_conditions_patient_delete ON public.conditions;
CREATE POLICY p_conditions_patient_delete ON public.conditions
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_patient_self(patient_id))
    AND asserter = 'patient'
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.conditions TO authenticated;

CREATE TRIGGER conditions_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.conditions
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
