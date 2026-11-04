-- Migration 038 — authz.has_patient_access() CREATE OR REPLACE: add the active-encounter
-- treatment-grant branch (D2-06, consensus #4 facility-scoped, NOT "any authenticated user").
--
-- Migration …0025 (Plan 03) deliberately OMITTED this branch because public.encounters did not
-- exist yet (Pitfall 3 — never forward-reference an undefined table). Now that migration …0030
-- (this plan) has created public.encounters, this migration re-emits the …0025 body PLUS the
-- new branch (2): a facility-team-scoped grant for an ACTIVE encounter.
--
-- ── Facility-scoped, not global (consensus #4 / T-02-48) ────────────────────────────────────
-- The branch requires the caller to be an ACTIVE member of the encounter's facility
-- (authz.has_facility_access(e.organization_id) — already gates on active staff of THAT
-- facility, reused as-is, not redefined). This is deliberately narrower than "any authenticated
-- user can read any in-progress-encounter patient's record" — it is scoped to the care team /
-- facility staff actually running that encounter. Header note (per the plan's own instruction):
-- Phase-4 MAY tighten this further to explicit encounter-participation (e.g. an
-- encounter_participants join table) if a facility-wide grant proves too broad in practice;
-- that is a future refinement, not a defect in this plan's scope.
--
-- Depends on: migration 025 (authz.has_patient_access — the function being replaced), migration
-- 008 (authz.has_facility_access, reused unchanged), migration 030 (public.encounters — now
-- exists, safe to reference). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE); no
-- secrets.

CREATE OR REPLACE FUNCTION authz.has_patient_access(
  p_patient_id uuid,
  p_category   text DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RETURN false;
  END IF;

  -- (0) The patient themselves.
  IF (SELECT authz.is_patient_self(p_patient_id)) THEN
    RETURN true;
  END IF;

  -- (1) Explicit consents grant: target = this provider OR a facility they're a member of;
  --     scope whole/category; must be active + unexpired.
  IF EXISTS (
    SELECT 1 FROM public.consents c
    WHERE c.patient_id = p_patient_id
      AND c.status = 'active'
      AND (c.expires_at IS NULL OR c.expires_at > now())
      AND (c.scope = 'whole' OR c.category = p_category)
      AND (
        (c.grantee_type = 'provider' AND c.grantee_user_id = v_uid)
        OR (c.grantee_type = 'facility' AND (SELECT authz.has_facility_access(c.grantee_facility_id)))
      )
  ) THEN
    RETURN true;
  END IF;

  -- (2) Active-encounter treatment grant (NEW — this migration, D2-06) — facility-team-scoped:
  --     the caller must be an ACTIVE member of the SAME facility as an in-progress encounter
  --     for this patient. Not "any authenticated user" (consensus #4 / T-02-48). Phase-4 may
  --     tighten to explicit encounter-participation if a facility-wide grant proves too broad.
  IF EXISTS (
    SELECT 1 FROM public.encounters e
    WHERE e.patient_id = p_patient_id
      AND e.status = 'in-progress'
      AND (SELECT authz.has_facility_access(e.organization_id))
  ) THEN
    RETURN true;
  END IF;

  -- (3) Live break-glass grant (D2-14): short, time-boxed, already HIGH-audited at creation.
  IF EXISTS (
    SELECT 1 FROM public.break_glass_grants b
    WHERE b.patient_id = p_patient_id
      AND b.actor_user_id = v_uid
      AND b.expires_at > now()
  ) THEN
    RETURN true;
  END IF;

  -- (4) Proxy/guardian relationship (modeled now; UI later, D2-13).
  IF EXISTS (
    SELECT 1 FROM public.patient_relationships r
    WHERE r.patient_id = p_patient_id
      AND r.proxy_user_id = v_uid
      AND r.status = 'active'
  ) THEN
    RETURN true;
  END IF;

  RETURN false;
END;
$$;

REVOKE ALL ON FUNCTION authz.has_patient_access(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.has_patient_access(uuid, text) TO authenticated;
