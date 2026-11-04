-- Migration 105 (Phase 6, Plan 06-07) — RX-04: api_dispense_medication.
-- The load-bearing dispense composition. Mirrors …0085 publish_report (the closest 1:1 template in
-- the codebase) but hardened against the five dispense-path defects the external code review found
-- (H2/H3/H4/H8/M1) and bound to D6-38: with …0109 having made medication_dispenses writes RPC-only,
-- THIS FUNCTION IS THE ONLY PATH A DISPENSE ROW CAN EVER EXIST.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- ⚠ C1 / D6-38 — RESTORE NO GRANT. EVER.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- This function is SECURITY DEFINER (owned by postgres, the table owner), so it bypasses BOTH RLS and
-- the client-role privilege check and writes public.medication_dispenses with NO table grant. …0109
-- (already committed, sorts AFTER this file on `db reset`) REVOKEd INSERT/UPDATE/DELETE from
-- anon+authenticated and dropped the 3 permissive client write policies. If a future change appears to
-- need the INSERT/UPDATE/DELETE privilege restored on this table for `authenticated`, that write is on
-- the WRONG SIDE of the boundary — move it into this RPC.
-- (The privilege statement is deliberately NOT spelled out verbatim anywhere in this file: the
-- acceptance guard is a grep for a restored table write grant, and a file that quotes its own needle
-- in a comment defeats the guard that protects it.)
-- `dispense_write_boundary_test.sql` assertions 6-9 fail
-- loudly the moment a grant returns; `dispense_test.sql` (13/14) asserts the combination — that THIS
-- migration did not re-open the door (M-013: two facts verified separately is not the combination).
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- THE FAIL-CLOSED CONTRACT — the property this file exists to enforce.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- …0104/…0111's api_check_medication_safety has NO exception handler BY DESIGN: an internal error
-- PROPAGATES. That propagation is what lets this RPC fail CLOSED, and it is the only reason a
-- fail-closed gate is possible at all. Here that propagation is converted into a REFUSAL:
--     the check raises anything            → safety_check_failed  (NEVER dispense blind)
--     the check returns NULL               → safety_check_failed
--     coverage.record_access <> 'granted'  → safety_check_failed  (see ZERO COVERAGE below)
--     any contraindicated finding          → contraindicated_blocked  (non-overridable in v1)
--     a major finding with no coded reason → unacknowledged_interaction
--     an ack for a NON-CURRENT finding_id  → unacknowledged_interaction  (H8 stale/fabricated)
--     p_expected_result_digest drift       → safety_findings_changed     (H8 preview→submit drift)
-- The deliberate inverse of the Phase-4 fail-OPEN bug (`e02d71f`). `dispense_test.sql` proves this by
-- MUTATION — it renames public.drug_interactions out from under a live dispense and asserts the call
-- goes RED with safety_check_failed and writes NO row, rather than dispensing cheerfully. A grep for
-- the absence of a swallow cannot prove behaviour; a guard that cannot go red is not a guard (M-025).
--
-- ── ZERO COVERAGE IS NOT ALL-CLEAR (and it is NOT the D6-37 case) ─────────────────────────────────
-- D6-37 rules that a REDUCED-coverage check (vault/hidden meds excluded) warns passively and PROCEEDS.
-- That governs PARTIAL exclusions and is honoured here — excluded_vault/excluded_hidden never block.
-- `coverage.record_access = 'denied'` is categorically different: it means the read-back of the
-- patient's other meds was not permitted AT ALL, so the union is empty and drug–drug, drug–allergy and
-- duplicate checks CANNOT FIRE. The compute correctly reports that rather than lying (06-06's own
-- addition), but a caller that dispensed on it would be dispensing with ZERO safety coverage while the
-- payload said `all_clear` — the fail-open bug wearing an all_clear's clothes. So it fails CLOSED.
--
-- ⚠ MEASURED, NOT ASSUMED — this is a REAL reachable state, not a theoretical one (M-017: ask whether
-- the gate ever FIRES). authz.pharmacy_holds_active_claim_for_safety (…0111, D6-49/D6-50) requires
-- `mr.status = 'active'`. This RPC's M1 recheck admits `status IN ('active','on-hold')` per the plan.
-- ⇒ For an ON-HOLD script the narrow read gate is FALSE, so the compute returns record_access:'denied'
--   and `all_clear` over an EMPTY union — and without this wall a pharmacist could put a script
--   on-hold (D6-03, awaiting stock) and then dispense it with every interaction check silently blind.
--   Asserted in dispense_test.sql (an on-hold script → safety_check_failed, NO dispense row).
-- ⚠ CONSEQUENCE, SURFACED NOT SILENT (→ DF-87): there is NO resume/un-hold RPC in this schema
--   (verified in pg_proc — the only medication RPCs are create/accept/decline/hold/check), so
--   `on-hold` is TERMINAL and an on-hold script is currently UNDISPENSABLE. That is the SAFE
--   direction, and widening the narrow read to on-hold is a PDPB/consent decision belonging to the
--   founder, never an implementer (Rule 4 — the same discipline that produced D6-49/D6-50). DF-87 asks
--   for the resume RPC. Nothing unsafe ships meanwhile: the refusal is loud, never a blind dispense.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- H2/M1 — LOCK FIRST, THEN REVALIDATE (ENGINEERING.md §11: "non-atomic booking" is a named prior defect).
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- `SELECT … FROM public.medication_requests WHERE id = … FOR UPDATE` is the FIRST row access, and
-- every status/validity/authority/fill decision is read UNDER it. This is one lock fixing two bugs:
--   • M1 (all-3-reviewer consensus): a prescriber cancels after an adverse event, the pharmacist taps
--     Dispense from a stale screen. Cancelling does NOT clear accepted_by_org, so the authority step
--     still passes — without the recheck a `completed` dispense lands FOR A CANCELLED DRUG. Checking
--     status BEFORE the lock is a TOCTOU hole; it is re-read under it.
--   • H2: two pharmacists (or one double-tap) dispensing concurrently. The loser blocks on the lock,
--     then re-reads the winner's COMMITTED row (READ COMMITTED takes a fresh snapshot per statement)
--     and is refused by the status recheck / over_dispense / no_refills_left walls.
-- Re-auth runs BEFORE the lock: a caller who cannot prove a step-up should never take a row lock on a
-- prescription (a lock held by an unproven caller is a cheap denial-of-service on dispensing).
-- ⚠ The genuine two-session race lives in `supabase/tests/race/pharmacy_dispense_race.sh`, NOT pgTAP:
-- pgTAP files are BEGIN/ROLLBACK-wrapped so a second session cannot see their fixtures, and dblink is
-- structurally unavailable to the role the suite runs as (measured 4 ways — 06-04-SUMMARY). Two
-- SEQUENTIAL calls prove idempotency, NOT locking (M8's whole point).
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- H3 — THE FILL-EPISODE MODEL. It REPLACES the `fills_used = COUNT(dispense rows)` model, which was
-- an outright bug: it made D6-12 impossible.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- 06-PATTERNS GROUP C step 7 and the pre-review plan both said: fills_used = COUNT(*) over dispenses,
-- block when fills_used > refills_allowed + 1. Replay D6-12 ("support partial fills… the remainder
-- dispenses later") on a 30-tablet, 0-refill script: dispense 10 → COUNT=1, ok. Dispense the
-- remaining 20 → COUNT=2 > 0+1 ⇒ **no_refills_left**. THE REMAINDER IS UNDISPENSABLE. A partial fill
-- burned a whole refill episode, and the patient cannot collect the other 20 tablets. That directly
-- contradicts the founder decision the same plan cited. (Ledger M-017 — visible in the PLAN TEXT
-- ALONE, needing no schema access, and the plan-checker PASSED it anyway.)
--
-- The model here counts EPISODES, not ROWS. A fill episode is a server-assigned `fill_number`; many
-- partial rows may sum into ONE episode:
--   N            := dispense_quantity                      (the per-fill authorised quantity)
--   max_fills    := COALESCE(refills_allowed, 0) + 1       (RESEARCH Pitfall 6 — the off-by-one:
--                                                           refills_allowed=2 ⇒ original + 2 = 3 fills)
--   current fill := MAX(fill_number) over COMPLETED dispenses of this script
--   if SUM(quantity) within the current fill >= N   → that episode is closed; this dispense opens
--                                                     fill_number + 1
--   else                                            → this dispense CONTINUES the current episode
--   fill_number > max_fills                         → no_refills_left
--   (sum within this episode) + p_quantity > N      → over_dispense
--   status → 'completed' ONLY when this episode reaches N **AND** fill_number = max_fills  (D6-16)
-- Replay verified in dispense_test.sql: 10-then-20 on a 30/0-refill script COMPLETES it; on a
-- 30/1-refill script 10+20 closes fill 1 but leaves the script `active` (fill 2 still owed).
--
-- ⚠ COALESCE(refills_allowed, 0): `refills_allowed` is NULLABLE and NULL means the prescriber named no
--   repeats. FHIR reads an absent numberOfRepeatsAllowed as no repeats authorised, and for a
--   safety-critical count the conservative reading is the only defensible one — the failure direction
--   is a refusal (loud, recoverable), never an over-dispense (silent, in the patient's body).
-- ⚠ dispense_quantity NULL (D6-16's open-ended repeat script): N is UNKNOWN. We will not invent one
--   (ENGINEERING.md §2 — no fake data), so there is no over_dispense wall and the script NEVER auto-
--   completes ("fully dispensed" cannot be established without N). Each dispense opens its own
--   episode, still bounded by max_fills — which is D6-16's "dispensed 2×" counter, returned as
--   `dispense_count`. Only the ROW COUNT is knowable there, and that is exactly what is reported.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- THE CANONICAL DISPENSE UNIT — why it is NOT dose_unit.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- The plan says "derive the expected unit from the prescription (dose_unit / a dispense_unit)". There
-- is no dispense_unit column, and **dose_unit is the wrong column**: verified live, dose_unit = 'mg'
-- (the dose STRENGTH — …0062:55 "e.g. 'mg'") while dispense_quantity is a COUNT ("…0062:60 e.g. 14
-- (tablets to dispense)"). Requiring quantity_unit = dose_unit would force a pharmacist handing over
-- 14 tablets to record unit='mg', and a 14-mg-vs-14-tablet confusion would pass the guard.
-- So: `medication_requests.dispense_unit` is added here (nullable, prescribe-side forward-looking) and
--   • dispense_unit IS NOT NULL  → p_quantity_unit MUST match it (case/space-insensitive);
--   • dispense_unit IS NULL      → the FIRST completed dispense ESTABLISHES the script's unit and every
--                                  later fill must match it.
-- The second limb is not a fallback, it is the actual hazard control: the danger H3 names is the
-- ROLLUP summing incompatible units (10 tablets + 20 mL = "30" of nothing, silently completing a
-- script). Requiring all fills of one script to share ONE unit is what makes SUM(quantity_value)
-- MEAN anything — and it needs no invented clinical default. A unit-less script is not left unguarded.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- H8 / D6-44 — the ack contract (the SERVER side; D6-43/D6-44 changed only CAPTURE, never this).
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
--   p_interaction_ack :: jsonb = [{"finding_id": "<md5>", "coded_reason": "<code>"}, …]
-- The findings are RECOMPUTED here, under the lock, against the ACTUALLY-DISPENSED product (H4) — a
-- client-supplied findings list is never trusted. Then:
--   • every ack MUST reference a finding_id in the CURRENT GATING set (contraindicated+major). An ack
--     keyed to anything else is stale (the client is working from a superseded preview) or fabricated
--     → unacknowledged_interaction. This is what stops a reason recorded for finding A satisfying
--     finding B — and it is why finding_id is a deterministic hash over (kind, rule, ORDERED pair)
--     rather than the bare drug_interactions.id, which is NOT unique for CLASS rules (06-06).
--   • the GATING set is exactly what `result_digest` covers, which is why acks are matched against it.
--   • D6-43: `moderate` RENDERS but NEVER GATES and carries NO ack affordance — this gate names
--     "moderate" nowhere, and a lone unacknowledged Moderate must NOT block (asserted).
--   • D6-41: `minor` is data-only, never rendered, never gates.
--   • D6-44: the coded reason (the per-pair picker selection) is what SATISFIES the gate. The optional
--     free-text note is NOT load-bearing — a Major carrying ONLY a note and no coded reason still
--     raises unacknowledged_interaction (asserted).
--   • D6-46: "Prescriber already reviewed this" is just one more coded_reason value — no server change.
--
-- ── M7 — the optional note is ENCRYPTED (interaction_override_reason_cipher :: BYTEA) ─────────────
-- authz.encrypt_phi(text, text DEFAULT 'phi_dek_v1') RETURNS **bytea** (live catalog, not inferred).
-- The plan specified `text`. Every sibling cipher on this schema is bytea (note_cipher,
-- decline_reason_cipher, prescribe_interaction_override_cipher). A text column would force a lossy
-- cast. This is the THIRD time this exact plan error has been corrected — 06-03 fixed it for
-- prescribe_interaction_override_cipher and 06-04 for decline_reason_cipher, and both SUMMARYs warned.
-- Free-text override entries are documented to contain PHI and sometimes passwords (D6-44 F6); D6-44
-- makes them optional and non-load-bearing, and this column keeps them encrypted at rest.
--
-- ── D6-13 validity ────────────────────────────────────────────────────────────────────────────────
-- `medication_requests.valid_until` is added here and ENFORCED (past it → prescription_expired). It is
-- NULLABLE and NULL does NOT block. ⚠ STATED PLAINLY RATHER THAN IMPLIED (M-017): **no writer sets it
-- today**, so in production this gate does not yet fire. A max-validity default (authored_on + N days)
-- is a clinical/regulatory POLICY number — Pakistani prescription validity is a DRAP/founder question
-- and transplanting a foreign rule (UK 6 months, US per-state) and presenting it as ours would be
-- fabricating clinical data (ENGINEERING.md §2). The MECHANISM ships and is tested; the NUMBER is DF-88.
--
-- ── Fan-out (D6-19/D6-20) ─────────────────────────────────────────────────────────────────────────
-- EXACTLY ONE minimal notifications row each to the patient (patients.user_id) and the prescriber
-- (encounters.recorded_by via the script's encounter_id) — NULL-safe and deduped. **NO DRUG NAME in
-- the title** (stricter than labs, which could name the report type): the drug reveals the condition
-- (HIV/psych/oncology — D6-28's whole premise), and a notification lands on a lock screen.
--
-- Audit is automatic: the AFTER triggers on medication_dispenses (…0035:93-95) and medication_requests
-- (…0034:105-107) record every write append-only with the caller as actor — including the coded ack
-- and the cipher. No explicit audit row is needed.
--
-- Depends on: 008 (authz.is_active/has_permission), 016/065/085 (the bcrypt step-up pattern), 017
-- (authz.encrypt_phi → bytea), 020 (public.patients.user_id), 029 (public.practitioners), 030
-- (public.encounters.recorded_by), 034/062/099 (medication_requests + PLAIN structured dosage + claim
-- columns), 035 (public.medication_dispenses + the audit trigger), 077 (public.notifications),
-- 104/110/111 (public.api_check_medication_safety — the fail-closed compute re-run here), 109 (the C1
-- RPC-only write boundary — sorts AFTER this file; no grant is restored). Portable standard SQL
-- (D-02): idempotent (ADD COLUMN IF NOT EXISTS / CREATE OR REPLACE); no secrets; no network I/O.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.medication_requests — additive columns (the …0062 ADD COLUMN IF NOT EXISTS idiom).
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.medication_requests
  -- D6-13 validity. Enforced below; NULL = no expiry recorded. No writer sets it yet — DF-88.
  ADD COLUMN IF NOT EXISTS valid_until   timestamptz,
  -- The unit `dispense_quantity` is counted in (tablets / mL / …). NOT dose_unit ('mg' = strength).
  ADD COLUMN IF NOT EXISTS dispense_unit text;

COMMENT ON COLUMN public.medication_requests.valid_until IS
  'D6-13 prescription validity. Past it, api_dispense_medication raises prescription_expired. NULLABLE '
  'and NULL does NOT block: no writer sets it yet, and the max-validity POLICY (authored_on + N days) '
  'is a DRAP/founder decision, never an implementer''s invention (DF-88).';

COMMENT ON COLUMN public.medication_requests.dispense_unit IS
  'The canonical unit dispense_quantity is counted in (e.g. ''tablet'', ''mL''). NOT dose_unit, which is '
  'the dose STRENGTH (''mg''). When NULL, the first completed dispense establishes the script''s unit and '
  'every later fill must match — this is what makes SUM(quantity_value) across partial fills meaningful.';

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.medication_dispenses — additive columns (D6-10/12/14/33/44, H2, M7).
--     Additive-safe: every CHECK admits the pre-existing rows (quantity_value is NULLABLE on …0035 and
--     a pre-existing 'preparation' row carries NULL) — a CHECK must hold for rows already on disk.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.medication_dispenses
  -- D6-14/D6-33: the ACTUALLY-dispensed product, distinct from the prescribed. A coded pick where one
  -- exists, OR an honest free-text brand. NEVER a fabricated DRAP code (DF-50).
  ADD COLUMN IF NOT EXISTS dispensed_code_system  text,
  ADD COLUMN IF NOT EXISTS dispensed_code_code    text,
  ADD COLUMN IF NOT EXISTS dispensed_code_display text,
  ADD COLUMN IF NOT EXISTS dispensed_brand_text   text,
  -- D6-44: the coded per-pair reason keyed to the exact finding_id. This is what satisfies the gate.
  ADD COLUMN IF NOT EXISTS interaction_ack        jsonb,
  -- D6-44/M7: the OPTIONAL free-text note. ENCRYPTED. bytea — encrypt_phi RETURNS bytea (live catalog).
  ADD COLUMN IF NOT EXISTS interaction_override_reason_cipher bytea,
  -- H3: the server-assigned fill episode. Existing rows default to 1.
  ADD COLUMN IF NOT EXISTS fill_number            int NOT NULL DEFAULT 1,
  -- H2: the client idempotency key (the retry backstop behind the row lock).
  ADD COLUMN IF NOT EXISTS idempotency_key        text;

-- Positive quantity (D6-12 boundary). Admits NULL so the …0035 rows on disk stay valid; the RPC
-- additionally REQUIRES a non-null positive quantity for every row IT writes (invalid_quantity).
ALTER TABLE public.medication_dispenses
  DROP CONSTRAINT IF EXISTS medication_dispenses_quantity_positive;
ALTER TABLE public.medication_dispenses
  ADD CONSTRAINT medication_dispenses_quantity_positive
  CHECK (quantity_value IS NULL OR quantity_value > 0);

ALTER TABLE public.medication_dispenses
  DROP CONSTRAINT IF EXISTS medication_dispenses_fill_number_positive;
ALTER TABLE public.medication_dispenses
  ADD CONSTRAINT medication_dispenses_fill_number_positive
  CHECK (fill_number >= 1);

-- H2: the idempotency backstop. Partial (non-error rows only) so a corrected dispense's key may be
-- reused by the corrected re-submit. The row lock is the PRIMARY serialiser; this is defence in depth
-- — it is what still holds if someone ever removes the FOR UPDATE.
CREATE UNIQUE INDEX IF NOT EXISTS uq_medication_dispenses_idempotency_key
  ON public.medication_dispenses (idempotency_key)
  WHERE idempotency_key IS NOT NULL AND status <> 'entered-in-error';

-- The fill-episode rollup reads (medication_request_id, fill_number) on every dispense.
CREATE INDEX IF NOT EXISTS idx_medication_dispenses_request_fill
  ON public.medication_dispenses (medication_request_id, fill_number);

COMMENT ON COLUMN public.medication_dispenses.fill_number IS
  'H3 server-assigned FILL EPISODE (1 … refills_allowed+1). Many partial dispense rows may sum into ONE '
  'episode — refills count EPISODES, never ROWS. Counting rows makes a partial fill burn a whole refill '
  'and the remainder undispensable, contradicting D6-12 (ledger M-017).';

COMMENT ON COLUMN public.medication_dispenses.interaction_ack IS
  'D6-44: [{"finding_id","coded_reason"}] — the per-pair CODED reason keyed to the EXACT current '
  'finding_id, recomputed server-side. Satisfies the Major gate (H8). The optional free-text note rides '
  'in interaction_override_reason_cipher and is NOT load-bearing.';

COMMENT ON COLUMN public.medication_dispenses.interaction_override_reason_cipher IS
  'D6-44/M7: the OPTIONAL free-text override note, ENCRYPTED via authz.encrypt_phi (bytea). Optional and '
  'non-load-bearing by design — mandatory free text is documented to produce junk and to contain PHI and '
  'sometimes passwords (D6-44 F5/F6). A Major with ONLY a note and no coded_reason still fails the gate.';

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.api_dispense_medication — the RX-04 composition.
--     ONE all-default signature, deliberately (M-031/M9): two fully-defaulted overloads produce this
--     project's known RUNTIME 42725 "function is not unique" while db reset and every internal-callee
--     test stay green (the 2026-07-12 api_record_security_event bug).
--
--     Returns {dispensed:true, dispense_id, fill_number, fill_complete, fills_used, fills_authorized,
--              refills_remaining, dispense_count, prescription_status, recipients, result_digest}
--          OR {dispensed:true, idempotent_replay:true, …} on a retried submit with the same key.
--     Every refusal is a RAISE (P0001), never a silent no-op: not_authenticated / not_authorized /
--     reauth_required / prescription_not_dispensable / prescription_expired / invalid_quantity /
--     unit_mismatch / no_refills_left / over_dispense / safety_check_failed / safety_findings_changed /
--     contraindicated_blocked / unacknowledged_interaction.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_dispense_medication(
  p_medication_request_id       uuid,
  p_quantity_value              numeric  DEFAULT NULL,
  p_quantity_unit               text     DEFAULT NULL,
  p_dispensed_brand_text        text     DEFAULT NULL,
  p_dispensed_code_system       text     DEFAULT NULL,
  p_dispensed_code_code         text     DEFAULT NULL,
  p_dispensed_code_display      text     DEFAULT NULL,
  p_dispensed_ingredient_rxcuis text[]   DEFAULT NULL,
  p_interaction_ack             jsonb    DEFAULT NULL,
  p_interaction_override_note   text     DEFAULT NULL,
  p_expected_result_digest      text     DEFAULT NULL,
  p_idempotency_key             text     DEFAULT NULL,
  p_stepup_password             text     DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid            uuid;
  v_pwd_hash       text;

  -- the locked prescription row
  v_pid            uuid;
  v_status         text;
  v_intent         text;
  v_pharmacy_org   uuid;
  v_enc            uuid;
  v_valid_until    timestamptz;
  v_n              numeric;      -- dispense_quantity (the per-fill authorised quantity); may be NULL
  v_script_unit    text;         -- dispense_unit; may be NULL
  v_max_fills      int;

  -- Scalars, not a record: a `SELECT … INTO <record>` that matches no row leaves the record
  -- unassigned, and touching a field of it then RAISEs "record is not assigned yet" — which would
  -- turn the FIRST-EVER dispense (the empty-idempotency case) into an internal error.
  v_prior_id       uuid;
  v_prior_fill     int;
  v_prior_qty      numeric;
  v_prior_unit     text;
  v_unit_norm      text;
  v_canon_unit     text;
  v_cur_fill       int;
  v_sum_cur        numeric;
  v_fill           int;
  v_filled         numeric;      -- already dispensed WITHIN the episode this dispense joins
  v_new_sum        numeric;
  v_fill_complete  boolean;
  v_dispense_count int;

  v_safety         jsonb;
  v_sqlstate       text;
  v_digest         text;
  v_gating         jsonb;
  v_cipher         bytea;

  v_id             uuid;
  v_performer      uuid;
  v_patient_uid    uuid;
  v_provider_uid   uuid;
  v_recipients     int := 0;
  v_new_status     text;
  r                record;
BEGIN
  -- ── (1) Auth + active. A suspended pharmacist keeps their membership, so is_active is the gate. ──
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── (2) C10 / AUTH-07 — SERVER-verified re-auth BEFORE any write AND before taking a row lock. ──
  --     bcrypt vs auth.users.encrypted_password (the …0016/…0065/…0085 pattern — never an invented
  --     helper). DF-49's lesson: the server ALWAYS verifies; a client-side step-up is not a boundary.
  IF p_stepup_password IS NULL OR p_stepup_password = '' THEN
    RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
  END IF;
  SELECT u.encrypted_password INTO v_pwd_hash FROM auth.users u WHERE u.id = v_uid;
  IF v_pwd_hash IS NULL OR v_pwd_hash = ''
     OR v_pwd_hash <> extensions.crypt(p_stepup_password, v_pwd_hash) THEN
    RAISE EXCEPTION 'reauth_required' USING ERRCODE = 'P0001';
  END IF;

  -- ── (3) H2/M1 — LOCK THE PRESCRIPTION ROW. The first row access; everything below reads under it. ──
  SELECT mr.patient_id, mr.status, mr.intent, mr.accepted_by_org, mr.encounter_id,
         mr.valid_until, mr.dispense_quantity, mr.dispense_unit,
         COALESCE(mr.refills_allowed, 0) + 1
    INTO v_pid, v_status, v_intent, v_pharmacy_org, v_enc,
         v_valid_until, v_n, v_script_unit,
         v_max_fills
  FROM public.medication_requests mr
  WHERE mr.id = p_medication_request_id
  FOR UPDATE;

  -- 0-leak: a missing script → not_authorized, never "not found" (the …0085 idiom).
  IF v_pid IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── (4) D6-30 order-scoped authority — the script must be one THIS pharmacy holds. A non-holding
  --     pharmacy → not_authorized BEFORE any write (T-06-18). The claim (06-04/…0102) is what stamps
  --     accepted_by_org, and its atomicity is the reason two pharmacies cannot both dispense — if this
  --     ever reads ownership any other way, that property is void.
  --     Authority does NOT depend on status, which is what lets the idempotency replay (6) sit ahead
  --     of the M1 status recheck (7) while still being served only to a caller who holds the claim.
  IF v_pharmacy_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id     = v_uid
         AND fm.facility_id = v_pharmacy_org
         AND fm.role        = 'pharmacist'
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── (5) Capability gate (…0035:16-18 seeds medication_dispense.write → pharmacist). ──
  IF NOT (SELECT authz.has_permission('medication_dispense.write', v_pharmacy_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── (6) H2 idempotency short-circuit — UNDER THE LOCK and AHEAD OF THE M1 RECHECK. Both placements
  --     are load-bearing and both were caught by a RED test, not by reasoning:
  --     • UNDER the lock: pre-lock this RACES — two concurrent retries with one key both see nothing,
  --       both proceed, and the loser gets a raw 23505 instead of the prior result.
  --     • AHEAD of the M1 status recheck: the canonical retry is "the network dropped AFTER the write
  --       committed", and a successful full fill FLIPS THE SCRIPT TO `completed` — so behind M1 the
  --       retry raises prescription_not_dispensable instead of replaying, which defeats the entire
  --       purpose of the key. A retry on a since-cancelled script likewise replays: the dispense
  --       already happened, and the client is asking whether its call landed, not to dispense again.
  --     • AFTER authority + capability: a key can never be probed by a caller with no rights here.
  IF p_idempotency_key IS NOT NULL AND p_idempotency_key <> '' THEN
    SELECT d.id, d.fill_number, d.quantity_value, d.quantity_unit
      INTO v_prior_id, v_prior_fill, v_prior_qty, v_prior_unit
    FROM public.medication_dispenses d
    WHERE d.idempotency_key = p_idempotency_key
      AND d.status <> 'entered-in-error';

    IF v_prior_id IS NOT NULL THEN
      RETURN jsonb_build_object(
        'dispensed',             true,
        'idempotent_replay',     true,
        'dispense_id',           v_prior_id,
        'medication_request_id', p_medication_request_id,
        'fill_number',           v_prior_fill,
        'quantity_value',        v_prior_qty,
        'quantity_unit',         v_prior_unit,
        'prescription_status',   v_status
      );
    END IF;
  END IF;

  -- ── (7) M1 — revalidate intent + status UNDER the lock. A cancelled/completed/stopped/draft script
  --     is refused HERE, even though its accepted_by_org survives the cancel and the authority gate
  --     above already passed. This is the TOCTOU wall: a prescriber cancels after an adverse event,
  --     the pharmacist taps Dispense from a stale screen. Checking status before the lock would be
  --     the same hole one statement earlier.
  IF v_intent <> 'order' OR v_status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'prescription_not_dispensable' USING ERRCODE = 'P0001';
  END IF;

  -- ── (8) D6-13 validity. Mechanism live + tested; no writer sets valid_until yet (DF-88). ──
  IF v_valid_until IS NOT NULL AND now() > v_valid_until THEN
    RAISE EXCEPTION 'prescription_expired' USING ERRCODE = 'P0001';
  END IF;

  -- ── (9) Quantity + the canonical unit (D6-12 boundaries). ──
  IF p_quantity_value IS NULL OR p_quantity_value <= 0 THEN
    RAISE EXCEPTION 'invalid_quantity' USING ERRCODE = 'P0001';
  END IF;
  v_unit_norm := lower(btrim(COALESCE(p_quantity_unit, '')));
  IF v_unit_norm = '' THEN
    RAISE EXCEPTION 'unit_mismatch' USING ERRCODE = 'P0001';
  END IF;

  -- The canonical unit: the script's declared dispense_unit, else the unit the FIRST completed
  -- dispense established. Either way, every fill of one script shares ONE unit — which is what makes
  -- the SUM below mean anything (10 tablets + 20 mL must never total "30").
  v_canon_unit := lower(btrim(COALESCE(
    v_script_unit,
    (SELECT d.quantity_unit
       FROM public.medication_dispenses d
      WHERE d.medication_request_id = p_medication_request_id
        AND d.status = 'completed'
        AND d.quantity_unit IS NOT NULL
      ORDER BY d.created_at
      LIMIT 1),
    '')));
  IF v_canon_unit <> '' AND v_canon_unit <> v_unit_norm THEN
    RAISE EXCEPTION 'unit_mismatch' USING ERRCODE = 'P0001';
  END IF;

  -- ── (10) H3 — the FILL-EPISODE rollup. Episodes, never rows. ──
  SELECT COALESCE(MAX(d.fill_number), 0)
    INTO v_cur_fill
  FROM public.medication_dispenses d
  WHERE d.medication_request_id = p_medication_request_id
    AND d.status = 'completed';

  IF v_cur_fill = 0 THEN
    v_fill   := 1;
    v_filled := 0;
  ELSE
    SELECT COALESCE(SUM(d.quantity_value), 0)
      INTO v_sum_cur
    FROM public.medication_dispenses d
    WHERE d.medication_request_id = p_medication_request_id
      AND d.status = 'completed'
      AND d.fill_number = v_cur_fill;

    IF v_n IS NOT NULL AND v_sum_cur >= v_n THEN
      -- The current episode is satisfied → this dispense opens the next one.
      v_fill   := v_cur_fill + 1;
      v_filled := 0;
    ELSIF v_n IS NULL THEN
      -- Open-ended (D6-16): N unknown ⇒ an episode can never be "satisfied", so every dispense opens
      -- its own. `dispense_count` is the only honest rollup here.
      v_fill   := v_cur_fill + 1;
      v_filled := 0;
    ELSE
      -- Partial fill outstanding → this dispense CONTINUES the same episode (D6-12: the remainder
      -- dispenses later, and it must NOT burn a refill).
      v_fill   := v_cur_fill;
      v_filled := v_sum_cur;
    END IF;
  END IF;

  IF v_fill > v_max_fills THEN
    RAISE EXCEPTION 'no_refills_left' USING ERRCODE = 'P0001';
  END IF;

  IF v_n IS NOT NULL AND (v_filled + p_quantity_value) > v_n THEN
    RAISE EXCEPTION 'over_dispense' USING ERRCODE = 'P0001';
  END IF;

  -- ── (11) THE FAIL-CLOSED SAFETY GATE — re-run UNDER THE LOCK against the ACTUALLY-DISPENSED
  --     product (H4). The dispensed ingredient set is UNIONed into the compute's target set, so a
  --     substituted product whose ingredients differ from the prescribed is genuinely re-checked and
  --     ITS findings apply. A substitution that is never checked is a drug reaching the patient
  --     unchecked.
  BEGIN
    v_safety := (SELECT public.api_check_medication_safety(
                   p_medication_request_id       := p_medication_request_id,
                   p_dispensed_ingredient_rxcuis := p_dispensed_ingredient_rxcuis));
  EXCEPTION WHEN OTHERS THEN
    -- NEVER dispense blind. The compute has no handler precisely so this one can catch and REFUSE.
    GET STACKED DIAGNOSTICS v_sqlstate = RETURNED_SQLSTATE;
    RAISE EXCEPTION 'safety_check_failed'
      USING ERRCODE = 'P0001', DETAIL = 'check_sqlstate=' || COALESCE(v_sqlstate, 'unknown');
  END;

  IF v_safety IS NULL THEN
    RAISE EXCEPTION 'safety_check_failed'
      USING ERRCODE = 'P0001', DETAIL = 'check_returned_null';
  END IF;

  -- ZERO coverage is not all-clear (see the header). The D6-37 PARTIAL exclusions
  -- (excluded_vault / excluded_hidden) are deliberately NOT blocked — only a total read denial is.
  IF COALESCE(v_safety -> 'coverage' ->> 'record_access', 'denied') <> 'granted' THEN
    RAISE EXCEPTION 'safety_check_failed'
      USING ERRCODE = 'P0001', DETAIL = 'record_access_denied';
  END IF;

  v_digest := v_safety ->> 'result_digest';

  -- H8: preview→submit drift. Optional (a client that sends no digest is not forced to), but when it
  -- IS sent it must match, or the pharmacist is acking a findings list that no longer exists.
  IF p_expected_result_digest IS NOT NULL
     AND p_expected_result_digest IS DISTINCT FROM v_digest THEN
    RAISE EXCEPTION 'safety_findings_changed' USING ERRCODE = 'P0001';
  END IF;

  -- The GATING set: contraindicated + major (which includes every `unresolved` — M4). This is exactly
  -- the set result_digest covers, and exactly the set acks are matched against.
  SELECT COALESCE(jsonb_agg(f), '[]'::jsonb)
    INTO v_gating
  FROM jsonb_array_elements(COALESCE(v_safety -> 'findings', '[]'::jsonb)) f
  WHERE f ->> 'tier' IN ('contraindicated', 'major');

  -- Contraindicated → hard stop, non-overridable in v1 (D6-41: the tier is populated ONLY for genuine
  -- danger — a handful of rows — precisely so this stop stays credible). Break-glass is DF-83/Phase 9.
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_gating) g WHERE g ->> 'tier' = 'contraindicated'
  ) THEN
    RAISE EXCEPTION 'contraindicated_blocked' USING ERRCODE = 'P0001';
  END IF;

  -- H8 (a) — reject STALE / FABRICATED acks: every ack must name a finding_id in the CURRENT gating
  -- set. This is what stops a reason recorded for finding A satisfying finding B.
  IF p_interaction_ack IS NOT NULL THEN
    IF jsonb_typeof(p_interaction_ack) <> 'array' THEN
      RAISE EXCEPTION 'unacknowledged_interaction'
        USING ERRCODE = 'P0001', DETAIL = 'ack_must_be_an_array';
    END IF;
    FOR r IN
      SELECT a.finding_id
      FROM jsonb_to_recordset(p_interaction_ack) AS a(finding_id text, coded_reason text)
    LOOP
      IF r.finding_id IS NULL
         OR NOT EXISTS (
           SELECT 1 FROM jsonb_array_elements(v_gating) g WHERE g ->> 'finding_id' = r.finding_id
         )
      THEN
        RAISE EXCEPTION 'unacknowledged_interaction'
          USING ERRCODE = 'P0001', DETAIL = 'stale_or_fabricated_ack';
      END IF;
    END LOOP;
  END IF;

  -- H8 (b) — every CURRENT major must carry a non-blank CODED reason for its EXACT finding_id (D6-44).
  -- The optional free-text note is NOT load-bearing and cannot satisfy this.
  FOR r IN
    SELECT g ->> 'finding_id' AS finding_id
    FROM jsonb_array_elements(v_gating) g
    WHERE g ->> 'tier' = 'major'
  LOOP
    IF NOT EXISTS (
      SELECT 1
      FROM jsonb_to_recordset(COALESCE(p_interaction_ack, '[]'::jsonb))
             AS a(finding_id text, coded_reason text)
      WHERE a.finding_id = r.finding_id
        AND btrim(COALESCE(a.coded_reason, '')) <> ''
    ) THEN
      RAISE EXCEPTION 'unacknowledged_interaction' USING ERRCODE = 'P0001';
    END IF;
  END LOOP;

  -- ── (12) The write. M7: the optional note is encrypted; a blank one stays NULL rather than storing
  --     a cipher of ''. performer_id is NULL-safe (a pharmacist may have no practitioner row).
  IF btrim(COALESCE(p_interaction_override_note, '')) <> '' THEN
    v_cipher := (SELECT authz.encrypt_phi(p_interaction_override_note));
  END IF;

  SELECT pr.id INTO v_performer FROM public.practitioners pr WHERE pr.user_id = v_uid;

  INSERT INTO public.medication_dispenses (
    patient_id, organization_id, medication_request_id, performer_id, status,
    quantity_value, quantity_unit, handed_over_at,
    dispensed_code_system, dispensed_code_code, dispensed_code_display, dispensed_brand_text,
    interaction_ack, interaction_override_reason_cipher, fill_number, idempotency_key
  )
  VALUES (
    v_pid, v_pharmacy_org, p_medication_request_id, v_performer, 'completed',
    p_quantity_value, btrim(p_quantity_unit), now(),
    p_dispensed_code_system, p_dispensed_code_code, p_dispensed_code_display,
    NULLIF(btrim(COALESCE(p_dispensed_brand_text, '')), ''),
    p_interaction_ack, v_cipher, v_fill, NULLIF(p_idempotency_key, '')
  )
  RETURNING id INTO v_id;

  -- ── (13) H3 rollup → D6-16. Complete ONLY when this episode reached N **AND** it is the last
  --     authorised fill. A partial fill, or an outstanding refill, leaves the script `active`.
  v_new_sum       := v_filled + p_quantity_value;
  v_fill_complete := v_n IS NOT NULL AND v_new_sum >= v_n;
  v_new_status    := v_status;

  IF v_fill_complete AND v_fill = v_max_fills THEN
    UPDATE public.medication_requests
       SET status = 'completed', updated_at = now()
     WHERE id = p_medication_request_id
       AND status <> 'completed';
    v_new_status := 'completed';
  END IF;

  -- D6-16's founder note: the dispense COUNTER, for open-ended scripts with no fixed quantity.
  SELECT COUNT(*)::int INTO v_dispense_count
  FROM public.medication_dispenses d
  WHERE d.medication_request_id = p_medication_request_id
    AND d.status = 'completed';

  -- ── (14) Fan-out (D6-19/D6-20). EXACTLY ONE minimal row per recipient. NO DRUG NAME — the drug
  --     reveals the condition and a notification lands on a lock screen.
  SELECT p.user_id INTO v_patient_uid FROM public.patients p WHERE p.id = v_pid;
  IF v_patient_uid IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_patient_uid, 'prescription_dispensed', 'medication_dispense', v_id,
            'Your prescription has been dispensed — open the app');
    v_recipients := v_recipients + 1;
  END IF;

  IF v_enc IS NOT NULL THEN
    SELECT e.recorded_by INTO v_provider_uid FROM public.encounters e WHERE e.id = v_enc;
  END IF;
  IF v_provider_uid IS NOT NULL AND v_provider_uid IS DISTINCT FROM v_patient_uid THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_provider_uid, 'prescription_dispensed', 'medication_dispense', v_id,
            'A prescription you issued has been dispensed');
    v_recipients := v_recipients + 1;
  END IF;

  -- (15) Audit is automatic — the AFTER triggers on medication_dispenses/medication_requests recorded
  --      every write append-only with (SELECT auth.uid()) as the actor.
  RETURN jsonb_build_object(
    'dispensed',             true,
    'idempotent_replay',     false,
    'dispense_id',           v_id,
    'medication_request_id', p_medication_request_id,
    'fill_number',           v_fill,
    'quantity_value',        p_quantity_value,
    'quantity_unit',         btrim(p_quantity_unit),
    'dispensed_this_fill',   v_new_sum,
    'fill_authorized',       v_n,
    'fill_complete',         v_fill_complete,
    'fills_used',            v_fill,
    'fills_authorized',      v_max_fills,
    -- Additional fill EPISODES still authorised after this one. Correct in both states: if this
    -- episode just closed, v_fill episodes are spent; if it is still partially open, it is still
    -- v_fill's episode and the balance rides inside it — either way the FUTURE episodes are the same.
    'refills_remaining',     GREATEST(v_max_fills - v_fill, 0),
    'dispense_count',        v_dispense_count,
    'prescription_status',   v_new_status,
    'recipients',            v_recipients,
    'result_digest',         v_digest
  );
END;
$$;

-- Footer (Shared Pattern A). The FUNCTION grant only — NEVER a table write grant (C1/D6-38/…0109).
REVOKE ALL ON FUNCTION public.api_dispense_medication(uuid, numeric, text, text, text, text, text, text[], jsonb, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_dispense_medication(uuid, numeric, text, text, text, text, text, text[], jsonb, text, text, text, text) TO authenticated;

COMMENT ON FUNCTION public.api_dispense_medication(uuid, numeric, text, text, text, text, text, text[], jsonb, text, text, text, text) IS
  'RX-04 dispense (D6-10..20/30, H2/H3/H4/H8/M1). SECURITY DEFINER — the ONLY path a medication_dispenses '
  'row can exist (C1/D6-38/…0109); restores NO table grant. Locks the script FOR UPDATE first, revalidates '
  'status/intent/validity under it (M1), server-verifies the step-up (AUTH-07), enforces claim-scoped '
  'authority (D6-30), then re-runs api_check_medication_safety UNDER THE LOCK against the actually-dispensed '
  'product (H4) and fails CLOSED (safety_check_failed / contraindicated_blocked / unacknowledged_interaction; '
  'a stale ack or a denied read-back is a refusal, never a pass). Refills count fill EPISODES, never rows, so '
  'a partial fill does not burn a refill (H3/D6-12).';
