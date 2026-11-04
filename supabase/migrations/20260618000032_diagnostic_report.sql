-- Migration 032 — public.diagnostic_reports (FHIR DiagnosticReport, D2-07/08) — uniform template.
--
-- The lab/imaging report a lab_technician/lab_admin/doctor publishes for a patient, linked to
-- the ServiceRequest that ordered it. `conclusion` is the sensitive free-text narrative — stored
-- ENCRYPTED via authz.encrypt_phi (D2-17), never plaintext.
--
-- ── diagnostic_report.write permission seed ─────────────────────────────────────────────────
-- Depends on: migration 020 (public.patients), migration 018 (authz.audit_row), migration 017
-- (authz.encrypt_phi), migration 019 (public.facilities), migration 029 (public.practitioners),
-- migration 031 (public.service_requests FK target), migration 028 (public.codes). Portable
-- standard SQL (D-02): idempotent; no secrets.

INSERT INTO authz.permissions (permission, description) VALUES
  ('diagnostic_report.write', 'Create/update diagnostic (lab/imaging) reports for a patient')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('lab_technician', 'diagnostic_report.write'),
  ('lab_admin',      'diagnostic_report.write'),
  ('doctor',         'diagnostic_report.write')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE public.diagnostic_reports (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id          uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  organization_id     uuid REFERENCES public.facilities(id),
  service_request_id  uuid REFERENCES public.service_requests(id),
  performer_id        uuid REFERENCES public.practitioners(id),
  status              text NOT NULL CHECK (status IN (
                        'registered', 'partial', 'preliminary', 'final', 'amended', 'corrected',
                        'appended', 'cancelled', 'entered-in-error', 'unknown'
                      )),
  code_system         text,
  code_code           text,
  code_display        text,
  conclusion_cipher   bytea,  -- authz.encrypt_phi(conclusion) — D2-17 sensitive narrative
  effective_time      timestamptz,
  issued_at           timestamptz,
  fhir_extensions     jsonb,
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT diagnostic_reports_code_fk
    FOREIGN KEY (code_system, code_code)
    REFERENCES public.codes (system, code)
);

CREATE INDEX idx_diagnostic_reports_patient_id         ON public.diagnostic_reports (patient_id);
CREATE INDEX idx_diagnostic_reports_organization_id    ON public.diagnostic_reports (organization_id);
CREATE INDEX idx_diagnostic_reports_service_request_id ON public.diagnostic_reports (service_request_id);
-- NO GIN on fhir_extensions — not queried yet (REC default, deliberate).

ALTER TABLE public.diagnostic_reports ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_diagnostic_reports_select ON public.diagnostic_reports;
CREATE POLICY p_diagnostic_reports_select ON public.diagnostic_reports
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

DROP POLICY IF EXISTS p_diagnostic_reports_insert ON public.diagnostic_reports;
CREATE POLICY p_diagnostic_reports_insert ON public.diagnostic_reports
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('diagnostic_report.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'labs'))
  );

DROP POLICY IF EXISTS p_diagnostic_reports_update ON public.diagnostic_reports;
CREATE POLICY p_diagnostic_reports_update ON public.diagnostic_reports
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('diagnostic_report.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'labs'))
  )
  WITH CHECK (
    (SELECT authz.has_permission('diagnostic_report.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'labs'))
  );

DROP POLICY IF EXISTS p_diagnostic_reports_delete ON public.diagnostic_reports;
CREATE POLICY p_diagnostic_reports_delete ON public.diagnostic_reports
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('diagnostic_report.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'labs'))
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.diagnostic_reports TO authenticated;

CREATE TRIGGER diagnostic_reports_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.diagnostic_reports
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
