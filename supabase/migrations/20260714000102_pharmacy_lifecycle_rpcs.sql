-- Migration 102 (Phase 6, Plan 06-04) — PHARMACY LIFECYCLE RPCs (RX-03, D6-01/03/19/22, review M7):
-- the atomic accept (claim) + decline + hold. Mirrors …0079 (the shipped lab lifecycle).
--
-- ══ ATOMIC ACCEPT (D6-01) — first-writer-wins, RETURN-not-RAISE on the loser ═════════════════════════
-- api_accept_medication_request is a SINGLE conditional UPDATE … WHERE accepted_by IS NULL RETURNING.
-- The statement takes a row-level lock, so two concurrent claims serialize: the loser blocks on the
-- winner's lock, and when the winner commits, READ COMMITTED re-evaluates the UPDATE's WHERE against the
-- NEWLY-COMMITTED row (EvalPlanQual), sees accepted_by already set, matches 0 rows, and RETURNs
-- {claimed:false, reason:'already_accepted'} — it NEVER RAISEs (a RAISE would roll back the audit rows
-- the loser path needs — the …0042 api_claim_with_code Rule-1 lesson, …0079:84-87).
--
-- ⚠ THE PREDICATE MUST STAY INSIDE THE UPDATE. Hoisting it into a preceding
--     SELECT accepted_by INTO v; IF v IS NOT NULL THEN RETURN already_accepted; END IF; UPDATE …
-- is the regression this design exists to prevent: a plain SELECT takes no row lock, so BOTH sessions
-- read NULL, both proceed, and both stamp themselves — a DOUBLE CLAIM, which (via …0105's claim-scoped
-- authority) would let two pharmacies each dispense the same script. That regression is INVISIBLE to two
-- sequential calls in one session (they prove idempotency, not locking — review finding M8), so it is
-- proven here by a GENUINE two-session race: supabase/tests/race/pharmacy_claim_race.sh (see that file's
-- header for why the race cannot live in pgTAP: dblink is unavailable to the `postgres` role that
-- `supabase test db` runs as). pharmacy_claim_test.sql carries a cheap structural sentinel for the same
-- regression, mutation-proven to go RED.
--
-- ══ DECLINE / HOLD (D6-03/19/22) — status-flip soft-updates, never DELETE ════════════════════════════
-- Both scope authority to the HOLDING pharmacy (accepted_by_org ∈ the caller's pharmacist memberships —
-- you must ACCEPT before you can decline/hold). Decline requires a real reason (length ≥ 10, the …0027
-- break-glass reason guard) and flips status → 'cancelled'; hold flips → 'on-hold'. Each inserts ONE
-- notifications row for the prescriber (resolved via encounters.recorded_by — medication_requests carry
-- no requester column, D6-19; NULL recorder → skip the row). NEITHER hard-DELETEs (immutable audit + the
-- DELETE-not-RLS-filtered realtime gotcha). Titles carry NO drug name (D6-20) — a notification is
-- lock-screen-visible.
--
-- ══ M7 (review finding, 2026-07-16) — the reason gets its OWN field; note_cipher is NEVER touched ════
-- The labs analog stores its reject reason in service_requests.note_cipher (…0079:159). Cloning that
-- verbatim onto medication_requests would be a DATA-INTEGRITY BUG, because note_cipher there is the
-- PRESCRIBER's own clinical note: overwriting "No substitution; take with food" with "stock unavailable"
-- corrupts the CURRENT clinical record, and an audit trail of the old value does not make the current
-- record correct. The pharmacy lifecycle reason therefore lands in a DEDICATED column,
-- decline_reason_cipher, added below. Asserted in pharmacy_claim_test.sql: after a decline, the
-- prescriber's note_cipher still decrypts to its EXACT original plaintext.
--
-- ── DELTA vs the plan, verified against live schema (M-004: the plan is a hypothesis) ────────────────
--   D-1  The plan specified `decline_reason_cipher text`. authz.encrypt_phi(text,text) RETURNS **bytea**
--        (verified in the live catalog: `encrypt_phi | p_plain text, p_key_name text DEFAULT
--        'phi_dek_v1' | bytea`), and EVERY cipher column in this schema is bytea (note_cipher,
--        dosage_instruction_narrative_cipher — …0034:39-40; prescribe_interaction_override_cipher —
--        …0099). A text column would have forced a lossy/bogus cast. This is the SAME plan error 06-03
--        corrected for prescribe_interaction_override_cipher; the type is bytea here for the same reason.
--   D-2  medication_requests has no fulfillment_actor → `intent='order'` is the actor gate (as …0099/…0100).
--
-- Depends on: 008 (authz.is_active), 017 (authz.encrypt_phi — DEFINER-only, callable here as owner), 034
-- (medication_requests — status / note_cipher, left untouched), 099 (accepted_by* / visibility_scope),
-- 100 (authz.pharmacy_sees_medication_request — the claim guard), 077 (public.notifications — the fan-out
-- target), 004/019 (facility_memberships), 030 (encounters — recorded_by). Portable standard SQL (D-02):
-- idempotent (ADD COLUMN IF NOT EXISTS / CREATE OR REPLACE); no secrets; no forward reference.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (0) The DEDICATED encrypted pharmacy-lifecycle reason (M7). NEVER reuse note_cipher.
--     Narrative PHI-adjacent free text → encrypted via authz.encrypt_phi, which returns BYTEA (D-1).
--     Shared by decline and hold: it is the script's CURRENT pharmacy-lifecycle reason (the audit trail
--     holds every prior value). It is deliberately NOT projected by any pharmacy-facing read in this
--     plan — it is written for the prescriber-facing surfaces (MSG-01, Phase 11) and the audit record.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.medication_requests
  ADD COLUMN IF NOT EXISTS decline_reason_cipher bytea;

COMMENT ON COLUMN public.medication_requests.decline_reason_cipher IS
  'The PHARMACY''s decline/hold reason, encrypted via authz.encrypt_phi (bytea). DEDICATED on purpose '
  '(review finding M7): it must NEVER be stored in note_cipher, which is the PRESCRIBER''s own clinical '
  'note — overwriting that corrupts the current clinical record, and audit history does not make the '
  'current record correct. Written only by api_decline_medication_request / api_hold_medication_request.';

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_accept_medication_request — the atomic idempotent claim (D6-01). Mirrors …0079:32-95.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_accept_medication_request(
  p_medication_request_id uuid,
  p_organization_id       uuid DEFAULT NULL   -- acting pharmacy org; else the caller's pharmacy membership
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid;
  v_org uuid;
  v_id  uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the acting PHARMACY org: the client-supplied org iff the caller is a pharmacist there, else
  -- their (a) pharmacy membership. A non-pharmacy caller resolves NULL → not_a_pharmacy_member. The org
  -- is DERIVED from the caller's own memberships, never trusted from the client (no org spoofing).
  SELECT fm.facility_id INTO v_org
  FROM public.facility_memberships fm
  WHERE fm.user_id = v_uid
    AND fm.role = 'pharmacist'
    AND (p_organization_id IS NULL OR fm.facility_id = p_organization_id)
  ORDER BY (fm.facility_id = p_organization_id) DESC NULLS LAST
  LIMIT 1;
  IF v_org IS NULL THEN
    RAISE EXCEPTION 'not_a_pharmacy_member' USING ERRCODE = 'P0001';
  END IF;

  -- ── THE ATOMIC FIRST-WRITER-WINS CLAIM ──────────────────────────────────────────────────────────
  -- ONE statement. The UPDATE row-locks the script; a concurrent loser blocks here, then re-evaluates
  -- this WHERE against the winner's committed row (READ COMMITTED / EvalPlanQual), sees accepted_by set,
  -- and matches 0 rows. DO NOT hoist `accepted_by IS NULL` into a preceding SELECT (see the header).
  -- The WHERE re-checks pharmacy_sees_medication_request (the CLAIM visibility guard — distinct from the
  -- …0101 detail-read DECRYPT gate, which is accepted-only per C1) as defence-in-depth: a pharmacy cannot
  -- claim a script it could not see. The OLD-row values apply here (accepted_by_org is still NULL).
  UPDATE public.medication_requests mr
     SET accepted_by     = v_uid,
         accepted_by_org = v_org,
         accepted_at     = now(),
         updated_at      = now()
   WHERE mr.id = p_medication_request_id
     AND mr.intent = 'order'
     AND mr.status IN ('active', 'on-hold')
     AND mr.accepted_by IS NULL
     AND (SELECT authz.pharmacy_sees_medication_request(
            mr.id, mr.visibility_scope, mr.accepted_by_org, mr.intent, mr.status))
  RETURNING mr.id INTO v_id;

  -- Loser (0 rows) — RETURN a status, NEVER RAISE (a RAISE rolls back the audit rows the loser needs).
  IF v_id IS NULL THEN
    RETURN jsonb_build_object('claimed', false, 'reason', 'already_accepted');
  END IF;

  -- Winner — the AFTER audit trigger recorded the UPDATE (+ actor) automatically, and
  -- trg_sync_pharmacy_inbox_feed (…0100) has already re-synced the masked feed row's accepted flag.
  RETURN jsonb_build_object('claimed', true, 'id', v_id);
END;
$$;

REVOKE ALL ON FUNCTION public.api_accept_medication_request(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_accept_medication_request(uuid, uuid) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_decline_medication_request — the holding pharmacy declines with a required reason
--     (D6-03/22). Status → 'cancelled'; reason ENCRYPTED into the DEDICATED decline_reason_cipher (M7 —
--     NEVER note_cipher); ONE prescriber notification; NEVER a DELETE. Mirrors …0079:101-176.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_decline_medication_request(
  p_medication_request_id uuid,
  p_reason                text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_accepted_org uuid;
  v_status       text;
  v_enc          uuid;
  v_prescriber   uuid;
  v_id           uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT mr.accepted_by_org, mr.status, mr.encounter_id
    INTO v_accepted_org, v_status, v_enc
  FROM public.medication_requests mr
  WHERE mr.id = p_medication_request_id
    AND mr.intent = 'order';

  -- Authority: ONLY a pharmacist at the script's accepted_by_org may decline (you must have ACCEPTED it).
  -- A missing / unaccepted script (v_accepted_org NULL) OR a non-holder → not_authorized (no oracle).
  IF v_accepted_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_accepted_org
         AND fm.role = 'pharmacist'
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Required, non-trivial reason (the …0027 break-glass reason guard: ≥ 10 chars). This is the interim
  -- pharmacist→prescriber clarification channel until MSG-01 (Phase 11), so a junk reason is useless.
  IF p_reason IS NULL OR length(trim(p_reason)) < 10 THEN
    RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001';
  END IF;

  -- Only an OPEN script can be declined (a completed/already-terminal one cannot).
  IF v_status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'prescription_not_actionable' USING ERRCODE = 'P0001';
  END IF;

  -- Status-flip soft-update → 'cancelled' (NEVER DELETE). The reason is encrypted into the DEDICATED
  -- lifecycle field. note_cipher — the PRESCRIBER's clinical note — is deliberately NOT in this SET list
  -- (M7); do not add it.
  UPDATE public.medication_requests
     SET status                = 'cancelled',
         decline_reason_cipher = authz.encrypt_phi(p_reason),
         updated_at            = now()
   WHERE id = p_medication_request_id
  RETURNING id INTO v_id;

  -- Notify the prescriber (resolved via encounters.recorded_by — medication_requests carry no requester
  -- column, D6-19; NULL → skip, a patient-fulfilled script has no clinician recorder). Title carries NO
  -- drug name (D6-20) — notifications are lock-screen-visible.
  SELECT e.recorded_by INTO v_prescriber FROM public.encounters e WHERE e.id = v_enc;
  IF v_prescriber IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_prescriber, 'prescription_declined', 'medication_request', p_medication_request_id,
            'A prescription was declined by the pharmacy');
  END IF;

  RETURN jsonb_build_object('id', v_id, 'status', 'cancelled');
END;
$$;

REVOKE ALL ON FUNCTION public.api_decline_medication_request(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_decline_medication_request(uuid, text) TO authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.api_hold_medication_request — the holding pharmacy places the script on hold (D6-03).
--     Status → 'on-hold'; an OPTIONAL reason lands in the same DEDICATED encrypted field (M7 — never
--     note_cipher); ONE prescriber notification; NEVER a DELETE. Mirrors …0079:182-246.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_hold_medication_request(
  p_medication_request_id uuid,
  p_reason                text DEFAULT NULL   -- optional (labs' hold takes none); stored encrypted if given
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_accepted_org uuid;
  v_status       text;
  v_enc          uuid;
  v_prescriber   uuid;
  v_id           uuid;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT mr.accepted_by_org, mr.status, mr.encounter_id
    INTO v_accepted_org, v_status, v_enc
  FROM public.medication_requests mr
  WHERE mr.id = p_medication_request_id
    AND mr.intent = 'order';

  -- Authority: ONLY the holding pharmacy (accepted_by_org ∈ the caller's pharmacist memberships).
  IF v_accepted_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id = v_uid
         AND fm.facility_id = v_accepted_org
         AND fm.role = 'pharmacist'
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Only an OPEN script can be placed on hold.
  IF v_status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'prescription_not_actionable' USING ERRCODE = 'P0001';
  END IF;

  -- Soft flip → 'on-hold'. A supplied reason is encrypted into the DEDICATED field; a blank/absent one
  -- leaves any prior value intact (COALESCE) rather than wiping it. note_cipher is NOT in this SET list
  -- (M7); do not add it.
  UPDATE public.medication_requests
     SET status                = 'on-hold',
         decline_reason_cipher = CASE
                                   WHEN p_reason IS NULL OR length(trim(p_reason)) = 0
                                     THEN decline_reason_cipher
                                   ELSE authz.encrypt_phi(p_reason)
                                 END,
         updated_at            = now()
   WHERE id = p_medication_request_id
  RETURNING id INTO v_id;

  SELECT e.recorded_by INTO v_prescriber FROM public.encounters e WHERE e.id = v_enc;
  IF v_prescriber IS NOT NULL THEN
    INSERT INTO public.notifications (recipient_uid, kind, resource_type, resource_id, title)
    VALUES (v_prescriber, 'prescription_on_hold', 'medication_request', p_medication_request_id,
            'A prescription was placed on hold by the pharmacy');
  END IF;

  RETURN jsonb_build_object('id', v_id, 'status', 'on-hold');
END;
$$;

REVOKE ALL ON FUNCTION public.api_hold_medication_request(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_hold_medication_request(uuid, text) TO authenticated;
