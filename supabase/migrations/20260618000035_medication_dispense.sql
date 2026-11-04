-- Migration 035 — public.medication_dispenses (FHIR MedicationDispense, D2-07/08) — the
-- pharmacy fulfilment record, uniform template. Links a medication_request (the prescription
-- being filled); no separate encrypted narrative column named for this table (no free-text
-- clinical narrative in the FHIR MedicationDispense minimal shape used here — status/quantity/
-- date fields only, per D2-17's "named narratives" scope).
--
-- ── medication_dispense.write permission seed ───────────────────────────────────────────────
-- Depends on: migration 020 (public.patients), migration 018 (authz.audit_row), migration 019
-- (public.facilities), migration 029 (public.practitioners), migration 034
-- (public.medication_requests FK target). Portable standard SQL (D-02): idempotent; no secrets.

INSERT INTO authz.permissions (permission, description) VALUES
  ('medication_dispense.write', 'Record pharmacy dispense/fulfilment of a prescription')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('pharmacist', 'medication_dispense.write')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE public.medication_dispenses (
  id                      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id              uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  organization_id         uuid REFERENCES public.facilities(id),
  medication_request_id   uuid REFERENCES public.medication_requests(id),
  performer_id            uuid REFERENCES public.practitioners(id),
  status                  text NOT NULL CHECK (status IN (
                            'preparation', 'in-progress', 'cancelled', 'on-hold', 'completed',
                            'entered-in-error', 'stopped', 'declined', 'unknown'
                          )),
  quantity_value           numeric,
  quantity_unit             text,
  handed_over_at           timestamptz,
  fhir_extensions          jsonb,
  created_at               timestamptz NOT NULL DEFAULT now(),
  updated_at               timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_medication_dispenses_patient_id            ON public.medication_dispenses (patient_id);
CREATE INDEX idx_medication_dispenses_organization_id       ON public.medication_dispenses (organization_id);
CREATE INDEX idx_medication_dispenses_medication_request_id ON public.medication_dispenses (medication_request_id);
-- NO GIN on fhir_extensions — not queried yet (REC default, deliberate).

ALTER TABLE public.medication_dispenses ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_medication_dispenses_select ON public.medication_dispenses;
CREATE POLICY p_medication_dispenses_select ON public.medication_dispenses
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

DROP POLICY IF EXISTS p_medication_dispenses_insert ON public.medication_dispenses;
CREATE POLICY p_medication_dispenses_insert ON public.medication_dispenses
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('medication_dispense.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'prescriptions'))
  );

DROP POLICY IF EXISTS p_medication_dispenses_update ON public.medication_dispenses;
CREATE POLICY p_medication_dispenses_update ON public.medication_dispenses
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('medication_dispense.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'prescriptions'))
  )
  WITH CHECK (
    (SELECT authz.has_permission('medication_dispense.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'prescriptions'))
  );

DROP POLICY IF EXISTS p_medication_dispenses_delete ON public.medication_dispenses;
CREATE POLICY p_medication_dispenses_delete ON public.medication_dispenses
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('medication_dispense.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'prescriptions'))
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.medication_dispenses TO authenticated;

CREATE TRIGGER medication_dispenses_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.medication_dispenses
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
