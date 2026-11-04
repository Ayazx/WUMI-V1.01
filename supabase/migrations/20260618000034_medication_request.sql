-- Migration 034 — public.medication_requests (FHIR MedicationRequest, D2-07/08) — the
-- e-prescription table, uniform template.
--
-- `medication_code` is composite-FK validated against public.codes under the local formulary
-- system (`urn:wumi:formulary`, seeded in migration 028). `note` and the dosage-instruction
-- narrative are sensitive free text — encrypted via authz.encrypt_phi (D2-17).
--
-- ── medication_request.write permission seed ────────────────────────────────────────────────
-- Depends on: migration 020 (public.patients), migration 018 (authz.audit_row), migration 017
-- (authz.encrypt_phi), migration 019 (public.facilities), migration 029 (public.practitioners),
-- migration 030 (public.encounters), migration 028 (public.codes). Portable standard SQL
-- (D-02): idempotent; no secrets.

INSERT INTO authz.permissions (permission, description) VALUES
  ('medication_request.write', 'Prescribe (create/update) medication requests for a patient')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('doctor', 'medication_request.write')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE public.medication_requests (
  id                                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id                            uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  organization_id                       uuid REFERENCES public.facilities(id),
  encounter_id                          uuid REFERENCES public.encounters(id),
  prescriber_id                         uuid REFERENCES public.practitioners(id),
  status                                text NOT NULL CHECK (status IN (
                                          'active', 'on-hold', 'cancelled', 'completed',
                                          'entered-in-error', 'stopped', 'draft', 'unknown'
                                        )),
  intent                                text NOT NULL CHECK (intent IN (
                                          'proposal', 'plan', 'order', 'original-order',
                                          'reflex-order', 'filler-order', 'instance-order', 'option'
                                        )),
  medication_code_system                text,
  medication_code_code                  text,
  medication_code_display               text,
  note_cipher                           bytea,  -- authz.encrypt_phi(note) — D2-17
  dosage_instruction_narrative_cipher   bytea,  -- authz.encrypt_phi(dosage instruction) — D2-17
  authored_on                           timestamptz NOT NULL DEFAULT now(),
  fhir_extensions                       jsonb,
  created_at                            timestamptz NOT NULL DEFAULT now(),
  updated_at                            timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT medication_requests_code_fk
    FOREIGN KEY (medication_code_system, medication_code_code)
    REFERENCES public.codes (system, code)
);

CREATE INDEX idx_medication_requests_patient_id      ON public.medication_requests (patient_id);
CREATE INDEX idx_medication_requests_organization_id ON public.medication_requests (organization_id);
CREATE INDEX idx_medication_requests_encounter_id    ON public.medication_requests (encounter_id);
-- NO GIN on fhir_extensions — not queried yet (REC default, deliberate).

ALTER TABLE public.medication_requests ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_medication_requests_select ON public.medication_requests;
CREATE POLICY p_medication_requests_select ON public.medication_requests
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

DROP POLICY IF EXISTS p_medication_requests_insert ON public.medication_requests;
CREATE POLICY p_medication_requests_insert ON public.medication_requests
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('medication_request.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'prescriptions'))
  );

DROP POLICY IF EXISTS p_medication_requests_update ON public.medication_requests;
CREATE POLICY p_medication_requests_update ON public.medication_requests
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('medication_request.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'prescriptions'))
  )
  WITH CHECK (
    (SELECT authz.has_permission('medication_request.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'prescriptions'))
  );

DROP POLICY IF EXISTS p_medication_requests_delete ON public.medication_requests;
CREATE POLICY p_medication_requests_delete ON public.medication_requests
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('medication_request.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'prescriptions'))
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.medication_requests TO authenticated;

CREATE TRIGGER medication_requests_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.medication_requests
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
