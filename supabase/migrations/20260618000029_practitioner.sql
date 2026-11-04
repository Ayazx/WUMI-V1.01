-- Migration 029 — public.practitioners (FHIR Practitioner, D2-09) — 1:1 with staff auth.users
--
-- Unlike the other 8 clinical tables in this plan, Practitioner is NOT patient_id-keyed — it
-- represents the STAFF MEMBER themselves (identifier/name/qualification), one row per staff
-- auth.users account. It still gets the full RLS + audit template, but its access rule is its
-- own (self / staff.view / audited-RPC-bypass), not a patient-consent check.
--
-- ── Exact RLS (Review H1 — a future non-facility consultant must be reachable) ──────────────
-- SELECT: the practitioner sees their OWN row; ANY active staff member holding the seeded
-- `staff.view` permission (global, NOT facility-scoped — a receptionist/admin looking up "which
-- doctor is this" needs to resolve practitioners across facilities) can see any practitioner;
-- OR the transaction-local audited-RPC bypass (consistent with every other clinical table's
-- self-or-bypass form, so a future cross-facility consultant lookup routes through an audited
-- RPC exactly like patient PHI, rather than being left undefined).
-- UPDATE: self-only (a practitioner edits their own qualification/contact fields) — no patient
-- write path exists on this table at all (it isn't patient-authored).
-- NO INSERT/DELETE client policy — a practitioner row is provisioned by a future staff-
-- onboarding RPC (Phase 8), out of this plan's scope; DDL-level creation only for now.
--
-- ── staff.view permission seed ───────────────────────────────────────────────────────────────
-- Seeded here (new capability, D2-09) and assigned to every staff-facing admin role so the
-- existing admin screens can resolve "who is this practitioner" without per-facility scoping.
--
-- Depends on: migration 008 (authz.is_active/has_permission), migration 011 (permissions
-- catalog — this migration ADDS staff.view to it), migration 018 (authz.audit_row). Portable
-- standard SQL (D-02): idempotent; no secrets.

-- ── staff.view permission seed (D2-09) ──────────────────────────────────────────────────────
INSERT INTO authz.permissions (permission, description) VALUES
  ('staff.view', 'View practitioner/staff directory records across facilities')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('clinic_admin',   'staff.view'),
  ('hospital_admin', 'staff.view'),
  ('super_admin',    'staff.view'),
  ('doctor',         'staff.view'),
  ('nurse',          'staff.view')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE public.practitioners (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id             uuid NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  identifier_system   text,   -- e.g. PMDC/PNC registration-number system URI (Phase-8 populates)
  identifier_value    text,
  given_name          text,
  family_name         text,
  qualification       text,   -- free text for now (e.g. "MBBS, FCPS") — no terminology server (D2-10)
  active              boolean NOT NULL DEFAULT true,
  fhir_extensions     jsonb,
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_practitioners_user_id ON public.practitioners (user_id);

ALTER TABLE public.practitioners ENABLE ROW LEVEL SECURITY;

-- ── SELECT: self OR staff.view holder OR the audited-RPC bypass (Review H1) ─────────────────
DROP POLICY IF EXISTS p_practitioners_select ON public.practitioners;
CREATE POLICY p_practitioners_select ON public.practitioners
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      user_id = (SELECT auth.uid())
      OR (SELECT authz.has_permission('staff.view', NULL))
      OR current_setting('wumi.bypass_audit_lock', true) = 'true'
    )
  );

-- ── UPDATE: self-only (a practitioner edits their own editable fields) ──────────────────────
DROP POLICY IF EXISTS p_practitioners_update_self ON public.practitioners;
CREATE POLICY p_practitioners_update_self ON public.practitioners
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND user_id = (SELECT auth.uid())
  )
  WITH CHECK (user_id = (SELECT auth.uid()));

-- NO INSERT/DELETE client policy — practitioner rows are provisioned by a future staff
-- onboarding RPC (Phase 8, out of this plan's scope); no such RPC exists yet.
GRANT SELECT, UPDATE ON public.practitioners TO authenticated;

CREATE TRIGGER practitioners_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.practitioners
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
