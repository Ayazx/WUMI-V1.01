-- Migration 111 (Phase 6, D6-50) — the D6-49 narrow read EXTENDS to ACTIVE ALLERGIES.
-- **Resolves DF-86. Amends D6-49's "ACTIVE prescriptions ONLY".**
--
-- D6-50 (founder, 2026-07-17), verbatim: a pharmacy holding an **ACCEPTED, active** claim may read
-- that patient's **ACTIVE allergies** solely for the safety compute — **audited**, **bounded to the
-- claim**, **no wider record**, **nothing pre-claim** (D6-39/C2 stands). D6-49's limits carry over
-- VERBATIM; the rationale is identical minimum-necessary logic, and an allergy is precisely what a
-- pharmacist must know before handing over a drug.
--
-- WHY: …0110 correctly did NOT widen to allergies — D6-49 said "prescriptions ONLY", twice, and
-- `allergy_intolerances` is a different table and a different clinical fact (the consent vocabulary
-- has no 'allergies' category at all: `consents_category_check = labs|prescriptions|encounters|imaging`).
-- The MEASURED consequence was that a claim-holding pharmacist saw real DDI/duplicate findings but
-- `checked.allergies: 0` — so the drug–allergy leg, incl. the penicillin→cefuroxime cross-reactivity
-- rule, **could not fire at the counter for anyone**, while **D6-06 lists drug–allergy as one of the
-- three v1 checks**. That was MORE dangerous than the pre-D6-49 state, not less: the check now had
-- real medication coverage, so `0` reads as "no known allergies" rather than "we were not allowed to
-- look". Raised as DF-86 rather than decided by an implementer (Rule 4); the founder chose to extend.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- THE RENAME — and why a gate's name is a safety property, not cosmetics.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
--   authz.pharmacy_may_read_active_meds_for_safety  →  authz.pharmacy_holds_active_claim_for_safety
--
-- The helper never computed "may read active meds". It computes ONE thing: **does this caller's
-- pharmacy hold an ACCEPTED, still-active claim on THIS script for THIS patient?** The *data* scoping
-- has always lived in the projections it gates, not in the predicate. That name was already slightly
-- off; the moment it gates the allergy projection too it becomes an outright LIE on a security gate —
-- and a gate whose name misdescribes what it opens is exactly how the next M-017 is born (everyone
-- confirms the rule EXISTS; nobody asks what it actually gates). It is also how a future maintainer
-- ends up CLONING it for the next category instead of reusing it (the duplicated-`_StatusChip`
-- failure, M-006 / `reusable-widgets-shared`): two copies of one security predicate WILL drift, and
-- the drift is silent.
--
-- ⚠ Renaming was safe, VERIFIED not assumed: the only CODE caller was …0110's compute (replaced
-- below in this same migration). Every other repo-wide hit was a comment or a doc, and all of them
-- are updated in this commit. The old name is DROPped at the end so it cannot linger as a second,
-- divergent door.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- STILL NOT A BLANKET WIDEN — the D6-49 boundary is unchanged and is the reason this is a helper.
-- ══════════════════════════════════════════════════════════════════════════════════════════════════
-- `authz.has_patient_access` remains **BYTE-FOR-BYTE UNTOUCHED**. Live-catalog audit (…0110's header):
-- **13 functions + 25 RLS policies = 38 call sites** route through it — the whole-record reads
-- (api_get_patient_record / api_get_clinician_summary / api_get_care_thread), the report-file
-- signed-URL path + 2 storage.objects policies, and the medication_requests / observations /
-- diagnostic_reports / encounters **WRITE** policies — plus it is **wall #2 of the three** the 06-04
-- M-003 audit found protecting medication_requests from pharmacy DML. A branch there would grant all
-- of it. This helper still has **exactly ONE caller** and **no EXECUTE grant**, which is what keeps a
-- purpose-limited grant purpose-limited. Asserted live: the claim-holding pharmacist STILL fails
-- has_patient_access for prescriptions/labs/encounters/imaging/NULL (test 32).
--
-- The DENY matrix is unchanged and is re-proven against the WIDENED door for allergies (M-003):
--   ✗ no claim → denied · ✗ DECLINED claim → denied · ✗ different patient → denied
--   ✗ PRE-CLAIM → denied (D6-39/C2 stands) · ✗ the wider record → denied
--   ⚠ THE DECLINE TRAP, unchanged and still the only thing standing between "claimed once" and
--     "reads forever": api_decline_medication_request (…0102:208) is a SOFT status flip that LEAVES
--     accepted_by_org SET. `status='active'` is the ONLY wall. It now guards TWO categories, so the
--     cost of losing it doubled. Do not "simplify" it away.
--   ⚠ released / expired: **NO SUCH STATE EXISTS** in this schema (there is no release RPC and no
--     expiry column). `status='active'` covers cancelled/completed/on-hold. No TTL is invented here —
--     that would be fabricating a policy the founder did not set (ENGINEERING.md §2). Honest gap, carried
--     forward from D6-49 unchanged.
--
-- ── SCOPE, STATED (M-001/M-017: read the decision, do not infer it) ───────────────────────────────
-- "ACTIVE allergies" = the SAME projection D6-06/M6 already established, unchanged: clinical_status
-- 'active' AND verification_status NOT IN ('refuted','entered-in-error'), minus per-item-hidden rows.
-- A **REFUTED penicillin allergy must never hard-stop** — that is the textbook manufacture of the
-- alert fatigue D6-08 exists to avoid, and it is why "active" here is a CLINICAL state, not a row
-- that merely exists. Nothing about that filter changes; D6-50 changes WHO may run it, never WHAT it
-- returns. The pharmacy path reads allergies through the identical statement the clinician path does,
-- so the M6 filter cannot diverge between them — and it is asserted on the PHARMACY path (test 25),
-- not merely inherited from the clinician's.
--
-- `coverage.allergy_access` **STAYS** — D6-50 is explicit, and this is the one instruction that would
-- be easiest to "tidy away" now that it always reports 'granted' beside `record_access`. It stays
-- because **coverage must remain legible even when it is COMPLETE**: the field is what makes a future
-- narrowing impossible to hide. Delete it and `checked.allergies: 0` silently becomes "no allergies
-- found" again — the exact conflation DF-85 and DF-86 were both about. It is asserted at 25.
--
-- Depends on: 110 (the D6-49 helper being renamed + the compute being replaced), 049
-- (allergy_intolerances — clinical_status/verification_status), 065 (authz.is_provider_hidden), 018
-- (authz.audit_log), 034/062/099 (medication_requests — status/intent/accepted_by_org), 004/019
-- (facility_memberships). Portable standard SQL (D-02): idempotent (CREATE OR REPLACE / DROP IF
-- EXISTS); no secrets; no forward reference. Adds NO table, NO column, NO policy, NO grant.

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.pharmacy_holds_active_claim_for_safety — the renamed, generalised gate.
--     Body is …0110's predicate UNCHANGED: the limits D6-50 says to carry over verbatim are carried
--     over by *reusing the same predicate*, not by re-deriving it (a re-derivation is where limits
--     quietly drift). plpgsql + DEFINER + search_path='' — NEVER `LANGUAGE sql` (the planner inlines
--     a sql DEFINER, dropping the DEFINER context so RLS re-applies — ENGINEERING.md "What NOT to Use").
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.pharmacy_holds_active_claim_for_safety(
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
      AND mr.intent          = 'order'              -- the actor gate (…0099/…0100/…0102)
      AND mr.accepted_by_org IS NOT NULL            -- ACCEPTED. Pre-claim reads nothing (D6-39/C2).
      AND mr.status          = 'active'             -- ACTIVE. Declined→'cancelled' / completed /
  );                                                --   on-hold all DENY. See the decline trap above.
END;
$$;

REVOKE ALL ON FUNCTION authz.pharmacy_holds_active_claim_for_safety(uuid, uuid) FROM PUBLIC, anon, authenticated;

COMMENT ON FUNCTION authz.pharmacy_holds_active_claim_for_safety(uuid, uuid) IS
  'D6-49 + D6-50 (…0110/…0111): the NARROW, purpose-limited pharmacy gate — TRUE only when the caller '
  'is an active pharmacist at the org holding an ACCEPTED, status=active claim on THIS script for THIS '
  'patient. It answers ONLY "does this pharmacy hold a live claim?"; the DATA scoping lives in the '
  'projections it gates (the safety compute''s ACTIVE medication union + ACTIVE allergy list — nothing '
  'else, ever). It exists so authz.has_patient_access — routed through by 13 functions + 25 RLS '
  'policies, incl. the whole-record reads and the medication_requests WRITE policies — is NOT widened. '
  'Do NOT reuse this elsewhere and do NOT clone it: a second caller or a second copy silently converts '
  'a purpose-limited grant into a general pharmacy read (D6-49/D6-50 forbid exactly that). '
  'status=''active'' is load-bearing: decline is a SOFT flip that leaves accepted_by_org set.';

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_check_medication_safety — …0110's body, with the ALLERGY gate widened (D6-50).
--
--     ⚠ THE FAIL-CLOSED CONTRACT IS UNCHANGED: **NO EXCEPTION HANDLER, BY DESIGN.** An internal error
--     MUST propagate so …0105 fails closed. Do not add one. Ever. Proven by mutation (test 37).
--
--     DIFF vs …0110 — exactly two things:
--       (a) v_allergy_access is now `clinical OR narrow` instead of `clinical` alone. That is the
--           whole of D6-50. It was ALREADY a separate variable — …0110 split the two gates precisely
--           so this would be a one-line change, and it was.
--       (b) the helper is called by its new name.
--     Everything else — the medication union, the M6 allergy filter, vault/hidden, the audited
--     bracket, coverage's shape — is byte-identical.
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
  v_clinical       boolean := false;   -- the ordinary has_patient_access authority
  v_narrow         boolean := false;   -- the D6-49/D6-50 claim-bounded pharmacy authority
  v_meds_access    boolean := false;   -- may we read the patient's OTHER medications?
  v_allergy_access boolean := false;   -- may we read the patient's allergies? (D6-50 widened this)
  v_basis          text    := 'none';  -- WHY the read was permitted — audited (D6-49)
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
    -- ⚠ D6-49/D6-50 do NOT reach this mode: there is no claimed script to bind a narrow read to, so
    -- this gate stays has_patient_access-only and a pharmacy still RAISEs here. That is what keeps
    -- the narrow read "bounded to the claim" — a pharmacy cannot name an arbitrary patient_id and
    -- read their allergies or their medication list.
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
  -- TWO authorities, ONE purpose. Post-D6-50 both categories ride the SAME gate:
  --   • clinical  → authz.has_patient_access (FALSE for every pharmacist — a pharmacy runs no
  --                 encounters; that measurement is what produced D6-49).
  --   • narrow    → an ACCEPTED, active claim on THIS script for THIS patient (D6-49 meds, D6-50
  --                 allergies). Structurally unreachable in mode (ii): p_medication_request_id is
  --                 NULL there, so the helper returns false and the read can never float free of the
  --                 claim that granted it.
  -- The two ACCESS booleans stay SEPARATE on purpose even though they are now equal: D6-50 requires
  -- coverage to remain legible when COMPLETE, so a future narrowing of either category is a one-line
  -- change that the coverage block reports honestly instead of hiding. (…0110 split them for exactly
  -- this reason, which is why D6-50 landed as one line.)
  v_clinical := (SELECT authz.has_patient_access(v_pid, 'prescriptions'));
  v_narrow   := (SELECT authz.pharmacy_holds_active_claim_for_safety(p_medication_request_id, v_pid));

  v_meds_access    := v_clinical OR v_narrow;   -- D6-49: the ACTIVE medication exposure union
  v_allergy_access := v_clinical OR v_narrow;   -- D6-50: the ACTIVE allergy list (was: v_clinical)

  IF v_clinical THEN
    v_basis := 'clinical_access';        -- the ordinary path wins the label when both are true
  ELSIF v_narrow THEN
    v_basis := 'pharmacy_safety_claim';  -- the narrow, claim-bounded pharmacy path
  END IF;

  -- AUDIT-02: exactly ONE READ row per call, written BEFORE the bypass so the trail exists
  -- regardless of what the projection returns. It records the check ran and what it could see —
  -- a check over a denied read-back is itself a fact an auditor needs. D6-49/D6-50 require the read
  -- be AUDITED, so `record_access_basis` names the AUTHORITY used: every narrow pharmacy read is
  -- retrievable with `new_data ->> 'record_access_basis' = 'pharmacy_safety_claim'`.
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
    -- THIS is "the patient's ACTIVE prescriptions" in D6-49's sense: current medication, not
    -- medication history (a finished course is silent — the 60-day control). Vault/hidden EXCLUDED
    -- and COUNTED (D6-37) — they narrow the D6-49 read further, and apply to the pharmacy path
    -- identically. is_provider_hidden is the deny (it subsumes the vault leg and honours a per-item
    -- reveal); is_vault_blocked ATTRIBUTES the exclusion to the right coverage bucket.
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

  -- The ALLERGY read-back — D6-50 widened WHO may run this, and NOTHING about WHAT it returns.
  -- The statement below is byte-identical to …0104/…0110's; the pharmacy path reads allergies
  -- through the SAME projection the clinician path does, so the M6 filter cannot diverge between
  -- them (and it is asserted on the PHARMACY path, not merely inherited — test 25).
  IF v_allergy_access THEN
    -- M6: a REFUTED / ENTERED-IN-ERROR / inactive / resolved allergy must NOT fire. A corrected
    -- penicillin allergy producing a hard stop is the textbook cause of the alert fatigue D6-08
    -- exists to avoid — it trains pharmacists to click through the ones that matter. This matters
    -- MORE now, not less: post-D6-50 these alerts finally reach the counter, so a false hard stop
    -- would be trained through by the very actor the check exists to protect.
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
  -- **This is the loop D6-50 exists to make reachable at the counter** (D6-06 names drug–allergy as
  -- one of the three v1 checks). Pre-D6-50 v_allergies was ALWAYS '[]' for a pharmacy, so this loop
  -- was structurally dead for the actor who hands the drug over.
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
      -- because the patient takes nothing else. Never conflate the two. (DF-85 → D6-49.)
      'record_access',           CASE WHEN v_meds_access THEN 'granted' ELSE 'denied' END,
      -- D6-49: WHICH authority permitted it. 'pharmacy_safety_claim' is the narrow, claim-bounded
      -- read; 'clinical_access' is the ordinary has_patient_access path. Mirrors the audit row.
      'record_access_basis',     v_basis,
      -- ⚠ **KEEP THIS FIELD (D6-50, explicit).** It now reports 'granted' wherever record_access
      -- does, which makes it look redundant — it is not. Coverage must stay legible even when it is
      -- COMPLETE, so that a future narrowing of the allergy category can never silently masquerade
      -- as "no allergies found". Deleting it re-opens the exact conflation DF-85 AND DF-86 were both
      -- about: `checked.allergies: 0` meaning "none" vs "we were not allowed to look". Asserted (25).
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
  'RX-02 fail-CLOSED safety compute (D6-06/11/36/37/41/43; D6-49 + D6-50 narrow pharmacy read). '
  'Returns {all_clear, checked, coverage, verification, honesty, result_digest, findings[]} '
  'highest-tier-first. HAS NO EXCEPTION HANDLER BY DESIGN: an internal error MUST propagate so the '
  'caller (…0105) fails closed. all_clear means "nothing found AND everything resolved" — never '
  '"safe"; always read coverage alongside it. D6-49/D6-50: a pharmacy holding an ACCEPTED, active '
  'claim reads that patient''s ACTIVE prescriptions AND ACTIVE allergies — and nothing else — with '
  'coverage.record_access_basis = pharmacy_safety_claim naming the authority used.';

-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- (3) Drop the old name — LAST, after its only caller above has been repointed.
--     Dropped rather than left as a deprecated alias ON PURPOSE: a second, identically-shaped door
--     into the same PDPB boundary is precisely how two copies of one security predicate drift apart
--     (M-006). One gate, one name, one caller.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
DROP FUNCTION IF EXISTS authz.pharmacy_may_read_active_meds_for_safety(uuid, uuid);
