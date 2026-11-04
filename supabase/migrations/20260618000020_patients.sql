-- Migration 020 — public.patients (FHIR Patient core, D2-01/03/04)
--
-- D2-01: `patients` is DECOUPLED from `auth.users` — `user_id` is UNIQUE but NULLABLE, so a
-- provider can create an "unclaimed" patient record (no account yet) that a real patient
-- later claims. Identity (CNIC/B-Form/Passport) is NOT stored on this table — it lives in the
-- `patient_identifiers` child table created in the next migration (…0021), because FHIR
-- `Patient.identifier` is an ARRAY (H5 — a patient can hold a CNIC AND a passport at once).
--
-- ── Claim-safe seam (consensus #3 / Review H1 deadlock fix — see …0023 header) ─────────────
-- This table is NEVER populated by the signup trigger. A NET-NEW patient's row is created by
-- `public.api_save_patient_identity` at the Save-Identity step (Plan 05, upsert-create keyed
-- on `auth.uid()`); an existing UNCLAIMED row (user_id IS NULL) is LINKED by
-- `public.api_claim_with_code` (Plan 09, `UPDATE ... SET user_id = auth.uid() WHERE id = ...
-- AND user_id IS NULL`). Because signup provisions NOTHING here, the claim UPDATE can never
-- collide with a UNIQUE(user_id) row the signup trigger would otherwise have pre-created —
-- that was the exact deadlock the prior design hit (a signup-created dummy row already held
-- user_id, so the claim UPDATE's own WHERE user_id IS NULL never matched it). Both create
-- paths are DEFINER RPCs, so `user_id` uniqueness is preserved and neither path can
-- double-create a row for the same auth.users id.
--
-- card_token (D2-04): a high-entropy opaque QR-health-card token, independent of app_id (never
-- derived from it) so it can be ROTATED (regenerated) without changing the patient's App ID.
--
-- RLS SEAM (documented per the plan's <backend_conventions> "Ordering" note): the SELECT
-- policy below is SELF-ONLY (`user_id = auth.uid()`). Plan 03 (…0024, once
-- `authz.has_patient_access()` exists) ALTERs this policy to OR in
-- `(SELECT authz.has_patient_access(id))` for the cross-actor (provider) read path. Written
-- self-only here deliberately — Pitfall 3: never forward-reference an undefined function.
--
-- Depends on: migration 008 (authz.is_active), migration 017 (crypto helpers — not called
-- directly by this file, but by …0021 which follows), migration 018 (authz.audit_row), and
-- migration 019 (public.facilities / managing_organization FK target). Portable standard SQL
-- (D-02): idempotent; no secrets.

CREATE TABLE public.patients (
  id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id                uuid UNIQUE REFERENCES auth.users(id) ON DELETE SET NULL,  -- NULLABLE (D2-01)
  app_id                 text UNIQUE NOT NULL,                                      -- WMH-XXXXXXX (D2-03), plaintext
  card_token             text UNIQUE NOT NULL
    DEFAULT encode(extensions.gen_random_bytes(24), 'base64'),                      -- opaque, rotatable (D2-04)
  given_name             text,
  family_name            text,
  gender                 text,
  birth_date             date,
  managing_organization  uuid REFERENCES public.facilities(id),
  fhir_extensions        jsonb,
  created_at             timestamptz NOT NULL DEFAULT now(),
  updated_at             timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_patients_user_id ON public.patients (user_id);

ALTER TABLE public.patients ENABLE ROW LEVEL SECURITY;

-- ── SELECT: self-only for now (Plan 03 ALTERs in the has_patient_access cross-actor OR) ────
DROP POLICY IF EXISTS p_patients_select ON public.patients;
CREATE POLICY p_patients_select ON public.patients
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT auth.uid()) = user_id
  );

-- ── UPDATE: a patient may touch ONLY their own row (identity columns are not on this table —
--    they live in patient_identifiers, which has NO client write policy at all; demographics
--    are normally written via the Plan-05 RPC, but the direct-self-UPDATE policy is still
--    scoped so a client can never repoint user_id or touch another patient's row). ───────────
DROP POLICY IF EXISTS p_patients_update_self_demographics ON public.patients;
CREATE POLICY p_patients_update_self_demographics ON public.patients
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT auth.uid()) = user_id
  )
  WITH CHECK ((SELECT auth.uid()) = user_id);

-- NO INSERT policy — rows are created ONLY by the Plan-05 `api_save_patient_identity` /
-- Plan-09 `api_claim_with_code` SECURITY DEFINER RPCs (T-02-07: a client cannot forge a
-- patient row). NO DELETE policy either — patient records are never client-deletable.

-- ── Table-level GRANT (RESEARCH.md Pitfall 6 — RLS never runs without this) ────────────────
-- No INSERT/DELETE grant: creation is RPC-only, deletion is not a client operation.
GRANT SELECT, UPDATE ON public.patients TO authenticated;

-- ── Audit trigger (every PHI table attaches this — Plan 02-01's substrate) ─────────────────
CREATE TRIGGER patients_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.patients
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
