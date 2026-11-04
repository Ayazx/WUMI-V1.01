-- Migration 024 — consents + break_glass_grants + patient_relationships (D2-11/12/13/14)
--
-- The three consent-substrate tables that authz.has_patient_access() (…0025) reads live, and
-- that the CONSENT-01/02/03/05 RPCs (…0026/…0027) write. Every RLS policy body below is
-- authored EXACTLY (no vague "TODO RLS" placeholder — consensus #4 review finding).
--
-- ── public.consents (FHIR Consent) ──────────────────────────────────────────────────────────
-- grantee_type ∈ {provider, facility}; scope ∈ {whole, category}; category is the FHIR-ish
-- resource-type slice (labs/prescriptions/encounters/imaging), NULL when scope='whole'.
-- status mirrors FHIR Consent.status (draft/proposed/active/rejected/inactive/entered-in-error).
-- NO client INSERT/UPDATE/DELETE policy — writes are RPC-only (api_grant_consent/
-- api_revoke_consent/api_request_consent, migration …0026) so a client cannot forge a grant or
-- silently flip its own status. Two SELECT policies (symmetric, Review M8 / H3):
--   p_consents_select_patient  — the patient sees their OWN consents (all statuses, incl. pending
--                                 requests) via the patients.user_id link.
--   p_consents_select_grantee  — the grantee (a provider by grantee_user_id, or any active member
--                                 of the grantee facility) sees consents TARGETING them, so a
--                                 provider/facility can see what access they hold/were granted and
--                                 when it expires (Phase-3 CONSENT-04 UI consumes this).
-- Neither policy leaks an unrelated patient's/provider's row — 0 rows returned for anyone else.
--
-- ── public.break_glass_grants (D2-14) ────────────────────────────────────────────────────────
-- A short, time-boxed emergency-access grant written ONLY by api_break_glass_access (…0027,
-- authz-gated + rate-limited). NO client INSERT/UPDATE/DELETE policy. One SELECT policy
-- (Review M7): the patient can see who used break-glass on their own record (Phase-3 CONSENT-04
-- "who accessed my record" screen consumes this) — nobody else may read another patient's rows.
--
-- ── public.patient_relationships (D2-13, proxy/guardian — modeled now, UI later) ────────────
-- A durable (patient, proxy_user_id) relationship the resolver's branch (4) reads. SELECT is
-- visible to BOTH the patient (via patients.user_id) and the proxy (proxy_user_id = caller) so
-- each side can see the relationship exists; no client write policy (managed later, e.g. by an
-- admin/patient-consent flow in a future phase — out of this plan's scope).
--
-- ── break_glass.access permission seed (Review/consensus #4) ─────────────────────────────────
-- Seeds the break_glass.access permission into the Phase-1 catalog (idempotent, ON CONFLICT DO
-- NOTHING) and assigns it to the clinical roles eligible to invoke emergency access — doctor and
-- nurse (D-42's 9-role model has no separate "head nurse" role; seniority is a per-membership
-- concept, not a role, so both are eligible and a facility can additionally deny it per-user via
-- the existing per-user override mechanism if a specific individual should not hold it).
--
-- Depends on: migration 003 (authz.valid_roles/permissions/role_permissions), migration 008
-- (authz.is_active/has_facility_access), migration 011 (permissions catalog — this migration
-- ADDS to it), migration 018 (authz.audit_row), migration 020 (public.patients FK target),
-- migration 004 (public.facilities FK target). Portable standard SQL (D-02): idempotent;
-- no secrets.

-- ── public.consents ──────────────────────────────────────────────────────────────────────────
CREATE TABLE public.consents (
  id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id           uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  grantee_type         text NOT NULL CHECK (grantee_type IN ('provider', 'facility')),
  grantee_user_id      uuid REFERENCES auth.users(id) ON DELETE CASCADE,
  grantee_facility_id  uuid REFERENCES public.facilities(id) ON DELETE CASCADE,
  scope                text NOT NULL CHECK (scope IN ('whole', 'category')),
  category             text CHECK (category IN ('labs', 'prescriptions', 'encounters', 'imaging')),
  status               text NOT NULL DEFAULT 'active'
                         CHECK (status IN ('draft', 'proposed', 'active', 'rejected', 'inactive', 'entered-in-error')),
  expires_at           timestamptz,
  granted_by           uuid,
  created_at           timestamptz NOT NULL DEFAULT now(),
  fhir_extensions      jsonb
);

CREATE INDEX idx_consents_patient_id           ON public.consents (patient_id);
CREATE INDEX idx_consents_grantee_user_id      ON public.consents (grantee_user_id);
CREATE INDEX idx_consents_grantee_facility_id  ON public.consents (grantee_facility_id);

-- Backs the idempotency lookup in api_grant_consent (…0026): one active row per
-- (patient, grantee, scope, category) tuple. COALESCE collapses the two mutually-exclusive
-- grantee columns and the nullable category into a stable partial-index key.
CREATE UNIQUE INDEX consents_active_grant_uq ON public.consents (
  patient_id,
  COALESCE(grantee_user_id, '00000000-0000-0000-0000-000000000000'::uuid),
  COALESCE(grantee_facility_id, '00000000-0000-0000-0000-000000000000'::uuid),
  scope,
  COALESCE(category, '')
) WHERE status = 'active';

ALTER TABLE public.consents ENABLE ROW LEVEL SECURITY;

-- SELECT: the patient sees their own consents (any status — including pending requests).
DROP POLICY IF EXISTS p_consents_select_patient ON public.consents;
CREATE POLICY p_consents_select_patient ON public.consents
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND EXISTS (
      SELECT 1 FROM public.patients p
      WHERE p.id = consents.patient_id
        AND p.user_id = (SELECT auth.uid())
    )
  );

-- SELECT: the grantee (a named provider, or any active member of the grantee facility) sees
-- consents targeting them (Review M8 — symmetric grantee read).
DROP POLICY IF EXISTS p_consents_select_grantee ON public.consents;
CREATE POLICY p_consents_select_grantee ON public.consents
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      grantee_user_id = (SELECT auth.uid())
      OR (grantee_type = 'facility' AND (SELECT authz.has_facility_access(grantee_facility_id)))
    )
  );

-- NO client INSERT/UPDATE/DELETE policy — writes are RPC-only (api_grant_consent /
-- api_revoke_consent / api_request_consent, migration …0026).
GRANT SELECT ON public.consents TO authenticated;

CREATE TRIGGER consents_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.consents
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ── public.break_glass_grants (D2-14) ────────────────────────────────────────────────────────
CREATE TABLE public.break_glass_grants (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id     uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  actor_user_id  uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  facility_id    uuid REFERENCES public.facilities(id) ON DELETE SET NULL,
  reason         text NOT NULL,
  started_at     timestamptz NOT NULL DEFAULT now(),
  expires_at     timestamptz NOT NULL
);

CREATE INDEX idx_break_glass_grants_patient_actor_expiry
  ON public.break_glass_grants (patient_id, actor_user_id, expires_at);

ALTER TABLE public.break_glass_grants ENABLE ROW LEVEL SECURITY;

-- SELECT: the patient can see who used break-glass on their own record (Review M7).
DROP POLICY IF EXISTS p_break_glass_select_patient ON public.break_glass_grants;
CREATE POLICY p_break_glass_select_patient ON public.break_glass_grants
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND EXISTS (
      SELECT 1 FROM public.patients p
      WHERE p.id = break_glass_grants.patient_id
        AND p.user_id = (SELECT auth.uid())
    )
  );

-- NO client INSERT/UPDATE/DELETE policy — writes are RPC-only (api_break_glass_access, …0027).
GRANT SELECT ON public.break_glass_grants TO authenticated;

CREATE TRIGGER break_glass_grants_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.break_glass_grants
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ── public.patient_relationships (D2-13 proxy/guardian — modeled now, UI later) ─────────────
CREATE TABLE public.patient_relationships (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id      uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  proxy_user_id   uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  relationship    text,
  status          text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'inactive')),
  created_at      timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_patient_relationships_patient_proxy
  ON public.patient_relationships (patient_id, proxy_user_id);

ALTER TABLE public.patient_relationships ENABLE ROW LEVEL SECURITY;

-- SELECT: visible to the patient (via patients.user_id) AND to the proxy themselves.
DROP POLICY IF EXISTS p_patient_relationships_select ON public.patient_relationships;
CREATE POLICY p_patient_relationships_select ON public.patient_relationships
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (
      proxy_user_id = (SELECT auth.uid())
      OR EXISTS (
        SELECT 1 FROM public.patients p
        WHERE p.id = patient_relationships.patient_id
          AND p.user_id = (SELECT auth.uid())
      )
    )
  );

-- NO client write policy — proxy/guardian relationships are managed later (out of this plan's
-- scope; the resolver's branch (4) only needs to READ live rows here).
GRANT SELECT ON public.patient_relationships TO authenticated;

CREATE TRIGGER patient_relationships_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.patient_relationships
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ── break_glass.access permission seed (Review/consensus #4) ─────────────────────────────────
INSERT INTO authz.permissions (permission, description) VALUES
  ('break_glass.access', 'Invoke emergency (break-glass) read access to a patient record without prior consent')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('doctor', 'break_glass.access'),
  ('nurse',  'break_glass.access')
ON CONFLICT (role, permission) DO NOTHING;
