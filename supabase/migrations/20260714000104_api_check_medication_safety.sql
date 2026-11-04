-- Migration 104 (Phase 6, Plan 06-06) — RX-02: api_check_medication_safety.
-- The fail-CLOSED, audited, server-side safety compute. This is the control the whole phase
-- exists to provide, and it is used THREE ways:
--   (1) the dispense-screen preview (06-11), (2) re-run INSIDE api_dispense_medication (06-07)
--   as the fail-closed gate, (3) the prescribe-time advisory panel (06-12, candidate set / H7).
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- ⚠ THE FAIL-CLOSED CONTRACT — the ONE property this file must never lose.
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- **THIS FUNCTION HAS NO EXCEPTION HANDLER, AND THAT IS THE FEATURE.** An internal error (a
-- missing reference table, a bad cast, an unresolvable target) MUST PROPAGATE so the caller can
-- fail CLOSED. Wrapping the body in `EXCEPTION WHEN OTHERS THEN RETURN jsonb_build_object(
-- 'all_clear', true …)` would look defensive and would be the Phase-4 fail-OPEN bug (`e02d71f`)
-- re-created inside the very control built to prevent it: the dispense would proceed with a
-- cheerful "no interactions found" when in truth NOTHING WAS CHECKED. Do not add one. Ever.
-- The ENFORCEMENT (RAISE `safety_check_failed` / `contraindicated_blocked` /
-- `unacknowledged_interaction`) lives in the dispense RPC (06-07, …0105) which re-runs this.
-- `medication_safety_test.sql` proves the propagation by MUTATION: it renames
-- public.drug_interactions out from under a live call and asserts the call goes RED (42P01)
-- rather than green-and-all_clear. A guard that cannot go red is not a guard (M-025).
--
-- ⚠ SILENCE IS THE OTHER FAILURE MODE. `all_clear` answers "did we find anything?", NEVER "is
-- this safe?". Three things can each hollow the check out while every assertion stays green, so
-- each one is RETURNED, not swallowed:
--   • `coverage`    — WHAT the union could see (D6-37/M5). Vaulted/hidden meds are excluded, and
--                     `record_access` says whether the read-back was permitted at all.
--   • `verification`— WHETHER every product resolved to an ingredient (M4). An unresolved product
--                     also emits a GATING finding, so it cannot ride inside a silent all_clear.
--   • `honesty`     — the STRUCTURAL limits (D6-36/G4): Wumi prescriptions only. No OTC. No
--                     patient-asserted meds (no such table exists — DF-79). The panel renders it.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- 🚨 SUPERSEDED (2026-07-17) — THE BLOCK BELOW DESCRIBED THE FINDING, NOT THE SHIPPED BEHAVIOUR.
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- **DF-85 AND DF-86 ARE BOTH RESOLVED. `authz.pharmacy_holds_active_claim_for_safety` + this
-- function's current body live in migration …0111 (D6-50), which CREATE OR REPLACEs the function
-- defined here. …0110 (D6-49) is the intermediate step and is itself superseded — see its header.**
-- ⚠ **READ …0111 BEFORE 06-07 / …0105.** Everything below is TRUE ABOUT THIS MIGRATION and is kept
-- as the record of the measurement that produced D6-49 — but as a description of CURRENT behaviour
-- it is now FALSE in exactly one respect: the founder decided (D6-49, 2026-07-17) that a pharmacy
-- holding an ACCEPTED, active claim MAY read that patient's ACTIVE prescriptions ONLY, for the
-- safety compute, audited and bounded to the claim. So:
--   • "the DISPENSE-time union is EMPTY in production" (line ~43) — NO LONGER TRUE for a
--     claim-holding pharmacy: it now reads the same exposure union a treating clinician would.
--   • "`coverage.record_access` returns 'denied'" (line ~52) — now 'granted' for that pharmacy,
--     with `coverage.record_access_basis = 'pharmacy_safety_claim'` naming the narrow authority.
--   • `coverage` gained TWO fields in …0110: `record_access_basis` and `allergy_access`.
--   • the ALLERGY read-back — D6-49 authorised "prescriptions ONLY", so …0110 left it denied to a
--     pharmacy and raised **DF-86**. The founder then extended it (**D6-50**, …0111): a claim-holding
--     pharmacy now reads that patient's ACTIVE allergies too, so the drug–allergy leg (incl.
--     penicillin→cefuroxime cross-reactivity) finally fires at the counter. **DF-86 is CLOSED.**
-- **STILL TRUE, and still the boundary:** `authz.has_patient_access` was NOT widened — …0110/…0111
-- add a separate purpose-limited helper precisely because 13 functions + 25 RLS policies route
-- through that function. The pharmacy read remains bounded to an ACCEPTED, active claim: it dies on
-- decline, never applies pre-claim (D6-39/C2), and never reaches the wider record.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- 🔴 [SUPERSEDED — see above] A MEASURED FINDING THAT NEEDED A FOUNDER DECISION → it got one (D6-49).
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- D6-31 locks the other-record read-back behind `authz.has_patient_access`. **Measured, not
-- assumed** (2026-07-17, seeded pharmacist holding an accepted script, probed as the DEFINER path
-- sees it):
--       PHARMACIST  has_patient_access(patient,'prescriptions') = FALSE
--       PRESCRIBER  has_patient_access(patient,'prescriptions') = TRUE
-- has_patient_access grants on: patient-self · explicit consent · an IN-PROGRESS ENCOUNTER AT THE
-- CALLER'S OWN FACILITY · open-posture (same treating shape) · break-glass · proxy. **A pharmacy
-- runs no encounters**, so a pharmacist matches none of them for an ordinary walk-in script.
-- ⇒ **As locked, the DISPENSE-time union is EMPTY in production**: 0 other meds, 0 allergies. The
--   check still runs (the prescribed/dispensed product resolves, and an unresolved product still
--   gates), but drug–drug, drug–allergy and duplicate-therapy findings cannot fire for a pharmacy.
-- ⇒ This collides head-on with **D6-46**, which keeps the dispense-time check precisely because it
--   "runs against the patient's CURRENT med list (a drug added after prescribing is structurally
--   invisible to the prescribe-time check)". It cannot do that without the read.
-- **This migration implements D6-31 EXACTLY AS LOCKED and does NOT widen it** — widening what a
-- pharmacy may read is a PDPB/consent decision that belongs to the founder, never to an implementer
-- (deviation Rule 4). What it does instead is make the reduction IMPOSSIBLE TO MISS:
-- `coverage.record_access` returns 'denied', so `active_meds_in_union: 0` can never be mistaken
-- for "this patient takes nothing else". That distinction IS D6-37's own logic applied to the case
-- D6-37 did not enumerate. Tracked as **DF-85**; asserted (both limbs) in medication_safety_test.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- WHAT "CURRENTLY TAKING" MEANS HERE — medication EXPOSURE, not fulfilment status (H1).
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- `status='active'` is NOT "still taking". A fully-dispensed 30-day warfarin course flips to
-- `completed` (D6-16) — so a union built on status alone goes BLIND to the very drug it just
-- handed over. The union is therefore:
--     (A) active medication_requests                                   -- in-flight + open-ended
--   UNION
--     (B) dispensed courses still inside their window:
--         handed_over_at + make_interval(days => duration_days) > now()
-- ⚠ **M-030 applies to (B) and is handled, not ignored.** `duration_days` is NULLABLE (verified in
-- information_schema), and a predicate needing BOTH bounds silently drops every row missing one —
-- which is exactly how the entire seeded lipid panel never auto-flagged. A NULL duration means the
-- course window is UNKNOWN, not zero, and we will not invent one (ENGINEERING.md §2 — no fake data). So
-- limb (B) requires duration_days, and every dispensed-but-no-longer-active course with a NULL
-- duration is COUNTED into `coverage.excluded_unknown_window`. Visible, never silent.
-- D6-36: Wumi prescriptions ONLY. There is no patient-asserted medication table (verified: …0049
-- creates allergy_intolerances + conditions and nothing else) — capture is DF-79.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- STABLE FINDING IDS (H8) — why the plan's literal scheme is not used.
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- The plan says "drug_interactions.id for a ddi". That is unique for INGREDIENT-pair rows (the
-- …0103 unique index guarantees one row per unordered pair) but **NOT for CLASS-pair rows**: one
-- rule (M01AE × C09AA) fires for ibuprofen×lisinopril AND ibuprofen×enalapril — two distinct
-- clinical findings sharing one id. H8 exists so a recorded reason for finding A is never accepted
-- for finding B, so a shared id defeats it, and de-duplicating by it would silently DROP a real
-- finding. `finding_id` is therefore a deterministic md5 over (kind, rule id, ORDERED pair keys) —
-- stable across preview→submit, unique per finding, and self-deduplicating. The underlying
-- `rule_id` rides alongside so a row stays traceable to its curated source.
-- `result_digest` = md5 of the sorted GATING (contraindicated + major) finding_id set, so 06-07 can
-- detect preview→submit drift.
--
-- ══════════════════════════════════════════════════════════════════════════════════════════════
-- BINDING CONSTRAINTS INHERITED FROM …0103 (06-05) — do not "simplify" these away.
-- ══════════════════════════════════════════════════════════════════════════════════════════════
--   • **Class rules resolve over `is_primary` rows ONLY** (06-05-SUMMARY, binding on 06-06).
--     RxClass returns EVERY ATC an ingredient appears in — topical, ophthalmic, fixed-combination —
--     so matching on the raw set would fire ibuprofen's C01EB (IV neonatal PDA closure) against
--     cardiology rules. Exactly one is_primary row exists per ingredient at level 4 and at level 1;
--     class rules and allergen member_atc are all LENGTH 5 = level 4 (verified in the live data).
--   • **Both orientations.** …0103 stores each pair ONCE (LEAST/GREATEST unique indexes) and says
--     verbatim that "the COMPUTE is responsible for firing in BOTH orientations". Hence the
--     symmetric join below. A one-way join would silently miss half the set.
--   • The severity tiers and the class expansion in …0103 are AUTHORED BY US, not inherited from
--     any panel, and are UNSIGNED (DF-80 is a hard PRE-PRODUCTION gate). A green run of this
--     compute is a floor, not a certificate: it cannot see a pair that was never curated.
--
-- Depends on: 008 (authz.is_active), 018 (authz.audit_log), 020 (public.patients), 024/025/038/065
-- (authz.has_patient_access), 028/057 (public.codes), 034/062/099 (medication_requests + the PLAIN
-- structured dosage + claim columns), 035 (medication_dispenses — handed_over_at), 049
-- (allergy_intolerances — clinical_status/verification_status), 055 (authz.is_vault_blocked), 065
-- (authz.is_provider_hidden), 103 (the RX-02 reference layer). Portable standard SQL (D-02):
-- idempotent (CREATE OR REPLACE); no secrets; no network I/O; no forward reference.

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (1) authz.resolve_ingredient_rxcuis — one coded/free-text medication -> its ingredient RXCUI(s).
--     Returns '{}' when nothing resolves. An EMPTY result is the M4 "unresolved" signal; the CALLER
--     turns it into a gating finding. This function never guesses and never returns a placeholder.
--
--     Three inputs, three behaviours (RESEARCH step 2 / Pitfall 1):
--       (a) RxNorm-coded    -> itself, but ONLY if we actually seeded that ingredient. An RXCUI
--                              outside our 94 resolves to nothing (G6) rather than to a code the
--                              reference layer has no rows for — which would read as "checked".
--       (b) urn:wumi:formulary -> ALL ingredients (a COMBINATION resolves to >= 2: COAMOX-625 ->
--                              amoxicillin + clavulanate). G5: ORS-STD maps to no ingredient at all
--                              (it is a salt/glucose mixture, none of them seeded RxNorm
--                              ingredients) -> '{}' -> reduced coverage, never a false all-clear.
--       (c) free text       -> best-effort WHOLE-NAME, word-boundary match against the seeded
--                              RxNorm ingredient names.
--
--     ⚠ WHY WHOLE-NAME AND NOT TOKENS. A token matcher looks more generous and is WRONG: 'Zinc
--     sulfate' tokenises to {zinc, sulfate}, so 'Ferrous sulfate 200mg' would match ZINC — a
--     fabricated ingredient attribution inside a safety check. Both sides are normalised to
--     [a-z0-9 ] and space-padded, so a plain LIKE gives real word boundaries with no regex escaping
--     and no metacharacter risk. A MISS is safe (-> unresolved -> gates); a FALSE MATCH is not.
--     Parenthesised synonyms are separate candidates, which is what lets 'Paracetamol 500mg' reach
--     'Acetaminophen (paracetamol)' and 'Co-trimoxazole 960mg' reach 10831.
--     A brand ('Panadol', 'Augmentin') resolves to NOTHING by design — the brand->ingredient
--     dictionary is a deferred data-gate (DF-50/D6-33), and inventing a mapping is forbidden
--     (ENGINEERING.md §2). It degrades to `unresolved`, which GATES. That is the honest failure.
-- ════════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.resolve_ingredient_rxcuis(
  p_system  text,
  p_code    text,
  p_display text
)
RETURNS text[]
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out  text[];
  v_norm text;
BEGIN
  -- (a) RxNorm-coded.
  IF p_system = 'http://www.nlm.nih.gov/research/umls/rxnorm' AND p_code IS NOT NULL THEN
    SELECT ARRAY[c.code] INTO v_out
    FROM public.codes c
    WHERE c.system = 'http://www.nlm.nih.gov/research/umls/rxnorm'
      AND c.code = p_code;
    RETURN COALESCE(v_out, '{}'::text[]);
  END IF;

  -- (b) Formulary product -> every ingredient it contains.
  IF p_system = 'urn:wumi:formulary' AND p_code IS NOT NULL THEN
    SELECT array_agg(fi.ingredient_rxcui ORDER BY fi.ingredient_rxcui) INTO v_out
    FROM public.formulary_ingredients fi
    WHERE fi.formulary_code = p_code;
    RETURN COALESCE(v_out, '{}'::text[]);
  END IF;

  -- (c) Free text (or any other system) -> whole-name, word-boundary match.
  v_norm := ' ' || btrim(regexp_replace(lower(COALESCE(p_display, '')), '[^a-z0-9]+', ' ', 'g')) || ' ';
  IF btrim(v_norm) = '' THEN
    RETURN '{}'::text[];
  END IF;

  SELECT array_agg(DISTINCT cand.code) INTO v_out
  FROM (
    SELECT c.code,
           ' ' || btrim(regexp_replace(lower(n.name), '[^a-z0-9]+', ' ', 'g')) || ' ' AS nm
    FROM public.codes c
    CROSS JOIN LATERAL (
      -- the display with any parenthetical stripped …
      SELECT regexp_replace(c.display, '\s*\([^)]*\)', '', 'g') AS name
      UNION ALL
      -- … and the parenthesised synonym itself, as an independent candidate.
      SELECT substring(c.display from '\(([^)]*)\)')
    ) n
    WHERE c.system = 'http://www.nlm.nih.gov/research/umls/rxnorm'
  ) cand
  WHERE length(btrim(cand.nm)) >= 4          -- never match on a 1-3 char fragment
    AND v_norm LIKE '%' || cand.nm || '%';

  RETURN COALESCE(v_out, '{}'::text[]);
END;
$$;

REVOKE ALL ON FUNCTION authz.resolve_ingredient_rxcuis(text, text, text) FROM PUBLIC, anon, authenticated;

COMMENT ON FUNCTION authz.resolve_ingredient_rxcuis(text, text, text) IS
  'RX-02 (…0104): one medication -> its ingredient RXCUI(s). RxNorm code -> itself; formulary '
  'product -> ALL ingredients; free text -> whole-name word-boundary match. Returns {} when '
  'nothing resolves — the caller MUST turn {} into a gating unresolved finding (M4), never a pass.';

-- ════════════════════════════════════════════════════════════════════════════════════════════════
-- (2) public.api_check_medication_safety — the compute.
--     ONE all-default signature, deliberately (M9/M-031): two fully-defaulted overloads produce
--     this project's known RUNTIME 42725 "function is not unique" while `db reset` and every
--     internal-callee test stay green (the 2026-07-12 api_record_security_event bug). Three call
--     modes ride on the one signature:
--       (i)  p_medication_request_id           -> dispense preview / the 06-07 gate (row + patient
--                                                 resolved from the script).
--       (ii) p_patient_id + p_candidate_ingredient_rxcuis -> prescribe-time, no row yet (H7/06-12).
--       (iii) p_dispensed_ingredient_rxcuis    -> ADDITIVE to either: the ACTUALLY-dispensed
--                                                 product (H4). A substitution that is never
--                                                 checked is a drug that reaches the patient
--                                                 unchecked, so the dispensed set is unioned into
--                                                 the target set, not compared against it.
--     Neither (i) nor (ii) satisfiable -> RAISE. Never a silent all_clear.
-- ════════════════════════════════════════════════════════════════════════════════════════════════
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
  v_record_access  boolean := false;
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
  -- D6-31: gated by has_patient_access. See the header's measured finding (DF-85) — this is FALSE
  -- for a pharmacist, so `record_access` is what stops `active_meds_in_union: 0` from reading as
  -- "this patient takes nothing else".
  v_record_access := (SELECT authz.has_patient_access(v_pid, 'prescriptions'));

  -- AUDIT-02: exactly ONE READ row per call, written BEFORE the bypass so the trail exists
  -- regardless of what the projection returns. It records the check ran and what it could see —
  -- a check over a denied read-back is itself a fact an auditor needs.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (
    v_uid,
    (SELECT authz.current_role_at(NULL)),
    'patients',
    v_pid,
    'READ',
    jsonb_build_object('op',                    'medication_safety_check',
                       'medication_request_id', p_medication_request_id,
                       'record_access',         CASE WHEN v_record_access THEN 'granted' ELSE 'denied' END)
  );

  PERFORM set_config('wumi.bypass_audit_lock', 'true', true);

  IF v_record_access THEN
    -- (A) active scripts UNION (B) dispensed courses still inside handed_over_at + duration_days.
    -- Vault/hidden EXCLUDED and COUNTED (D6-37). is_provider_hidden is the deny (it subsumes the
    -- vault leg and honours a per-item reveal); is_vault_blocked ATTRIBUTES the exclusion to the
    -- right coverage bucket. Both chokepoints do real work — neither is decoration.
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
      -- DF-85 (see header): 'denied' means the union is empty because the read-back was not
      -- permitted, NOT because the patient takes nothing else. Never conflate the two.
      'record_access',           CASE WHEN v_record_access THEN 'granted' ELSE 'denied' END),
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
  'RX-02 fail-CLOSED safety compute (D6-06/11/36/37/41/43). Returns {all_clear, checked, coverage, '
  'verification, honesty, result_digest, findings[]} highest-tier-first. HAS NO EXCEPTION HANDLER '
  'BY DESIGN: an internal error MUST propagate so the caller (…0105) fails closed. all_clear means '
  '"nothing found AND everything resolved" — never "safe"; always read coverage alongside it.';
