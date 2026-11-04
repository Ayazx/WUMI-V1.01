-- Migration 031 — public.service_requests (FHIR ServiceRequest, D2-07/08) — uniform template.
--
-- Represents an order (lab test, imaging, referral) a clinician places for a patient. Status +
-- intent value sets per RESEARCH.md Code Examples lines 565-566. `code` is LOINC/local-coded
-- (composite FK -> public.codes). Narratives (note/reason) are encrypted per D2-17.
--
-- ── service_request.write permission seed ───────────────────────────────────────────────────
-- Depends on: migration 020 (public.patients), migration 018 (authz.audit_row), migration 017
-- (authz.encrypt_phi), migration 019 (public.facilities), migration 029 (public.practitioners),
-- migration 028 (public.codes — code composite FK target). Portable standard SQL (D-02):
-- idempotent; no secrets.

INSERT INTO authz.permissions (permission, description) VALUES
  ('service_request.write', 'Create/update clinical service requests (orders) for a patient')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('doctor', 'service_request.write'),
  ('nurse',  'service_request.write')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE public.service_requests (
  id                        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id                uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  organization_id           uuid REFERENCES public.facilities(id),
  requester_id              uuid REFERENCES public.practitioners(id),
  encounter_id              uuid REFERENCES public.encounters(id),
  status                    text NOT NULL CHECK (status IN (
                              'draft', 'active', 'on-hold', 'revoked', 'completed',
                              'entered-in-error', 'unknown'
                            )),
  intent                    text NOT NULL CHECK (intent IN (
                              'proposal', 'plan', 'directive', 'order', 'original-order',
                              'reflex-order', 'filler-order', 'instance-order', 'option'
                            )),
  code_system               text,
  code_code                 text,
  code_display              text,
  note_cipher               bytea,  -- authz.encrypt_phi(note) — D2-17
  reason_narrative_cipher   bytea,  -- authz.encrypt_phi(reason narrative) — D2-17
  authored_on               timestamptz NOT NULL DEFAULT now(),
  fhir_extensions           jsonb,
  created_at                timestamptz NOT NULL DEFAULT now(),
  updated_at                timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT service_requests_code_fk
    FOREIGN KEY (code_system, code_code)
    REFERENCES public.codes (system, code)
);

CREATE INDEX idx_service_requests_patient_id       ON public.service_requests (patient_id);
CREATE INDEX idx_service_requests_organization_id  ON public.service_requests (organization_id);
CREATE INDEX idx_service_requests_encounter_id     ON public.service_requests (encounter_id);
-- NO GIN on fhir_extensions — not queried yet (REC default, deliberate).

ALTER TABLE public.service_requests ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_service_requests_select ON public.service_requests;
CREATE POLICY p_service_requests_select ON public.service_requests
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

DROP POLICY IF EXISTS p_service_requests_insert ON public.service_requests;
CREATE POLICY p_service_requests_insert ON public.service_requests
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('service_request.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

DROP POLICY IF EXISTS p_service_requests_update ON public.service_requests;
CREATE POLICY p_service_requests_update ON public.service_requests
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('service_request.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  )
  WITH CHECK (
    (SELECT authz.has_permission('service_request.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

DROP POLICY IF EXISTS p_service_requests_delete ON public.service_requests;
CREATE POLICY p_service_requests_delete ON public.service_requests
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('service_request.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.service_requests TO authenticated;

CREATE TRIGGER service_requests_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.service_requests
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
