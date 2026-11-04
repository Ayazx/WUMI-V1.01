-- ════════════════════════════════════════════════════════════════════════════
-- Phase-6 Pharmacy Vertical — RX-02 MEDICATION-SAFETY CHECK (D6-06..11, D6-36/37/
-- 41/43) · GREENED 06-06 (was the Plan-06-01 skip stub).
-- **THE LOAD-BEARING SUITE OF THIS PHASE.**
--
-- ⚠ WHAT A GREEN RUN HERE DOES AND DOES NOT MEAN — read before trusting it.
-- It proves the COMPUTE behaves: that it fires on the rules …0103 actually carries,
-- that it fails CLOSED, that it excludes what it must, and that it never dresses a
-- reduced check up as an all-clear. It CANNOT prove the DATA is complete or
-- clinically right — a high-severity pair nobody curated is silent here, in …0105,
-- and at the counter (review H5). The tiers and the class expansion are OURS and
-- are UNSIGNED; DF-80 is a hard PRE-PRODUCTION gate. **A green run is a floor, not
-- a certificate.**
--
-- ══ EVERY GUARD HERE HAS A DISCRIMINATING LEG, BECAUSE MOST OF THEM COULD NOT
--    FAIL WITHOUT ONE (M-025 / the 06-05 "guard 23b" lesson) ═══════════════════
-- "The vaulted med produced no finding" passes identically if that med simply has
-- no rule. "The refuted allergy did not fire" passes identically if the allergen
-- map is empty. So each DENY is paired with the same probe run with the wall
-- REMOVED, proving the assertion can go RED:
--    14 (vault DENY)          <-> 15 (un-vault it: the finding APPEARS)
--    18 (refuted does NOT fire) <-> 19 (confirm it: it FIRES)
--    21 (out-of-window is silent) <-> 20 (in-window FIRES)
--    27 (declined claim reads nothing) <-> 24 (the SAME actor + SAME script with the
--        claim active: the contraindicated interaction APPEARS)
-- and the fail-closed contract (37) is proven by MUTATION — the reference table is
-- renamed out from under a live call and the call must go RED rather than green.
--
-- ══ SECTION (h) IS D6-49 + D6-50, AND IT IS MOSTLY DENIES — THAT IS THE POINT ═══
-- D6-49 (founder, 2026-07-17) resolved DF-85: a pharmacy holding an ACCEPTED, active
-- claim may read that patient's ACTIVE PRESCRIPTIONS, for the safety compute, audited
-- and bounded to the claim. **D6-50 (founder, same day) resolved DF-86 by extending
-- that read to the patient's ACTIVE ALLERGIES, with D6-49's limits carried over
-- VERBATIM.** The founder explicitly rejected a BLANKET widen both times, so the
-- load-bearing assertions are not 24/25/32 (the pharmacist sees the interaction, reads
-- the allergies, and gets the cross-reactivity alert) but 26-31 — the walls proving the
-- read went no further: no bypass of vault/hidden, dead on decline (BOTH legs), bounded
-- to the claim not the patient, nothing for a pharmacy without a claim, nothing
-- pre-claim (D6-39/C2), and the wider record still unreachable because
-- authz.has_patient_access was NOT touched (13 fns + 25 RLS policies route through it).
--
-- ══ THIS FILE'S TRIPWIRES HAVE NOW FIRED TWICE, ON PURPOSE ════════════════════
-- The old 24 asserted record_access='denied' so that widening would turn it RED — D6-49
-- did, and it was FLIPPED, not deleted. The old 25 then asserted allergy_access='denied'
-- for the same reason — D6-50 turned it RED, and it too was flipped, not deleted.
-- That is why these were written as TESTS rather than comments. `allergy_access` is
-- still asserted even though it now always reports 'granted' (D6-50 is explicit:
-- coverage stays legible when COMPLETE, so a future narrowing cannot masquerade as
-- "no allergies found"). The next person to widen or narrow this boundary will be told
-- by a RED test, not by a comment they might not read.
--
-- ══ WHY THE FAIL-CLOSED ASSERTION LIVES HERE AND NOT ONLY IN dispense_test ═════
-- The dispense-side RAISEs (`safety_check_failed` / `contraindicated_blocked` /
-- `unacknowledged_interaction`) belong to …0105 / dispense_test.sql (06-07). What
-- is provable TODAY, and is the whole reason the dispense RPC CAN fail closed, is
-- the PROPAGATION property: when this compute cannot run it ERRORS — it never
-- swallows to `all_clear`. If it swallowed, …0105's gate would inspect a cheerful
-- "no interactions found" over a check that never ran, and the phase's safety
-- contract would be void with every test still green. That is the Phase-4 fail-OPEN
-- bug (`e02d71f`) rebuilt inside the control meant to prevent it. Hence 26.
--
-- ══ D6-43 — do NOT add a moderate-gating assertion ════════════════════════════
-- `moderate` renders and NEVER gates. This gate has always named `moderate` zero
-- times, which is exactly WHY the client-only ack was retired. Asserting one here
-- would build the superseded design.
--
-- Fixed-UUID cohort: doctor 6d…01 @ clinic 6f…09 (has_patient_access via an
-- in-progress encounter) · pharmacist 6a…01 @ pharmacy 6f…01 (holds a1).
--   P1 6b…01 — the findings patient. P2 6b…02 — clean (all-clear + audit count).
-- Every RXCUI below is a real seeded ingredient; every pair asserted is a real
-- curated …0103 row. Rule ids are looked up LIVE, never hard-coded — `db reset`
-- regenerates them (M-020).
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

-- Counted, not remembered (M-014): `grep -cE "^SELECT (is|ok|throws_ok)\(" ` = 37.
SELECT plan(37);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures. A bare auth.users insert fires the signup trigger → an ACTIVE
-- user_coarse_roles row, so is_active() is true for every fixture user.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','6d000000-0000-0000-0000-000000000001','authenticated','authenticated','rxsafe_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','6a000000-0000-0000-0000-000000000001','authenticated','authenticated','rxsafe_pharm@test.wumi'),
  -- Pharmacist B @ Pharmacy B — an ACTIVE, legitimate pharmacist who holds NO claim on P1. He is the
  -- D6-49 deny fixture: the narrow read must be bounded to the CLAIM, not granted to pharmacies at
  -- large (29). Without him "a pharmacy can read" and "the pharmacy HOLDING this script can read"
  -- are indistinguishable, and that difference IS the decision.
  ('00000000-0000-0000-0000-000000000000','6a000000-0000-0000-0000-000000000002','authenticated','authenticated','rxsafe_pharm_b@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','6c000000-0000-0000-0000-000000000001','authenticated','authenticated','rxsafe_p1@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','6c000000-0000-0000-0000-000000000002','authenticated','authenticated','rxsafe_p2@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('6f000000-0000-0000-0000-000000000001','Rx Safety Test — Pharmacy A','pharmacy'),
  ('6f000000-0000-0000-0000-000000000002','Rx Safety Test — Pharmacy B (holds nothing)','pharmacy'),
  ('6f000000-0000-0000-0000-000000000009','Rx Safety Test — Prescribing Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('6a000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000001','pharmacist'),
  ('6a000000-0000-0000-0000-000000000002','6f000000-0000-0000-0000-000000000002','pharmacist'),
  ('6d000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('6b000000-0000-0000-0000-000000000001','6c000000-0000-0000-0000-000000000001', authz.issue_app_id(),'Rx','Findings','male','1975-03-01'),
  ('6b000000-0000-0000-0000-000000000002','6c000000-0000-0000-0000-000000000002', authz.issue_app_id(),'Rx','Clean','female','1988-09-09');

-- The doctor's in-progress encounters are what make authz.has_patient_access TRUE for them
-- (branch 2 — the treatment grant). See the DF-85 note at assertion 27: a PHARMACIST matches
-- no branch of that function, which is the whole point of 27.
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('6e000000-0000-0000-0000-000000000001','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),'6d000000-0000-0000-0000-000000000001'),
  ('6e000000-0000-0000-0000-000000000002','6b000000-0000-0000-0000-000000000002','6f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),'6d000000-0000-0000-0000-000000000001');

-- ── P1's scripts. Every lane of the exposure union is represented. ────────────────────────────
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent,
   medication_code_system, medication_code_code, medication_code_display,
   duration_days, dispense_quantity, refills_allowed, visibility_scope, priority,
   accepted_by, accepted_by_org, authored_on)
VALUES
  -- a1 — THE TARGET. Simvastatin (36567, C10AA), ACCEPTED by Pharmacy A → the mode-(i) subject.
  ('60000000-0000-0000-0000-0000000000a1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','36567','Simvastatin 20mg tablet',30,30,1,'global','routine',
   '6a000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000001', now()),
  -- b1 — clarithromycin (21212). ACTIVE. × simvastatin = the set's ONLY contraindicated row.
  ('60000000-0000-0000-0000-0000000000b1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','21212','Clarithromycin 500mg tablet',7,14,0,'global','routine', NULL, NULL, now()),
  -- c1 — atorvastatin (83367). ACTIVE. Same ATC level-4 (C10AA) as the target → duplicate therapy.
  ('60000000-0000-0000-0000-0000000000c1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','83367','Atorvastatin 20mg tablet',30,30,1,'global','routine', NULL, NULL, now()),
  -- f1 — rosuvastatin (301542). ACTIVE but VAULTED. ALSO C10AA, so without the vault deny it WOULD
  --      raise a duplicate against the target. That is what makes 14/15 discriminating rather than
  --      vacuous (the 06-05 seed proof, same reasoning).
  ('60000000-0000-0000-0000-0000000000f1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','301542','Rosuvastatin 10mg tablet',30,30,1,'global','routine', NULL, NULL, now()),
  -- d1 — fluconazole (4450). ACTIVE but per-item HIDDEN. × simvastatin = a real `major` row, so the
  --      hidden deny is likewise discriminating, not vacuous.
  ('60000000-0000-0000-0000-0000000000d1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','4450','Fluconazole 150mg capsule',7,7,0,'global','routine', NULL, NULL, now()),
  -- g1 — metronidazole (6922). H1: FULLY DISPENSED → status `completed`, handed over 2 days ago on a
  --      7-day course ⇒ STILL BEING TAKEN. × warfarin = `major`. A union built on status='active'
  --      is BLIND to this row — that is exactly the H1 defect (assertion 20).
  ('60000000-0000-0000-0000-0000000000e2','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','completed','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','6922','Metronidazole 400mg tablet',7,21,0,'global','routine', NULL, NULL, now() - interval '2 days'),
  -- e1 — ciprofloxacin (2551). The CONTROL for g1: identical shape, but handed over 60 days ago on a
  --      7-day course ⇒ the course ENDED. × warfarin is ALSO a real `major` row, so if the window
  --      predicate did nothing, this would fire too (assertion 21).
  ('60000000-0000-0000-0000-0000000000e1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','completed','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','2551','Ciprofloxacin 500mg tablet',7,14,0,'global','routine', NULL, NULL, now() - interval '60 days'),
  -- h1 — ferrous sulfate (24947). Dispensed, no longer active, duration_days NULL ⇒ the course window
  --      is UNKNOWN. M-030: not droppable in silence, and not inventable either → counted (17).
  ('60000000-0000-0000-0000-0000000000d2','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','completed','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','24947','Ferrous sulfate 200mg tablet',NULL,30,0,'global','routine', NULL, NULL, now() - interval '3 days'),
  -- u1 — a free-text product no dictionary can resolve. ACTIVE. Rides in the union unresolved.
  ('60000000-0000-0000-0000-0000000000ea','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order',
   NULL, NULL, 'Zephrol XR 400 capsule',10,10,0,'global','routine', NULL, NULL, now()),
  -- ors1 — G5, a REAL documented gap: ORS-STD is properly coded to the formulary yet maps to NO
  --        RxNorm ingredient (it is a salt/glucose mixture). A coded product is not a checked one.
  ('60000000-0000-0000-0000-0000000000eb','6b000000-0000-0000-0000-000000000002','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000002','active','order',
   'urn:wumi:formulary','ORS-STD','Oral rehydration salts sachet',3,6,0,'global','routine', NULL, NULL, now());

-- The dispenses that create EXPOSURE (H1). Only `completed` ones count as handed over.
INSERT INTO public.medication_dispenses (id, patient_id, organization_id, medication_request_id, status, quantity_value, quantity_unit, handed_over_at) VALUES
  ('6dd00000-0000-0000-0000-0000000000e2','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-0000000000e2','completed',21,'tablet', now() - interval '2 days'),
  ('6dd00000-0000-0000-0000-0000000000e1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-0000000000e1','completed',14,'tablet', now() - interval '60 days'),
  ('6dd00000-0000-0000-0000-0000000000d2','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-0000000000d2','completed',30,'tablet', now() - interval '3 days');

-- The two exclusion walls (D6-11/D6-31/D6-37).
INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
VALUES ('6b000000-0000-0000-0000-000000000001','medication_request','60000000-0000-0000-0000-0000000000f1');
INSERT INTO public.record_shares (patient_id, resource_type, resource_id, share_state)
VALUES ('6b000000-0000-0000-0000-000000000001','medication_request','60000000-0000-0000-0000-0000000000d1','hidden');

-- P1's allergies: one live, one CORRECTED (M6).
INSERT INTO public.allergy_intolerances (id, patient_id, code_system, code_code, code_display, clinical_status, verification_status, asserter, recorded_date) VALUES
  ('6aa00000-0000-0000-0000-000000000001','6b000000-0000-0000-0000-000000000001','urn:wumi:allergen','penicillin','Penicillin','active','confirmed','patient', now()),
  -- REFUTED: the patient was tested and does NOT have it. It must stop producing a hard stop —
  -- an alert that fires on a corrected allergy is how the ones that matter get clicked through.
  ('6aa00000-0000-0000-0000-000000000002','6b000000-0000-0000-0000-000000000001','urn:wumi:allergen','sulfa','Sulfonamides (sulfa drugs)','active','refuted','patient', now());

-- ── P3 (D6-50) — THE WALK-IN. The counter-side drug–allergy fixture. ──────────────────────────
-- **P3 has NO ENCOUNTER, deliberately.** That is not a shortcut — it is the point, and it is the
-- production scenario D6-49/D6-50 exist for: an ordinary walk-in hands a script over a counter. With
-- no encounter, NO clinician holds has_patient_access to P3 either, so the narrow claim is the ONLY
-- authority in the system that can read this patient at all. If the D6-50 leg is ever removed, there
-- is no clinical fallback silently covering for it — 32 goes red and stays red.
-- Kept on a SEPARATE patient from P1 on purpose: an active cefuroxime script on P1 would join P1's
-- exposure union and shift the counts asserted at 8/24/27 (blast radius — M-026).
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','6c000000-0000-0000-0000-000000000003','authenticated','authenticated','rxsafe_p3@test.wumi');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('6b000000-0000-0000-0000-000000000003','6c000000-0000-0000-0000-000000000003', authz.issue_app_id(),'Rx','Walkin','female','1990-01-01');

-- Same M6 pair as P1: one CONFIRMED (must fire) + one REFUTED (must NOT). Asserted on the PHARMACY
-- path at 32, not merely inherited from the clinician's — a filter is only verified where it runs.
INSERT INTO public.allergy_intolerances (id, patient_id, code_system, code_code, code_display, clinical_status, verification_status, asserter, recorded_date) VALUES
  ('6aa00000-0000-0000-0000-000000000003','6b000000-0000-0000-0000-000000000003','urn:wumi:allergen','penicillin','Penicillin','active','confirmed','patient', now()),
  ('6aa00000-0000-0000-0000-000000000004','6b000000-0000-0000-0000-000000000003','urn:wumi:allergen','sulfa','Sulfonamides (sulfa drugs)','active','refuted','patient', now());

-- a3 — cefuroxime (2194, J01DC), ACCEPTED + active, held by Pharmacy A. Chosen because penicillin ×
-- cefuroxime is the CROSS-REACTIVITY rule (allergen_cross_map's member_atc leg), which is the harder
-- limb: it needs the allergy list AND the ATC class expansion, so it cannot pass by accident.
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent,
   medication_code_system, medication_code_code, medication_code_display,
   duration_days, dispense_quantity, refills_allowed, visibility_scope, priority,
   accepted_by, accepted_by_org, accepted_at, authored_on)
VALUES
  ('60000000-0000-0000-0000-0000000000a3','6b000000-0000-0000-0000-000000000003','6f000000-0000-0000-0000-000000000009',NULL,'active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','2194','Cefuroxime 500mg tablet',7,14,0,'global','routine',
   '6a000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000001', now(), now());

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) Contract + the structural sentinels.
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. The compute exists and is SECURITY DEFINER (it must out-rank the caller's RLS to read the
--    patient's other records inside the audited bracket).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_check_medication_safety'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(1) public.api_check_medication_safety(...) exists and is SECURITY DEFINER');

-- 2. M9 / M-031 — EXACTLY ONE signature. Two fully-defaulted overloads give this project's known
--    RUNTIME 42725 ("function is not unique") while db reset and every internal-callee test stay
--    green — the 2026-07-12 api_record_security_event bug. Both call shapes are invoked at 24/25.
SELECT is(
  (SELECT count(*)::int FROM pg_proc WHERE proname = 'api_check_medication_safety'
     AND pronamespace = 'public'::regnamespace),
  1,
  '(2) M9: exactly ONE api_check_medication_safety signature exists (no 42725 overload trap)');

-- 3. ══ THE FAIL-CLOSED SENTINEL ══ The body carries NO exception handler. A future
--    `EXCEPTION WHEN OTHERS THEN RETURN jsonb_build_object('all_clear', true …)` would look
--    defensive and would silently convert every internal failure into "no interactions found" —
--    the Phase-4 fail-OPEN bug rebuilt inside the control that exists to prevent it. This is the
--    cheap catalog tripwire; assertion 26 is the behavioural proof by mutation.
SELECT ok(
  pg_get_functiondef('public.api_check_medication_safety(uuid,uuid,text[],text[])'::regprocedure)
    NOT ILIKE '%WHEN OTHERS%',
  '(3) FAIL-CLOSED sentinel: the compute has NO `WHEN OTHERS` handler — errors PROPAGATE (proof at 26)');

SET LOCAL ROLE authenticated;

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) The three finding kinds — as the DOCTOR, who genuinely holds has_patient_access
--     (an in-progress encounter at their own facility). See 27 for why this matters.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"6d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- mode-(i): resolve the drug + the patient from the script row itself.
SELECT set_config('wumi.r1',
  public.api_check_medication_safety('60000000-0000-0000-0000-0000000000a1')::text, true);

-- 4. DRUG–DRUG at the curated tier, with a stable finding_id (H8). simvastatin × clarithromycin is
--    the set's ONLY `contraindicated` row (rhabdomyolysis — the danger limb, D6-41).
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.r1')::jsonb -> 'findings') f
    WHERE f ->> 'kind' = 'ddi' AND f ->> 'tier' = 'contraindicated'
      AND f ->> 'a' = 'Simvastatin' AND f ->> 'b' = 'Clarithromycin'
      AND length(COALESCE(f ->> 'finding_id', '')) > 0),
  1,
  '(4) DDI: simvastatin x clarithromycin fires at its curated tier (contraindicated) with a finding_id');

-- 5. H8 — the ddi finding is traceable to the exact curated row it came from. Looked up LIVE: a
--    `db reset` regenerates these uuids, so hard-coding one would be a fixture that rots (M-020).
SELECT is(
  (SELECT f ->> 'rule_id' FROM jsonb_array_elements(current_setting('wumi.r1')::jsonb -> 'findings') f
    WHERE f ->> 'kind' = 'ddi' AND f ->> 'b' = 'Clarithromycin'),
  (SELECT id::text FROM public.drug_interactions
    WHERE (ingredient_a_rxcui, ingredient_b_rxcui) IN (('36567','21212'), ('21212','36567'))),
  '(5) H8: the ddi finding carries the rule_id of the exact drug_interactions row that produced it');

-- 6. DUPLICATE THERAPY — atorvastatin shares the target's ATC level-4 class (C10AA). Tier
--    `moderate`, which per D6-43 renders but never gates: duplicate therapy is often deliberate.
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.r1')::jsonb -> 'findings') f
    WHERE f ->> 'kind' = 'duplicate' AND f ->> 'b' = 'Atorvastatin'
      AND length(COALESCE(f ->> 'finding_id', '')) > 0),
  1,
  '(6) DUPLICATE: an active med sharing the target ATC level-4 class fires a duplicate finding');

-- 7. GROUPING — highest tier first (D6-45 renders in this order and hoists a contraindicated into a
--    pinned banner, so the order is not cosmetic).
SELECT is(
  (SELECT (current_setting('wumi.r1')::jsonb #>> '{findings,0,tier}')),
  'contraindicated',
  '(7) findings are grouped highest-tier-first (contraindicated leads)');

-- 8. COVERAGE (D6-37) — the union is exactly the 4 visible exposures (clarithromycin, atorvastatin,
--    the free-text product, and the in-course metronidazole); the vaulted + hidden rows are excluded
--    AND counted; the unknowable-window row is counted. The target itself never self-pairs.
--    Compared as a WHOLE OBJECT on purpose: a field added to this contract without a decision behind
--    it turns this red. That is how D6-49's two new fields arrived here — deliberately, not silently.
--    THE CLINICIAN'S BASELINE, unchanged by D6-49: basis 'clinical_access' + allergy_access 'granted'
--    (contrast 24/25 — the pharmacy path reaches the SAME med union by a NARROWER authority and gets
--    NO allergy access at all).
SELECT is(
  current_setting('wumi.r1')::jsonb -> 'coverage',
  jsonb_build_object('active_meds_in_union', 4, 'excluded_vault', 1, 'excluded_hidden', 1,
                     'excluded_unknown_window', 1, 'record_access', 'granted',
                     'record_access_basis', 'clinical_access', 'allergy_access', 'granted'),
  '(8) D6-37 coverage: union=4, vault=1, hidden=1, unknown_window=1, record_access=granted via clinical_access');

-- 9. D6-36/G4 HONESTY — the check states its own structural limit rather than implying completeness.
--    OTC/self-medication is common in Pakistan and there is no patient-asserted med table at all
--    (DF-79); this is what keeps that gap visible instead of silent.
SELECT ok(
  (current_setting('wumi.r1')::jsonb #>> '{honesty,scope}') = 'wumi_prescriptions_only'
  AND (current_setting('wumi.r1')::jsonb #>> '{honesty,note}') ILIKE '%over the counter%'
  AND (current_setting('wumi.r1')::jsonb #>> '{honesty,signed_off}') = 'false',
  '(9) D6-36: the result carries the honesty note (Wumi prescriptions only, unsigned dataset)');

-- ── DRUG–ALLERGY, via the mode-(ii) candidate shape ───────────────────────────────────────────
SELECT set_config('wumi.amox',
  public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000001', ARRAY['723'])::text, true);

-- 10. ALLERGY (direct) — a penicillin allergy vs amoxicillin (J01CA). `contraindicated`: direct
--     re-exposure, and the failure mode is anaphylaxis.
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.amox')::jsonb -> 'findings') f
    WHERE f ->> 'kind' = 'allergy' AND f ->> 'tier' = 'contraindicated'
      AND f ->> 'a' = 'Penicillin' AND f ->> 'b' = 'Amoxicillin'
      AND (f ->> 'cross_reactivity') = 'false'
      AND length(COALESCE(f ->> 'finding_id', '')) > 0),
  1,
  '(10) ALLERGY: a penicillin allergy vs amoxicillin fires contraindicated (direct, not cross-reactivity)');

SELECT set_config('wumi.cefu',
  public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000001', ARRAY['2194'])::text, true);

-- 11. ══ CROSS-REACTIVITY ══ penicillin → cefuroxime (J01DC) via allergen_cross_map's member_atc
--     leg. `major`, NOT contraindicated, and that is a deliberate clinical call: cross-reactivity is
--     partial and side-chain-driven, far rarer than the folklore, so we ask what the reaction was
--     rather than hard-blocking. Tier and flag are both asserted — a regression that flattened this
--     to a hard stop would still "fire".
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.cefu')::jsonb -> 'findings') f
    WHERE f ->> 'kind' = 'allergy' AND f ->> 'tier' = 'major'
      AND f ->> 'a' = 'Penicillin' AND f ->> 'b' = 'Cefuroxime'
      AND (f ->> 'cross_reactivity') = 'true'),
  1,
  '(11) CROSS-REACTIVITY: penicillin -> cefuroxime fires at major with cross_reactivity=true');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) H4 SUBSTITUTION — the DISPENSED product is what reaches the patient.
-- ══════════════════════════════════════════════════════════════════════════════

-- 12. The prescribed drug is paracetamol — inert here (0 interaction rows, 0 allergen rows,
--     verified). The pharmacy substitutes and hands over simvastatin. If the check only ever looked
--     at the PRESCRIBED row it would return a clean all-clear while a contraindicated combination
--     walked out of the shop. It fires on the DISPENSED product.
SELECT set_config('wumi.sub',
  public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000001', ARRAY['161'], ARRAY['36567'])::text, true);
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.sub')::jsonb -> 'findings') f
    WHERE f ->> 'kind' = 'ddi' AND f ->> 'tier' = 'contraindicated' AND f ->> 'a' = 'Simvastatin'),
  1,
  '(12) H4 SUBSTITUTION: a finding fires for the ACTUALLY-DISPENSED product, not just the prescribed one');

-- 13. The H4 control — the SAME call WITHOUT the dispensed set is clean. This is what proves 12
--     measures the substitution and not some pre-existing noise on this patient.
SELECT is(
  (public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000001', ARRAY['161']) ->> 'all_clear'),
  'true',
  '(13) H4 control: the same call WITHOUT the dispensed set is all_clear — 12 measures the substitution');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) THE D6-11/D6-37 EXCLUSION WALLS — each with its discriminating leg.
-- ══════════════════════════════════════════════════════════════════════════════

-- 14. VAULT DENY — the vaulted rosuvastatin (C10AA, same class as the target) produces NO finding
--     and never appears in `checked`.
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.r1')::jsonb -> 'findings') f
    WHERE f ->> 'b' = 'Rosuvastatin'),
  0,
  '(14) VAULT DENY: a vaulted med raises no finding and is absent from the checked union (D6-11)');

-- 15. ══ THE DISCRIMINATOR FOR 14 ══ 14 alone is worth nothing: it passes identically if
--     rosuvastatin simply has no rule against the target. Remove ONLY the vault row and the same
--     probe must now FIND the duplicate. If 15 ever fails, 14 has silently stopped being a test.
-- The un-vaulting itself is the PATIENT's privilege, not the caller's — `authenticated` holds no
-- DELETE on vault_items (correctly), so drop to the test superuser for the mutation only, then go
-- straight back to the doctor's role for the probe. The claims GUC is txn-local and survives
-- RESET ROLE; the ROLE does not, so it is re-taken explicitly.
RESET ROLE;
DELETE FROM public.vault_items WHERE resource_id = '60000000-0000-0000-0000-0000000000f1';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"6d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.unvault',
  public.api_check_medication_safety('60000000-0000-0000-0000-0000000000a1')::text, true);
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.unvault')::jsonb -> 'findings') f
    WHERE f ->> 'kind' = 'duplicate' AND f ->> 'b' = 'Rosuvastatin'),
  1,
  '(15) DISCRIMINATOR for 14: un-vault the row and the duplicate APPEARS — the vault deny is what suppressed it');

-- 16. And un-vaulting moves it from `excluded_vault` INTO the union — the count is real bookkeeping,
--     not a constant.
SELECT is(
  current_setting('wumi.unvault')::jsonb -> 'coverage' -> 'excluded_vault',
  '0'::jsonb,
  '(16) DISCRIMINATOR for 8: excluded_vault drops 1 -> 0 when the vault row is removed');

-- 17. HIDDEN DENY (+ M-030) — the per-item hidden fluconazole (a real `major` against the target)
--     raises nothing and is counted separately from the vault; and the dispensed course whose
--     duration_days is NULL is counted rather than silently dropped. A NULL window is UNKNOWN, not
--     zero — the exact shape that left the entire seeded lipid panel never auto-flagging (M-030).
SELECT ok(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.r1')::jsonb -> 'findings') f
     WHERE f ->> 'b' = 'Fluconazole') = 0
  AND (current_setting('wumi.r1')::jsonb #>> '{coverage,excluded_hidden}') = '1'
  AND (current_setting('wumi.r1')::jsonb #>> '{coverage,excluded_unknown_window}') = '1',
  '(17) HIDDEN DENY: a hidden med raises no finding + is counted; a NULL-duration course is counted (M-030)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) M6 — a CORRECTED allergy must stop firing.
-- ══════════════════════════════════════════════════════════════════════════════

-- 18. The sulfa allergy is REFUTED (tested, and the patient does not have it). Co-trimoxazole
--     (10831) is a direct `contraindicated` member of the sulfa allergen map, so an unfiltered
--     engine hard-stops here — the textbook manufacture of alert fatigue (D6-08).
SELECT is(
  (public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000001', ARRAY['10831']) #>> '{checked,allergies}'),
  '1',
  '(18) M6: a refuted allergy is excluded from the checked set (only the 1 live allergy counts)');

-- 19. ══ THE DISCRIMINATOR FOR 18 ══ Flip that same row refuted → confirmed and the hard stop
--     APPEARS. Without this, 18 passes just as happily on an engine that never checks allergies.
RESET ROLE;
UPDATE public.allergy_intolerances SET verification_status = 'confirmed'
 WHERE id = '6aa00000-0000-0000-0000-000000000002';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"6d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(
     public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000001', ARRAY['10831']) -> 'findings') f
    WHERE f ->> 'kind' = 'allergy' AND f ->> 'tier' = 'contraindicated' AND f ->> 'a' ILIKE '%Sulfonamides%'),
  1,
  '(19) DISCRIMINATOR for 18: confirm the same allergy and it FIRES — 18 measures the M6 filter');
RESET ROLE;
UPDATE public.allergy_intolerances SET verification_status = 'refuted'
 WHERE id = '6aa00000-0000-0000-0000-000000000002';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"6d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) H1 EXPOSURE — "active" is not "currently taking".
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('wumi.warf',
  public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000001', ARRAY['11289'])::text, true);

-- 20. ══ H1 ══ The metronidazole script was FULLY dispensed and flipped to `completed` two days ago
--     on a 7-day course — the patient is still taking it. A union built on status='active' goes
--     blind to the very drug it just handed over. It fires.
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.warf')::jsonb -> 'findings') f
    WHERE f ->> 'kind' = 'ddi' AND f ->> 'tier' = 'major' AND f ->> 'b' = 'Metronidazole'),
  1,
  '(20) H1 EXPOSURE: a COMPLETED script still inside handed_over_at + duration_days STILL fires');

-- 21. ══ THE DISCRIMINATOR FOR 20 ══ Ciprofloxacin is g1's twin — same completed status, same
--     7-day course, an equally real `major` row against warfarin — but handed over 60 days ago, so
--     the course is OVER. It must be SILENT. Together, 20+21 prove the predicate is the WINDOW and
--     not "completed rows are always included", which would resurrect every drug the patient ever
--     finished and bury the pharmacist in noise.
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.warf')::jsonb -> 'findings') f
    WHERE f ->> 'b' = 'Ciprofloxacin'),
  0,
  '(21) DISCRIMINATOR for 20: an identical course handed over 60 days ago is SILENT — the WINDOW is the predicate');

-- ══════════════════════════════════════════════════════════════════════════════
-- (g) M4 UNRESOLVED — "we could not check this" must never equal "this is fine".
-- ══════════════════════════════════════════════════════════════════════════════

-- 22. A free-text brand no dictionary can resolve (the brand catalog is deferred — DF-50) yields an
--     explicit `unresolved` finding AT A GATING TIER, flips fully_resolved false, and is NOT
--     all_clear. Emitting it at `major` is what makes 06-07 hold the CTA for it.
SELECT set_config('wumi.unres',
  public.api_check_medication_safety('60000000-0000-0000-0000-0000000000ea')::text, true);
SELECT ok(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.unres')::jsonb -> 'findings') f
     WHERE f ->> 'kind' = 'unresolved' AND f ->> 'tier' = 'major'
       AND f ->> 'a' = 'Zephrol XR 400 capsule') = 1
  AND (current_setting('wumi.unres')::jsonb #>> '{verification,fully_resolved}') = 'false'
  AND (current_setting('wumi.unres')::jsonb ->> 'all_clear') = 'false'
  AND jsonb_array_length(current_setting('wumi.unres')::jsonb #> '{verification,unresolved}') = 1,
  '(22) M4 UNRESOLVED: an unresolvable product yields a GATING finding + fully_resolved=false, never a silent pass');

-- 23. G5 — the same contract for a product that is properly CODED yet maps to no ingredient
--     (ORS-STD is a salt/glucose mixture; mapping it to an arbitrary RXCUI would be fabricating a
--     mapping, ENGINEERING.md §2). A coded product is not automatically a checked one.
SELECT set_config('wumi.ors',
  public.api_check_medication_safety('60000000-0000-0000-0000-0000000000eb')::text, true);
SELECT ok(
  (current_setting('wumi.ors')::jsonb #>> '{verification,fully_resolved}') = 'false'
  AND (current_setting('wumi.ors')::jsonb ->> 'all_clear') = 'false',
  '(23) G5: a coded formulary product with NO ingredient row (ORS-STD) is unresolved, not all_clear');

-- ══════════════════════════════════════════════════════════════════════════════
-- (h) ══ D6-49 — THE NARROW, PURPOSE-LIMITED PHARMACY READ (…0110). RESOLVES DF-85 ══
--
-- Everything in (b)-(g) ran as the DOCTOR, who holds has_patient_access via an
-- in-progress encounter at their OWN facility. A PHARMACIST matches NO branch of that
-- function — not patient-self, not consent, not the treatment grant (a pharmacy runs no
-- encounters), not open-posture, not break-glass, not proxy. MEASURED 2026-07-17.
--
-- So D6-31 as originally locked made the DISPENSE-time union EMPTY in production: the
-- pharmacist got all_clear on the very script the doctor sees a CONTRAINDICATED
-- interaction on — colliding with D6-46, which keeps the dispense-time check precisely
-- to catch drugs added AFTER prescribing. That was DF-85. **The founder resolved it
-- (D6-49, 2026-07-17): a pharmacy holding an ACCEPTED, active claim may read that
-- patient's ACTIVE PRESCRIPTIONS ONLY, solely for the safety compute — audited, and
-- bounded to the claim.** The old assertion 24 asserted `record_access=denied`
-- precisely so that widening the gate would turn it RED and force this update. It did.
--
-- ⚠ **SCOPE DISCIPLINE IS THE DECISION — so this section is mostly DENIES.** The founder
-- explicitly rejected a blanket widen, which means the valuable assertions here are not
-- "the pharmacist sees the interaction" (24) but the SIX walls proving it went no
-- further (25-31). A read that works is easy; a read that works AND stops exactly where
-- it was told to is the whole deliverable. Each deny has a discriminating leg, per this
-- file's own doctrine — 27 is 24's mutation-grade twin (same actor, same script, only
-- the claim's status changed).
-- ══════════════════════════════════════════════════════════════════════════════
-- RESTORE the vault row that assertion 15 deleted and never put back (MEASURED, not assumed: without
-- this, the pharmacist's union here is 5/excluded_vault 0, because f1's rosuvastatin is no longer
-- vaulted). Section (h) must run against the SAME baseline the doctor's coverage was captured on at
-- (8) — otherwise "the pharmacist sees the same 4-med union as the prescriber" compares two different
-- worlds, and 26's vault wall would be asserted over a vault that is not there (the exact non-
-- exercising-guard shape this file exists to avoid — M-025). Restored HERE, after 23, so assertions
-- 1-23 keep running in precisely the state they always did.
RESET ROLE;
INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
VALUES ('6b000000-0000-0000-0000-000000000001','medication_request','60000000-0000-0000-0000-0000000000f1');
SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.pharm',
  public.api_check_medication_safety('60000000-0000-0000-0000-0000000000a1')::text, true);

-- 24. ══ D6-49 / DF-85 RESOLVED ══ The holding pharmacist now SEES the contraindicated interaction
--     the prescriber sees at (4) — on the SAME script, over the SAME 4-med union (8). This is the
--     dispense-time control the whole phase exists to provide, and until …0110 it returned all_clear.
--     `record_access_basis` names the authority used: the NARROW claim-bounded read, never the
--     clinical one (contrast 8's 'clinical_access'). If this ever reverts to all_clear, the phase's
--     core safety property is void with every other test still green.
SELECT ok(
  (current_setting('wumi.pharm')::jsonb #>> '{coverage,record_access}') = 'granted'
  AND (current_setting('wumi.pharm')::jsonb #>> '{coverage,record_access_basis}') = 'pharmacy_safety_claim'
  AND (current_setting('wumi.pharm')::jsonb #>> '{coverage,active_meds_in_union}') = '4'
  AND (current_setting('wumi.pharm')::jsonb ->> 'all_clear') = 'false'
  AND (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.pharm')::jsonb -> 'findings') f
        WHERE f ->> 'kind' = 'ddi' AND f ->> 'tier' = 'contraindicated'
          AND f ->> 'a' = 'Simvastatin' AND f ->> 'b' = 'Clarithromycin') = 1,
  '(24) D6-49 (resolves DF-85): the HOLDING PHARMACIST now SEES simvastatin x clarithromycin — same union as the prescriber, via basis=pharmacy_safety_claim');

-- 25. ══ D6-50 (resolves DF-86): ALLERGIES ARE NOW READABLE — AND THE MARKER STAYS ══
--     D6-49 said "ACTIVE prescriptions ONLY" twice, so …0110 correctly did NOT widen to allergies
--     (a different table, a different clinical fact — and the consent vocabulary has no 'allergies'
--     category: consents_category_check = labs|prescriptions|encounters|imaging). That left the
--     drug–allergy leg dead at the counter while D6-06 names it one of the three v1 checks, which
--     was MORE dangerous than the pre-D6-49 state, not less — the check had real medication
--     coverage, so `0` read as "no known allergies" rather than "we were not allowed to look".
--     Raised as DF-86 (Rule 4); the founder extended the read (D6-50, …0111).
--     **The old assertion 25 asserted allergy_access='denied' precisely so that widening WOULD turn
--     it RED and force this update. It did — exactly as 24 had, one decision earlier.**
--
--     ⚠ **`allergy_access` IS DELIBERATELY STILL ASSERTED, NOT DELETED.** It now reports 'granted'
--     wherever record_access does, which makes it look redundant — and that is exactly when a marker
--     gets "tidied away". D6-50 is explicit: coverage must stay legible even when COMPLETE, so a
--     future narrowing of the allergy category can never silently masquerade as "no allergies
--     found". Its discriminator is the mutation proof (neuter the allergy leg → this goes RED),
--     so the field measures a real gate rather than a hard-coded constant.
--
--     ⚠ **checked.allergies = 1, NOT 2 — the M6 filter holds ON THE PHARMACY PATH.** P1 carries a
--     CONFIRMED penicillin allergy and a REFUTED sulfa one. D6-50 widened WHO may read, and nothing
--     about WHAT is returned: a corrected allergy must still never hard-stop. That matters MORE now,
--     not less — these alerts finally reach the counter, so a false hard stop would be trained
--     through by the very actor the check exists to protect (D6-08 alert fatigue). Asserted here
--     rather than inherited from 18: a filter is only verified where it actually runs.
SELECT ok(
  (current_setting('wumi.pharm')::jsonb #>> '{coverage,allergy_access}') = 'granted'
  AND (current_setting('wumi.pharm')::jsonb #>> '{checked,allergies}') = '1',
  '(25) D6-50 (resolves DF-86): the HOLDING PHARMACIST reads ACTIVE allergies — allergy_access=granted, and M6 still holds on the pharmacy path (1 live, refuted excluded)');

-- 26. ══ D6-49 SCOPE WALL 2 of 6 — the D6-11 VAULT/HIDDEN WALLS STILL HOLD ON THE PHARMACY PATH ══
--     The narrow read routes through the SAME posture/vault/hidden chokepoints as the clinical one:
--     the vaulted rosuvastatin and the per-item-hidden fluconazole raise nothing for the pharmacist
--     either, and both are still counted. A "narrow" read that quietly bypassed the patient's own
--     vault would be a far worse widening than the one D6-49 authorised. Discriminated by 15: those
--     same rows DO fire once the wall is removed, so this is not passing for want of a rule.
SELECT ok(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.pharm')::jsonb -> 'findings') f
     WHERE f ->> 'b' IN ('Rosuvastatin', 'Fluconazole')) = 0
  AND (current_setting('wumi.pharm')::jsonb #>> '{coverage,excluded_vault}') = '1'
  AND (current_setting('wumi.pharm')::jsonb #>> '{coverage,excluded_hidden}') = '1',
  '(26) D6-49 WALL: the vault + per-item-hidden denies (D6-11) hold on the NARROW pharmacy path too — excluded and counted');

-- 27. ══ D6-49 SCOPE WALL 3 of 6 — THE READ DOES **NOT** SURVIVE A DECLINE ══
--     ══ AND IT IS THE DISCRIMINATOR FOR 24 ══
--     THE TRAP THIS CATCHES: api_decline_medication_request (…0102:208) is a SOFT status flip that
--     LEAVES accepted_by_org SET. So a gate keyed on "accepted_by_org is my org" — the obvious
--     predicate, and the one …0101's detail read legitimately uses — would keep reading this
--     patient's medication list FOREVER after the pharmacy declined the script. `status='active'`
--     in authz.pharmacy_holds_active_claim_for_safety is the ONLY thing that kills it.
--     Same actor, same script, ONE column changed ⇒ granted → denied. That makes 24 a measurement
--     rather than a coincidence: it proves the claim is what grants, and its life is what bounds.
--     ⚠ **RE-PROVEN AGAINST THE WIDENED DOOR (D6-50):** this one wall now guards TWO categories, so
--     the cost of losing it doubled — a declined pharmacy would keep reading BOTH the medication
--     list AND the allergy list forever. Both limbs are asserted dead, and it is the discriminator
--     for 25 and 32 as well as for 24.
RESET ROLE;
UPDATE public.medication_requests SET status = 'cancelled'   -- exactly what a decline does…
 WHERE id = '60000000-0000-0000-0000-0000000000a1';          -- …and note accepted_by_org STAYS SET.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.declined',
  public.api_check_medication_safety('60000000-0000-0000-0000-0000000000a1')::text, true);
SELECT ok(
  (current_setting('wumi.declined')::jsonb #>> '{coverage,record_access}') = 'denied'
  AND (current_setting('wumi.declined')::jsonb #>> '{coverage,record_access_basis}') = 'none'
  AND (current_setting('wumi.declined')::jsonb #>> '{coverage,active_meds_in_union}') = '0'
  AND (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.declined')::jsonb -> 'findings') f
        WHERE f ->> 'kind' = 'ddi') = 0
  -- D6-50: the ALLERGY leg dies with the same claim. A decline that killed the meds read but left
  -- allergies readable would be a silent half-revocation of a PDPB boundary.
  AND (current_setting('wumi.declined')::jsonb #>> '{coverage,allergy_access}') = 'denied'
  AND (current_setting('wumi.declined')::jsonb #>> '{checked,allergies}') = '0',
  '(27) D6-49/D6-50 DENY + DISCRIMINATOR for 24/25: DECLINE the claim (status->cancelled, accepted_by_org still set!) and BOTH the med AND allergy reads DIE');
RESET ROLE;
UPDATE public.medication_requests SET status = 'active'
 WHERE id = '60000000-0000-0000-0000-0000000000a1';
SET LOCAL ROLE authenticated;

-- 28. ══ D6-49 SCOPE WALL 4 of 6 — BOUNDED TO THE CLAIM: the mode-(ii) bypass is CLOSED ══
--     The holding pharmacist tries the prescribe-time candidate shape, naming the patient DIRECTLY
--     instead of the script. If this were permitted, the narrow read would float free of the claim
--     that justifies it: a pharmacy could read any patient's med list by naming a patient_id, and
--     "bounded to the claim" would be decoration. Mode (ii) stays has_patient_access-only, so this
--     RAISEs even for the pharmacy that legitimately holds a1 (compare 24, which succeeds).
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000001', ARRAY['36567'])$$,
  'P0001',
  'not_authorized',
  '(28) D6-49 DENY: the HOLDING pharmacist cannot use the mode-(ii) patient-named call — the read is bounded to the CLAIM, not to the patient');

-- 29. ══ D6-49 SCOPE WALL 5 of 6 — A PHARMACY WITH NO CLAIM ON THIS PATIENT READS NOTHING ══
--     Pharmacist B is an active, legitimate pharmacist at a real pharmacy — he simply does not hold
--     THIS script. He cannot even RUN the check on it. This is what separates "a pharmacy may read"
--     (the blanket widen the founder rejected) from "the pharmacy HOLDING this script may read"
--     (D6-49). It also covers the cross-patient case: the only thing that ever binds the read is the
--     claim, and he has none.
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_check_medication_safety('60000000-0000-0000-0000-0000000000a1')$$,
  'P0001',
  'not_authorized',
  '(29) D6-49 DENY: a pharmacist at a DIFFERENT pharmacy holding NO claim on this script cannot run the check at all');

-- 30. ══ D6-49 SCOPE WALL 6 of 6 — PRE-CLAIM STAYS DENIED (D6-39 / review finding C2 STANDS) ══
--     Un-accept the script (accepted_by_org → NULL) and even Pharmacy A — the pharmacy that
--     targeted it and can SEE it as claimable — is refused. D6-49 says the read "does not apply
--     pre-claim", and C2 is the reason: pre-claim a pharmacy must not learn the drug name at all.
--     The claim, not the targeting, is the key.
RESET ROLE;
UPDATE public.medication_requests SET accepted_by = NULL, accepted_by_org = NULL
 WHERE id = '60000000-0000-0000-0000-0000000000a1';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_check_medication_safety('60000000-0000-0000-0000-0000000000a1')$$,
  'P0001',
  'not_authorized',
  '(30) D6-49 DENY: PRE-CLAIM (accepted_by_org NULL) the targeted pharmacy is refused — D6-39/C2 stands, the claim is the key');
RESET ROLE;
UPDATE public.medication_requests
   SET accepted_by = '6a000000-0000-0000-0000-000000000001', accepted_by_org = '6f000000-0000-0000-0000-000000000001'
 WHERE id = '60000000-0000-0000-0000-0000000000a1';

-- 31. ══ THE ANTI-BLANKET-WIDEN ASSERTION — THE WIDER RECORD IS UNREACHABLE ══
--     This is the one that proves the DESIGN, not just the behaviour. authz.has_patient_access is
--     routed through by 13 functions + 25 RLS policies (live-catalog count, …0110's header) —
--     api_get_patient_record, api_get_clinician_summary, api_get_care_thread, the report-file
--     signed-URL path and storage.objects policies, and the medication_requests / observations /
--     diagnostic_reports / encounters WRITE policies. A sixth branch there would have handed a
--     claim-holding pharmacy ALL of it, which is the blanket widen D6-49 rejects in its own words —
--     and it would have removed one of the THREE walls the 06-04 M-003 audit found protecting
--     medication_requests from pharmacy DML. So D6-49 was implemented as a SEPARATE purpose-limited
--     helper, and THIS asserts the difference is real: after …0110 the pharmacist STILL matches no
--     branch of has_patient_access, for prescriptions or for anything else.
--     Read as superuser with the pharmacist's claims: `authenticated` has no USAGE on schema authz
--     (that GRANT exists only for supabase_auth_admin — M-013), which is exactly why every authz
--     helper is reachable only from inside a DEFINER function.
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
--     Every category in the live vocabulary is enumerated, not a sample: consents_category_check =
--     labs|prescriptions|encounters|imaging (verified live), plus NULL = the whole-record probe. A
--     3-of-4 sample would leave the untested category as the exact hole a future branch slips
--     through — and "every category" is a claim a sample cannot support (M-038: a probe's scope must
--     match the claim's scope).
SELECT ok(
  (SELECT authz.has_patient_access('6b000000-0000-0000-0000-000000000001', 'prescriptions')) = false
  AND (SELECT authz.has_patient_access('6b000000-0000-0000-0000-000000000001', 'labs')) = false
  AND (SELECT authz.has_patient_access('6b000000-0000-0000-0000-000000000001', 'encounters')) = false
  AND (SELECT authz.has_patient_access('6b000000-0000-0000-0000-000000000001', 'imaging')) = false
  AND (SELECT authz.has_patient_access('6b000000-0000-0000-0000-000000000001', NULL)) = false,
  '(31) NOT A BLANKET WIDEN: the claim-holding pharmacist STILL fails has_patient_access on ALL FOUR categories + whole-record — the wider record (13 fns + 25 policies) is untouched');

-- 32. ══ D6-50's WHOLE POINT — THE DRUG–ALLERGY CHECK FIRES AT THE COUNTER ══
--     Everything above proves the pharmacy read is bounded. THIS proves it is worth having.
--     P3 is a WALK-IN with NO encounter, so no clinician holds has_patient_access to her: the D6-50
--     narrow claim is the ONLY authority in the system that can read her. Pharmacy A holds an
--     accepted, active cefuroxime script; P3 has a CONFIRMED penicillin allergy.
--     **Pre-D6-50 this was structurally impossible** — v_allergies was always '[]' for a pharmacy, so
--     the drug–allergy loop was DEAD CODE for the one actor who physically hands the drug over,
--     while D6-06 lists drug–allergy as one of the three v1 checks. That is the gap D6-50 closes,
--     and this assertion is what makes closing it non-reversible.
--     The CROSS-REACTIVITY limb is chosen deliberately over the direct one: it needs the allergy
--     list AND …0103's ATC class expansion (allergen_cross_map.member_atc → J01DC), so it cannot
--     pass by accident. Tier `major` + cross_reactivity=true are BOTH asserted — a regression that
--     flattened this to a hard stop would still "fire", and a hard stop here is wrong on the merits:
--     penicillin/cephalosporin cross-reactivity is partial and side-chain-driven, so the check asks
--     what the reaction was rather than blocking (D6-08 alert fatigue).
--     checked.allergies=1 (not 2) re-proves M6 on this patient too: her refuted sulfa stays silent.
-- Re-take `authenticated`: 31 dropped to the test superuser to reach schema authz (M-013), and this
-- must exercise the REAL client role, not the superuser — a DEFINER function called as superuser can
-- hide a grant/RLS problem that a real caller would hit.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.walkin',
  public.api_check_medication_safety('60000000-0000-0000-0000-0000000000a3')::text, true);
SELECT ok(
  (SELECT count(*)::int FROM jsonb_array_elements(current_setting('wumi.walkin')::jsonb -> 'findings') f
     WHERE f ->> 'kind' = 'allergy' AND f ->> 'tier' = 'major'
       AND f ->> 'a' = 'Penicillin' AND f ->> 'b' = 'Cefuroxime'
       AND (f ->> 'cross_reactivity') = 'true') = 1
  AND (current_setting('wumi.walkin')::jsonb ->> 'all_clear') = 'false'
  AND (current_setting('wumi.walkin')::jsonb #>> '{coverage,record_access_basis}') = 'pharmacy_safety_claim'
  AND (current_setting('wumi.walkin')::jsonb #>> '{checked,allergies}') = '1',
  '(32) D6-50 AT THE COUNTER: penicillin -> cefuroxime cross-reactivity FIRES for the holding pharmacist on a walk-in no clinician can even read');

-- ══════════════════════════════════════════════════════════════════════════════
-- (i) The clean patient — the all-clear shape + M9 shape (ii).
--     (M9 shape (i) is already invoked live at 4/8/14/23; 2 guards the overload.)
-- ══════════════════════════════════════════════════════════════════════════════
-- Back to `authenticated` — 31 dropped to the test superuser to reach schema authz (M-013). The
-- claims GUC is txn-local and survives RESET ROLE; the ROLE does not, so it is re-taken explicitly.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"6d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 33. ALL-CLEAR — paracetamol against P2, who has no allergies and nothing else resolvable.
--     all_clear=true arrives ONLY with the checked counts and a coverage block beside it:
--     `all_clear` says "we found nothing AND resolved everything", never "this is safe".
SELECT set_config('wumi.clean',
  public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000002', ARRAY['161'])::text, true);
SELECT ok(
  (current_setting('wumi.clean')::jsonb ->> 'all_clear') = 'true'
  AND jsonb_array_length(current_setting('wumi.clean')::jsonb -> 'findings') = 0
  AND (current_setting('wumi.clean')::jsonb #>> '{checked,allergies}') = '0'
  AND (current_setting('wumi.clean')::jsonb #>> '{coverage,record_access}') = 'granted'
  AND (current_setting('wumi.clean')::jsonb ->> 'result_digest') IS NOT NULL,
  '(33) M9 shape (ii) + ALL-CLEAR: the candidate shape resolves and returns all_clear with checked + coverage');

-- ══════════════════════════════════════════════════════════════════════════════
-- (j) AUDIT-02 — the cross-actor read is on the record.
--     Read as the test superuser: `authenticated` has no USAGE on schema authz (that
--     GRANT exists only for supabase_auth_admin), which is exactly why every authz
--     helper is reachable only from inside a DEFINER function (M-013).
-- ══════════════════════════════════════════════════════════════════════════════
RESET ROLE;

-- 34. Exactly ONE READ row per call. P2's lane is used because its call count is known EXACTLY:
--     23 (the ORS script) + 33 (the clean candidate call) = 2 calls ⇒ 2 rows. A regression that
--     fanned one open into N READ rows, or skipped the row entirely, turns this red.
SELECT is(
  (SELECT count(*)::int FROM authz.audit_log
     WHERE table_name = 'patients' AND row_pk = '6b000000-0000-0000-0000-000000000002'
       AND action = 'READ' AND new_data ->> 'op' = 'medication_safety_check'),
  2,
  '(34) AUDIT-02: every safety check writes exactly ONE audit READ row (2 calls against P2 = 2 rows)');

-- 35. ══ D6-49's "AUDITED" IS A CAPABILITY, NOT A CLAIM ══
--     "Audited" only means something if a compliance reviewer can actually FIND every narrow
--     pharmacy read and tell it apart from an ordinary consented clinician read — otherwise the
--     audit row records that *a* read happened while silently losing WHICH authority permitted it,
--     and the PDPB boundary becomes unauditable. `record_access_basis` is what makes the D6-49
--     population retrievable with a single predicate. Asserted on the actor: the pharmacist's read
--     of P1 at 24 is on the record as 'pharmacy_safety_claim', while the doctor's reads of the same
--     patient are 'clinical_access' — the discriminator, proving the column tracks the real gate
--     rather than being stamped with a constant.
SELECT ok(
  (SELECT count(*)::int FROM authz.audit_log
     WHERE table_name = 'patients' AND row_pk = '6b000000-0000-0000-0000-000000000001'
       AND action = 'READ' AND new_data ->> 'op' = 'medication_safety_check'
       AND new_data ->> 'record_access_basis' = 'pharmacy_safety_claim'
       AND actor_uid = '6a000000-0000-0000-0000-000000000001') >= 1
  AND (SELECT count(*)::int FROM authz.audit_log
         WHERE row_pk = '6b000000-0000-0000-0000-000000000001'
           AND new_data ->> 'op' = 'medication_safety_check'
           AND new_data ->> 'record_access_basis' = 'pharmacy_safety_claim'
           AND actor_uid = '6d000000-0000-0000-0000-000000000001') = 0,
  '(35) D6-49 AUDITED: every narrow pharmacy read is retrievable by record_access_basis=pharmacy_safety_claim, and the doctor''s reads are NOT labelled with it');

-- ══════════════════════════════════════════════════════════════════════════════
-- (k) ══ THE FAIL-CLOSED CONTRACT — PROVEN BY MUTATION, NOT ASSERTED ══
--
-- 26 and below are the only reason …0105 CAN fail closed. Assertion 3 greps for the
-- absence of a `WHEN OTHERS` handler, but a grep cannot prove BEHAVIOUR — so break
-- the compute for real and watch it go RED. Rename the reference table out from under
-- a live call: the function MUST error. If a future edit wraps the body in a
-- swallow-and-return-all_clear, this is the assertion that catches it, because every
-- other test in this file would still pass — the check would simply report "no
-- interactions found" over a check that never ran.
-- Kept LAST because the rename is destructive; ROLLBACK undoes it.
-- ══════════════════════════════════════════════════════════════════════════════
RESET ROLE;

-- 36. First prove the call is GREEN with the reference layer intact — otherwise 37 could pass for
--      the wrong reason (a call that was already broken raises too, and would tell us nothing).
SELECT is(
  (public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000001', ARRAY['36567']) #>> '{findings,0,tier}'),
  'contraindicated',
  '(36) anti-vacuity for 37: with the reference layer intact the SAME call returns a contraindicated finding');

ALTER TABLE public.drug_interactions RENAME TO drug_interactions_mutated;

-- 37. ══ THE PROOF ══ With drug_interactions gone the check CANNOT run. It RAISES (42P01). It does
--     NOT return all_clear. This is the deliberate inverse of the Phase-4 fail-OPEN bug (e02d71f):
--     when we cannot check, we say so, and the caller blocks the dispense.
--     (4-arg throws_ok with a NULL errmsg: assert the SQLSTATE only. The 3-arg form would read the
--     description as the expected MESSAGE and fail on Postgres's own wording.)
SELECT throws_ok(
  $$SELECT public.api_check_medication_safety(NULL, '6b000000-0000-0000-0000-000000000001', ARRAY['36567'])$$,
  '42P01',
  NULL,
  '(37) FAIL-CLOSED PROOF (mutation): break the reference layer and the check ERRORS — it never swallows to all_clear');

SELECT * FROM finish();

ROLLBACK;
