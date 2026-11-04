-- Migration 033 — public.observations (FHIR Observation, D2-07/08) — the polymorphic value[x]
-- table, uniform template.
--
-- ── Typed value[x] (Pitfall 7 — settle FHIR depth, not one TEXT column) ─────────────────────
-- FHIR Observation.value[x] is a CHOICE type. We store it as typed columns + a `value_type`
-- discriminator (RESEARCH.md Code Examples lines 560-562): value_quantity numeric + value_unit
-- text + value_string text + value_codeable jsonb (long-tail export escape hatch) + value_type.
--
-- ── value_codeable validated (M4 review finding) ────────────────────────────────────────────
-- A bare `value_codeable jsonb` cannot be FK-validated (jsonb isn't a composite-FK target), so a
-- typo'd/retired coded RESULT (e.g. a qualitative lab flag like "positive"/"reactive" coded
-- against LOINC answer lists) would silently slip through as free JSON. We add typed
-- `value_codeable_system text` + `value_codeable_code text` alongside the jsonb column, with a
-- composite FK to public.codes AND a CHECK that when value_type='codeable' those typed columns
-- are NON-NULL — a bad/typo coded result is REJECTED at INSERT (M4). The `value_codeable jsonb`
-- column is retained ONLY for the FHIR-export long tail (extra CodeableConcept fields beyond
-- system/code/display); it is not itself the validation surface.
--
-- `code` (Observation.code, e.g. the LOINC test being measured) is ALSO composite-FK validated
-- against public.codes — a bad/typo'd test code is rejected the same way.
--
-- `note` is the sensitive free-text narrative — encrypted via authz.encrypt_phi (D2-17).
--
-- ── observation.write permission seed ───────────────────────────────────────────────────────
-- Depends on: migration 020 (public.patients), migration 018 (authz.audit_row), migration 017
-- (authz.encrypt_phi), migration 019 (public.facilities), migration 029 (public.practitioners),
-- migration 030 (public.encounters FK target), migration 028 (public.codes — code AND
-- value_codeable composite FK targets). Portable standard SQL (D-02): idempotent; no secrets.

INSERT INTO authz.permissions (permission, description) VALUES
  ('observation.write', 'Record clinical observations (vitals/labs) for a patient')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('doctor',         'observation.write'),
  ('nurse',          'observation.write'),
  ('lab_technician', 'observation.write'),
  ('lab_admin',      'observation.write')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE public.observations (
  id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id               uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  organization_id          uuid REFERENCES public.facilities(id),
  encounter_id             uuid REFERENCES public.encounters(id),
  performer_id             uuid REFERENCES public.practitioners(id),
  status                   text NOT NULL CHECK (status IN (
                             'registered', 'preliminary', 'final', 'amended', 'corrected',
                             'cancelled', 'entered-in-error', 'unknown'
                           )),
  code_system              text,
  code_code                text,
  code_display             text,
  -- ── polymorphic value[x], typed + discriminated (Pitfall 7) ────────────────────────────
  value_type               text CHECK (value_type IN (
                             'quantity', 'string', 'codeable', 'boolean', 'integer'
                           )),
  value_quantity           numeric,
  value_unit               text,
  value_string             text,
  value_boolean            boolean,
  value_integer            integer,
  value_codeable_system    text,
  value_codeable_code      text,
  value_codeable_display   text,
  value_codeable           jsonb,   -- FHIR-export long-tail only — NOT the validation surface (M4)
  note_cipher              bytea,   -- authz.encrypt_phi(note) — D2-17
  effective_time           timestamptz,
  fhir_extensions          jsonb,
  created_at               timestamptz NOT NULL DEFAULT now(),
  updated_at               timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT observations_code_fk
    FOREIGN KEY (code_system, code_code)
    REFERENCES public.codes (system, code),
  CONSTRAINT observations_value_codeable_fk
    FOREIGN KEY (value_codeable_system, value_codeable_code)
    REFERENCES public.codes (system, code),
  -- M4: a codeable-typed value MUST carry a validated typed code — never a bare jsonb blob.
  CONSTRAINT observations_value_codeable_required_when_typed
    CHECK (
      value_type IS DISTINCT FROM 'codeable'
      OR (value_codeable_system IS NOT NULL AND value_codeable_code IS NOT NULL)
    )
);

CREATE INDEX idx_observations_patient_id     ON public.observations (patient_id);
CREATE INDEX idx_observations_organization_id ON public.observations (organization_id);
CREATE INDEX idx_observations_encounter_id   ON public.observations (encounter_id);
-- NO GIN on fhir_extensions/value_codeable — not queried yet (REC default, deliberate).

ALTER TABLE public.observations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_observations_select ON public.observations;
CREATE POLICY p_observations_select ON public.observations
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

DROP POLICY IF EXISTS p_observations_insert ON public.observations;
CREATE POLICY p_observations_insert ON public.observations
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('observation.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'labs'))
  );

DROP POLICY IF EXISTS p_observations_update ON public.observations;
CREATE POLICY p_observations_update ON public.observations
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('observation.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'labs'))
  )
  WITH CHECK (
    (SELECT authz.has_permission('observation.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'labs'))
  );

DROP POLICY IF EXISTS p_observations_delete ON public.observations;
CREATE POLICY p_observations_delete ON public.observations
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('observation.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'labs'))
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.observations TO authenticated;

CREATE TRIGGER observations_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.observations
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
