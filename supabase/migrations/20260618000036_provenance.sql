-- Migration 036 — public.provenance (FHIR Provenance, D2-07/08/16) — uniform template.
--
-- Captures "who/when/what" for a clinical resource, mirroring the FHIR Provenance shape (agent,
-- recorded, target). This DOUBLES with authz.audit_log on export (D2-16) — a future FHIR-export
-- job derives Provenance resources FROM authz.audit_log rows, so this table is the FIRST-CLASS
-- projection surface a client/consumer can read directly (audit_log itself is REVOKEd from
-- every app role and unreachable — migration 018), while THIS table is a normal RLS-gated
-- clinical resource a clinician write flow populates explicitly for a given target resource
-- (e.g. "Dr. X authored this DiagnosticReport").
--
-- `target_table` + `target_row_id` identify the resource this Provenance record describes
-- (loosely typed — no cross-schema polymorphic FK is possible in Postgres for a "any table"
-- reference; validity is enforced at the RPC layer that writes it, not by a DB constraint here,
-- matching the FHIR Reference(Any) pattern).
--
-- ── provenance.write permission seed ────────────────────────────────────────────────────────
-- Depends on: migration 020 (public.patients), migration 018 (authz.audit_row), migration 029
-- (public.practitioners). Portable standard SQL (D-02): idempotent; no secrets.

INSERT INTO authz.permissions (permission, description) VALUES
  ('provenance.write', 'Record Provenance (who/when/what) entries for a clinical resource')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('doctor',         'provenance.write'),
  ('nurse',          'provenance.write'),
  ('lab_technician', 'provenance.write'),
  ('lab_admin',      'provenance.write'),
  ('pharmacist',     'provenance.write')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE public.provenance (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id      uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  target_table    text NOT NULL,   -- e.g. 'diagnostic_reports' — the resource this describes
  target_row_id   uuid NOT NULL,
  agent_user_id   uuid REFERENCES auth.users(id),
  agent_practitioner_id uuid REFERENCES public.practitioners(id),
  activity        text,            -- e.g. 'CREATE' | 'UPDATE' | 'AMEND' — free text (D2-10 pragmatic depth)
  recorded_at     timestamptz NOT NULL DEFAULT now(),
  fhir_extensions jsonb,
  created_at      timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_provenance_patient_id            ON public.provenance (patient_id);
CREATE INDEX idx_provenance_target                ON public.provenance (target_table, target_row_id);
-- NO GIN on fhir_extensions — not queried yet (REC default, deliberate).

ALTER TABLE public.provenance ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS p_provenance_select ON public.provenance;
CREATE POLICY p_provenance_select ON public.provenance
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

DROP POLICY IF EXISTS p_provenance_insert ON public.provenance;
CREATE POLICY p_provenance_insert ON public.provenance
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('provenance.write', NULL))
    AND (SELECT authz.has_patient_access(patient_id, NULL))
  );

-- NO UPDATE/DELETE client policy — Provenance is append-only by nature (mirrors audit_log's
-- immutability intent, D2-16); a correction is a NEW Provenance row, never an edit of a past one.
GRANT SELECT, INSERT ON public.provenance TO authenticated;

CREATE TRIGGER provenance_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.provenance
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
