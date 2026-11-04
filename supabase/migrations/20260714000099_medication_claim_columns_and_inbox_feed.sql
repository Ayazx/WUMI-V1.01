-- Migration 099 (Phase 6, Plan 06-03) — PHARMACY CLAIM/VISIBILITY COLUMNS + THE MASKED INBOX FEED
-- (RX-03, D6-01/05/28/39, H7).
--
-- Lands the SCHEMA the pharmacy-scoped boundary (…0100) builds on. The load-bearing object here is
-- public.pharmacy_inbox_feed — the MASKED PROJECTION that makes the D6-28 pre-claim drug-name mask hold
-- BY CONSTRUCTION rather than by policy.
--
-- ── Why a projection table and NOT a pharmacy branch on medication_requests (C2 / D6-39) ─────────────
-- Review C2 (2026-07-16, Phase-6 code review) found the original column-scoped-publication design
-- BYPASSABLE. The reasoning, verified against this repo rather than assumed:
--   • RLS is ROW-level, NOT column security (incident M-016). A SELECT policy decides WHICH ROWS a
--     caller reads — never WHICH COLUMNS.
--   • …0034:103 grants SELECT on public.medication_requests **table-wide** to `authenticated`, and this
--     project has ZERO column-level grants anywhere.
--   • Every actor (patient, prescriber, pharmacist) authenticates as the SAME `authenticated` role, so a
--     column-level REVOKE could not separate them even if we added one — privileges are per-ROLE.
--   ⇒ The moment a pharmacy OR-branch is added to the base table's SELECT policy (which a realtime
--     subscription on medication_requests would REQUIRE, since postgres_changes evaluates that policy
--     per-subscriber), a pharmacist reads medication_code_display pre-claim with ONE direct PostgREST
--     call — `GET /rest/v1/medication_requests?select=medication_code_display&status=eq.active` — and
--     D6-28 is defeated. A column-scoped ALTER PUBLICATION masks only the WAL/realtime payload; it does
--     nothing about that direct read.
-- So the base table keeps NO pharmacy SELECT branch at all (…0034:57-67 is left UNTOUCHED by …0100), and
-- pharmacies read/subscribe ONLY to this projection, which has no drug-name column to leak. The drug name
-- is unreachable pre-claim because it is ABSENT, not because a predicate hides it. DENY-tested in
-- supabase/tests/pharmacy_inbox_rls_test.sql (the C2 direct-base-table-read assertion).
--
-- ── Deltas from the labs analog (…0075), verified against the live schema ────────────────────────────
--   D-1  medication_requests has NO fulfillment_actor → the inbox predicate is
--        `intent='order' AND status IN ('active','on-hold')`, never fulfillment_actor='pharmacy'.
--   D-2  (plan said "derive the feed's priority from the source encounter") — public.encounters has NO
--        priority column (verified: …0030's CREATE TABLE has none, and no later migration adds one), and
--        neither did medication_requests. A prescription therefore had NO priority source anywhere in the
--        schema, so the D6-04 triage ordering (stat→urgent→routine) would have been structurally dead —
--        every feed row 'routine' forever. `priority` is added here to medication_requests via the EXACT
--        additive idiom …0061:54-61 used to add priority to service_requests for the identical lab-inbox
--        triage need, and …0100 gives api_create_medication_request a p_priority param so it is actually
--        WRITABLE end-to-end (a column no caller can set is a placeholder — ENGINEERING.md §2 principle 1).
--   D-3  (plan said the prescribe-override cipher column is `text`) — authz.encrypt_phi(text,text) RETURNS
--        **bytea** (…0017:88-89), and every cipher column in this schema is bytea (note_cipher,
--        dosage_instruction_narrative_cipher — …0034:39-40). prescribe_interaction_override_cipher is
--        bytea to match; a text column would have forced a lossy/bogus cast.
--
-- ── Realtime DELETE note (RESEARCH landmine #2) ──────────────────────────────────────────────────────
-- …0100 publishes THIS table to supabase_realtime. Supabase does NOT RLS-filter DELETE events, so every
-- subscriber sees a feed-row DELETE — but the DELETE payload carries only the REPLICA IDENTITY (the PK,
-- medication_request_id, an opaque uuid). That is not PHI and reveals nothing about the drug. This is a
-- property of the projection design, not an accident: there is no sensitive column for a DELETE to leak.
--
-- Depends on: 034 (public.medication_requests — the table ALTERed + the base SELECT policy left intact),
-- 062 (the additive-ALTER precedent + the structured dosage), 061 (the priority ALTER + named-CHECK idiom
-- cloned here), 004/019 (public.facilities — accepted_by_org FK target + Organization.type), 020
-- (public.patients — the app_id the feed carries), 008 (authz.is_active — the targets SELECT gate).
-- Portable standard SQL (D-02): idempotent (ADD COLUMN IF NOT EXISTS / DROP+ADD named CHECK /
-- CREATE TABLE|INDEX IF NOT EXISTS); no secrets; no PHI; no local-only setting.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.medication_requests — additive claim + visibility + triage + prescribe-override columns.
--     The …0075:37-41 / …0061:54-61 DEFAULT-safe idiom: every column is nullable or DEFAULTed, so every
--     existing row stays valid and every existing caller is unaffected.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.medication_requests
  -- Claim ownership (a script is unclaimed until a pharmacy accepts it — …0102 stamps these).
  ADD COLUMN IF NOT EXISTS accepted_by      uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS accepted_by_org  uuid REFERENCES public.facilities(id),
  ADD COLUMN IF NOT EXISTS accepted_at      timestamptz,
  -- D6-01 pharmacy targeting: 'global' (any pharmacy) | 'targeted' | 'named'.
  ADD COLUMN IF NOT EXISTS visibility_scope text NOT NULL DEFAULT 'global',
  -- D6-28: the COARSE, non-revealing class a pharmacy may see PRE-claim. Deliberately blunt — 06-05
  -- (…0103) refines it from the RxNorm→ATC level-1 class at prescribe time. It must NEVER narrow to
  -- something that re-reveals the condition (the whole point is that 'Medication' tells a pre-consent
  -- audience nothing about HIV/psych/oncology).
  ADD COLUMN IF NOT EXISTS pharmacy_display_category text NOT NULL DEFAULT 'Medication',
  -- D6-04 triage (Delta D-2 above): the ONLY priority source in the schema. …0061's shape verbatim.
  ADD COLUMN IF NOT EXISTS priority         text DEFAULT 'routine',
  -- H7 / D6-10 — the PERSISTED prescribe-time DDI/duplicate acknowledgement (consumed by 06-12).
  -- The structured ack is non-narrative (tier/pair codes) → plain jsonb, queryable. The free-text reason
  -- is narrative PHI → encrypted via authz.encrypt_phi, which returns BYTEA (Delta D-3 above).
  ADD COLUMN IF NOT EXISTS prescribe_interaction_ack             jsonb,
  ADD COLUMN IF NOT EXISTS prescribe_interaction_override_cipher bytea;

-- Re-emittable named CHECKs (idempotent DROP + ADD) — the closed vocabularies D6-01/D6-04 need.
ALTER TABLE public.medication_requests DROP CONSTRAINT IF EXISTS medication_requests_visibility_scope_check;
ALTER TABLE public.medication_requests
  ADD CONSTRAINT medication_requests_visibility_scope_check
  CHECK (visibility_scope IN ('global', 'targeted', 'named'));

-- priority is NULLABLE-tolerant exactly like …0061:61 (pre-existing rows predate the column).
ALTER TABLE public.medication_requests DROP CONSTRAINT IF EXISTS medication_requests_priority_check;
ALTER TABLE public.medication_requests
  ADD CONSTRAINT medication_requests_priority_check
  CHECK (priority IS NULL OR priority IN ('routine', 'urgent', 'stat'));

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) Inbox indexes on the base table — the unclaimed-script scan the feed trigger + backfill drive.
--     DELTA D-1: the predicate is intent/status, NOT fulfillment_actor (which does not exist here).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE INDEX IF NOT EXISTS idx_mr_pharmacy_inbox
  ON public.medication_requests (status, accepted_by)
  WHERE intent = 'order' AND status IN ('active', 'on-hold') AND accepted_by IS NULL;

CREATE INDEX IF NOT EXISTS idx_mr_accepted_by_org
  ON public.medication_requests (accepted_by_org);

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.medication_request_targets — the script→pharmacy visibility map (the …0075:68-92 shape).
--     Only target_type='pharmacy' is written this phase; 'company'|'area' are schema-forward (DF-77),
--     exactly the labs DF-68 resolution. Owner-of-truth is the DEFINER create-RPC (…0100) — NO client
--     write policy. Non-PHI routing config → allow-listed in the catalog-derived audit gate, NOT
--     trigger-attached (05-PATTERNS §H).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.medication_request_targets (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  medication_request_id uuid NOT NULL REFERENCES public.medication_requests(id) ON DELETE CASCADE,
  target_type           text NOT NULL CHECK (target_type IN ('pharmacy', 'company', 'area')),  -- only 'pharmacy' built now
  target_id             uuid NOT NULL,   -- a public.facilities.id when target_type='pharmacy'
  created_at            timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_mrt_script ON public.medication_request_targets (medication_request_id);
CREATE INDEX IF NOT EXISTS idx_mrt_target ON public.medication_request_targets (target_type, target_id);

ALTER TABLE public.medication_request_targets ENABLE ROW LEVEL SECURITY;

-- SELECT: any ACTIVE authenticated staff may read routing rows (non-PHI visibility metadata) —
-- the …0075:84-88 policy verbatim. The boundary does NOT rely on this policy: the DEFINER helper
-- authz.pharmacy_sees_medication_request (…0100) reads targets as the function owner regardless.
DROP POLICY IF EXISTS p_medication_request_targets_select ON public.medication_request_targets;
CREATE POLICY p_medication_request_targets_select ON public.medication_request_targets
  FOR SELECT
  TO authenticated
  USING ((SELECT authz.is_active((SELECT auth.uid()))));

-- NO client INSERT/UPDATE/DELETE policy — targets are written ONLY by the DEFINER
-- api_create_medication_request (…0100), which runs as the owner and bypasses RLS.
GRANT SELECT ON public.medication_request_targets TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (4) public.pharmacy_inbox_feed — THE MASKED PROJECTION (D6-39). The only pharmacy-readable pre-claim
--     surface, and the only table published to supabase_realtime for this feature (…0100).
--
--     Every column below is either an OPAQUE identifier or a COARSE routing/triage attribute. There is
--     deliberately NO drug identity (no medication_code_system/_code/_display), NO dosage, and NO cipher
--     column: the pre-claim mask is a property of this table's SHAPE, so no future policy edit, no
--     publication mis-scope, and no direct PostgREST call can leak the drug name through it. Anything
--     that would re-reveal the condition belongs on the AUDITED post-claim detail read (…0101), never here.
--
--     patient_app_id is the WMH-XXXXXXX opaque App ID (…0020:38) — never a name, never a CNIC.
--     RLS is enabled with NO client write policy; the SELECT policy lands in …0100 (it needs the helper).
--     Rows are maintained EXCLUSIVELY by the DEFINER trigger authz.sync_pharmacy_inbox_feed (…0100).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE TABLE IF NOT EXISTS public.pharmacy_inbox_feed (
  medication_request_id     uuid PRIMARY KEY REFERENCES public.medication_requests(id) ON DELETE CASCADE,
  patient_app_id            text        NOT NULL,   -- opaque WMH-XXXXXXX (…0020:38) — NEVER name/CNIC
  pharmacy_display_category text        NOT NULL,   -- coarse class only (D6-28)
  priority                  text        NOT NULL DEFAULT 'routine',
  visibility_scope          text        NOT NULL,
  status                    text        NOT NULL,
  accepted_by_org           uuid,
  authored_on               timestamptz NOT NULL,
  updated_at                timestamptz NOT NULL DEFAULT now()
);

-- The inbox hot path: the SELECT policy + api_get_pharmacy_inbox scan unclaimed/own-accepted rows in
-- triage order.
CREATE INDEX IF NOT EXISTS idx_pif_inbox
  ON public.pharmacy_inbox_feed (status, accepted_by_org, authored_on);

ALTER TABLE public.pharmacy_inbox_feed ENABLE ROW LEVEL SECURITY;

-- NO client write policy — the DEFINER maintenance trigger (…0100) is the ONLY writer. The SELECT policy
-- is created in …0100 (it depends on authz.pharmacy_sees_medication_request). Until then RLS denies every
-- client read by default, which is the safe ordering: the table can never be readable before its gate exists.
GRANT SELECT ON public.pharmacy_inbox_feed TO authenticated;

-- Record the boundary in the catalog so anyone running `\d+ public.pharmacy_inbox_feed` sees WHY the shape
-- is what it is (the …0109 COMMENT precedent) — not only a reader of this file.
COMMENT ON TABLE public.pharmacy_inbox_feed IS
  'MASKED pharmacy inbox projection (D6-39 / review C2). The ONLY pharmacy-readable pre-claim surface and '
  'the only table in supabase_realtime for the pharmacy inbox. Carries opaque App-ID + coarse category + '
  'priority + time + accepted-flag ONLY: it has NO drug identity, NO dosage and NO cipher column BY '
  'CONSTRUCTION, because RLS is row-level and cannot hide a column from a role that can read the row. '
  'The base public.medication_requests deliberately has NO pharmacy SELECT branch. Do NOT add a drug '
  'column here, and do NOT add a pharmacy branch to medication_requests — either one re-opens the '
  'pre-claim drug-name leak that reveals a patient''s condition. Written ONLY by the SECURITY DEFINER '
  'trigger authz.sync_pharmacy_inbox_feed (migration 100); no client write policy exists.';
