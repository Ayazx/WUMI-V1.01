-- Migration 021 — public.patient_identifiers (FHIR Patient.identifier ARRAY, D2-02/H5/D2-17)
--
-- ── Founder-confirmed shape (H5, 2026-06-30) ────────────────────────────────────────────────
-- FHIR `Patient.identifier` is an ARRAY — a real patient (an overseas Pakistani, e.g.) can hold
-- a CNIC AND a passport at once. This child table replaces the single-identifier-column design
-- the plan's own <interfaces> draft sketched, per the founder-confirmed review adjudication.
-- A patient with NO identifier yet simply has NO row here (the D2-02 "none-yet" case) — no
-- sentinel row is inserted.
--
-- CNIC storage mirrors Plan 02-01's crypto substrate exactly (Pitfall 1 — encrypting a column
-- you also need UNIQUE-by breaks equality, so it's split into two columns):
--   value_cipher — authz.encrypt_phi(raw_value)   (pgp_sym_encrypt, non-deterministic, DISPLAY)
--   value_bidx   — authz.cnic_blind_index(raw_value) (deterministic keyed HMAC, SEARCH/UNIQUE)
-- Both columns are populated for a CNIC-type row by the caller (a SECURITY DEFINER RPC — Plan
-- 05/09), never directly by a client (no client write policy on this table at all).
--
-- UNIQUENESS (D2-02): only CNIC-type identifiers are globally unique (two patients cannot share
-- a CNIC). B-Form/Passport identifiers are NOT constrained against each other (the child table
-- has no equivalent HMAC/unique mechanism for those types in this plan — B-Form/Passport values
-- are accepted but not blind-indexed since only CNIC is the primary anchor, D2-02). The partial
-- UNIQUE index below is scoped to `type = 'cnic'` so a passport row with a coincidentally equal
-- value_bidx (impossible in practice since only CNIC rows ever populate value_bidx, but the
-- partial WHERE makes the invariant explicit and future-proof) never collides with the CNIC
-- uniqueness constraint.
--
-- UNIQUE(patient_id, type): a patient holds AT MOST ONE identifier of each type — one CNIC +
-- one passport is allowed (two different rows, two different types); two CNICs on one patient
-- is not (would need two rows with the same type).
--
-- RLS: SELECT is self-only via the parent `patients.user_id` (mirrors the p_patients_select
-- self-scoped seam — Plan 03 may extend cross-actor identifier reads through an AUDITED RPC,
-- never a direct RLS OR here, since identifier reads should always be logged per Pitfall 4).
-- NO client INSERT/UPDATE/DELETE policy at all — identifier writes are RPC-only (T-02-45).
--
-- Depends on: migration 017 (authz.encrypt_phi/cnic_blind_index — called by the RPCs that
-- write this table, not by this migration itself), migration 018 (authz.audit_row), migration
-- 020 (public.patients, this table's FK target — patients-first ordering, no forward
-- reference per Pitfall 3). Portable standard SQL (D-02): idempotent; no secrets.

CREATE TABLE public.patient_identifiers (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  patient_id   uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  type         text NOT NULL CHECK (type IN ('cnic', 'bform', 'passport')),
  system       text NOT NULL,   -- FHIR identifier system URI (e.g. the NADRA CNIC system for 'cnic')
  value_cipher bytea,           -- authz.encrypt_phi(raw value) — DISPLAY (non-deterministic)
  value_bidx   bytea,           -- authz.cnic_blind_index(raw value) — SEARCH/UNIQUE (deterministic)
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (patient_id, type)
);

-- Partial UNIQUE: only CNIC-type identifiers are globally unique across ALL patients (D2-02).
CREATE UNIQUE INDEX patient_identifiers_cnic_bidx_uq ON public.patient_identifiers (value_bidx)
  WHERE type = 'cnic' AND value_bidx IS NOT NULL;

CREATE INDEX idx_patient_identifiers_patient_id ON public.patient_identifiers (patient_id);
CREATE INDEX idx_patient_identifiers_value_bidx ON public.patient_identifiers (value_bidx);

ALTER TABLE public.patient_identifiers ENABLE ROW LEVEL SECURITY;

-- ── SELECT: a patient reads their OWN identifiers via the parent patients.user_id link ─────
DROP POLICY IF EXISTS p_patient_identifiers_select ON public.patient_identifiers;
CREATE POLICY p_patient_identifiers_select ON public.patient_identifiers
  FOR SELECT
  TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND EXISTS (
      SELECT 1 FROM public.patients p
      WHERE p.id = patient_identifiers.patient_id
        AND p.user_id = (SELECT auth.uid())
    )
  );

-- NO INSERT/UPDATE/DELETE policy — identifier writes are RPC-only (T-02-45): the Plan-05
-- `api_save_patient_identity` and Plan-09 claim RPCs are the only writers, both SECURITY
-- DEFINER and both call authz.encrypt_phi/cnic_blind_index server-side.

-- ── Table-level GRANT: SELECT only (RESEARCH.md Pitfall 6) ─────────────────────────────────
GRANT SELECT ON public.patient_identifiers TO authenticated;

-- ── Audit trigger ────────────────────────────────────────────────────────────────────────
CREATE TRIGGER patient_identifiers_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.patient_identifiers
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
