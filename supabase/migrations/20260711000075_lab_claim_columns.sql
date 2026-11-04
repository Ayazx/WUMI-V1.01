-- Migration 075 (Phase 5, Plan 05-02) — LAB CLAIM COLUMNS + ORDER-VISIBILITY TARGETS (LAB-02, D5-01).
--
-- Adds the claim/ownership + visibility-targeting SCHEMA that the lab-scoped realtime boundary (…0076)
-- and the atomic accept RPC (Plan 05-03) build on:
--   • public.service_requests gains nullable accepted_by / accepted_by_org / accepted_at (the claim
--     ownership stamp) + a visibility_scope ('global'|'targeted'|'named', DEFAULT 'global') — the
--     additive, DEFAULT-safe, named-idempotent-CHECK idiom copied VERBATIM from …0061's priority /
--     fulfillment_actor add (20260707000061_service_request_order.sql:53-71).
--   • a partial inbox index idx_sr_lab_inbox (status, fulfillment_actor, accepted_by) WHERE
--     fulfillment_actor='lab' AND accepted_by IS NULL — the realtime-policy + reconcile-read scan
--     predicate; plus idx_sr_accepted_by_org for the accepted (In-progress) lane.
--   • public.service_request_targets — the order→lab visibility map (the record_shares new-table + RLS
--     shape, 20260707000065_consent_posture.sql:81-120). The target_type CHECK INCLUDES 'company'|'area'
--     (schema-forward) but ONLY 'lab' rows are ever written this phase — the full company/area targeting
--     + the provider-side lab directory is DEFERRED to DF-68 / Phase-8 (facility grouping / geo metadata
--     does not exist yet; global + named-lab is a complete, non-stub slice). Non-PHI visibility-routing
--     config → ALLOW-LISTED in the catalog-derived audit gate (NOT trigger-attached; RESEARCH Pitfall 4 /
--     05-PATTERNS §H — audit_trigger_gate_test.sql gains it in this plan's Task 1).
--
-- ── C2 pre-claim-transport seam (founder ACCEPT 2026-07-11, 05-REVIEW-TRIAGE) ─────────────────────────
-- Pre-claim realtime ships raw service_requests rows (opaque patient_id/encounter_id UUIDs +
-- reason_narrative_cipher CIPHERTEXT); D5-31 "name-free" holds literally — the table has NO name column
-- and the reason is undecryptable client-side, so NO plaintext PHI leaks pre-claim. A future
-- lab_order_inbox_events projection could further minimize (accepted residual, founder 2026-07-11); it is
-- NOT built this phase (no projection table added).
--
-- Depends on: migration 031 (public.service_requests — the table ALTERed), 061 (the additive-ALTER +
-- priority/fulfillment_actor precedent), 004/019 (public.facilities — accepted_by_org FK target), 008
-- (authz.is_active — the targets SELECT-policy gate). Portable standard SQL (D-02): idempotent (ADD
-- COLUMN IF NOT EXISTS / DROP+ADD named CHECK / CREATE TABLE|INDEX IF NOT EXISTS); no secrets; no PHI.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.service_requests — additive claim + visibility columns (the …0061 DEFAULT-safe idiom).
--     accepted_by* are nullable (an order is unclaimed until a lab accepts it — Plan 05-03 stamps them);
--     visibility_scope defaults 'global' so every existing row (and the never-passed default) is valid.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.service_requests
  ADD COLUMN IF NOT EXISTS accepted_by      uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS accepted_by_org  uuid REFERENCES public.facilities(id),
  ADD COLUMN IF NOT EXISTS accepted_at      timestamptz,
  ADD COLUMN IF NOT EXISTS visibility_scope text NOT NULL DEFAULT 'global';

-- Re-emittable named CHECK (idempotent DROP + ADD) — the closed vocabulary D5-01 needs.
ALTER TABLE public.service_requests DROP CONSTRAINT IF EXISTS service_requests_visibility_scope_check;
ALTER TABLE public.service_requests
  ADD CONSTRAINT service_requests_visibility_scope_check
  CHECK (visibility_scope IN ('global', 'targeted', 'named'));

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) Inbox indexes — the partial index the lab-scoped SELECT policy + reconcile read scan (unclaimed
--     active lab orders), plus the accepted-org (In-progress) lane lookup.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE INDEX IF NOT EXISTS idx_sr_lab_inbox
  ON public.service_requests (status, fulfillment_actor, accepted_by)
  WHERE fulfillment_actor = 'lab' AND accepted_by IS NULL;

CREATE INDEX IF NOT EXISTS idx_sr_accepted_by_org
  ON public.service_requests (accepted_by_org);

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.service_request_targets — the order→lab visibility map (record_shares shape, …0065:81-120).
--     target_type CHECK includes 'company'|'area' (schema-forward — DF-68/Phase-8) but only 'lab' is
--     written this phase. Owner-of-truth is the DEFINER create-RPC (…0076) — NO client write policy; a
--     broad is_active SELECT policy lets active staff read routing rows (the DEFINER
--     authz.lab_sees_service_request helper reads it as owner regardless). Non-PHI config → allow-listed
--     in the audit gate, NOT trigger-attached.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.service_request_targets (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  service_request_id uuid NOT NULL REFERENCES public.service_requests(id) ON DELETE CASCADE,
  target_type        text NOT NULL CHECK (target_type IN ('lab', 'company', 'area')),  -- only 'lab' built now
  target_id          uuid NOT NULL,   -- a public.facilities.id when target_type='lab'
  created_at         timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_srt_order  ON public.service_request_targets (service_request_id);
CREATE INDEX IF NOT EXISTS idx_srt_target ON public.service_request_targets (target_type, target_id);

ALTER TABLE public.service_request_targets ENABLE ROW LEVEL SECURITY;

-- SELECT: any ACTIVE authenticated staff may read routing rows (non-PHI visibility metadata). initPlan-
-- wrapped for advisor parity (…0047). The lab-scoped realtime boundary does NOT rely on this policy — the
-- DEFINER helper reads targets as the function owner — but the plan mandates a readable-by-staff policy.
DROP POLICY IF EXISTS p_service_request_targets_select ON public.service_request_targets;
CREATE POLICY p_service_request_targets_select ON public.service_request_targets
  FOR SELECT
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));

-- NO client INSERT/UPDATE/DELETE policy — targets are written ONLY by the DEFINER
-- api_create_service_request (…0076), which runs as the function owner and bypasses RLS.
GRANT SELECT ON public.service_request_targets TO authenticated;
