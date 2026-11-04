-- Migration 030 — public.encounters (FHIR Encounter, D2-07/08) — the uniform clinical-table
-- template's first patient_id-keyed instance.
--
-- ── Uniform template (RESEARCH.md Pattern 5, PATTERNS.md clinical-FHIR-tables) ──────────────
-- (1) CREATE TABLE — patient_id FK (REC-02: no facility partition of the record), typed FHIR
--     columns, encrypted narrative *_cipher columns (D2-17), fhir_extensions jsonb.
-- (2) Indexes on patient_id + FK cols; NO GIN on fhir_extensions (not queried yet — REC default).
-- (3) ENABLE ROW LEVEL SECURITY.
-- (4) EXACT per-op RLS: SELECT self-or-bypass (no per-row has_patient_access — review consensus
--     #1, the audited-RPC-only cross-actor read model); write gated by encounter.write +
--     has_patient_access; NO patient write policy (REC-03 read-only projection).
-- (5) Table-level GRANT (Pitfall 6).
-- (6) AFTER audit trigger.
--
-- ── encounter.write permission seed ──────────────────────────────────────────────────────────
-- Seeded here (D2-09/REC-03) and assigned to the clinically-authoring roles.
--
-- Depends on: migration 020 (public.patients), migration 018 (authz.audit_row), migration 017
-- (authz.encrypt_phi — narrative columns), migration 019 (public.facilities/organization FK
-- target), migration 029 (public.practitioners FK target), migration 028 (public.codes —
-- diagnosis composite FK target). Portable standard SQL (D-02): idempotent; no secrets.

-- ── encounter.write permission seed ──────────────────────────────────────────────────────────
INSERT INTO authz.permissions (permission, description) VALUES
  ('encounter.write', 'Create/update clinical encounters at a facility')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('doctor', 'encounter.write'),
  ('nurse',  'encounter.write')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE public.encounters (
  id                        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id                uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  organization_id           uuid REFERENCES public.facilities(id),
  practitioner_id           uuid REFERENCES public.practitioners(id),
  status                    text NOT NULL CHECK (status IN (
                              'planned', 'arrived', 'triaged', 'in-progress', 'onleave',
                              'finished', 'cancelled', 'entered-in-error', 'unknown'
                            )),
  class_code                text,   -- v3 ActCode-shaped (AMB|IMP|EMER|...); free text, no lookup yet
  period_start              timestamptz,
  period_end                timestamptz,
  diagnosis_system          text,
  diagnosis_code            text,
  diagnosis_display         text,
  note_cipher               bytea,  -- authz.encrypt_phi(note) — D2-17 encrypted narrative
  reason_narrative_cipher   bytea,  -- authz.encrypt_phi(reason narrative) — D2-17
  recorded_by               uuid REFERENCES auth.users(id),
  fhir_extensions           jsonb,
  created_at                timestamptz NOT NULL DEFAULT now(),
  updated_at                timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT encounters_diagnosis_code_fk
    FOREIGN KEY (diagnosis_system, diagnosis_code)
    REFERENCES public.codes (system, code)
);

CREATE INDEX idx_encounters_patient_id       ON public.encounters (patient_id);
CREATE INDEX idx_encounters_organization_id  ON public.encounters (organization_id);
CREATE INDEX idx_encounters_practitioner_id  ON public.encounters (practitioner_id);
-- NO GIN on fhir_extensions — not queried by any current flow (REC default, deliberate).

ALTER TABLE public.encounters ENABLE ROW LEVEL SECURITY;

-- ── SELECT: self-or-bypass (review consensus #1) — no per-row has_patient_access here ───────
DROP POLICY IF EXISTS p_encounters_select ON public.encounters;
CREATE POLICY p_encounters_select ON public.encounters
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

-- ── INSERT/UPDATE/DELETE: clinician-authored, gated by encounter.write + has_patient_access.
--    NO patient write policy (REC-03 read-only projection). ──────────────────────────────────
DROP POLICY IF EXISTS p_encounters_insert ON public.encounters;
CREATE POLICY p_encounters_insert ON public.encounters
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('encounter.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

DROP POLICY IF EXISTS p_encounters_update ON public.encounters;
CREATE POLICY p_encounters_update ON public.encounters
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('encounter.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  )
  WITH CHECK (
    (SELECT authz.has_permission('encounter.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

DROP POLICY IF EXISTS p_encounters_delete ON public.encounters;
CREATE POLICY p_encounters_delete ON public.encounters
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('encounter.write', organization_id))
    AND (SELECT authz.has_patient_access(patient_id, 'encounters'))
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.encounters TO authenticated;

CREATE TRIGGER encounters_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.encounters
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
