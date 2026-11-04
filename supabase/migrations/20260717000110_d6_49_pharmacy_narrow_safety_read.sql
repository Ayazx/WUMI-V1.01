-- Migration 110 (Phase 6, D6-49) — THE NARROW, PURPOSE-LIMITED PHARMACY READ for the dispense-time
-- RX-02 safety check. **Resolves DF-85. Amends D6-31.**
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- 🚨 PARTIALLY SUPERSEDED by …0111 (D6-50, same day) — TWO CHANGES, everything else below stands.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
--   (1) **The helper was RENAMED** — `authz.pharmacy_may_read_active_meds_for_safety` no longer
--       exists (…0111 DROPs it). It is now **`authz.pharmacy_holds_active_claim_for_safety`**, with
--       an IDENTICAL predicate. The rename is not cosmetic: this function never computed "may read
--       active meds", it computes "does this pharmacy hold a live claim?" — and once it gates the
--       allergy projection too, the old name is a lie on a security gate. Read wherever this header
--       says the old name as naming the same gate.
--   (2) **"ALLERGIES ARE NOT WIDENED" IS NO LONGER TRUE.** That was correct for D6-49 (which said
--       "prescriptions ONLY"), and …0110 raised the residue as **DF-86**. The founder resolved DF-86
--       by EXTENDING the read (**D6-50**): a claim-holding pharmacy now reads that patient's ACTIVE
--       allergies as well, so the drug–allergy leg fires at the counter. `coverage.allergy_access`
--       still exists and is still asserted — D6-50 explicitly keeps it so a future narrowing cannot
--       masquerade as "no allergies found".
-- **UNCHANGED and still the whole point:** the 38-call-site caller audit below, the reason this is a
-- separate helper rather than a branch on has_patient_access, and every DENY (claim-bounded, dead on
-- decline, nothing pre-claim, no wider record). D6-50 carried those limits over VERBATIM by reusing
-- this exact predicate. **…0111 is the current definition — read it before 06-07 / …0105.**
--
-- D6-49 (founder, 2026-07-17), verbatim: "A pharmacy holding an ACCEPTED, active claim may read that
-- patient's ACTIVE prescriptions ONLY, solely to run the safety compute — audited, and bounded to the
-- claim." Its rationale: the MINIMUM NECESSARY for the safety purpose, mirroring the treatment-grant
-- logic already accepted for clinicians (an active clinical relationship justifies access) — NOT a
-- blanket widening. **Scope discipline IS the decision**, because this is a PDPB boundary.
--
-- WHY: …0104 MEASURED what D6-31 only asserted — authz.has_patient_access(pharmacist, patient,
-- 'prescriptions') is FALSE in production (a pharmacy runs no encounters, so it matches no branch), so
-- the dispense-time union was structurally EMPTY: the prescriber saw `contraindicated: Simvastatin ×
-- Clarithromycin` while the pharmacist got `all_clear` on THE SAME SCRIPT. That collided head-on with
-- D6-46, which keeps the dispense-time check precisely to catch drugs added AFTER prescribing.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- ⚠ WHY THIS IS A NEW HELPER AND **NOT** A SIXTH BRANCH ON authz.has_patient_access.
--   THE OBVIOUS IMPLEMENTATION IS THE WRONG ONE. This is the load-bearing design decision.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- Adding a pharmacy branch to authz.has_patient_access would grant it through EVERY caller of that
-- function — which IS the blanket widen the founder explicitly rejected, and it would reach the wider
-- record. **Enumerated from the LIVE catalog (not grepped from migration files, which still contain
-- superseded definitions): 13 functions + 25 RLS policies = 38 call sites.** What a sixth branch would
-- have handed a claim-holding pharmacy:
--
--   • public.api_get_patient_record ······················ THE WIDER PATIENT RECORD — exactly what
--     public.api_get_clinician_summary                      D6-49 forbids in its own words.
--     public.api_get_care_thread
--   • public.api_get_report_signed_url ··················· LAB REPORT FILES (PHI documents) —
--     authz.can_read_report_object                          storage.objects: p_reports_object_select_photo,
--                                                           p_reports_object_insert.
--   • p_medication_requests_insert / _update / _delete ··· **WRITE** on prescriptions.
--   • p_observations_* · p_diagnostic_reports_* ·········· WRITE labs + vitals (3 policies each).
--     p_encounters_* · p_encounter_diagnoses_* ··········· WRITE encounters/diagnoses.
--     p_episode_of_care_* · p_service_requests_* ········· WRITE episodes + orders.
--     p_encounter_addenda_insert · p_provenance_insert
--   • public.api_save_encounter · api_start_episode ······ create clinical events.
--     public.api_create_service_request · api_create_medication_request
--     public.api_create_upload_target · api_save_attachment · api_list_encounter_attachments
--
-- **And it would knock out a documented wall.** The 06-04 M-003 bypass audit (ledger §5, 2026-07-17)
-- established by INSTRUMENTATION that a pharmacist's direct DML on medication_requests is stopped by
-- THREE independent walls — facility scope · **authz.has_patient_access** · the D6-39 SELECT policy.
-- A sixth branch would remove wall #2 from the very table this phase protects. A helper cannot: it is
-- referenced by exactly one caller (the compute below), and by nothing else, ever.
--
-- **authz.has_patient_access is therefore left BYTE-FOR-BYTE UNTOUCHED by this migration.** Its live
-- definition (…0065:243 — NOT …0038, which …0065 superseded; verified in pg_proc: 6 branch markers,
-- has_open_posture_access present) keeps its 6 branches: patient-self · explicit consent ·
-- active-encounter treatment grant · open posture · break-glass · proxy. No pharmacy branch. Ever.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- THE SCOPE BOUNDARY — what this read is, and every thing it deliberately is NOT.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- GRANTS (all four must hold simultaneously — see the helper):
--   the caller is an active pharmacist AT the org that holds the claim · on THIS script · for THIS
--   patient · and the script is status='active'.
-- DENIES — each is a REQUIRED property of D6-49, and each is deny-tested in medication_safety_test:
--   ✗ no claim on this patient            → denied (nothing to bind the read to)
--   ✗ claim DECLINED (status='cancelled') → denied.  ⚠ THE TRAP: api_decline_medication_request
--        (…0102:208) is a SOFT status flip that LEAVES accepted_by_org SET. A predicate keyed on
--        accepted_by_org alone would SURVIVE A DECLINE — precisely what D6-49 forbids. `status='active'`
--        is what kills it. This is the M-003 bypass of this migration; do not "simplify" it away.
--   ✗ claim released/expired/completed    → denied (any non-'active' status; there is no separate claim
--        -state column — the claim's life IS the script's status. No TTL is invented here: inventing an
--        expiry window would be fabricating a policy the founder did not set, ENGINEERING.md §2.)
--   ✗ a DIFFERENT patient                 → denied (the read is bound to the claimed script's patient_id)
--   ✗ PRE-CLAIM (accepted_by_org IS NULL) → denied. **D6-39 / review-finding C2 STANDS**: pre-claim a
--        pharmacy cannot see the drug name at all, and base medication_requests keeps NO pharmacy SELECT
--        branch. This migration adds no policy and no grant — RLS is untouched (M-016: RLS is row-level,
--        so the mask lives in the projection, not in a column grant).
--   ✗ the WIDER RECORD                    → denied. This helper is called from ONE place: the medication
--        exposure projection. It cannot reach labs / conditions / notes / encounters / reports — not by
--        policy, but STRUCTURALLY: nothing else references it, and it grants nothing to RLS.
--   ✗ mode (ii), the prescribe-time candidate call → unreachable for a pharmacy: that mode requires
--        has_patient_access and RAISEs without it (…0104:307). The narrow read rides ONLY on mode (i),
--        which is bounded to a specific claimed script. That is "bounded to the claim", literally.
--
-- ── TWO SCOPE READINGS, STATED EXPLICITLY RATHER THAN ASSUMED (M-001/M-017) ───────────────────────
-- (1) "ACTIVE prescriptions" = the compute's EXPOSURE UNION (active scripts ∪ dispensed courses still
--     inside handed_over_at + duration_days), NOT a literal `WHERE status='active'`. Both limbs are
--     medication_requests rows — the SAME data category, never a wider one — and limb (B) is restricted
--     to courses the patient is STILL TAKING; a finished course is silent (assertion 21's 60-day
--     ciprofloxacin). So this is the patient's CURRENT medication, not their medication HISTORY.
--     Reading "active" as the literal status column would contradict …0104's own documented union
--     ("status='active' is NOT 'still taking'") and would leave D6-46 — catch drugs added AFTER
--     prescribing — only half-served. Vault/hidden exclusions (D6-11) still apply and narrow it further.
-- (2) **ALLERGIES ARE NOT WIDENED BY THIS MIGRATION.** D6-49 says "ACTIVE prescriptions ONLY", twice.
--     allergy_intolerances is a DIFFERENT data category (a different table, a different clinical fact),
--     and the consent vocabulary has no 'allergies' category at all (verified: consents_category_check
--     = labs|prescriptions|encounters|imaging), so nothing in D6-49 authorises it. Widening it is a
--     PDPB/consent call belonging to the founder, never an implementer (Rule 4) — the exact discipline
--     that produced D6-49 itself. The allergy read-back therefore stays on the UNCHANGED
--     has_patient_access gate → still DENIED for a pharmacy.
--     ⚠ **That makes `checked.allergies: 0` MORE dangerous than before, not less** — a pharmacist who
--     can now see real interaction findings will reasonably read the check as having real coverage, and
--     `0` would look like "this patient has no allergies" rather than "we were not allowed to look".
--     That is DF-85's own conflation wearing a new hat, so it is RETURNED, not swallowed:
--     `coverage.allergy_access` states it out loud, and it is asserted. Raised for the founder as
--     **DF-86** (Rule 2 — make the reduction impossible to miss; NOT a unilateral design change).
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- AUDITED — the audit trail is part of D6-49, not optional.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- …0104 already writes exactly ONE authz.audit_log READ row per call, BEFORE the bypass, inside the
-- …0059 audited bracket (gate → ONE READ row → txn-local bypass → project → re-close). This migration
-- keeps that bracket byte-for-byte and adds the fact an auditor actually needs: `record_access_basis`,
-- which names WHY the read was permitted — 'pharmacy_safety_claim' (this D6-49 path) vs
-- 'clinical_access' (the ordinary has_patient_access path) vs 'none'. Without it the audit row cannot
-- distinguish a D6-49 narrow read from a consented clinician read, and "audited" would be a claim rather
-- than a capability. Every D6-49 read is therefore findable with a single predicate:
--     SELECT * FROM authz.audit_log
--      WHERE new_data ->> 'record_access_basis' = 'pharmacy_safety_claim';
--
-- Depends on: 008 (authz.is_active / current_role_at), 018 (authz.audit_log), 034/062/099
-- (medication_requests — status / intent / accepted_by_org), 004/019 (facility_memberships), 104 (the
-- compute being replaced + authz.resolve_ingredient_rxcuis, reused unchanged). Portable standard SQL
-- (D-02): idempotent (CREATE OR REPLACE); no secrets; no forward reference. Adds NO table, NO column,
-- NO policy, NO grant to `authenticated` beyond …0104's existing EXECUTE.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.pharmacy_may_read_active_meds_for_safety — THE narrow gate. D6-49, and nothing more.
--
--     Bounded to the CLAIM (not merely to the patient): it takes the specific medication_request whose
--     claim justifies the read, so the authority can never float free of the script that granted it.
--
--     plpgsql + SECURITY DEFINER + SET search_path = '' — NEVER `LANGUAGE sql`: the planner INLINES a
--     LANGUAGE sql DEFINER, dropping the DEFINER context so RLS re-applies (ENGINEERING.md "What NOT to Use").
--     DEFINER is required because it reads medication_requests, whose SELECT policy (D6-39) deliberately
--     carries no pharmacy branch — the whole point of C2.
--
--     `authenticated` gets NO EXECUTE (see the footer): this is reachable ONLY from inside the DEFINER
--     compute below. A helper the client can call is a helper that can be probed as an oracle.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.pharmacy_may_read_active_meds_for_safety(
  p_medication_request_id uuid,
  p_patient_id            uuid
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
  -- No caller, no script, or no patient ⇒ nothing to bind the read to. Fail CLOSED.
  IF v_uid IS NULL OR p_medication_request_id IS NULL OR p_patient_id IS NULL THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.medication_requests mr
    JOIN public.facility_memberships fm
      ON fm.facility_id = mr.accepted_by_org        -- the read is scoped to the org HOLDING the claim
     AND fm.user_id     = v_uid
     AND fm.role        = 'pharmacist'              -- a pharmacy actor, not any staffer at that org
    WHERE mr.id              = p_medication_request_id
      AND mr.patient_id      = p_patient_id         -- bound to THIS patient — no cross-patient reach
      AND mr.intent          = 'order'              -- the actor gate (…0099/…0100/…0102: no fulfillment_actor column)
      AND mr.accepted_by_org IS NOT NULL            -- ACCEPTED. Pre-claim reads nothing (D6-39/C2 stands).
      AND mr.status          = 'active'             -- ACTIVE. Declined→'cancelled' / completed / on-hold
  );                                                --   all DENY here. See the header's decline trap.
END;
$$;

-- NOT callable by clients — DEFINER-internal only. (authz has no USAGE grant to `authenticated`
-- anyway — that GRANT exists only for supabase_auth_admin, M-013 — but this is explicit, not incidental.)
REVOKE ALL ON FUNCTION authz.pharmacy_may_read_active_meds_for_safety(uuid, uuid) FROM PUBLIC, anon, authenticated;

COMMENT ON FUNCTION authz.pharmacy_may_read_active_meds_for_safety(uuid, uuid) IS
  'D6-49 (…0110): the NARROW, purpose-limited pharmacy read gate — TRUE only when the caller is an '
  'active pharmacist at the org holding an ACCEPTED, status=active claim on THIS script for THIS '
  'patient. Purpose-limited to the RX-02 safety compute''s medication exposure union; it grants NOTHING '
  'else and is referenced by exactly ONE caller (public.api_check_medication_safety). It exists so that '
  'authz.has_patient_access — routed through by 13 functions + 25 RLS policies, incl. the whole-record '
  'reads and the medication_requests WRITE policies — is NOT widened. Do NOT reuse this elsewhere: a '
  'second caller silently converts a purpose-limited grant into a general pharmacy read (D6-49 forbids '
  'exactly that). status=''active'' is load-bearing: decline is a SOFT flip that leaves accepted_by_org set.';

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_check_medication_safety — …0104's body, re-emitted with the D6-49 branch.
--
--     ⚠ THE FAIL-CLOSED CONTRACT IS UNCHANGED AND STILL LOAD-BEARING: **NO EXCEPTION HANDLER, BY
--     DESIGN.** An internal error MUST propagate so …0105 fails closed. Wrapping this body in
--     `EXCEPTION WHEN OTHERS THEN RETURN jsonb_build_object('all_clear', true …)` would be the Phase-4
--     fail-OPEN bug (e02d71f) rebuilt inside the control built to prevent it. Do not add one. Ever.
--     Proven by MUTATION in medication_safety_test (rename the reference table → the call must go RED).
--
--     DIFF vs …0104 — four changes, nothing else touched:
--       (a) the read-back gate splits in two: v_meds_access (widened per D6-49) vs v_allergy_access
--           (UNCHANGED — has_patient_access only). They were one boolean; conflating them now would
--           silently widen allergies, which D6-49 does not authorise.
--       (b) v_basis records WHY the meds read was permitted → the audit row + coverage.
--       (c) coverage gains `record_access_basis` + `allergy_access` (both additive; D6-37's own logic —
--           "a reduced-coverage check is NOT a silent all_clear" — applied to the cases it did not
--           enumerate, exactly as …0104 did for `record_access`).
--       (d) the allergy projection moves under its own IF. The medication projection is byte-identical.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION public.api_check_medication_safety(
  p_medication_request_id       uuid   DEFAULT NULL,
  p_patient_id                  uuid   DEFAULT NULL,
  p_candidate_ingredient_rxcuis text[] DEFAULT NULL,
  p_dispensed_ingredient_rxcuis text[] DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid            uuid;
  v_pid            uuid;
  v_accepted_org   uuid;
  v_holds          boolean := false;
  v_meds_access    boolean := false;   -- may we read the patient's OTHER medications? (D6-49 widens this)
  v_allergy_access boolean := false;   -- may we read the patient's allergies?          (UNCHANGED gate)
  v_basis          text    := 'none';  -- WHY the meds read was permitted — audited (D6-49)
  v_rx_system      text;
  v_rx_code        text;
  v_rx_display     text;

  v_target_rxcuis  text[] := '{}'::text[];   -- every ingredient reaching the patient
  v_unresolved     jsonb  := '[]'::jsonb;    -- [{label}] — products we could NOT resolve
  v_target_labels  text[] := '{}'::text[];   -- normalised displays of UNRESOLVED targets (Pitfall 5)

  v_exposure       jsonb  := '[]'::jsonb;    -- [{id,label,rxcuis[],resolved}] — what they take now
  v_allergies      jsonb  := '[]'::jsonb;
  v_excl_vault     int    := 0;
  v_excl_hidden    int    := 0;
  v_excl_unknown   int    := 0;

  v_findings       jsonb  := '[]'::jsonb;
  v_digest         text;
  v_fully_resolved boolean;
  r                record;
  v_res            text[];
BEGIN
  -- ── (1) Auth ─────────────────────────────────────────────────────────────────────────────────
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  -- ── (2) Resolve the call mode + the TARGET ingredient set ────────────────────────────────────
  IF p_medication_request_id IS NOT NULL THEN
    -- Mode (i): the script carries the patient AND the prescribed drug.
    SELECT mr.patient_id, mr.accepted_by_org,
           mr.medication_code_system, mr.medication_code_code, mr.medication_code_display
      INTO v_pid, v_accepted_org, v_rx_system, v_rx_code, v_rx_display
    FROM public.medication_requests mr
    WHERE mr.id = p_medication_request_id
      AND mr.intent = 'order';

    IF v_pid IS NULL THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;

    -- D6-31 "the prescription self-consents": the pharmacy HOLDING this script may check it
    -- without a separate consent. …0101's branch-(ii) gate, verbatim.
    v_holds := v_accepted_org IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.facility_memberships fm
      WHERE fm.user_id = v_uid
        AND fm.facility_id = v_accepted_org
        AND fm.role = 'pharmacist'
    );

    -- A treating clinician / consented provider may also check an existing row (they can already
    -- read it). Anyone who is neither has nothing to act on here.
    IF NOT v_holds AND NOT (SELECT authz.has_patient_access(v_pid, 'prescriptions')) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;

    v_res := (SELECT authz.resolve_ingredient_rxcuis(v_rx_system, v_rx_code, v_rx_display));
    IF COALESCE(array_length(v_res, 1), 0) = 0 THEN
      v_unresolved    := v_unresolved || jsonb_build_object('label', COALESCE(v_rx_display, '(uncoded)'),
                                                            'role',  'prescribed');
      v_target_labels := v_target_labels || btrim(regexp_replace(lower(COALESCE(v_rx_display, '')), '[^a-z0-9]+', ' ', 'g'));
    ELSE
      v_target_rxcuis := v_target_rxcuis || v_res;
    END IF;

  ELSIF p_patient_id IS NOT NULL AND COALESCE(array_length(p_candidate_ingredient_rxcuis, 1), 0) > 0 THEN
    -- Mode (ii): prescribe-time. No row exists yet, so the caller names the candidate ingredients.
    -- ⚠ D6-49 does NOT reach this mode: there is no claimed script to bind a narrow read to, so this
    -- gate stays has_patient_access-only and a pharmacy still RAISEs here. That is what keeps the
    -- narrow read "bounded to the claim" — a pharmacy cannot name an arbitrary patient_id and read.
    v_pid := p_patient_id;
    IF NOT (SELECT authz.has_patient_access(v_pid, 'prescriptions')) THEN
      RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
    END IF;

    FOREACH v_rx_code IN ARRAY p_candidate_ingredient_rxcuis LOOP
      v_res := (SELECT authz.resolve_ingredient_rxcuis('http://www.nlm.nih.gov/research/umls/rxnorm', v_rx_code, NULL));
      IF COALESCE(array_length(v_res, 1), 0) = 0 THEN
        v_unresolved := v_unresolved || jsonb_build_object('label', v_rx_code, 'role', 'candidate');
      ELSE
        v_target_rxcuis := v_target_rxcuis || v_res;
      END IF;
    END LOOP;

  ELSE
    -- FAIL CLOSED. A caller who names neither a script nor a patient+candidate set gets an ERROR,
    -- never an empty-set "all_clear" — an all_clear over nothing is the worst possible answer.
    RAISE EXCEPTION 'safety_check_target_unresolvable' USING ERRCODE = 'P0001';
  END IF;

  -- (iii) H4 — the ACTUALLY-dispensed product joins the target set in BOTH modes.
  IF COALESCE(array_length(p_dispensed_ingredient_rxcuis, 1), 0) > 0 THEN
    FOREACH v_rx_code IN ARRAY p_dispensed_ingredient_rxcuis LOOP
      v_res := (SELECT authz.resolve_ingredient_rxcuis('http://www.nlm.nih.gov/research/umls/rxnorm', v_rx_code, NULL));
      IF COALESCE(array_length(v_res, 1), 0) = 0 THEN
        v_unresolved := v_unresolved || jsonb_build_object('label', v_rx_code, 'role', 'dispensed');
      ELSE
        v_target_rxcuis := v_target_rxcuis || v_res;
      END IF;
    END LOOP;
  END IF;

  SELECT COALESCE(array_agg(DISTINCT t), '{}'::text[]) INTO v_target_rxcuis
  FROM unnest(v_target_rxcuis) t;

  -- ── (3) The AUDITED read-back of the patient's OTHER records ─────────────────────────────────
  -- TWO gates, deliberately separate (D6-49 authorises prescriptions ONLY — see the header):
  --   • allergies  → has_patient_access, UNCHANGED. Still denied for a pharmacy. Stated in coverage.
  --   • medications→ has_patient_access OR the D6-49 narrow, claim-bounded pharmacy gate.
  -- Ordered so the ordinary clinical path wins the `basis` label when both are true.
  v_allergy_access := (SELECT authz.has_patient_access(v_pid, 'prescriptions'));

  IF v_allergy_access THEN
    v_meds_access := true;
    v_basis       := 'clinical_access';
  ELSIF (SELECT authz.pharmacy_may_read_active_meds_for_safety(p_medication_request_id, v_pid)) THEN
    -- D6-49: an ACCEPTED, active claim justifies reading THIS patient's current medication — and only
    -- that. Structurally unreachable in mode (ii) (p_medication_request_id IS NULL → the helper
    -- returns false), so it can never float free of the claim that granted it.
    v_meds_access := true;
    v_basis       := 'pharmacy_safety_claim';
  END IF;

  -- AUDIT-02: exactly ONE READ row per call, written BEFORE the bypass so the trail exists
  -- regardless of what the projection returns. It records the check ran and what it could see —
  -- a check over a denied read-back is itself a fact an auditor needs. D6-49 requires the read be
  -- AUDITED, so `record_access_basis` names the AUTHORITY the read used: every narrow pharmacy read
  -- is retrievable with `new_data ->> 'record_access_basis' = 'pharmacy_safety_claim'`.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'patients',
    v_pid,
    'READ',
    jsonb_build_object('op',                    'medication_safety_check',
                       'medication_request_id', p_medication_request_id,
                       'record_access',         CASE WHEN v_meds_access THEN 'granted' ELSE 'denied' END,
                       'record_access_basis',   v_basis,
                       'allergy_access',        CASE WHEN v_allergy_access THEN 'granted' ELSE 'denied' END)
  );

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  IF v_meds_access THEN
    -- (A) active scripts UNION (B) dispensed courses still inside handed_over_at + duration_days.
    -- THIS is "the patient's ACTIVE prescriptions" in D6-49's sense: current medication, not medication
    -- history (a finished course is silent — the 60-day control). Vault/hidden EXCLUDED and COUNTED
    -- (D6-37) — they narrow the D6-49 read further, and they apply to the pharmacy path identically.
    -- is_provider_hidden is the deny (it subsumes the vault leg and honours a per-item reveal);
    -- is_vault_blocked ATTRIBUTES the exclusion to the right coverage bucket. Both chokepoints do real
    -- work — neither is decoration.
    SELECT
      COALESCE(jsonb_agg(jsonb_build_object(
                 'id',       x.id,
                 'label',    x.label,
                 'rxcuis',   to_jsonb(x.rxcuis),
                 'resolved', COALESCE(array_length(x.rxcuis, 1), 0) > 0
               ) ORDER BY x.label) FILTER (WHERE NOT x.excluded), '[]'::jsonb),
      COUNT(*) FILTER (WHERE x.excluded AND x.vaulted),
      COUNT(*) FILTER (WHERE x.excluded AND NOT x.vaulted)
    INTO v_exposure, v_excl_vault, v_excl_hidden
    FROM (
      SELECT m.id,
             COALESCE(NULLIF(m.medication_code_display, ''), '(uncoded medication)') AS label,
             (SELECT authz.resolve_ingredient_rxcuis(m.medication_code_system,
                                                     m.medication_code_code,
                                                     m.medication_code_display)) AS rxcuis,
             (SELECT authz.is_provider_hidden('medication_request', m.id, v_pid)) AS excluded,
             (SELECT authz.is_vault_blocked('medication_request', m.id, v_pid))   AS vaulted
      FROM public.medication_requests m
      WHERE m.patient_id = v_pid
        AND (p_medication_request_id IS NULL OR m.id <> p_medication_request_id)   -- never self-pair
        AND (
          -- (A) still active
          m.status = 'active'
          -- (B) EXPOSURE (H1): fully dispensed but still inside its course window.
          OR EXISTS (
            SELECT 1 FROM public.medication_dispenses d
            WHERE d.medication_request_id = m.id
              AND d.status = 'completed'
              AND d.handed_over_at IS NOT NULL
              AND m.duration_days IS NOT NULL
              AND d.handed_over_at + make_interval(days => m.duration_days) > now()
          )
        )
    ) x;

    -- M-030: a NULL duration_days is an UNKNOWN window, not a zero one. Limb (B) cannot window it
    -- and we will not invent a length, so it is COUNTED rather than silently dropped.
    SELECT COUNT(*) INTO v_excl_unknown
    FROM public.medication_requests m
    WHERE m.patient_id = v_pid
      AND m.status <> 'active'
      AND m.duration_days IS NULL
      AND (p_medication_request_id IS NULL OR m.id <> p_medication_request_id)
      AND EXISTS (
        SELECT 1 FROM public.medication_dispenses d
        WHERE d.medication_request_id = m.id
          AND d.status = 'completed'
          AND d.handed_over_at IS NOT NULL
      );
  END IF;

  -- The allergy read-back is gated SEPARATELY and was NOT widened by D6-49 (header, reading 2).
  -- A pharmacy lands here with v_allergy_access = false ⇒ v_allergies stays '[]' ⇒ checked.allergies = 0,
  -- which coverage.allergy_access = 'denied' is what stops anyone reading as "no known allergies".
  IF v_allergy_access THEN
    -- M6: a REFUTED / ENTERED-IN-ERROR / inactive / resolved allergy must NOT fire. A corrected
    -- penicillin allergy producing a hard stop is the textbook cause of the alert fatigue D6-08
    -- exists to avoid — it trains pharmacists to click through the ones that matter.
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
             'id',      a.id,
             'code',    a.code_code,
             'display', a.code_display
           ) ORDER BY a.recorded_date DESC), '[]'::jsonb)
    INTO v_allergies
    FROM public.allergy_intolerances a
    WHERE a.patient_id = v_pid
      AND a.clinical_status = 'active'
      AND a.verification_status NOT IN ('refuted', 'entered-in-error')
      AND NOT (SELECT authz.is_provider_hidden('allergy', a.id, v_pid));
  END IF;

  PERFORM set_config('wumi.bypass_audit_lock', 'false', true);

  -- ── (4) DRUG–ALLERGY (incl. cross-reactivity) ────────────────────────────────────────────────
  -- Two match paths per …0103's exactly-one-of shape: member_rxcui (a specific ingredient) or
  -- member_atc (a whole class, resolved over is_primary ONLY — the 06-05 binding).
  FOR r IN
    SELECT DISTINCT
           md5('allergy|' || m.id::text || '|' || al.id || '|' || tgt.rxcui) AS finding_id,
           m.id::text     AS rule_id,
           m.severity     AS tier,
           al.display     AS a_label,
           tc.display     AS b_label,
           tgt.rxcui      AS b_rxcui,
           m.cross_reactivity,
           m.mechanism,
           m.management,
           m.source
    FROM jsonb_to_recordset(v_allergies) AS al(id text, code text, display text)
    JOIN public.allergen_cross_map m ON m.allergen_code = al.code
    CROSS JOIN LATERAL unnest(v_target_rxcuis) AS tgt(rxcui)
    JOIN public.codes tc
      ON tc.system = 'http://www.nlm.nih.gov/research/umls/rxnorm' AND tc.code = tgt.rxcui
    WHERE
      m.member_rxcui = tgt.rxcui
      OR (m.member_atc IS NOT NULL AND EXISTS (
            SELECT 1 FROM public.rxnorm_atc_class rc
            WHERE rc.rxcui = tgt.rxcui AND rc.is_primary AND rc.atc_code = m.member_atc))
  LOOP
    v_findings := v_findings || jsonb_build_object(
      'finding_id', r.finding_id, 'rule_id', r.rule_id, 'tier', r.tier, 'kind', 'allergy',
      'a', r.a_label, 'b', r.b_label,
      'cross_reactivity', r.cross_reactivity,
      'reason', r.mechanism, 'action', r.management, 'source', r.source);
  END LOOP;

  -- ── (5) DRUG–DRUG ────────────────────────────────────────────────────────────────────────────
  -- …0103 stores each pair ONCE and delegates BOTH orientations to this compute, hence the
  -- symmetric predicates. Class rules resolve over is_primary rows only (the 06-05 binding).
  FOR r IN
    SELECT DISTINCT
           md5('ddi|' || di.id::text || '|' || LEAST(tgt.rxcui, ex.rxcui) || '|' || GREATEST(tgt.rxcui, ex.rxcui)) AS finding_id,
           di.id::text AS rule_id,
           di.severity AS tier,
           tc.display  AS a_label,
           ec.display  AS b_label,
           di.mechanism, di.management, di.source
    FROM jsonb_to_recordset(v_exposure) AS e(id uuid, label text, rxcuis jsonb, resolved boolean)
    CROSS JOIN LATERAL jsonb_array_elements_text(e.rxcuis) AS ex(rxcui)
    CROSS JOIN LATERAL unnest(v_target_rxcuis) AS tgt(rxcui)
    JOIN public.codes tc ON tc.system = 'http://www.nlm.nih.gov/research/umls/rxnorm' AND tc.code = tgt.rxcui
    JOIN public.codes ec ON ec.system = 'http://www.nlm.nih.gov/research/umls/rxnorm' AND ec.code = ex.rxcui
    JOIN public.drug_interactions di
      ON (
           -- ingredient pair, both orientations
           (di.ingredient_a_rxcui = tgt.rxcui AND di.ingredient_b_rxcui = ex.rxcui)
        OR (di.ingredient_a_rxcui = ex.rxcui  AND di.ingredient_b_rxcui = tgt.rxcui)
           -- class pair, both orientations
        OR (di.atc_class_a IS NOT NULL AND (
              (EXISTS (SELECT 1 FROM public.rxnorm_atc_class ra
                        WHERE ra.rxcui = tgt.rxcui AND ra.is_primary AND ra.atc_code = di.atc_class_a)
               AND EXISTS (SELECT 1 FROM public.rxnorm_atc_class rb
                        WHERE rb.rxcui = ex.rxcui  AND rb.is_primary AND rb.atc_code = di.atc_class_b))
           OR (EXISTS (SELECT 1 FROM public.rxnorm_atc_class ra
                        WHERE ra.rxcui = ex.rxcui  AND ra.is_primary AND ra.atc_code = di.atc_class_a)
               AND EXISTS (SELECT 1 FROM public.rxnorm_atc_class rb
                        WHERE rb.rxcui = tgt.rxcui AND rb.is_primary AND rb.atc_code = di.atc_class_b))))
         )
    WHERE tgt.rxcui <> ex.rxcui      -- an ingredient does not interact with itself; that is (6)
  LOOP
    v_findings := v_findings || jsonb_build_object(
      'finding_id', r.finding_id, 'rule_id', r.rule_id, 'tier', r.tier, 'kind', 'ddi',
      'a', r.a_label, 'b', r.b_label,
      'reason', r.mechanism, 'action', r.management, 'source', r.source);
  END LOOP;

  -- ── (6) DUPLICATE THERAPY ────────────────────────────────────────────────────────────────────
  -- Same exact ingredient, or the same ATC level-4 class (is_primary — so ibuprofen's IV-neonatal
  -- C01EB never pairs it with a cardiology drug). Tier `moderate`: D6-43 makes moderate render
  -- without ever gating, which is right here — duplicate therapy is frequently deliberate
  -- (dual antiplatelet, titration overlap) and hard-stopping it would train click-through.
  FOR r IN
    SELECT DISTINCT
           md5('duplicate|' || LEAST(tgt.rxcui, ex.rxcui) || '|' || GREATEST(tgt.rxcui, ex.rxcui)) AS finding_id,
           tc.display AS a_label,
           ec.display AS b_label,
           CASE WHEN tgt.rxcui = ex.rxcui THEN 'same_ingredient' ELSE 'same_class' END AS how,
           (SELECT rc.atc_name FROM public.rxnorm_atc_class rc
             WHERE rc.rxcui = tgt.rxcui AND rc.is_primary AND rc.atc_level = 4) AS class_name
    FROM jsonb_to_recordset(v_exposure) AS e(id uuid, label text, rxcuis jsonb, resolved boolean)
    CROSS JOIN LATERAL jsonb_array_elements_text(e.rxcuis) AS ex(rxcui)
    CROSS JOIN LATERAL unnest(v_target_rxcuis) AS tgt(rxcui)
    JOIN public.codes tc ON tc.system = 'http://www.nlm.nih.gov/research/umls/rxnorm' AND tc.code = tgt.rxcui
    JOIN public.codes ec ON ec.system = 'http://www.nlm.nih.gov/research/umls/rxnorm' AND ec.code = ex.rxcui
    WHERE tgt.rxcui = ex.rxcui
       OR EXISTS (
            SELECT 1
            FROM public.rxnorm_atc_class ra
            JOIN public.rxnorm_atc_class rb ON rb.atc_code = ra.atc_code AND rb.is_primary AND rb.atc_level = 4
            WHERE ra.rxcui = tgt.rxcui AND ra.is_primary AND ra.atc_level = 4
              AND rb.rxcui = ex.rxcui)
  LOOP
    v_findings := v_findings || jsonb_build_object(
      'finding_id', r.finding_id, 'rule_id', NULL, 'tier', 'moderate', 'kind', 'duplicate',
      'a', r.a_label, 'b', r.b_label,
      'reason', CASE WHEN r.how = 'same_ingredient'
                     THEN 'The patient already has a course of this same ingredient.'
                     ELSE 'The patient already has another drug in the same class ('
                          || COALESCE(r.class_name, 'same ATC level-4 class') || ').' END,
      'action', 'Confirm with the prescriber that both are intended before handing over.',
      'source', 'Computed: RxNorm ingredient / WHO ATC level-4 overlap (…0103 rxnorm_atc_class).');
  END LOOP;

  -- ── (6b) Pitfall 5 — the UNRESOLVED free-text duplicate fallback ─────────────────────────────
  -- A product neither side could resolve has no ingredient and no class, so (6) is structurally
  -- blind to it. Compare normalised displays instead and say plainly that it is unverified.
  -- Deliberately narrow: it catches a free-text product repeated against a free-text product
  -- ('Panadol 500' vs 'Panadol Extra'). It CANNOT catch 'Panadol' vs a coded paracetamol — that
  -- needs the brand dictionary (DF-50), and the `unresolved` finding below is what covers it.
  IF jsonb_array_length(v_unresolved) > 0 THEN
    FOR r IN
      SELECT DISTINCT
             md5('duplicate_unverified|' || LEAST(tl.lbl, el.lbl) || '|' || GREATEST(tl.lbl, el.lbl)) AS finding_id,
             tl.lbl AS a_label, el.lbl AS b_label
      FROM unnest(v_target_labels) AS tl(lbl)
      CROSS JOIN LATERAL (
        SELECT btrim(regexp_replace(lower(e.label), '[^a-z0-9]+', ' ', 'g')) AS lbl
        FROM jsonb_to_recordset(v_exposure) AS e(id uuid, label text, rxcuis jsonb, resolved boolean)
        WHERE NOT e.resolved
      ) el
      WHERE length(split_part(tl.lbl, ' ', 1)) >= 4
        AND split_part(tl.lbl, ' ', 1) = split_part(el.lbl, ' ', 1)
    LOOP
      v_findings := v_findings || jsonb_build_object(
        'finding_id', r.finding_id, 'rule_id', NULL, 'tier', 'moderate', 'kind', 'duplicate',
        'a', r.a_label, 'b', r.b_label, 'unverified', true,
        'reason', 'Possible duplicate (unverified product): neither product could be resolved to an '
                  || 'ingredient, so this is a name match only.',
        'action', 'Confirm with the patient or prescriber what each product actually contains.',
        'source', 'Computed: normalised-display fallback for unresolved products (RESEARCH Pitfall 5).');
    END LOOP;
  END IF;

  -- ── (7) UNRESOLVED (M4) — a GATING finding, never a silent pass ──────────────────────────────
  -- Emitted at `major` so it holds the CTA exactly like a Major interaction (06-07 blocks a Major
  -- without a recorded reason). "We could not verify what this product is" and "we verified it and
  -- it is fine" must NEVER produce the same answer — that equivalence IS the fail-open bug.
  FOR r IN SELECT DISTINCT u.label FROM jsonb_to_recordset(v_unresolved) AS u(label text, role text)
  LOOP
    v_findings := v_findings || jsonb_build_object(
      'finding_id', md5('unresolved|' || r.label), 'rule_id', NULL,
      'tier', 'major', 'kind', 'unresolved',
      'a', r.label, 'b', NULL,
      'reason', 'This product could not be matched to a known ingredient, so NO interaction, '
                || 'allergy or duplicate check could run against it.',
      'action', 'Identify the active ingredient from the pack and re-check, or contact the prescriber.',
      'source', 'Computed: ingredient resolution failed (…0104; brand catalog is deferred — DF-50).');
  END LOOP;

  -- ── (8) Assemble ─────────────────────────────────────────────────────────────────────────────
  v_fully_resolved := jsonb_array_length(v_unresolved) = 0;

  -- Highest-tier-first (D6-45 renders in this order and hoists a contraindicated into a banner).
  SELECT COALESCE(jsonb_agg(f ORDER BY
           CASE f ->> 'tier' WHEN 'contraindicated' THEN 1 WHEN 'major' THEN 2
                             WHEN 'moderate' THEN 3 ELSE 4 END,
           f ->> 'kind', f ->> 'finding_id'), '[]'::jsonb)
  INTO v_findings
  FROM jsonb_array_elements(v_findings) f;

  -- H8: the digest covers the GATING set only (contraindicated + major, which includes every
  -- `unresolved`), so 06-07 can detect preview->submit drift in exactly the findings that gate.
  SELECT md5(COALESCE(string_agg(f ->> 'finding_id', ',' ORDER BY f ->> 'finding_id'), ''))
  INTO v_digest
  FROM jsonb_array_elements(v_findings) f
  WHERE f ->> 'tier' IN ('contraindicated', 'major');

  RETURN jsonb_build_object(
    -- `all_clear` = we found nothing AND we resolved everything. It does NOT mean "safe": read
    -- `coverage` alongside it. A reduced-coverage run is not silently all_clear (D6-37) precisely
    -- because `coverage` always ships with it.
    'all_clear', jsonb_array_length(v_findings) = 0 AND v_fully_resolved,
    'checked', jsonb_build_object(
      'allergies',   jsonb_array_length(v_allergies),
      'active_meds', jsonb_array_length(v_exposure)),
    'coverage', jsonb_build_object(
      'active_meds_in_union',    jsonb_array_length(v_exposure),
      'excluded_vault',          v_excl_vault,
      'excluded_hidden',         v_excl_hidden,
      -- M-030: dispensed courses whose window cannot be known (duration_days IS NULL).
      'excluded_unknown_window', v_excl_unknown,
      -- 'denied' means the MEDICATION union is empty because the read-back was not permitted, NOT
      -- because the patient takes nothing else. Never conflate the two. (DF-85, resolved by D6-49:
      -- a claim-holding pharmacy now reads 'granted' via basis 'pharmacy_safety_claim'.)
      'record_access',           CASE WHEN v_meds_access THEN 'granted' ELSE 'denied' END,
      -- D6-49: WHICH authority permitted it. 'pharmacy_safety_claim' is the narrow, claim-bounded
      -- read; 'clinical_access' is the ordinary has_patient_access path. Mirrors the audit row.
      'record_access_basis',     v_basis,
      -- ⚠ D6-49 authorises ACTIVE PRESCRIPTIONS ONLY — allergies were NOT widened (DF-86). 'denied'
      -- is what stops `checked.allergies: 0` being read as "this patient has no known allergies".
      -- For a pharmacy this is 'denied' while record_access is 'granted' — the check has REAL med
      -- coverage and NO allergy coverage, and saying so is the whole point of D6-37's logic.
      'allergy_access',          CASE WHEN v_allergy_access THEN 'granted' ELSE 'denied' END),
    'verification', jsonb_build_object(
      'fully_resolved', v_fully_resolved,
      'unresolved',     v_unresolved),
    -- D6-36/G4: the structural limits, returned so the panel can state them rather than imply
    -- completeness. OTC and self-medication are common in Pakistan; this is what keeps that
    -- visible instead of silent.
    'honesty', jsonb_build_object(
      'scope',      'wumi_prescriptions_only',
      'note',       'Checks cover prescriptions issued through Wumi Health only. Medicines bought '
                    || 'over the counter or obtained elsewhere are not known to this check.',
      'signed_off', false),
    'result_digest', v_digest,
    'findings',      v_findings
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_check_medication_safety(uuid, uuid, text[], text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_check_medication_safety(uuid, uuid, text[], text[]) TO authenticated;

COMMENT ON FUNCTION public.api_check_medication_safety(uuid, uuid, text[], text[]) IS
  'RX-02 fail-CLOSED safety compute (D6-06/11/36/37/41/43; D6-49 narrow pharmacy read). Returns '
  '{all_clear, checked, coverage, verification, honesty, result_digest, findings[]} highest-tier-first. '
  'HAS NO EXCEPTION HANDLER BY DESIGN: an internal error MUST propagate so the caller (…0105) fails '
  'closed. all_clear means "nothing found AND everything resolved" — never "safe"; always read coverage '
  'alongside it. D6-49: a pharmacy holding an ACCEPTED, active claim reads the patient''s ACTIVE '
  'PRESCRIPTIONS ONLY (coverage.record_access_basis = pharmacy_safety_claim) — allergies are NOT '
  'widened (coverage.allergy_access = denied; DF-86).';
