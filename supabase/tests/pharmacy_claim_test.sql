-- ════════════════════════════════════════════════════════════════════════════
-- Phase-6 Pharmacy Vertical — PHARMACY CLAIM + PRESCRIPTION-DETAIL gate (RX-03,
-- D6-28/D6-29, review M7/M8) · GREENED 06-04 (was the Plan-06-01 skip stub).
--
-- Three things prove out here (all Plan 06-04):
--   • PRESCRIPTION-DETAIL OPEN (…0101) — api_get_pharmacy_prescription_detail has THREE
--       branches and which one a caller lands on IS the D6-28/D6-29 privacy property:
--       (ii) the ACCEPTED-HOLDING pharmacy gets the full drug + structured dosage +
--       decrypted instructions + age/sex, writing exactly ONE audit READ row; (i) a
--       SEE/CLAIMABLE-but-NOT-accepted caller gets the MASKED pre-claim projection
--       (claimable:true, App-ID, coarse category) with NO drug field and NO audit row —
--       this is BOTH the cold-start/deep-link insurance AND the C1 pre-accept-decrypt
--       DENY; (iii) a caller with no relationship → not_authorized.
--   • ATOMIC CLAIM (…0102) — the winner stamps its OWN pharmacy; a second accept RETURNs
--       {claimed:false, already_accepted} and never RAISEs (the …0042 Rule-1 lesson); a
--       non-pharmacy caller → not_a_pharmacy_member.
--   • DECLINE / HOLD (…0102) — soft flips (row persists, never DELETE) + exactly ONE
--       prescriber notification via encounters.recorded_by; and M7: the decline reason
--       lands ENCRYPTED in the DEDICATED decline_reason_cipher while the PRESCRIBER's own
--       note_cipher is left byte-for-byte intact.
--
-- ══ ⚠ WHERE THE M8 TWO-SESSION RACE LIVES — READ THIS BEFORE "FIXING" IT ═══════════════
-- Review finding M8 is right that two SEQUENTIAL accepts in one session prove IDEMPOTENCY,
-- not LOCKING: a read-then-update regression still returns already_accepted sequentially
-- while two real sessions both claim. Assertion 14 below is therefore explicitly NOT the
-- proof of atomicity — it is the idempotency case only.
--
-- The genuine race CANNOT run in this file, and that is a measured fact, not an excuse:
--   • pgTAP files are BEGIN/ROLLBACK-wrapped, so a second session cannot see these fixtures.
--   • dblink — the escape hatch 06-04's plan suggests — is unavailable to the role that runs
--     the suite: `supabase test db` connects as current_user=postgres / is_superuser=off;
--     postgres cannot SET ROLE supabase_admin; dblink_connect() fails its security check
--     under the stack's trust auth ("password … required" — it tests whether a password was
--     USED, not offered); and dblink_connect_u() is permission-denied because the dblink
--     functions are owned by supabase_admin.
-- The race therefore runs as two real client connections in
--     supabase/tests/race/pharmacy_claim_race.sh
-- which asserts session B is genuinely Lock-waiting on A's uncommitted row lock and that
-- exactly one winner emerges. It is MUTATION-PROVEN: under the read-then-update regression
-- it reports 2 winners and exits 1. Assertion 4 here is a cheap structural sentinel for the
-- same regression so the default suite is not blind to it — but the harness is the proof.
--
-- Analog: lab_claim_test.sql (the whole file — fixed-UUID cohort, the accepted/unclaimed/
-- other-holder lanes, the pre-accept DENY, the winner/loser pair, the I-19 encrypted-reason
-- round-trip). Fixed-UUID cohort: 6a…01 pharmacist A @ pharmacy 6f…01 · 6a…02 pharmacist B
-- @ pharmacy 6f…02 · 6d…01 prescribing DOCTOR @ clinic 6f…09 (also the non-pharmacy
-- authority-DENY caller) · patient 6b…01 (user 6c…01).
--   Scripts — a1 accepted-by-A (detail ALLOW) · c1 unclaimed global (masked pre-claim DENY +
--   the claim target) · b1 accepted-by-B (no-relationship DENY) · t1 unclaimed but TARGETED
--   to B only (the untargeted DENY) · d1 accepted-by-A (decline target, carries a real
--   prescriber note_cipher for M7) · e1 accepted-by-A (hold target).
-- The fixture drug is deliberately condition-revealing (Efavirenz ⇒ HIV): that PHI is exactly
-- what a pre-claim leak would disclose to a broad pre-consent pharmacy audience (D6-28).
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

-- Counted, not remembered: `grep -cE "^SELECT (is|ok|throws_ok)(" ` = 25.
SELECT plan(25);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained). A bare auth.users insert fires the signup trigger →
-- an ACTIVE user_coarse_roles row, so is_active() is true for every fixture user.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','6a000000-0000-0000-0000-000000000001','authenticated','authenticated','rxclaim_pharm_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','6a000000-0000-0000-0000-000000000002','authenticated','authenticated','rxclaim_pharm_b@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','6d000000-0000-0000-0000-000000000001','authenticated','authenticated','rxclaim_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','6c000000-0000-0000-0000-000000000001','authenticated','authenticated','rxclaim_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('6f000000-0000-0000-0000-000000000001','Rx Claim Test — Pharmacy A','pharmacy'),
  ('6f000000-0000-0000-0000-000000000002','Rx Claim Test — Pharmacy B','pharmacy'),
  ('6f000000-0000-0000-0000-000000000009','Rx Claim Test — Prescribing Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('6a000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000001','pharmacist'),
  ('6a000000-0000-0000-0000-000000000002','6f000000-0000-0000-0000-000000000002','pharmacist'),
  ('6d000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','doctor');   -- NOT a pharmacy member

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('6b000000-0000-0000-0000-000000000001','6c000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Rx', 'Patient', 'female', '1990-02-15');

-- The prescriber's encounter (recorded_by resolves the notification recipient in (d)/(e)).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('6e000000-0000-0000-0000-000000000001','6b000000-0000-0000-0000-000000000001',
        '6f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),
        '6d000000-0000-0000-0000-000000000001');

-- Scripts (superuser → RLS-bypassed). medication_code_* left NULL-coded with a free-text display (the
-- …0034 composite-code FK is MATCH SIMPLE, so a NULL system/code skips it) — the DISPLAY is what D6-28
-- masks, and it is what assertions 5/8 turn on. Instructions encrypted so the ACCEPTED-branch decrypt
-- returns real plaintext. accepted_by* set explicitly to place each script in the right lane.
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent, medication_code_display,
   dose_quantity, dose_unit, route, frequency, duration_days, dispense_quantity, refills_allowed,
   dosage_instruction_narrative_cipher, note_cipher,
   visibility_scope, priority, accepted_by, accepted_by_org, authored_on)
VALUES
  -- a1 ACCEPTED by Pharmacy A — the detail-open ALLOW (full drug + dosage + instructions + age/sex).
  ('60000000-0000-0000-0000-0000000000a1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order','Efavirenz 600mg tablet',
   600,'mg','oral','ON',30,30,2, authz.encrypt_phi('Take one tablet at night on an empty stomach.'), NULL,
   'global','routine','6a000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000001', now() - interval '5 hours'),
  -- c1 UNCLAIMED global — Pharmacy A can SEE/claim it but has NOT accepted → the MASKED pre-claim
  --    branch (the C1 DENY); also the atomic-claim target in (c).
  ('60000000-0000-0000-0000-0000000000c1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order','Olanzapine 10mg tablet',
   10,'mg','oral','ON',28,28,1, authz.encrypt_phi('Take one tablet at bedtime.'), NULL,
   'global','routine', NULL, NULL, now() - interval '4 hours'),
  -- b1 ACCEPTED by Pharmacy B — Pharmacy A has NO relationship → detail-open DENY.
  ('60000000-0000-0000-0000-0000000000b1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order','Tamoxifen 20mg tablet',
   20,'mg','oral','OD',90,90,3, authz.encrypt_phi('Take one tablet daily.'), NULL,
   'global','routine','6a000000-0000-0000-0000-000000000002','6f000000-0000-0000-0000-000000000002', now() - interval '3 hours'),
  -- t1 UNCLAIMED but TARGETED to Pharmacy B only — A can NEITHER see NOR has accepted → DENY.
  ('60000000-0000-0000-0000-0000000000f1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order','Lithium 300mg tablet',
   300,'mg','oral','BD',30,60,0, authz.encrypt_phi('Take one tablet twice daily.'), NULL,
   'targeted','routine', NULL, NULL, now() - interval '2 hours'),
  -- d1 ACCEPTED by A — the decline target. note_cipher carries the PRESCRIBER's OWN clinical note:
  --    M7 asserts a decline leaves it byte-for-byte intact (assertion 19).
  ('60000000-0000-0000-0000-0000000000d1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order','Warfarin 5mg tablet',
   5,'mg','oral','OD',30,30,1, authz.encrypt_phi('Take one tablet daily.'),
   authz.encrypt_phi('No substitution; take with food'),
   'global','routine','6a000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000001', now() - interval '1 hour'),
  -- e1 ACCEPTED by A — the hold target.
  ('60000000-0000-0000-0000-0000000000e1','6b000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000009','6e000000-0000-0000-0000-000000000001','active','order','Amoxicillin 500mg capsule',
   500,'mg','oral','TDS',7,21,0, authz.encrypt_phi('Take one capsule three times a day.'), NULL,
   'global','routine','6a000000-0000-0000-0000-000000000001','6f000000-0000-0000-0000-000000000001', now() - interval '30 minutes');

-- t1 is addressed to Pharmacy B ONLY (so Pharmacy A is neither a target nor the holder).
INSERT INTO public.medication_request_targets (medication_request_id, target_type, target_id)
VALUES ('60000000-0000-0000-0000-0000000000f1','pharmacy','6f000000-0000-0000-0000-000000000002');

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) Contract — the two RPCs + the two structural sentinels.
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. api_get_pharmacy_prescription_detail(uuid) exists and is SECURITY DEFINER (the audited reveal).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_get_pharmacy_prescription_detail'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(1) public.api_get_pharmacy_prescription_detail(uuid) exists and is SECURITY DEFINER');

-- 2. api_accept_medication_request(uuid,uuid) exists and is SECURITY DEFINER (the atomic claim).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_accept_medication_request'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(2) public.api_accept_medication_request(uuid,uuid) exists and is SECURITY DEFINER');

-- 3. C1 sentinel — the detail read's reveal gate references accepted_by_org.
--    ⚠ The labs analog (lab_claim_test assertion 2) ALSO asserts the body does NOT mention its
--    sees-helper. That half does NOT port: this function's MASKED pre-claim branch legitimately calls
--    authz.pharmacy_sees_medication_request to distinguish "claimable" from "not_authorized", so a
--    NOT-ILIKE assertion could never pass however correct the code is. A token grep cannot tell WHICH
--    branch a helper gates — so the real C1 proof is BEHAVIOURAL, at assertion 8.
SELECT ok(
  pg_get_functiondef('public.api_get_pharmacy_prescription_detail(uuid)'::regprocedure)
    ILIKE '%accepted_by_org%',
  '(3) api_get_pharmacy_prescription_detail gates its reveal on accepted_by_org (C1; behaviour proven at 8)');

-- 4. M8 sentinel — the claim's guard lives INSIDE the UPDATE, not in a preceding lock-free SELECT.
--    Cheap catalog check so the default suite is not blind to the read-then-update regression; the
--    actual proof is the two-session race in supabase/tests/race/pharmacy_claim_race.sh (see header).
SELECT ok(
  pg_get_functiondef('public.api_accept_medication_request(uuid,uuid)'::regprocedure)
    ILIKE '%accepted_by IS NULL%',
  '(4) M8 sentinel: the atomic claim keeps `accepted_by IS NULL` in its UPDATE (race proof: tests/race/)');

SET LOCAL ROLE authenticated;

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) PRESCRIPTION-DETAIL OPEN (…0101) — the three branches (C1/D6-28/D6-29).
-- ══════════════════════════════════════════════════════════════════════════════

-- ── As Pharmacy A's pharmacist (6a…01) — opens the script IT accepted exactly ONCE. ──
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.det',
  public.api_get_pharmacy_prescription_detail('60000000-0000-0000-0000-0000000000a1')::text, true);

-- 5. ALLOW (accepted) — the FULL drug identity is revealed post-claim (D6-29 un-masking).
SELECT is(
  (current_setting('wumi.det')::jsonb ->> 'medication_code_display'),
  'Efavirenz 600mg tablet',
  '(5) ALLOW: the ACCEPTED script reveals the full drug name to its holding pharmacy (D6-29)');

-- 6. ALLOW (accepted) — the structured dosage (PLAIN, …0062) + the DECRYPTED instructions narrative.
SELECT ok(
  (current_setting('wumi.det')::jsonb ->> 'instructions') = 'Take one tablet at night on an empty stomach.'
  AND (current_setting('wumi.det')::jsonb ->> 'dose_quantity') = '600'
  AND (current_setting('wumi.det')::jsonb ->> 'dose_unit') = 'mg'
  AND (current_setting('wumi.det')::jsonb ->> 'frequency') = 'ON'
  AND (current_setting('wumi.det')::jsonb ->> 'dispense_quantity') = '30'
  AND (current_setting('wumi.det')::jsonb ->> 'refills_allowed') = '2',
  '(6) ALLOW: the accepted script reveals the structured dosage + the DECRYPTED instructions narrative');

-- 7. ALLOW (accepted) — minimal demographics: age computed + sex present.
SELECT ok(
  (current_setting('wumi.det')::jsonb ->> 'patient_age') IS NOT NULL
  AND (current_setting('wumi.det')::jsonb ->> 'patient_sex') = 'female'
  AND (current_setting('wumi.det')::jsonb ->> 'patient_app_id') LIKE 'WMH-%',
  '(7) ALLOW: the accepted script reveals patient age + sex + the opaque App-ID');

-- ── THE C1 DENY / the masked pre-claim branch ──────────────────────────────────────────────────
SELECT set_config('wumi.pre',
  public.api_get_pharmacy_prescription_detail('60000000-0000-0000-0000-0000000000c1')::text, true);

-- 8. C1 DENY + cold-start insurance — Pharmacy A can SEE/claim c1 but has NOT accepted it. It gets the
--    MASKED projection: claimable:true + App-ID + coarse category, and the drug/dosage/instruction keys
--    are ABSENT (not merely null). This is THE D6-28 property: asserting key ABSENCE means a regression
--    that starts projecting the drug pre-claim turns this RED rather than passing on a null.
SELECT ok(
  (current_setting('wumi.pre')::jsonb ->> 'claimable') = 'true'
  AND (current_setting('wumi.pre')::jsonb ->> 'accepted') = 'false'
  AND (current_setting('wumi.pre')::jsonb ->> 'pharmacy_display_category') = 'Medication'
  AND (current_setting('wumi.pre')::jsonb ->> 'patient_app_id') LIKE 'WMH-%'
  AND NOT (current_setting('wumi.pre')::jsonb ? 'medication_code_display')
  AND NOT (current_setting('wumi.pre')::jsonb ? 'medication_code_code')
  AND NOT (current_setting('wumi.pre')::jsonb ? 'instructions')
  AND NOT (current_setting('wumi.pre')::jsonb ? 'dose_quantity'),
  '(8) C1 DENY: a SEE/claimable-but-NOT-accepted caller gets the MASKED pre-claim card — claimable:true, NO drug/dosage/instructions key (D6-28)');

-- 9. DENY (no relationship) — Pharmacy A opens a script accepted by Pharmacy B → not_authorized.
SELECT throws_ok(
  $$SELECT public.api_get_pharmacy_prescription_detail('60000000-0000-0000-0000-0000000000b1')$$,
  'P0001', 'not_authorized',
  '(9) DENY: a pharmacy with NO relationship (script accepted by another pharmacy) is refused');

-- 10. DENY (untargeted) — t1 is unclaimed but addressed to Pharmacy B only → A neither sees nor holds it.
SELECT throws_ok(
  $$SELECT public.api_get_pharmacy_prescription_detail('60000000-0000-0000-0000-0000000000f1')$$,
  'P0001', 'not_authorized',
  '(10) DENY: an UNCLAIMED script targeted to another pharmacy is not even claimable here → not_authorized');

RESET ROLE;

-- 11. AUDIT-02 — the ONE successful accepted-branch open wrote EXACTLY ONE READ row. The masked
--     pre-claim open wrote NONE (it reveals nothing the inbox has not already shown), and both DENY
--     opens raised before any audit INSERT.
SELECT is(
  (SELECT count(*)::int FROM authz.audit_log
     WHERE table_name = 'patients' AND row_pk = '6b000000-0000-0000-0000-000000000001'
       AND action = 'READ' AND new_data ->> 'op' = 'pharmacy_prescription_detail'),
  1,
  '(11) the accepted-branch open wrote EXACTLY ONE audit READ row (masked + DENY opens wrote none)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) ATOMIC CLAIM (…0102) — first-writer-wins; the loser RETURNs a status, never RAISEs.
--     ⚠ The CONCURRENCY property is proven by tests/race/pharmacy_claim_race.sh (M8 — see header).
--       14 below is the SEQUENTIAL idempotency case only, and is not evidence of locking.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 12. ALLOW (winner) — the first pharmacy to accept an unclaimed global script → claimed:true.
SELECT is(
  (public.api_accept_medication_request('60000000-0000-0000-0000-0000000000c1', NULL) ->> 'claimed'),
  'true',
  '(12) ALLOW (claim winner): the first pharmacy to accept an unclaimed script → claimed:true');

RESET ROLE;

-- 13. The winning claim stamped accepted_by_org = the caller's OWN pharmacy (never a client-supplied org).
--     ⚠ This MUST read as the test superuser, not as the pharmacist. medication_requests deliberately has
--     NO pharmacy SELECT branch (D6-39 / review C2 — the drug name would leak pre-claim via one direct
--     PostgREST call, since RLS is row-level and …0034:103 grants SELECT table-wide), so a pharmacist
--     reading the base table gets 0 ROWS and this subquery would return NULL — a VACUOUS failure that
--     says nothing about the claim. The labs analog reads this as its lab tech only because
--     service_requests DOES carry a lab SELECT branch; that half of the clone does not port.
SELECT is(
  (SELECT accepted_by_org FROM public.medication_requests WHERE id = '60000000-0000-0000-0000-0000000000c1'),
  '6f000000-0000-0000-0000-000000000001'::uuid,
  '(13) the winning claim stamped accepted_by_org = the caller''s own pharmacy facility');

-- ── As Pharmacy B's pharmacist (6a…02) — a second accept of the SAME script. ──
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 14. IDEMPOTENCY (not locking — M8) — a second accept RETURNs {claimed:false, already_accepted} and
--     does NOT RAISE (the …0042 lesson: a RAISE rolls back the audit rows the loser path needs). If it
--     raised, this assertion would ERROR — so a passing `is` proves the RETURN-not-RAISE contract.
SELECT is(
  public.api_accept_medication_request('60000000-0000-0000-0000-0000000000c1', NULL),
  jsonb_build_object('claimed', false, 'reason', 'already_accepted'),
  '(14) IDEMPOTENT: a second accept → {claimed:false, already_accepted}, never RAISE (concurrency: tests/race/)');

-- ── As the prescribing DOCTOR (6d…01 — NOT a pharmacy member) — the authority DENY. ──
SELECT set_config('request.jwt.claims',
  '{"sub":"6d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 15. DENY (authority) — a non-pharmacy caller cannot claim → not_a_pharmacy_member.
SELECT throws_ok(
  $$SELECT public.api_accept_medication_request('60000000-0000-0000-0000-0000000000f1', NULL)$$,
  'P0001', 'not_a_pharmacy_member',
  '(15) DENY: a non-pharmacy caller cannot accept a script → not_a_pharmacy_member');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) DECLINE (…0102) — the HOLDING pharmacy only; required reason; status→cancelled
--     (row persists) + notify; and M7 — the prescriber's note is NOT collateral damage.
-- ══════════════════════════════════════════════════════════════════════════════

-- ── As Pharmacy B (6a…02) — does NOT hold d1 (held by A) → decline DENY. ──
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 16. DENY — a pharmacy NOT holding the script cannot decline it (a valid-length reason is supplied so
--     it is the authority check, not the reason guard, that fires).
SELECT throws_ok(
  $$SELECT public.api_decline_medication_request('60000000-0000-0000-0000-0000000000d1', 'Out of stock at this branch today')$$,
  'P0001', 'not_authorized',
  '(16) DENY: a pharmacy NOT holding the script cannot decline it (not_authorized)');

-- ── As Pharmacy A (6a…01) — holds d1. ──
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 17. DENY — an empty/short reason is rejected (< 10 chars → reason_required), even for the holder.
SELECT throws_ok(
  $$SELECT public.api_decline_medication_request('60000000-0000-0000-0000-0000000000d1', 'no')$$,
  'P0001', 'reason_required',
  '(17) DENY: decline with an empty/short reason → reason_required');

-- 18. ALLOW — the holding pharmacy declines with a real reason → status cancelled (returned).
SELECT is(
  (public.api_decline_medication_request('60000000-0000-0000-0000-0000000000d1', 'Out of stock; please re-route to another pharmacy') ->> 'status'),
  'cancelled',
  '(18) ALLOW: the holding pharmacy declines with a real reason → status cancelled');

RESET ROLE;

-- 19. ══ M7 (THE review fix) — DECLINE PRESERVES THE PRESCRIBER'S CLINICAL NOTE ══
--     The labs analog stores its reject reason in note_cipher (…0079:159). Cloned verbatim onto
--     medication_requests, "No substitution; take with food" would now read "Out of stock…" — the
--     CURRENT clinical record silently corrupted by a pharmacy's operational message. An audit trail of
--     the old value does not make the current record correct. Assert the prescriber's note still
--     decrypts to its EXACT original plaintext AFTER the decline.
SELECT is(
  authz.decrypt_phi(
    (SELECT note_cipher FROM public.medication_requests
       WHERE id = '60000000-0000-0000-0000-0000000000d1')),
  'No substitution; take with food',
  '(19) M7: a decline leaves the PRESCRIBER''s own note_cipher byte-for-byte intact (never overwritten)');

-- 20. M7 + I-19 — the decline reason landed in the DEDICATED lifecycle field, ENCRYPTED (bytea), and
--     round-trips to the exact reason. 18 only proves status='cancelled': a regression writing the
--     reason as plaintext, or into note_cipher, stays GREEN without this. decrypt_phi is REVOKEd from
--     authenticated, so this reads as the test superuser (post-RESET ROLE).
SELECT ok(
  (SELECT decline_reason_cipher FROM public.medication_requests
     WHERE id = '60000000-0000-0000-0000-0000000000d1') IS NOT NULL
  AND authz.decrypt_phi(
        (SELECT decline_reason_cipher FROM public.medication_requests
           WHERE id = '60000000-0000-0000-0000-0000000000d1'))
      = 'Out of stock; please re-route to another pharmacy',
  '(20) M7: the decline reason is stored ENCRYPTED in the DEDICATED decline_reason_cipher and round-trips exactly');

-- 21. Decline is a SOFT flip — the row STILL EXISTS with status='cancelled' (never DELETEd), and EXACTLY
--     ONE notification fanned out to the prescriber (encounters.recorded_by), carrying NO drug name (D6-20).
SELECT ok(
  (SELECT status FROM public.medication_requests WHERE id = '60000000-0000-0000-0000-0000000000d1') = 'cancelled'
  AND (SELECT count(*)::int FROM public.notifications
         WHERE recipient_uid = '6d000000-0000-0000-0000-000000000001'
           AND kind = 'prescription_declined'
           AND resource_id = '60000000-0000-0000-0000-0000000000d1') = 1
  AND (SELECT title FROM public.notifications
         WHERE resource_id = '60000000-0000-0000-0000-0000000000d1') NOT ILIKE '%warfarin%',
  '(21) decline SOFT-flips (row persists, status=cancelled) + exactly ONE prescriber notification, no drug name in the title (D6-20)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) HOLD (…0102) — the holding pharmacy places the script on hold + notifies the prescriber.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.hold',
  public.api_hold_medication_request('60000000-0000-0000-0000-0000000000e1', 'Awaiting prescriber clarification on the dose')::text, true);
RESET ROLE;

-- 22. Hold flips status → 'on-hold' (a soft update, never DELETE) + exactly ONE prescriber notification,
--     and its reason ALSO lands in the dedicated encrypted field (never note_cipher — M7).
SELECT ok(
  (SELECT status FROM public.medication_requests WHERE id = '60000000-0000-0000-0000-0000000000e1') = 'on-hold'
  AND (SELECT count(*)::int FROM public.notifications
         WHERE recipient_uid = '6d000000-0000-0000-0000-000000000001'
           AND kind = 'prescription_on_hold'
           AND resource_id = '60000000-0000-0000-0000-0000000000e1') = 1
  AND authz.decrypt_phi(
        (SELECT decline_reason_cipher FROM public.medication_requests
           WHERE id = '60000000-0000-0000-0000-0000000000e1'))
      = 'Awaiting prescriber clarification on the dose'
  AND (SELECT note_cipher FROM public.medication_requests
         WHERE id = '60000000-0000-0000-0000-0000000000e1') IS NULL,
  '(22) hold flips status → on-hold + exactly ONE prescriber notification + its reason in the dedicated encrypted field (M7)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) M-003 — TEST THE BYPASS, NOT THE MECHANICS. Everything above proves the claim RPC's
--     ALLOWED path. This section asks the other question: what ELSE can write this row?
--
--     This is not paranoia — it is review finding C1 replayed. …0035 shipped table-wide
--     write grants on medication_dispenses AND seeded medication_dispense.write to the
--     pharmacist, so every policy predicate passed and a pharmacist could POST a fabricated
--     dispense straight past the RPC (closed by …0109). public.medication_requests carries
--     the SAME table-wide grant shape: `authenticated` holds INSERT/UPDATE/DELETE/SELECT
--     (verified in information_schema.role_table_grants). So the grant-shaped hole is here
--     too; only the policies stand in front of it.
--
--     WHY THE BYPASS IS SHUT (instrumented leg-by-leg, not inferred — the write policies are
--     gated on is_active AND has_permission('medication_request.write', organization_id) AND
--     has_patient_access(patient_id,'prescriptions')). Measured as the seeded pharmacist:
--       is_active           = TRUE
--       has_permission      = FALSE  ← and it STAYS false even after granting the pharmacist
--                                      role medication_request.write, because has_permission is
--                                      FACILITY-SCOPED and a script's organization_id is the
--                                      PRESCRIBING CLINIC, which no pharmacist is a member of.
--       has_patient_access  = FALSE  ← no consent/treatment grant for that patient.
--     Two INDEPENDENT walls, either sufficient — plus a third: an UPDATE/DELETE with a WHERE
--     must read its target row through the SELECT policy, and medication_requests has no
--     pharmacy SELECT branch at all (D6-39/C2). So 06-03's masked-projection decision is not
--     only a read boundary; it is load-bearing for WRITES too.
--
--     Do NOT downgrade this to "the permission just isn't seeded" — that was this implementer's
--     first (wrong) reading, falsified by granting the permission and watching nothing change.
--     These assertions are the standing tripwire if any of those walls is ever relaxed.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"6a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- Pharmacy B tries to self-claim one script Pharmacy A holds (a1) and to erase a DIFFERENT one (c1),
-- by DIRECT DML. RLS filters both to 0 rows (no error — a failed UPDATE/DELETE under RLS is SILENT,
-- which is exactly why this asserts on ROW COUNTS and not on an exception).
--
-- ⚠ The two probes MUST target DIFFERENT rows. Written against the same row they are data-modifying
-- CTEs racing one statement's snapshot: the DELETE then no-ops because the UPDATE already touched the
-- row, so the erase assertion would read 0 forever and could NEVER fail. That mistake was caught by
-- mutation-testing this very block (loosen every policy → 23 went RED at have:1 while 24 stayed green,
-- which is the signature of a guard that cannot discriminate — M-025). Keep them on separate rows.
CREATE TEMP TABLE bypass_probe AS
WITH
  steal AS (
    UPDATE public.medication_requests
       SET accepted_by = '6a000000-0000-0000-0000-000000000002',
           accepted_by_org = '6f000000-0000-0000-0000-000000000002'
     WHERE id = '60000000-0000-0000-0000-0000000000a1'
    RETURNING 1),
  erase AS (
    DELETE FROM public.medication_requests
     WHERE id = '60000000-0000-0000-0000-0000000000c1'
    RETURNING 1)
SELECT (SELECT count(*) FROM steal)::int AS stolen,
       (SELECT count(*) FROM erase)::int AS erased;

RESET ROLE;

-- 23. BYPASS DENY (claim) — a pharmacist CANNOT claim/steal a script by direct DML. If this ever goes
--     RED, the atomic-claim RPC has stopped being the only door and the M8 race property is void.
SELECT is(
  (SELECT stolen FROM bypass_probe), 0,
  '(23) M-003 BYPASS DENY: a pharmacist cannot claim/re-assign a script by direct DML — the RPC is the only door');

-- 24. BYPASS DENY (delete) — D6-17's "never DELETE" holds at the TABLE, not merely inside the RPCs.
SELECT is(
  (SELECT erased FROM bypass_probe), 0,
  '(24) M-003 BYPASS DENY: a pharmacist cannot DELETE a prescription by direct DML (D6-17 holds at the table)');

-- 25. ANTI-VACUITY — the two counts above could read 0 for the WRONG reason (a typo'd id matching
--     nothing, a fixture that never landed). This proves both probes hit real, correctly-targeted rows
--     that are still intact: a1 still belongs to Pharmacy A, and c1 still exists.
SELECT ok(
  (SELECT accepted_by_org FROM public.medication_requests WHERE id = '60000000-0000-0000-0000-0000000000a1')
    = '6f000000-0000-0000-0000-000000000001'::uuid
  AND EXISTS (SELECT 1 FROM public.medication_requests WHERE id = '60000000-0000-0000-0000-0000000000c1'),
  '(25) anti-vacuity: a1 still belongs to Pharmacy A and c1 still exists — 23/24 denied REAL attempts, not no-ops');

SELECT * FROM finish();

ROLLBACK;
