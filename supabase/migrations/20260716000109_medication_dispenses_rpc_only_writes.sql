-- Migration 109 (quick task 260716-2dl) — public.medication_dispenses WRITES ARE RPC-ONLY.
-- Closes review finding C1 from the Phase-6 code review.
--
-- ── The hole ────────────────────────────────────────────────────────────────────────────────
-- …0035 shipped `GRANT SELECT, INSERT, UPDATE, DELETE … TO authenticated` plus three permissive
-- client write policies gated ONLY on `is_active AND has_permission('medication_dispense.write',
-- organization_id) AND has_patient_access(patient_id,'prescriptions')` — every predicate a SEEDED
-- pharmacist satisfies TODAY (…0035:17 seeds the role→permission grant). So a pharmacist could
-- `POST /rest/v1/medication_dispenses` and FABRICATE a `completed` dispense row in a patient's
-- permanent record, or `DELETE` one outright — bypassing everything Phase 6's api_dispense_medication
-- will enforce (re-auth, claim ownership, the fail-CLOSED RX-02 interaction gate, refill limits,
-- notifications) and defeating D6-17's "never DELETE, soft-flip to entered-in-error".
--
-- This migration shuts the direct-DML door BEFORE Phase 6 builds the RPC behind it, so the RPC is the
-- ONLY way a dispense row can ever exist. It is a pure privilege/policy REMOVAL — no new object.
--
-- ── Blast radius: ZERO (verified, not assumed) ──────────────────────────────────────────────
--   • NOTHING in lib/ reads or writes public.medication_dispenses (no Flutter call site yet).
--   • NO RPC writes it today (api_dispense_medication is Phase 6, not yet built).
--   • NO seed row is inserted into it.
--   • The only two tests that touch it assert CATALOG facts and never INSERT:
--       audit_trigger_gate_test.sql  — medication_dispenses has authz.audit_row() (retained below);
--       fhir_schema_test.sql         — RLS enabled / columns exist (both untouched).
--
-- ── DO NOT "RESTORE" THE GRANT ──────────────────────────────────────────────────────────────
-- A `SECURITY DEFINER` function owned by `postgres` (the table owner) executes with the OWNER's
-- privileges and bypasses BOTH RLS and this client-role privilege check. Phase 6's
-- api_dispense_medication therefore needs NO grant restored here — it will write this table fine.
-- The project already relies on this exact property (…0076 api_create_service_request writes
-- public.service_request_targets, which has NO client write policy and only `GRANT SELECT`).
-- If some future write appears to need `GRANT INSERT … TO authenticated` on this table, that write is
-- on the WRONG SIDE of the boundary — move it into the DEFINER RPC instead of re-opening the door.
--
-- ── Why `anon` is in the REVOKE even though …0035 never granted to it ───────────────────────
-- …0010:133-144 records that hosted Supabase grants the client roles table DML out-of-band via a
-- platform bootstrap (`ALTER DEFAULT PRIVILEGES … GRANT … TO anon, authenticated`), which the
-- portability mandate (D-02) forbids us from depending on. Locally `anon` holds nothing, so
-- `REVOKE … FROM anon` is a harmless NO-OP; on cloud `wumi-health-dev` that bootstrap fired when
-- …0035 ran CREATE TABLE, so `anon` may hold a REAL residual DML grant there. Revoking from both
-- roles is what makes this fix hold on cloud (ENGINEERING.md: "every bug fix MUST be expressed so it ALSO
-- holds on cloud"). `FROM anon, authenticated` is the established house form (…0007:42).
--
-- ── What is deliberately RETAINED (do not over-revoke) ──────────────────────────────────────
--   • `GRANT SELECT … TO authenticated`      — Phase 6 + the patient timeline read through it;
--   • policy p_medication_dispenses_select   — the self-or-bypass read gate;
--   • trigger medication_dispenses_audit     — the immutable audit trail (authz.audit_row).
--   • `service_role`                         — untouched (the …0046 baseline grants stand).
--
-- Depends on: migration 035 (public.medication_dispenses — the table, the 3 policies and the GRANT
-- being narrowed here). Portable standard SQL (D-02): idempotent (REVOKE and DROP POLICY IF EXISTS
-- are naturally re-runnable); no secrets; no local-only settings; no PHI.

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) Table-level privilege — remove the write verbs from BOTH client roles. SELECT is KEPT.
-- ════════════════════════════════════════════════════════════════════════════════════════════
REVOKE INSERT, UPDATE, DELETE ON public.medication_dispenses FROM anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) Drop the three permissive client write policies. With the privilege revoked these are already
--     unreachable, but they are removed so the catalog states the boundary honestly — nobody should
--     read `\d public.medication_dispenses` and believe a client INSERT path exists.
-- ════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_medication_dispenses_insert ON public.medication_dispenses;
DROP POLICY IF EXISTS p_medication_dispenses_update ON public.medication_dispenses;
DROP POLICY IF EXISTS p_medication_dispenses_delete ON public.medication_dispenses;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) Record the constraint in the catalog so it is visible to anyone introspecting the table
--     (`\d+ public.medication_dispenses`), not only to a reader of this file.
-- ════════════════════════════════════════════════════════════════════════════════════════════
COMMENT ON TABLE public.medication_dispenses IS
  'FHIR MedicationDispense — the pharmacy fulfilment record (D2-07/08). WRITES ARE RPC-ONLY '
  '(migration 109, review finding C1): anon/authenticated hold SELECT only, and there is no client '
  'INSERT/UPDATE/DELETE policy. Rows are created and amended EXCLUSIVELY by the SECURITY DEFINER '
  'api_dispense_medication (Phase 6), which runs as the table owner and bypasses both RLS and the '
  'client-role privilege check — it needs no GRANT here, so do NOT restore one. Removal is a '
  'soft-flip of status to entered-in-error (D6-17), never a DELETE.';
