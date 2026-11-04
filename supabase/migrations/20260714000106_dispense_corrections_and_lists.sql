-- Migration 106 (Phase 6, Plan 06-08) — RX-04: dispense CORRECTIONS + the my-work list + resume-a-partial.
--
-- Three RPCs, one theme: everything a pharmacy does with a dispense AFTER the dispense itself.
--   api_mark_dispense_entered_in_error — D6-17 soft-flip + reopen (the correction path)
--   api_get_pharmacy_prescriptions     — D6-24 my-work list, 4 lanes + search
--   api_get_dispense_draft             — D6-12 resume-a-partial-fill
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- ⚠ C1 / D6-38 — THE CORRECTION IS A SECOND WRITE DOOR. It is held to the SAME boundary.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- …0109 made medication_dispenses writes RPC-only: anon/authenticated hold SELECT and nothing else,
-- and there is no client INSERT/UPDATE/DELETE policy. …0105 is the only door a dispense row can be
-- BORN through; this file adds the only door one can be AMENDED through. Both are SECURITY DEFINER
-- (owned by postgres, the table owner), so both write past RLS and the client-role privilege check
-- with NO table grant — and NEITHER restores one. If a future correction feature appears to need
-- `GRANT UPDATE … TO authenticated` on this table, that write is on the WRONG SIDE of the boundary:
-- move it into an RPC here. `dispense_write_boundary_test.sql` (the direct-DML limb) and
-- `dispense_test.sql` (the combination — M-013) are the tripwires.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- D6-17 — SOFT-FLIP, NEVER DELETE. And the reopen is BY CONSTRUCTION, not by bookkeeping.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- There is no DELETE in this file, by design: a hard delete would erase the immutable audit trail and
-- trip the "DELETE events are not RLS-filtered" realtime limitation (ENGINEERING.md §11 / RESEARCH L167).
-- The status flip is the WHOLE mechanism, because every consumer of a dispense already gates on
-- status='completed' — …0105's fill-episode rollup, its canonical-unit resolution, this file's lanes
-- and draft, and …0108's timeline branch. So flipping ONE row to 'entered-in-error' reopens the
-- balance everywhere at once, with the row and its audit trail retained (06-07-SUMMARY's handoff note:
-- "the fill maths counts status='completed' ONLY, so a soft-flip REOPENS the balance with no extra
-- code"). VERIFIED against …0105's live body rather than trusted from the note (M-004): every rollup
-- read there is `AND d.status = 'completed'`.
--
-- The one thing that is NOT free is `medication_requests.status`: …0105 flips it to 'completed' on the
-- last authorised fill, and a correction of that fill must flip it back — see the guard below.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- ⚠ THE REOPEN GUARD — why the reopen fires ONLY from 'completed'. This is a SECURITY wall, not tidiness.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- This RPC is DEFINER, so it writes public.medication_requests past all THREE walls the 06-04 M-003
-- audit found protecting that table from pharmacy DML (facility-scoped has_permission · has_patient_
-- access · the D6-39 absent SELECT branch). It is therefore the pharmacy's ONLY ability to move a
-- prescription's status — and it must not become a general one.
--
-- Replay the hole an unguarded reopen would open:
--   1. Pharmacy dispenses the last fill      → …0105 flips the script to 'completed'.
--   2. The prescriber cancels it after an adverse event → status 'cancelled'.
--      (M1 in …0105 is exactly the wall that refuses a dispense on a cancelled script.)
--   3. The pharmacy corrects its own dispense. An unguarded `SET status='active'` RESURRECTS the
--      cancelled script — and the very next api_dispense_medication call sails through M1, because
--      M1 re-reads a status this RPC just falsified. accepted_by_org survives a cancel, so the
--      authority gate never noticed.
--   ⇒ A pharmacy would be able to un-cancel a prescription a prescriber killed, and then fill it.
-- So the reopen is gated on `v_mr_status = 'completed'` — the ONLY status …0105 itself ever writes.
-- A cancelled / stopped / entered-in-error / draft script is left EXACTLY as the prescriber left it;
-- the dispense is still corrected (the patient's record is fixed either way), only the resurrection
-- is refused. Proven by MUTATION in dispense_test.sql, never asserted: drop the guard and the
-- cancelled-script assertion goes RED (M-001 — remove the wall, watch the guard go red).
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- CORRECTION AUTHORITY = the pharmacy that PERFORMED the dispense (narrower than the script's holder).
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- The gate is `medication_dispenses.organization_id ∈ the caller's pharmacist memberships` — the
-- pharmacy that physically handed the drug over owns the correction of its own record. This is the
-- …0084 api_mark_attachment_entered_in_error shape (Shared Pattern I: resolve → authorize → UPDATE …
-- RETURNING → return), specialised: …0084 authorised on "a lab holding an order for this patient",
-- which is deliberately NOT copied — that predicate is order-scoped and would let ANY pharmacy holding
-- ANY script for the same patient correct a rival's dispense. A dispense row's own organization_id is
-- the tighter and more honest key, and it is stamped by …0105 from the claim itself.
-- A missing id / a NULL organization_id → not_authorized (the …0085 0-leak convention: never an
-- existence oracle for a caller with nothing to act on). DENY-tested (M-003: test the bypass).
--
-- ── No step-up on the correction — a considered call, stated rather than silent ──────────────────
-- …0105 demands a bcrypt step-up (AUTH-07/D6-18) because it hands a controlled drug to a human. The
-- correction does not: it is a SOFT, audited, reversible-in-record annotation on the correcting
-- pharmacy's OWN row, and the project's own precedent for exactly this operation — …0084, the
-- soft-remove of a PUBLISHED lab report, an equally permanent clinical record — takes no step-up
-- either. Following the analog is ENGINEERING.md §2 principle 3 ("make new code indistinguishable from its
-- neighborhood"); inventing a stricter gate than the shipped sibling would be an implementer's unilateral
-- policy change. The failure direction is also benign: a correction can only ever REMOVE a claim from
-- the record and reopen a balance — it can never make a drug reach a patient (the reopen guard above
-- is what keeps that true).
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- D6-24 — the four lanes are a TOTAL PARTITION of the 8-value status vocabulary.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- medication_requests_status_check admits exactly: active · on-hold · cancelled · completed ·
-- entered-in-error · stopped · draft · unknown (read from the live catalog, not from …0034). Every one
-- is mapped, so no script this pharmacy holds can be invisible in its own work list — a lane set with
-- a hole silently loses a patient's prescription, which is worse than a wrong label:
--   dispensed         → status = 'completed'
--   declined          → status IN ('cancelled', 'stopped', 'entered-in-error')
--                       (api_decline_medication_request flips to 'cancelled' — read from pg_proc, not
--                        from PATTERNS, which says "'cancelled'/'revoked'"; 'revoked' is not even in
--                        the CHECK. A prescriber-cancelled script lands here too: from the pharmacy's
--                        my-work frame both are "ended, not fillable".)
--   partially_filled  → still-open status AND ≥1 completed dispense
--   pending           → still-open status AND no completed dispense
-- `entered-in-error` dispenses are excluded from the EXISTS, so a corrected fill correctly returns its
-- script to `pending` — the same by-construction reopen as everything else here.
--
-- ── The my-work list reveals the drug name. That is D6-28-safe ONLY because of its WHERE. ────────
-- D6-28/D6-39 mask medication_code_display PRE-claim, and this is a DEFINER read that bypasses RLS —
-- so its scope IS the boundary. It is filtered to `accepted_by_org ∈ the caller's pharmacist
-- memberships`, i.e. scripts THIS pharmacy has already claimed, whose drug names …0101 already
-- revealed to it through the audited bracket. An unclaimed script (accepted_by_org IS NULL) and
-- another pharmacy's script are both structurally unreachable here. Widening this WHERE would rebuild
-- the C2 leak inside an RPC — DENY-tested in dispense_test.sql and MUTATION-proven.
-- No audited-read bracket: a PLAIN projection of the caller's own claimed work, no decrypt — the
-- …0088 api_get_lab_results precedent, whose reasoning (the audited cross-actor read already fired at
-- detail-open, …0101; re-reading a worklist must not flood the audit log) transfers exactly.
--
-- Depends on: 008 (authz.is_active / has_permission), 018 (authz.audit_log / current_role_at), 020
-- (patients.app_id), 004/019 (facility_memberships), 034/062/099 (medication_requests + the PLAIN
-- structured dosage + claim columns), 035/105 (medication_dispenses + fill_number/status), 109 (the C1
-- RPC-only write boundary — sorts AFTER this file; no grant is restored). Portable standard SQL
-- (D-02): idempotent (CREATE OR REPLACE); no secrets; no network I/O; no DELETE.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) public.api_mark_dispense_entered_in_error(p_dispense_id, p_reason) — D6-17.
--     Resolve → authorize (the performing pharmacy) → soft-flip status (NEVER DELETE) → recompute the
--     FILL-EPISODE rollup and reopen the script IF AND ONLY IF this correction un-completed it.
--     Returns {id, status, changed, prescription_status, prescription_reopened}.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_mark_dispense_entered_in_error(
  p_dispense_id uuid,
  p_reason      text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid        uuid;
  v_org        uuid;
  v_status     text;
  v_patient    uuid;
  v_mr         uuid;
  v_id         uuid;

  -- the parent script, re-read AFTER the flip
  v_mr_status  text;
  v_n          numeric;
  v_max_fills  int;
  v_cur_fill   int;
  v_sum_cur    numeric;
  v_full       boolean := false;
  v_reopened   boolean := false;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Resolve the dispense. A missing id → not_authorized (0-leak — no existence oracle).
  SELECT d.organization_id, d.status, d.patient_id, d.medication_request_id
    INTO v_org, v_status, v_patient, v_mr
  FROM public.medication_dispenses d
  WHERE d.id = p_dispense_id;
  IF v_patient IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Authority: ONLY the pharmacy that PERFORMED this dispense may correct it. A rival pharmacy — even
  -- one holding another script for the same patient — is refused (M-003: test the bypass).
  IF v_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id     = v_uid
         AND fm.facility_id = v_org
         AND fm.role        = 'pharmacist'
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Capability gate (…0035:16-18 seeds medication_dispense.write → pharmacist), at the DERIVED org.
  IF NOT (SELECT authz.has_permission('medication_dispense.write', v_org)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- Idempotent: an already-corrected dispense is a no-op (never re-flip, never DELETE).
  IF v_status = 'entered-in-error' THEN
    RETURN jsonb_build_object(
      'id', p_dispense_id, 'status', v_status, 'changed', false, 'prescription_reopened', false);
  END IF;

  -- ── The soft flip. This ONE UPDATE reopens the balance everywhere, because every rollup/projection
  --    that counts a dispense gates on status='completed' (…0105's episode maths + canonical unit,
  --    this file's lanes + draft, …0108's timeline branch).
  UPDATE public.medication_dispenses
     SET status = 'entered-in-error', updated_at = now()
   WHERE id = p_dispense_id
     AND status <> 'entered-in-error'
  RETURNING id INTO v_id;

  -- ── Recompute the FILL-EPISODE rollup over what REMAINS, mirroring …0105's model exactly (episodes,
  --    never rows — H3/D6-12). A naive COUNT here would reopen the wrong scripts.
  IF v_mr IS NOT NULL THEN
    SELECT mr.status, mr.dispense_quantity, COALESCE(mr.refills_allowed, 0) + 1
      INTO v_mr_status, v_n, v_max_fills
    FROM public.medication_requests mr
    WHERE mr.id = v_mr
    FOR UPDATE;

    SELECT COALESCE(MAX(d.fill_number), 0)
      INTO v_cur_fill
    FROM public.medication_dispenses d
    WHERE d.medication_request_id = v_mr
      AND d.status = 'completed';

    IF v_cur_fill > 0 THEN
      SELECT COALESCE(SUM(d.quantity_value), 0)
        INTO v_sum_cur
      FROM public.medication_dispenses d
      WHERE d.medication_request_id = v_mr
        AND d.status = 'completed'
        AND d.fill_number = v_cur_fill;

      -- …0105's own completion rule: the LAST authorised episode reached the authorised quantity.
      -- An open-ended script (v_n NULL) can never be "fully dispensed" — the same reasoning as …0105.
      v_full := v_n IS NOT NULL AND v_sum_cur >= v_n AND v_cur_fill = v_max_fills;
    END IF;

    -- ⚠ THE REOPEN GUARD (see the header). ONLY a script THIS correction un-completed is reopened.
    --   'completed' is the only status …0105 ever writes, so it is the only one a correction may undo.
    --   A cancelled/stopped/entered-in-error/draft script is left exactly as the prescriber left it —
    --   otherwise a pharmacy could resurrect a cancelled prescription and then dispense it past M1.
    IF v_mr_status = 'completed' AND NOT v_full THEN
      UPDATE public.medication_requests
         SET status = 'active', updated_at = now()
       WHERE id = v_mr
         AND status = 'completed';
      v_mr_status := 'active';
      v_reopened  := true;
    END IF;
  END IF;

  -- Tightly audited (D6-17 "full audit"): the AFTER triggers on medication_dispenses (…0035:93-95) and
  -- medication_requests (…0034:105-107) already recorded the status changes + actor append-only. This
  -- explicit row carries the REASON — the account of WHY the dispense was withdrawn, not just THAT it
  -- changed (the …0084 idiom). action='UPDATE' (a write annotation).
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(v_org)),
    'medication_dispenses',
    p_dispense_id,
    'UPDATE',
    jsonb_build_object(
      'op',                    'dispense_entered_in_error',
      'reason',                p_reason,
      'patient_id',            v_patient,
      'medication_request_id', v_mr,
      'prescription_reopened', v_reopened
    )
  );

  RETURN jsonb_build_object(
    'id',                    v_id,
    'status',                'entered-in-error',
    'changed',               true,
    'medication_request_id', v_mr,
    'prescription_status',   v_mr_status,
    'prescription_reopened', v_reopened
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_mark_dispense_entered_in_error(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_mark_dispense_entered_in_error(uuid, text) TO authenticated;

COMMENT ON FUNCTION public.api_mark_dispense_entered_in_error(uuid, text) IS
  'D6-17 dispense correction: SOFT-flips medication_dispenses.status to entered-in-error (NEVER DELETE) '
  'and reopens the prescription IF AND ONLY IF this correction un-completed it (the fill-episode rollup '
  'is recomputed, not counted). SECURITY DEFINER — the only door a dispense row can be AMENDED through; '
  'restores NO table grant (C1/D6-38/…0109). Authority is the PERFORMING pharmacy, not merely a holder. '
  'The reopen fires only from ''completed'' — otherwise a pharmacy could resurrect a prescriber-cancelled '
  'script and then dispense it past …0105''s M1 wall.';

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_get_pharmacy_prescriptions(p_filter, p_search, p_limit, p_offset) — D6-24 my-work.
--     Clones api_get_lab_results (…0088): the DEFINER list-read shape — auth + is_active + a role-
--     membership gate, jsonb_agg projection, App-ID join, search, REVOKE/GRANT footer.
--     DELTA: the lanes are computed from the DISPENSE ROLLUP, not from a report status.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_pharmacy_prescriptions(
  p_filter text DEFAULT NULL,   -- NULL = all · 'pending' | 'partially_filled' | 'dispensed' | 'declined'
  p_search text DEFAULT NULL,   -- matches patient App-ID / drug display / date (YYYY-MM-DD or "DD Mon YYYY")
  p_limit  int  DEFAULT 50,
  p_offset int  DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_search text;
  v_out    jsonb;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The caller MUST be a pharmacist at ≥1 facility — else not_a_pharmacy_member (a clear error rather
  -- than a silent empty list; the …0088 not_a_lab_member idiom).
  IF NOT EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = v_uid
      AND fm.role    = 'pharmacist'
  ) THEN
    RAISE EXCEPTION 'not_a_pharmacy_member' USING ERRCODE = 'P0001';
  END IF;

  v_search := NULLIF(btrim(COALESCE(p_search, '')), '');

  SELECT COALESCE(jsonb_agg(q.row ORDER BY q.sort_ts DESC NULLS LAST), '[]'::jsonb)
  INTO v_out
  FROM (
    SELECT
      jsonb_build_object(
        'id',                mr.id,
        'patient_app_id',    pt.app_id,
        'lane',              roll.lane,
        'status',            mr.status,
        'medication_code_system',  mr.medication_code_system,
        'medication_code_code',    mr.medication_code_code,
        'medication_code_display', mr.medication_code_display,
        'priority',          mr.priority,
        'authored_on',       mr.authored_on,
        'accepted_at',       mr.accepted_at,
        -- The fill state the Resume affordance renders on (D6-12/16).
        'dispense_quantity', mr.dispense_quantity,
        'dispense_unit',     mr.dispense_unit,
        'refills_allowed',   mr.refills_allowed,
        'dispensed_so_far',  roll.dispensed_so_far,
        'dispense_count',    roll.dispense_count,
        'fills_used',        roll.cur_fill,
        'fills_authorized',  COALESCE(mr.refills_allowed, 0) + 1
      ) AS row,
      COALESCE(mr.accepted_at, mr.authored_on, mr.created_at) AS sort_ts,
      roll.lane
    FROM public.medication_requests mr
    JOIN public.patients pt ON pt.id = mr.patient_id
    CROSS JOIN LATERAL (
      SELECT
        -- 'entered-in-error' rows are excluded EVERYWHERE below, so a corrected fill returns its
        -- script to `pending` by construction (D6-17) — the same rule …0105's rollup uses.
        COALESCE(SUM(d.quantity_value) FILTER (WHERE d.status = 'completed'), 0)      AS dispensed_so_far,
        COUNT(*) FILTER (WHERE d.status = 'completed')::int                           AS dispense_count,
        COALESCE(MAX(d.fill_number) FILTER (WHERE d.status = 'completed'), 0)::int    AS cur_fill,
        CASE
          WHEN mr.status = 'completed' THEN 'dispensed'
          WHEN mr.status IN ('cancelled', 'stopped', 'entered-in-error') THEN 'declined'
          WHEN COUNT(*) FILTER (WHERE d.status = 'completed') > 0 THEN 'partially_filled'
          ELSE 'pending'
        END AS lane
      FROM public.medication_dispenses d
      WHERE d.medication_request_id = mr.id
    ) roll
    -- ⚠ THE BOUNDARY. This read is DEFINER (it bypasses RLS), so this WHERE is the whole of D6-28 on
    --   this path: ONLY scripts THIS pharmacy has already CLAIMED. An unclaimed script
    --   (accepted_by_org IS NULL) and a rival pharmacy's script are structurally unreachable — the
    --   drug name below can never be a pre-claim reveal. Widening this rebuilds the C2 leak.
    WHERE mr.accepted_by_org IN (
            SELECT fm.facility_id
            FROM public.facility_memberships fm
            WHERE fm.user_id = v_uid
              AND fm.role    = 'pharmacist'
          )
      AND mr.intent = 'order'
      AND (
        p_filter IS NULL
        OR p_filter = roll.lane
      )
      AND (
        v_search IS NULL
        OR pt.app_id ILIKE '%' || v_search || '%'
        OR COALESCE(mr.medication_code_display, '') ILIKE '%' || v_search || '%'
        OR to_char(COALESCE(mr.accepted_at, mr.authored_on, mr.created_at), 'YYYY-MM-DD') ILIKE '%' || v_search || '%'
        OR to_char(COALESCE(mr.accepted_at, mr.authored_on, mr.created_at), 'FMDD Mon YYYY') ILIKE '%' || v_search || '%'
      )
    ORDER BY sort_ts DESC NULLS LAST
    LIMIT  GREATEST(p_limit, 0)
    OFFSET GREATEST(p_offset, 0)
  ) q;

  RETURN v_out;
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_pharmacy_prescriptions(text, text, int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_pharmacy_prescriptions(text, text, int, int) TO authenticated;

COMMENT ON FUNCTION public.api_get_pharmacy_prescriptions(text, text, int, int) IS
  'D6-24 pharmacy my-work list: the caller''s CLAIMED scripts, laned pending / partially_filled / '
  'dispensed / declined (a total partition of the status vocabulary — no held script is invisible) with '
  'App-ID/drug/date search. Lanes come from the DISPENSE ROLLUP; entered-in-error dispenses are excluded, '
  'so a corrected fill returns its script to `pending` by construction (D6-17). DEFINER, so the '
  'accepted_by_org filter IS the D6-28/D6-39 boundary: an unclaimed script''s drug name is unreachable.';

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) public.api_get_dispense_draft(p_medication_request_id) — D6-12 resume-a-partial-fill.
--     Clones api_get_lab_result_draft (…0090): gate on the holding org (the SAME predicate …0105
--     writes with, so a pharmacy reads back EXACTLY the fill state it can act on) → project.
--     No audited-read bracket: the caller re-reading its OWN in-progress work (…0090's reasoning).
--     No decrypt: the override note is deliberately NOT read back — the ack set is RECOMPUTED on every
--     dispense (…0105 H8), so a stale note is not an input to anything. Minimum necessary.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_get_dispense_draft(
  p_medication_request_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid       uuid;
  v_org       uuid;
  v_status    text;
  v_n         numeric;
  v_unit      text;
  v_max_fills int;
  v_cur_fill  int;
  v_sum_cur   numeric;
  v_fill_next int;
  v_rows      jsonb;
  v_count     int;
  v_total     numeric;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT mr.accepted_by_org, mr.status, mr.dispense_quantity, mr.dispense_unit,
         COALESCE(mr.refills_allowed, 0) + 1
    INTO v_org, v_status, v_n, v_unit, v_max_fills
  FROM public.medication_requests mr
  WHERE mr.id = p_medication_request_id
    AND mr.intent = 'order';

  -- Holding-org gate — the SAME predicate …0105 dispenses with (D6-30). A non-holding pharmacy, a
  -- non-pharmacy caller, and a missing/unclaimed script all → not_authorized, BEFORE any projection
  -- (M-003: test the bypass; the …0085 0-leak convention — never an existence oracle).
  IF v_org IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.facility_memberships fm
       WHERE fm.user_id     = v_uid
         AND fm.facility_id = v_org
         AND fm.role        = 'pharmacist'
     )
  THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- The fill-episode state, recomputed exactly as …0105 computes it (episodes, never rows).
  SELECT COALESCE(MAX(d.fill_number), 0)
    INTO v_cur_fill
  FROM public.medication_dispenses d
  WHERE d.medication_request_id = p_medication_request_id
    AND d.status = 'completed';

  v_sum_cur := 0;
  IF v_cur_fill > 0 THEN
    SELECT COALESCE(SUM(d.quantity_value), 0)
      INTO v_sum_cur
    FROM public.medication_dispenses d
    WHERE d.medication_request_id = p_medication_request_id
      AND d.status = 'completed'
      AND d.fill_number = v_cur_fill;
  END IF;

  -- Which episode the NEXT dispense joins — …0105 step (10), mirrored. An open-ended script (v_n NULL)
  -- can never satisfy an episode, so every dispense opens its own.
  IF v_cur_fill = 0 THEN
    v_fill_next := 1;
  ELSIF v_n IS NULL OR v_sum_cur >= v_n THEN
    v_fill_next := v_cur_fill + 1;
  ELSE
    v_fill_next := v_cur_fill;
  END IF;

  -- The dispense rows so far. Corrected (entered-in-error) rows ARE returned, flagged by their status,
  -- so the pharmacist can SEE that a correction happened rather than watch a row vanish (D6-17 keeps
  -- the record; hiding it here would be a soft delete by another name). They are excluded from every
  -- rollup above, as everywhere else.
  SELECT COALESCE(jsonb_agg(
           jsonb_build_object(
             'id',                     d.id,
             'status',                 d.status,
             'quantity_value',         d.quantity_value,
             'quantity_unit',          d.quantity_unit,
             'fill_number',            d.fill_number,
             'handed_over_at',         d.handed_over_at,
             'dispensed_code_system',  d.dispensed_code_system,
             'dispensed_code_code',    d.dispensed_code_code,
             'dispensed_code_display', d.dispensed_code_display,
             'dispensed_brand_text',   d.dispensed_brand_text
           )
           ORDER BY d.created_at
         ), '[]'::jsonb)
  INTO v_rows
  FROM public.medication_dispenses d
  WHERE d.medication_request_id = p_medication_request_id;

  SELECT COUNT(*) FILTER (WHERE d.status = 'completed')::int,
         COALESCE(SUM(d.quantity_value) FILTER (WHERE d.status = 'completed'), 0)
    INTO v_count, v_total
  FROM public.medication_dispenses d
  WHERE d.medication_request_id = p_medication_request_id;

  RETURN jsonb_build_object(
    'medication_request_id', p_medication_request_id,
    'prescription_status',   v_status,
    'dispense_quantity',     v_n,
    'dispense_unit',         v_unit,
    'fills_authorized',      v_max_fills,
    'fill_number_next',      v_fill_next,
    -- The balance owed WITHIN the episode the next dispense joins — the number the Resume screen
    -- pre-fills. NULL (not 0) on an open-ended script: the balance is genuinely UNKNOWN without an
    -- authorised quantity, and 0 would be a fabricated answer (ENGINEERING.md §2).
    'balance_this_fill',     CASE WHEN v_n IS NULL THEN NULL
                                  WHEN v_fill_next > v_cur_fill THEN v_n
                                  ELSE GREATEST(v_n - v_sum_cur, 0) END,
    'dispensed_this_fill',   CASE WHEN v_fill_next > v_cur_fill THEN 0 ELSE v_sum_cur END,
    'dispensed_total',       v_total,
    'dispense_count',        v_count,
    'refills_remaining',     GREATEST(v_max_fills - GREATEST(v_cur_fill, 1), 0),
    'dispenses',             v_rows
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_dispense_draft(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_dispense_draft(uuid) TO authenticated;

COMMENT ON FUNCTION public.api_get_dispense_draft(uuid) IS
  'D6-12 resume-a-partial-fill: the fill-episode state of a script THIS pharmacy holds — which episode '
  'the next dispense joins, the balance owed within it, and every dispense row so far (corrected rows '
  'included and flagged, never hidden — D6-17). Gated on the SAME holding-org predicate …0105 dispenses '
  'with, so a pharmacy reads back exactly the state it can act on. balance_this_fill is NULL, never 0, '
  'on an open-ended script: the balance is unknowable without an authorised quantity.';
