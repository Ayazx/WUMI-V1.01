-- Migration 037 — public.appointments (FHIR Appointment, D2-07/08/11) — uniform template, with
-- the EXACT receptionist/facility-admin write case (Review #22).
--
-- ── Exact RLS (consensus #4 — no vague RLS) ─────────────────────────────────────────────────
-- SELECT: self-or-bypass, same form as every other clinical table (patient sees their own
-- appointments; cross-actor only via the audited-RPC bypass).
-- INSERT/UPDATE/DELETE: a patient books/edits their OWN appointment (is_patient_self), OR a
-- provider/facility-scoped staff member holding `appointment.write` at the target facility
-- books on the patient's behalf, OR a facility-scoped admin/receptionist (any active member of
-- the facility, via has_facility_access) — the D2-11 appointment-scoped-grant seam: a
-- receptionist doesn't need per-patient consent to book a slot, only facility membership. This
-- is a Phase-7 UI surface; the schema/RLS supports it now so nothing is re-architected later.
--
-- ── appointment.write permission seed ───────────────────────────────────────────────────────
-- Depends on: migration 020 (public.patients), migration 018 (authz.audit_row), migration 019
-- (public.facilities), migration 029 (public.practitioners), migration 025
-- (authz.is_patient_self / authz.has_patient_access — not required for the write path here,
-- since booking is a facility-membership operation, not a consent-gated clinical-read one; see
-- header). Portable standard SQL (D-02): idempotent; no secrets.

INSERT INTO authz.permissions (permission, description) VALUES
  ('appointment.write', 'Create/update appointments for a patient at a facility')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('doctor',         'appointment.write'),
  ('nurse',          'appointment.write'),
  ('clinic_admin',   'appointment.write'),
  ('hospital_admin', 'appointment.write')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE public.appointments (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id        uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  organization_id   uuid REFERENCES public.facilities(id),
  practitioner_id   uuid REFERENCES public.practitioners(id),
  status            text NOT NULL CHECK (status IN (
                      'proposed', 'pending', 'booked', 'arrived', 'fulfilled', 'cancelled',
                      'noshow', 'entered-in-error', 'checked-in', 'waitlist'
                    )),
  start_time        timestamptz,
  end_time          timestamptz,
  description       text,   -- short appointment purpose label — NOT a clinical narrative (D2-17
                             -- scope is DiagnosticReport.conclusion/Observation.note/Encounter
                             -- note+reason/ServiceRequest note+reason/MedicationRequest
                             -- note+dosage-instruction ONLY; a booking-purpose label is plaintext)
  fhir_extensions   jsonb,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_appointments_patient_id      ON public.appointments (patient_id);
CREATE INDEX idx_appointments_organization_id ON public.appointments (organization_id);
CREATE INDEX idx_appointments_practitioner_id ON public.appointments (practitioner_id);
-- NO GIN on fhir_extensions — not queried yet (REC default, deliberate).

ALTER TABLE public.appointments ENABLE ROW LEVEL SECURITY;

-- ── SELECT: self-or-bypass, same as every other clinical table ─────────────────────────────
DROP POLICY IF EXISTS p_appointments_select ON public.appointments;
CREATE POLICY p_appointments_select ON public.appointments
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

-- ── INSERT/UPDATE/DELETE: patient-self OR provider/appointment.write-holder OR
--    facility-scoped admin/receptionist (has_facility_access) — the exact D2-11 case
--    (Review #22). ──────────────────────────────────────────────────────────────────────────
DROP POLICY IF EXISTS p_appointments_insert ON public.appointments;
CREATE POLICY p_appointments_insert ON public.appointments
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT authz.has_permission('appointment.write', organization_id))
      OR (SELECT authz.has_facility_access(organization_id))
    )
  );

DROP POLICY IF EXISTS p_appointments_update ON public.appointments;
CREATE POLICY p_appointments_update ON public.appointments
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT authz.has_permission('appointment.write', organization_id))
      OR (SELECT authz.has_facility_access(organization_id))
    )
  )
  WITH CHECK (
    (SELECT authz.is_patient_self(patient_id))
    OR (SELECT authz.has_permission('appointment.write', organization_id))
    OR (SELECT authz.has_facility_access(organization_id))
  );

DROP POLICY IF EXISTS p_appointments_delete ON public.appointments;
CREATE POLICY p_appointments_delete ON public.appointments
  FOR DELETE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      (SELECT authz.is_patient_self(patient_id))
      OR (SELECT authz.has_permission('appointment.write', organization_id))
      OR (SELECT authz.has_facility_access(organization_id))
    )
  );

GRANT SELECT, INSERT, UPDATE, DELETE ON public.appointments TO authenticated;

CREATE TRIGGER appointments_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.appointments
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
