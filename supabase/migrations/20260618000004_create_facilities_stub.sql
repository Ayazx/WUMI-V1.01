-- Migration 004 — facilities stub + facility_memberships (AUTHZ-04, D-41/D-43)
--
-- D-41: facility_memberships(user, facility, role) is the UNIT OF ASSIGNMENT (FHIR
--       PractitionerRole-shaped). One user → many memberships → doctor@HospitalA +
--       doctor@HospitalB + admin@HospitalC. The coarse JWT role picks the landing shell;
--       real scope is resolved live by authz.has_facility_access()/current_role_at() (migration 8).
-- D-43: facilities is a lightweight stub here (id + name); it graduates to a full FHIR
--       Organization in Phase 2 (the membership FK hardens then). Membership grain is the
--       TERMINAL model — no re-architecture ("no v2").
-- facility_id is NULLABLE: a NULL-facility membership is a GLOBAL / non-facility-scoped role
--       (e.g. the bootstrapped super_admin). The resolver treats NULL as "any facility" via
--       IS NOT DISTINCT FROM so a global membership is never locked out of a facility-scoped check.
--
-- RESEARCH.md Pitfall 2: index every column used in an RLS policy. facility_memberships(user_id)
--       and (facility_id) are both read by the resolver and by RLS USING clauses — indexed below.
--
-- Portable standard SQL (D-02): idempotent; no secrets. Depends on migration 003 (authz.valid_roles).

-- ── Facilities stub (Organization in Phase 2) ───────────────────────────────
CREATE TABLE IF NOT EXISTS public.facilities (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name       text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.facilities ENABLE ROW LEVEL SECURITY;

-- ── Facility memberships — (user, facility, role), facility nullable = global ─
CREATE TABLE IF NOT EXISTS public.facility_memberships (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  facility_id uuid REFERENCES public.facilities(id) ON DELETE CASCADE,  -- NULLABLE = global membership
  role        text NOT NULL REFERENCES authz.valid_roles(role),
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, facility_id, role)
);

ALTER TABLE public.facility_memberships ENABLE ROW LEVEL SECURITY;

-- ── Indexes for RLS policy performance (RESEARCH.md Pitfall 2) ───────────────
CREATE INDEX IF NOT EXISTS idx_facility_memberships_user_id
  ON public.facility_memberships (user_id);
CREATE INDEX IF NOT EXISTS idx_facility_memberships_facility_id
  ON public.facility_memberships (facility_id);
