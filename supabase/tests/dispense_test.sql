-- ════════════════════════════════════════════════════════════════════════════
-- Phase-6 Pharmacy Vertical — RX-04 DISPENSE gate (D6-12..18, D6-38, D6-43/44).
-- GREENED by plan 06-07 (…0105 api_dispense_medication). DENY-FIRST.
-- ════════════════════════════════════════════════════════════════════════════
-- ⚠ SCOPE — C1/D6-38 IS SPLIT ACROSS TWO FILES ON PURPOSE (the Wave-0 stub's rule, kept).
--   The **direct-DML limb** — a fully-privileged pharmacist's direct INSERT/UPDATE/DELETE on
--   public.medication_dispenses being refused because writes are RPC-only (…0109) — is ALREADY
--   OWNED and GREEN in `dispense_write_boundary_test.sql` (21 assertions; the runtime 42501 throws
--   14/16/18 each paired with an RLS-bypassed state proof 15/17/19). **It is NOT duplicated here** —
--   two owners of one boundary rot apart. Verified before relying on it, rather than trusted from
--   the stub's say-so (M-004).
--   THIS file owns the limb D6-38 binds on 06-07/06-08, which that file could not assert because the
--   RPCs did not exist when it was written: api_dispense_medication (the CREATE door) and
--   api_mark_dispense_entered_in_error (the AMEND door, …0106) both EXIST, are both SECURITY DEFINER,
--   and **neither …0105 nor …0106 restored a client write grant**. 4-7 assert the COMBINATION — a
--   privilege catalog check plus a working RPC does not prove the RPCs' own migrations didn't re-open
--   the door (M-013). 40-41 bind the same property to the correction path specifically.
--
-- ⚠ WHY THE TWO-SESSION RACE IS NOT IN THIS FILE (H2/M8) — measured, not an excuse.
--   pgTAP files are BEGIN/ROLLBACK-wrapped, so a second session cannot see these fixtures, and
--   dblink is unavailable to the role `supabase test db` runs as (probed 4 ways — 06-04-SUMMARY:
--   current_user=postgres/is_superuser=off; SET ROLE supabase_admin denied; dblink_connect requires
--   a password the trust-auth stack never uses; dblink_connect_u permission-denied).
--   ⇒ The genuine race lives in `supabase/tests/race/pharmacy_dispense_race.sh` (two real client
--   connections, the loser provably Lock-waiting). This file carries the SEQUENTIAL idempotency case
--   (37/38) and **never claims it proves atomicity** — two sequential calls prove idempotency, NOT
--   locking (M8's whole point). Run the shell harness explicitly; `Files` stays 43.
--
-- THE TWO PROPERTIES THIS FILE EXISTS FOR, both proven by MUTATION rather than asserted (M-001 —
-- remove the wall and watch the guard go red; a guard that cannot go red is not a guard, M-025):
--   • the safety gate fails CLOSED (68/69/70). 68 is the anti-vacuity partner — without it 69 could
--     pass for the wrong reason (a call that was already broken raises too, telling us nothing).
--   • the D6-17 correction's REOPEN GUARD (50/51) — a correction must never resurrect a
--     prescriber-cancelled script. Drop `v_mr_status = 'completed'` from …0106 and 50/51 go RED while
--     every other assertion here stays green.
--
-- D6-43 (moderate RENDERS but NEVER GATES) is asserted POSITIVELY at 22: a lone unacknowledged
-- Moderate must NOT block. This gate names "moderate" zero times, by design.
-- D6-41: `minor` is data-only and never gates.
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

-- plan(N) is COUNTED (grep -cE '^SELECT (ok|is|throws_ok|lives_ok|results_eq|has_function)\('),
-- never remembered from the draft (M-014).
SELECT plan(71);

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained → cloud-portable). Prefix `7d…`.
--   THREE patients, deliberately: the interaction fixtures are kept OFF the fill-episode patient so
--   a background drug can never silently gate an H3 assertion (and so an H3 failure can never be
--   misread as a safety block). Every drug is a REAL seeded RxNorm ingredient and every pair below
--   is a REAL curated rule — nothing invented (ENGINEERING.md §2):
--     b7…01 FILL patient — Amoxicillin (723) only. Same-ingredient scripts produce DUPLICATE
--           findings (tier `moderate`), which is deterministic and NON-gating — so it doubles as
--           live proof of D6-43 and can never block an H3 test.
--     b7…02 CONTRA patient — on Simvastatin (36567); dispensing Clarithromycin (21212) is the ONE
--           curated `contraindicated` rule in …0103 (verified: SELECT severity → exactly 1 row).
--     b7…03 MAJOR patient — on Warfarin (11289); dispensing Fluconazole (4450) is a curated `major`.
--   The pharmacists carry a bcrypt encrypted_password (GoTrue shape) so the C10 step-up can verify.
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-000000000000','7d000000-0000-0000-0000-0000000000a1','authenticated','authenticated','disp_pharm_a@test.wumi',
     extensions.crypt('DispenseA9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','7d000000-0000-0000-0000-0000000000a2','authenticated','authenticated','disp_pharm_b@test.wumi',
     extensions.crypt('DispenseB9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','7d000000-0000-0000-0000-0000000000d1','authenticated','authenticated','disp_doc@test.wumi', NULL),
  ('00000000-0000-0000-0000-000000000000','7d000000-0000-0000-0000-0000000000c1','authenticated','authenticated','disp_pat1@test.wumi', NULL),
  ('00000000-0000-0000-0000-000000000000','7d000000-0000-0000-0000-0000000000c2','authenticated','authenticated','disp_pat2@test.wumi', NULL),
  ('00000000-0000-0000-0000-000000000000','7d000000-0000-0000-0000-0000000000c3','authenticated','authenticated','disp_pat3@test.wumi', NULL);

INSERT INTO public.facilities (id, name, type) VALUES
  ('7d000000-0000-0000-0000-0000000000f1','Dispense Test — Pharmacy A','pharmacy'),
  ('7d000000-0000-0000-0000-0000000000f2','Dispense Test — Pharmacy B','pharmacy'),
  ('7d000000-0000-0000-0000-0000000000f9','Dispense Test — Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1','pharmacist'),
  ('7d000000-0000-0000-0000-0000000000a2','7d000000-0000-0000-0000-0000000000f2','pharmacist'),
  ('7d000000-0000-0000-0000-0000000000d1','7d000000-0000-0000-0000-0000000000f9','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('7d000000-0000-0000-0000-0000000000b1','7d000000-0000-0000-0000-0000000000c1', authz.issue_app_id(),'Fill','Patient','female','1990-01-01'),
  ('7d000000-0000-0000-0000-0000000000b2','7d000000-0000-0000-0000-0000000000c2', authz.issue_app_id(),'Contra','Patient','male','1975-05-05'),
  ('7d000000-0000-0000-0000-0000000000b3','7d000000-0000-0000-0000-0000000000c3', authz.issue_app_id(),'Major','Patient','female','1968-09-09');

-- The FILL patient's encounter carries the prescriber (the fan-out's second recipient, D6-19).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('7d000000-0000-0000-0000-0000000000e1','7d000000-0000-0000-0000-0000000000b1',
        '7d000000-0000-0000-0000-0000000000f9','in-progress','AMB', now(),
        '7d000000-0000-0000-0000-0000000000d1');

-- ── The FILL patient's scripts — all Amoxicillin (723), all held by Pharmacy A unless noted. ──
INSERT INTO public.medication_requests
  (id, patient_id, encounter_id, status, intent, medication_code_system, medication_code_code,
   medication_code_display, dispense_quantity, refills_allowed, valid_until,
   accepted_by, accepted_by_org, accepted_at, authored_on)
VALUES
  -- 01: the D6-12 replay — 30 tablets, 0 refills.
  ('7d000000-0000-0000-0000-000000000001','7d000000-0000-0000-0000-0000000000b1','7d000000-0000-0000-0000-0000000000e1',
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 02: 30 tablets, 1 REFILL — the episode-accounting replay.
  ('7d000000-0000-0000-0000-000000000002','7d000000-0000-0000-0000-0000000000b1',NULL,
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,1,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 03: CANCELLED — M1. Note accepted_by_org SURVIVES the cancel, so authority still passes.
  ('7d000000-0000-0000-0000-000000000003','7d000000-0000-0000-0000-0000000000b1',NULL,
   'cancelled','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 04: already COMPLETED — M1.
  ('7d000000-0000-0000-0000-000000000004','7d000000-0000-0000-0000-0000000000b1',NULL,
   'completed','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 07: held by Pharmacy B — the authority DENY for pharmacist A.
  ('7d000000-0000-0000-0000-000000000007','7d000000-0000-0000-0000-0000000000b1',NULL,
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   '7d000000-0000-0000-0000-0000000000a2','7d000000-0000-0000-0000-0000000000f2', now(), now()),
  -- 08: ON-HOLD — the zero-coverage wall (the narrow read gate …0111 requires status='active').
  ('7d000000-0000-0000-0000-000000000008','7d000000-0000-0000-0000-0000000000b1',NULL,
   'on-hold','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 09: EXPIRED — D6-13 validity.
  ('7d000000-0000-0000-0000-000000000009','7d000000-0000-0000-0000-0000000000b1',NULL,
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,
   now() - interval '1 day',
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 0a: idempotency + fan-out.
  ('7d000000-0000-0000-0000-00000000000a','7d000000-0000-0000-0000-0000000000b1','7d000000-0000-0000-0000-0000000000e1',
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 0b: quantity/unit boundaries + the MUTATION proof.
  ('7d000000-0000-0000-0000-00000000000b','7d000000-0000-0000-0000-0000000000b1',NULL,
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 0c: OPEN-ENDED (dispense_quantity NULL — D6-16's repeat script), 0 refills. This is the ONLY
  --     shape on which `no_refills_left` is reachable — see (30).
  ('7d000000-0000-0000-0000-00000000000c','7d000000-0000-0000-0000-0000000000b1',NULL,
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',NULL,0,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- ── 06-08 fixtures (corrections + lanes + draft) ──────────────────────────────────────────────
  -- 0d: the CORRECTION replay — dispensed in full (→ completed), then corrected (→ reopened).
  ('7d000000-0000-0000-0000-00000000000d','7d000000-0000-0000-0000-0000000000b1','7d000000-0000-0000-0000-0000000000e1',
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 0e: THE REOPEN-GUARD replay — dispensed in full, then the PRESCRIBER cancels it, then corrected.
  --     A correction must NOT resurrect it. See (49).
  ('7d000000-0000-0000-0000-00000000000e','7d000000-0000-0000-0000-0000000000b1',NULL,
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 0f: the PARTIALLY-FILLED lane + the resume-a-partial draft (D6-24/D6-12).
  ('7d000000-0000-0000-0000-00000000000f','7d000000-0000-0000-0000-0000000000b1',NULL,
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,1,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now()),
  -- 10: UNCLAIMED (accepted_by_org IS NULL) — the D6-28/D6-39 boundary DENY for the my-work list.
  --     Its drug name must be unreachable through api_get_pharmacy_prescriptions.
  ('7d000000-0000-0000-0000-000000000010','7d000000-0000-0000-0000-0000000000b1',NULL,
   'active','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   NULL,NULL,NULL, now()),
  -- 11: DECLINED lane (api_decline_medication_request soft-flips to 'cancelled' — read from pg_proc).
  ('7d000000-0000-0000-0000-000000000011','7d000000-0000-0000-0000-0000000000b1',NULL,
   'cancelled','order','http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',30,0,NULL,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now());

-- ── The CONTRA patient: on Simvastatin; the claimed script is Clarithromycin. ──
INSERT INTO public.medication_requests
  (id, patient_id, status, intent, medication_code_system, medication_code_code, medication_code_display,
   dispense_quantity, refills_allowed, accepted_by, accepted_by_org, accepted_at, authored_on)
VALUES
  ('7d000000-0000-0000-0000-0000000000f5','7d000000-0000-0000-0000-0000000000b2','active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','36567','Simvastatin',30,0,NULL,NULL,NULL, now()),
  ('7d000000-0000-0000-0000-000000000005','7d000000-0000-0000-0000-0000000000b2','active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','21212','Clarithromycin',14,0,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now());

-- ── The MAJOR patient: on Warfarin; the claimed script is Fluconazole. ──
INSERT INTO public.medication_requests
  (id, patient_id, status, intent, medication_code_system, medication_code_code, medication_code_display,
   dispense_quantity, refills_allowed, accepted_by, accepted_by_org, accepted_at, authored_on)
VALUES
  ('7d000000-0000-0000-0000-0000000000f6','7d000000-0000-0000-0000-0000000000b3','active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','11289','Warfarin',30,0,NULL,NULL,NULL, now()),
  ('7d000000-0000-0000-0000-000000000006','7d000000-0000-0000-0000-0000000000b3','active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','4450','Fluconazole',14,0,
   '7d000000-0000-0000-0000-0000000000a1','7d000000-0000-0000-0000-0000000000f1', now(), now());

-- ════════════════════════════════════════════════════════════════════════════
-- (a) 1-7 · C1/D6-38 — THE RPC-SIDE LIMB. The direct-DML limb is owned by
--     dispense_write_boundary_test.sql; 4-7 are the COMBINATION it cannot assert (M-013).
-- ════════════════════════════════════════════════════════════════════════════
SELECT has_function('public', 'api_dispense_medication',
  '(1) public.api_dispense_medication EXISTS (…0105)');

SELECT ok(
  (SELECT p.prosecdef FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'api_dispense_medication'),
  '(2) it is SECURITY DEFINER — D6-38''s binding on 06-07: it runs as the table owner, bypasses RLS '
  'and the client-role privilege check, and therefore needs NO table grant');

SELECT ok(
  has_function_privilege('authenticated',
    'public.api_dispense_medication(uuid, numeric, text, text, text, text, text, text[], jsonb, text, text, text, text)', 'EXECUTE'),
  '(3) `authenticated` holds EXECUTE on the FUNCTION — the only door that is open');

-- 4-7: the RPCs exist and work, AND neither …0105 (CREATE) nor …0106 (AMEND) restored a table write
-- grant. Asserted TOGETHER: a privilege check in another file plus a working RPC here does not prove
-- the combination (M-013). Both migrations have applied by the time this runs, so these assert the
-- END state of the whole write boundary — which is the state that matters.
SELECT ok(
  NOT has_table_privilege('authenticated', 'public.medication_dispenses', 'INSERT'),
  '(4) …0105/…0106 restored NO INSERT grant on medication_dispenses — the DEFINER RPCs need none (C1)');

SELECT ok(
  NOT has_table_privilege('authenticated', 'public.medication_dispenses', 'UPDATE'),
  '(5) …0105/…0106 restored NO UPDATE grant — the D6-17 CORRECTION is an RPC, not client DML (C1)');

SELECT ok(
  NOT has_table_privilege('authenticated', 'public.medication_dispenses', 'DELETE'),
  '(6) …0105/…0106 restored NO DELETE grant — D6-17: destruction is never a client operation (C1)');

SELECT ok(
  has_table_privilege('authenticated', 'public.medication_dispenses', 'SELECT'),
  '(7) …0105/…0106 did not over-revoke — SELECT is retained for the patient timeline');

-- ════════════════════════════════════════════════════════════════════════════
-- (b) 8-11 · AUTHORITY + RE-AUTH — refused BEFORE any write.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

-- 8. A NON-HOLDING pharmacy (the script is accepted by Pharmacy B) → not_authorized (T-06-18).
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000007',
      p_quantity_value := 30, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'not_authorized',
  '(8) DENY authority: pharmacist A dispensing a script Pharmacy B holds → not_authorized (D6-30)');

-- 9. An ABSENT step-up proof → reauth_required (AUTH-07 / the DF-49 "server always verifies" lesson).
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000001',
      p_quantity_value := 30, p_quantity_unit := 'tablet', p_stepup_password := NULL)$$,
  'P0001', 'reauth_required',
  '(9) DENY re-auth: an ABSENT step-up proof → reauth_required (nothing written)');

-- 10. A WRONG proof → reauth_required. The bypass: a stale/idle session cannot hand over a drug.
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000001',
      p_quantity_value := 30, p_quantity_unit := 'tablet', p_stepup_password := 'WrongPassword1!')$$,
  'P0001', 'reauth_required',
  '(10) DENY re-auth: a WRONG step-up proof → reauth_required (AUTH-07 earned SERVER-side)');

-- 11. …and NOTHING was written by 8-10 (each throw paired with its state proof — a refusal that
--     silently wrote would pass a throws_ok. Asserted RLS-bypassed as the owner).
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.medication_dispenses
    WHERE medication_request_id IN ('7d000000-0000-0000-0000-000000000001','7d000000-0000-0000-0000-000000000007')),
  0,
  '(11) … and the authority/re-auth refusals wrote NO dispense row (asserted RLS-bypassed)');

-- ════════════════════════════════════════════════════════════════════════════
-- (c) 12-14 · M1 — the status recheck UNDER THE LOCK (strongest cross-reviewer consensus).
--     A prescriber cancels after an adverse event; the pharmacist taps Dispense from a stale screen.
--     accepted_by_org SURVIVES the cancel, so the authority gate still passes — the status recheck is
--     the only thing between that tap and a `completed` dispense FOR A CANCELLED DRUG.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000003',
      p_quantity_value := 30, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'prescription_not_dispensable',
  '(12) M1 DENY: a CANCELLED script is refused under the lock — even though its accepted_by_org '
  'survives the cancel and the authority gate still passes');

SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000004',
      p_quantity_value := 30, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'prescription_not_dispensable',
  '(13) M1 DENY: an already-COMPLETED script is refused (no second dispense on a finished script)');

-- 14. D6-13 validity. The MECHANISM is live and enforced; ⚠ no writer sets valid_until yet, so in
--     production this does not fire until the prescribe side stamps it (DF-88 — the max-validity
--     POLICY number is a DRAP/founder decision, never an implementer's invention). Stated, not implied.
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000009',
      p_quantity_value := 30, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'prescription_expired',
  '(14) D6-13 DENY: a script past valid_until → prescription_expired');

-- ════════════════════════════════════════════════════════════════════════════
-- (d) 15-21 · THE FAIL-CLOSED SAFETY GATE (RX-02 → RX-04).
-- ════════════════════════════════════════════════════════════════════════════
-- 15. CONTRAINDICATED → hard stop. Simvastatin × Clarithromycin is the ONE curated `contraindicated`
--     rule (D6-41 keeps that tier to genuine danger precisely so this stop stays credible).
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000005',
      p_quantity_value := 14, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'contraindicated_blocked',
  '(15) FAIL-CLOSED: a Contraindicated finding (simvastatin × clarithromycin) hard-stops the dispense');

-- 16. MAJOR with NO ack → unacknowledged_interaction (warfarin × fluconazole, a curated `major`).
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000006',
      p_quantity_value := 14, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'unacknowledged_interaction',
  '(16) FAIL-CLOSED: a Major with NO recorded reason → unacknowledged_interaction');

-- 17. H8 — a STALE/FABRICATED ack: a coded reason keyed to a finding_id that is not in the CURRENT
--     recomputed gating set. This is the wall that stops a reason recorded for finding A satisfying
--     finding B (and it is why finding_id is a hash over (kind, rule, ORDERED pair), not the bare
--     drug_interactions.id, which is NOT unique for class rules — 06-06).
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000006',
      p_quantity_value := 14, p_quantity_unit := 'tablet',
      p_interaction_ack := '[{"finding_id":"deadbeefdeadbeefdeadbeefdeadbeef","coded_reason":"prescriber_reviewed"}]'::jsonb,
      p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'unacknowledged_interaction',
  '(17) H8 DENY: an ack naming a finding_id that is NOT in the current recomputed set (stale or '
  'fabricated) is REJECTED — a reason for finding A never satisfies finding B');

-- 18. D6-44 — the CODED reason is what satisfies the gate; the free-text note is NOT load-bearing.
--     A Major carrying ONLY a note and no coded_reason must still raise.
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000006',
      p_quantity_value := 14, p_quantity_unit := 'tablet',
      p_interaction_override_note := 'Discussed with the prescriber, proceeding.',
      p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'unacknowledged_interaction',
  '(18) D6-44 DENY: a Major with ONLY a free-text note and NO coded reason still raises — the '
  'optional note is explicitly not load-bearing');

-- 19. H8 — preview→submit DRIFT: a digest that no longer matches the recomputed findings.
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000006',
      p_quantity_value := 14, p_quantity_unit := 'tablet',
      p_expected_result_digest := 'ffffffffffffffffffffffffffffffff',
      p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'safety_findings_changed',
  '(19) H8 DENY: a stale p_expected_result_digest → safety_findings_changed (the pharmacist is '
  'acking a findings list that no longer exists)');

-- 20. ⚠ THE ZERO-COVERAGE WALL — measured, not theoretical (M-017: does the gate ever FIRE?).
--     authz.pharmacy_holds_active_claim_for_safety (…0111) requires status='active'; this RPC's M1
--     recheck admits 'on-hold'. So for an ON-HOLD script the narrow read is DENIED, the exposure
--     union is EMPTY, and the compute honestly returns record_access:'denied' + all_clear over
--     nothing. Without this wall a pharmacist could hold a script for stock (D6-03) and then dispense
--     it with drug–drug, drug–allergy and duplicate checks ALL silently blind.
--     D6-37's PARTIAL exclusions (vault/hidden) still PROCEED — only a TOTAL read denial refuses.
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000008',
      p_quantity_value := 30, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'safety_check_failed',
  '(20) FAIL-CLOSED: an ON-HOLD script yields record_access:''denied'' (zero coverage) → '
  'safety_check_failed. all_clear over an EMPTY union is never a pass');

-- 21. ALLOW — a Major WITH a coded reason for its EXACT current finding_id dispenses, the CODED
--     reason persists, and the optional note is stored ENCRYPTED (bytea) and round-trips.
--     ⚠ EVERY current major must be acked, not just one — asserted by construction (jsonb_agg over
--     all majors). This caught a real probe bug: acking 1 of N majors is correctly still refused.
DO $$
DECLARE v_ack jsonb;
BEGIN
  SELECT jsonb_agg(jsonb_build_object('finding_id', f ->> 'finding_id', 'coded_reason', 'prescriber_reviewed'))
    INTO v_ack
  FROM jsonb_array_elements(public.api_check_medication_safety(
         p_medication_request_id := '7d000000-0000-0000-0000-000000000006') -> 'findings') f
  WHERE f ->> 'tier' = 'major';

  PERFORM public.api_dispense_medication(
    p_medication_request_id     := '7d000000-0000-0000-0000-000000000006',
    p_quantity_value            := 14,
    p_quantity_unit             := 'tablet',
    p_interaction_ack           := v_ack,
    p_interaction_override_note := 'Monitored INR; agreed with the prescriber.',
    p_stepup_password           := 'DispenseA9!');
END $$;

RESET ROLE;
SELECT results_eq(
  $$SELECT (d.interaction_ack -> 0 ->> 'coded_reason'),
           authz.decrypt_phi(d.interaction_override_reason_cipher),
           pg_typeof(d.interaction_override_reason_cipher)::text,
           d.status
      FROM public.medication_dispenses d
     WHERE d.medication_request_id = '7d000000-0000-0000-0000-000000000006'$$,
  $$VALUES ('prescriber_reviewed', 'Monitored INR; agreed with the prescriber.', 'bytea', 'completed')$$,
  '(21) ALLOW (D6-10/44): a Major WITH a coded reason for the exact finding_id dispenses — the CODED '
  'reason persists and the optional note is stored ENCRYPTED (bytea, round-trips), never plaintext');

-- ════════════════════════════════════════════════════════════════════════════
-- (e) 22 · D6-43 — `moderate` RENDERS but NEVER GATES.
-- ════════════════════════════════════════════════════════════════════════════
-- The FILL patient holds several concurrent Amoxicillin scripts, so every dispense below recomputes
-- real DUPLICATE-therapy findings at tier `moderate` — UNACKNOWLEDGED, every time. That they never
-- block is D6-43 in force, and it is why the H3 block below can be trusted to be measuring H3.
-- (The client-only moderate ack was retired precisely because this gate names "moderate" zero times.)
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

SELECT ok(
  (SELECT count(*) FROM jsonb_array_elements(
      public.api_check_medication_safety(
        p_medication_request_id := '7d000000-0000-0000-0000-000000000001') -> 'findings') f
    WHERE f ->> 'tier' = 'moderate') > 0,
  '(22) D6-43 premise: this script really does carry UNACKNOWLEDGED `moderate` findings (duplicate '
  'therapy) — so the dispenses below are live proof that moderate never gates, not a vacuous pass');

-- ════════════════════════════════════════════════════════════════════════════
-- (f) 23-30 · H3 — THE FILL-EPISODE REPLAY. The review finding that contradicted D6-12 in the PLAN
--     TEXT ALONE (needing no schema access) while the plan-checker PASSED it (ledger M-017).
-- ════════════════════════════════════════════════════════════════════════════
-- 23. A PARTIAL fill of 10 on a 30/0-refill script leaves the script `active` with a balance owed.
SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-000000000001',
     p_quantity_value := 10, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') ->> 'prescription_status'),
  'active',
  '(23) H3/D6-12: a PARTIAL fill (10 of 30) leaves the script `active` — the balance is still owed');

-- 24. ══ THE M-017 PROOF ══ The REMAINDER dispenses and COMPLETES the script.
--     Under the replaced `fills_used = COUNT(dispense rows)` model this raised **no_refills_left**:
--     COUNT=2 > refills_allowed+1 = 1. The partial fill had burned the whole refill episode and the
--     patient could NEVER collect the other 20 tablets — directly contradicting D6-12, which the
--     same plan cited. Episodes, not rows.
SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-000000000001',
     p_quantity_value := 20, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') ->> 'prescription_status'),
  'completed',
  '(24) H3/D6-12 REPLAY: the REMAINDER (20) dispenses and COMPLETES the script — the old '
  'COUNT-of-rows model raised no_refills_left here and made the remainder undispensable');

-- 25. Both partial rows sit in ONE episode — refills count EPISODES, never ROWS.
RESET ROLE;
SELECT results_eq(
  $$SELECT d.fill_number, d.quantity_value FROM public.medication_dispenses d
     WHERE d.medication_request_id = '7d000000-0000-0000-0000-000000000001'
     ORDER BY d.quantity_value$$,
  $$VALUES (1, 10::numeric), (1, 20::numeric)$$,
  '(25) H3: BOTH partial rows carry fill_number=1 — one refill episode, two dispense rows');

-- 26-28. The 1-REFILL script: 10+20 closes fill 1 but must NOT complete the script (fill 2 owed).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-000000000002',
     p_quantity_value := 10, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') ->> 'prescription_status'),
  'active',
  '(26) H3 refill accounting: a partial 10 of 30 on a 1-refill script leaves it `active`');

SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-000000000002',
     p_quantity_value := 20, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') ->> 'prescription_status'),
  'active',
  '(27) H3 refill accounting: 10+20 CLOSES fill 1 but the script stays `active` — fill 2 is still '
  'owed (D6-16: complete ONLY when the LAST authorised fill is full)');

SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-000000000002',
     p_quantity_value := 30, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') #>> '{fill_number}'),
  '2',
  '(28) H3: the next dispense opens fill EPISODE 2 (refills_allowed=1 ⇒ original + 1 = 2 fills — '
  'RESEARCH Pitfall 6''s off-by-one)');

-- 29. A THIRD fill on the now-exhausted 1-refill script is refused. ⚠ The refusal is
--     `prescription_not_dispensable`, NOT `no_refills_left` — MEASURED, and the test was written the
--     other way round first and went RED. On a FIXED-quantity script the last fill reaching N flips
--     the status to `completed` (D6-16), so the M1 wall (7) refuses before the refill wall (10) is
--     ever reached. Asserting the wrong error here would have been a guard that passes on a fiction.
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-000000000002',
      p_quantity_value := 30, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'prescription_not_dispensable',
  '(29) H3 DENY: a THIRD fill on an exhausted 1-refill script is refused — via M1 (the script went '
  '`completed` on its last authorised fill), which fires BEFORE the refill wall on fixed-qty scripts');

-- 30. …so `no_refills_left` needs the shape where it is genuinely REACHABLE (M-017: a gate nobody
--     can make fire is not a gate). An OPEN-ENDED script (dispense_quantity NULL — D6-16's repeat
--     script) never auto-completes, because "fully dispensed" cannot be established without N. Each
--     dispense therefore opens its own episode, and the refill bound is the ONLY thing stopping an
--     unbounded stream of fills. First dispense = fill 1 (max_fills = COALESCE(refills_allowed,0)+1
--     = 1); the second is fill 2 > 1 → no_refills_left.
SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-00000000000c',
     p_quantity_value := 20, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') ->> 'prescription_status'),
  'active',
  '(30) D6-16: an OPEN-ENDED script (no dispense_quantity) dispenses and stays `active` — it never '
  'auto-completes, because "fully dispensed" is not knowable without an authorised quantity');

SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-00000000000c',
      p_quantity_value := 20, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'no_refills_left',
  '(31) H3 DENY: a SECOND fill on a 0-refill open-ended script → no_refills_left (Pitfall 6''s '
  'off-by-one: refills_allowed=0 ⇒ exactly ONE fill). COALESCE(refills_allowed,0) is deliberate — '
  'FHIR reads an absent numberOfRepeatsAllowed as no repeats, and the safe failure is a refusal');

-- 30. Over-dispensing the remaining balance → over_dispense (30 authorised, 10 already out, ask 25).
SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-00000000000b',
     p_quantity_value := 10, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') ->> 'prescription_status'),
  'active',
  '(32) setup for 33: a partial 10 of 30 leaves a 20-tablet balance');

SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-00000000000b',
      p_quantity_value := 25, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'over_dispense',
  '(33) H3 DENY: 25 against a 20-tablet balance → over_dispense (never 35-of-30)');

-- ════════════════════════════════════════════════════════════════════════════
-- (g) 32-33 · Quantity + unit boundaries — BOTH shapes, not the convenient one (M-030's lesson).
-- ════════════════════════════════════════════════════════════════════════════
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-00000000000b',
      p_quantity_value := 0, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'invalid_quantity',
  '(34) DENY: a ZERO quantity → invalid_quantity');

SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-00000000000b',
      p_quantity_value := -5, p_quantity_unit := 'tablet', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'invalid_quantity',
  '(35) DENY: a NEGATIVE quantity → invalid_quantity');

-- 34. UNIT MISMATCH. The first completed dispense established `tablet`; 10 mL must not be summable
--     into the same balance (10 tablets + 20 mL = "30" of nothing, silently completing the script).
--     This is why the canonical unit is NOT dose_unit — dose_unit is 'mg' (the STRENGTH) while
--     dispense_quantity is a tablet COUNT.
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-00000000000b',
      p_quantity_value := 10, p_quantity_unit := 'mL', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'unit_mismatch',
  '(36) DENY: a unit that does not match the script''s established dispense unit → unit_mismatch — '
  'the rollup must never sum tablets into mL');

-- ════════════════════════════════════════════════════════════════════════════
-- (h) 35-36 · IDEMPOTENCY (H2, the SEQUENTIAL case) + the FAN-OUT (D6-19/20).
--     ⚠ This is idempotency, NOT atomicity. The genuine two-session race is
--     supabase/tests/race/pharmacy_dispense_race.sh — see the header.
-- ════════════════════════════════════════════════════════════════════════════
SELECT lives_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-00000000000a',
      p_quantity_value := 30, p_quantity_unit := 'tablet',
      p_idempotency_key := 'idem-7d-0a-0001', p_stepup_password := 'DispenseA9!'),
           public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-00000000000a',
      p_quantity_value := 30, p_quantity_unit := 'tablet',
      p_idempotency_key := 'idem-7d-0a-0001', p_stepup_password := 'DispenseA9!')$$,
  '(37) H2 idempotency: a RETRIED submit with the same key REPLAYS rather than raising (the second '
  'call would otherwise hit no_refills_left or a raw 23505)');

RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.medication_dispenses
    WHERE medication_request_id = '7d000000-0000-0000-0000-00000000000a'),
  1,
  '(38) H2 idempotency: … and the retry created NO second dispense row');

-- 37. FAN-OUT (D6-19/20): EXACTLY ONE notification each to the patient (patients.user_id) and the
--     prescriber (encounters.recorded_by), and NO DRUG NAME anywhere in the payload. Asserted as the
--     ABSENCE of the drug, not merely a row count — a payload that starts naming the drug must go RED.
SELECT results_eq(
  $$SELECT n.recipient_uid,
           (n.title ILIKE '%amoxicillin%' OR n.title ILIKE '%723%') AS leaks_drug
      FROM public.notifications n
      JOIN public.medication_dispenses d ON d.id = n.resource_id
     WHERE d.medication_request_id = '7d000000-0000-0000-0000-00000000000a'
     ORDER BY n.recipient_uid$$,
  $$VALUES ('7d000000-0000-0000-0000-0000000000c1'::uuid, false),
           ('7d000000-0000-0000-0000-0000000000d1'::uuid, false)$$,
  '(39) FAN-OUT: exactly ONE notification each to the patient and the prescriber, and NEITHER names '
  'the drug (D6-20 — the drug reveals the condition and this lands on a lock screen)');

-- ════════════════════════════════════════════════════════════════════════════
-- (i) 40-49 · D6-17 CORRECTIONS — THE SECOND WRITE DOOR (…0106).
--     Everything C1 taught applies here: a correction that could be made by direct DML, or that could
--     bypass the claim binding or the audit trail, would undo the whole RPC-only property. So this
--     block asks M-003's question of the AMEND path, not just the CREATE path: what ELSE can write or
--     amend a dispense row, and is every other door DENIED?
-- ════════════════════════════════════════════════════════════════════════════
SELECT has_function('public', 'api_mark_dispense_entered_in_error',
  '(40) public.api_mark_dispense_entered_in_error EXISTS (…0106) — corrections have a door');

SELECT ok(
  (SELECT p.prosecdef FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'api_mark_dispense_entered_in_error'),
  '(41) …the correction RPC is SECURITY DEFINER — so it amends the row with NO table grant, and the '
  'C1 boundary (4-7, re-asserted AFTER …0106 exists) is not re-opened by the second write door');

-- 42-43. DENY authority: a RIVAL pharmacy cannot correct another pharmacy's dispense. Pharmacist B
--        holds script …0007 for THE SAME PATIENT, so a looser "holds an order for this patient" gate
--        (which is what the …0084 analog uses) would have let B erase A's dispense. The gate is the
--        dispense's OWN organization_id. Testing the bypass, not the mechanics (M-003).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

-- Dispense …000d in full → the script completes. This is the row 42-48 correct.
SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-00000000000d',
     p_quantity_value := 30, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') ->> 'prescription_status'),
  'completed',
  '(42) setup for 43-48: a FULL fill of …000d completes the script (so the correction below has a '
  'real completion to undo — otherwise 46 would pass vacuously)');

-- ⚠ The dispense ids are resolved AS OWNER into transaction-local GUCs, because
--   p_medication_dispenses_select gates on is_patient_self — a PHARMACIST cannot SELECT the row it
--   just wrote. Inlining `(SELECT d.id … )` inside the assertions (the obvious way to write this)
--   silently yields NULL under the pharmacist role, and the RPC then refuses the NULL id — so every
--   DENY below would have passed for the WRONG REASON, testing nothing. Caught by a RED run, not by
--   reasoning: 45 died on it and exposed 43 as vacuous (M-025 — a guard that cannot go red).
RESET ROLE;
SELECT set_config('wumi.t_disp_0d',
  (SELECT d.id::text FROM public.medication_dispenses d
    WHERE d.medication_request_id = '7d000000-0000-0000-0000-00000000000d' LIMIT 1), true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_mark_dispense_entered_in_error(
      current_setting('wumi.t_disp_0d')::uuid, 'not my dispense')$$,
  'P0001', 'not_authorized',
  '(43) DENY: pharmacist B — who holds a live script for THE SAME PATIENT — cannot correct pharmacy '
  'A''s dispense. Authority is the PERFORMING pharmacy, never merely "a pharmacy holding an order '
  'for this patient" (which is what the …0084 lab analog gates on, and would have let B erase it). '
  '⚠ The id is REAL (resolved as owner above) — an unresolved NULL id would refuse identically');

RESET ROLE;
SELECT is(
  (SELECT d.status FROM public.medication_dispenses d
    WHERE d.medication_request_id = '7d000000-0000-0000-0000-00000000000d'),
  'completed',
  '(44) … and the rival''s refusal changed NOTHING (asserted RLS-bypassed — a refusal that silently '
  'flipped the row would pass a throws_ok)');

-- 45-48. ALLOW: the PERFORMING pharmacy corrects. Soft-flip + reopen with a RECOMPUTED rollup.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

SELECT results_eq(
  $$SELECT (r ->> 'status'), (r ->> 'changed')::boolean, (r ->> 'prescription_reopened')::boolean,
           (r ->> 'prescription_status')
      FROM (SELECT public.api_mark_dispense_entered_in_error(
              current_setting('wumi.t_disp_0d')::uuid, 'Wrong strength handed over') AS r) s$$,
  $$VALUES ('entered-in-error', true, true, 'active')$$,
  '(45) ALLOW (D6-17): the performing pharmacy corrects → status soft-flips to entered-in-error AND '
  'the prescription REOPENS to active (the fill-episode rollup is RECOMPUTED over what remains)');

RESET ROLE;
SELECT results_eq(
  $$SELECT count(*)::int, max(d.status) FROM public.medication_dispenses d
     WHERE d.medication_request_id = '7d000000-0000-0000-0000-00000000000d'$$,
  $$VALUES (1, 'entered-in-error')$$,
  '(46) D6-17 — NEVER DELETE: the corrected dispense ROW STILL EXISTS, carrying its new status and '
  'its immutable audit trail. A correction that removed the row would pass 45 identically');

-- 47. The reopen is REAL, not cosmetic: the reopened script accepts a FRESH FULL 30. Under a naive
--     rollup (or a status flip that did not reopen the balance) this raises over_dispense or
--     no_refills_left — the corrected 30 would still be counted against the 30 authorised, and the
--     patient could never be re-dispensed. This is the by-construction reopen, actually exercised.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-00000000000d',
     p_quantity_value := 30, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') ->> 'prescription_status'),
  'completed',
  '(47) … and the reopen is REAL: the corrected script accepts a fresh FULL 30 and completes again. '
  'The corrected row does not count against the balance (every rollup gates status=''completed''), so '
  'D6-17 reopens fillability BY CONSTRUCTION — no bookkeeping to drift');

-- 48. Idempotent: a second correction of the same row is a no-op (never re-flip, never DELETE).
--     (wumi.t_disp_0d is the row 45 corrected — the same real id, not a re-lookup.)
SELECT is(
  (public.api_mark_dispense_entered_in_error(
     current_setting('wumi.t_disp_0d')::uuid, 'again') ->> 'changed'),
  'false',
  '(48) idempotent: correcting an ALREADY-corrected dispense is a no-op (changed:false) — never a '
  're-flip, never a DELETE');

-- 49. ══ THE REOPEN GUARD ══ A correction must NOT resurrect a prescriber-CANCELLED script.
--     This RPC is DEFINER, so it writes medication_requests past all THREE walls the 06-04 M-003 audit
--     found protecting that table from pharmacy DML — it is the pharmacy's ONLY ability to move a
--     prescription's status, and it must not become a general one. Replay: A dispenses in full (script
--     → completed); the prescriber cancels after an adverse event; A corrects its dispense. An
--     unguarded `SET status='active'` un-cancels the script, and the NEXT dispense sails through
--     …0105's M1 wall, because M1 re-reads a status this RPC just falsified. accepted_by_org survives
--     a cancel, so the authority gate never notices.
--     ⚠ MUTATION-PROVEN, not asserted: drop `v_mr_status = 'completed'` from the guard and THIS
--     assertion goes RED while every other test in this file stays green (M-001 — remove the wall and
--     watch the guard go red; a guard that cannot go red is not a guard).
SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-00000000000e',
     p_quantity_value := 30, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') ->> 'prescription_status'),
  'completed',
  '(49) setup for 50-51: …000e is dispensed in full and completes');

-- The prescriber cancels it (an owner UPDATE — there is no prescriber-side medication cancel RPC in
-- this schema; verified in pg_proc: create/accept/decline/hold/check are the only medication_request
-- RPCs. Seeding the state directly is the honest way to reach it).
RESET ROLE;
UPDATE public.medication_requests SET status = 'cancelled'
 WHERE id = '7d000000-0000-0000-0000-00000000000e';

-- Resolve the id AS OWNER (see the note at 43 — a pharmacist cannot SELECT its own dispense row).
SELECT set_config('wumi.t_disp_0e',
  (SELECT d.id::text FROM public.medication_dispenses d
    WHERE d.medication_request_id = '7d000000-0000-0000-0000-00000000000e' LIMIT 1), true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

SELECT results_eq(
  $$SELECT (r ->> 'status'), (r ->> 'prescription_reopened')::boolean, (r ->> 'prescription_status')
      FROM (SELECT public.api_mark_dispense_entered_in_error(
              current_setting('wumi.t_disp_0e')::uuid, 'wrong patient') AS r) s$$,
  $$VALUES ('entered-in-error', false, 'cancelled')$$,
  '(50) ══ REOPEN GUARD ══ correcting a dispense on a PRESCRIBER-CANCELLED script still corrects the '
  'dispense (the record is fixed) but does NOT resurrect the script — reopened:false, still cancelled. '
  'Without this guard a pharmacy could un-cancel a prescription and then dispense it past M1');

RESET ROLE;
SELECT is(
  (SELECT mr.status FROM public.medication_requests mr
    WHERE mr.id = '7d000000-0000-0000-0000-00000000000e'),
  'cancelled',
  '(51) … and the cancelled script is STILL cancelled in the table (asserted RLS-bypassed — the '
  'return payload could lie; the row cannot)');

-- 52. D6-17 "full audit": the REASON is recorded. The AFTER triggers already record THAT the status
--     changed + the actor; this explicit row is the account of WHY (the …0084 idiom).
SELECT results_eq(
  $$SELECT (al.new_data ->> 'op'), (al.new_data ->> 'reason'), (al.new_data ->> 'prescription_reopened')
      FROM authz.audit_log al
     WHERE al.table_name = 'medication_dispenses'
       AND al.new_data ->> 'op' = 'dispense_entered_in_error'
       AND al.new_data ->> 'reason' = 'Wrong strength handed over'$$,
  $$VALUES ('dispense_entered_in_error', 'Wrong strength handed over', 'true')$$,
  '(52) D6-17 full audit: the correction''s REASON is recorded in authz.audit_log (append-only) — the '
  'account of WHY the dispense was withdrawn, not merely THAT it changed');

-- ════════════════════════════════════════════════════════════════════════════
-- (j) 53-59 · D6-24 MY-WORK LIST (…0106) — the four lanes + THE D6-28 BOUNDARY.
-- ════════════════════════════════════════════════════════════════════════════
-- ⚠ This read is DEFINER: it bypasses RLS, so its WHERE is the whole of D6-28 on this path. It
--   projects medication_code_display — safe ONLY because it is scoped to scripts this pharmacy has
--   already CLAIMED (whose drug …0101 already revealed through the audited bracket). 55/56 are the
--   walls; widening that WHERE would rebuild the C2 leak inside an RPC.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

-- Partially fill …000f (10 of 30) so the `partially_filled` lane has a real member.
SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-00000000000f',
     p_quantity_value := 10, p_quantity_unit := 'tablet',
     p_stepup_password := 'DispenseA9!') ->> 'prescription_status'),
  'active',
  '(53) setup for 54: a partial 10 of 30 on …000f leaves it active with a balance owed');

-- 54. THE FOUR LANES, asserted together as a partition. Each is a real, distinct fixture state:
--     …0009 active + no dispense → pending · …000f active + a completed dispense → partially_filled ·
--     …0001 completed → dispensed · …0011 cancelled → declined.
SELECT results_eq(
  $$SELECT r ->> 'id', r ->> 'lane'
      FROM jsonb_array_elements(public.api_get_pharmacy_prescriptions()) r
     WHERE r ->> 'id' IN ('7d000000-0000-0000-0000-000000000009',
                          '7d000000-0000-0000-0000-00000000000f',
                          '7d000000-0000-0000-0000-000000000001',
                          '7d000000-0000-0000-0000-000000000011')
     ORDER BY r ->> 'id'$$,
  $$VALUES ('7d000000-0000-0000-0000-000000000001','dispensed'),
           ('7d000000-0000-0000-0000-000000000009','pending'),
           ('7d000000-0000-0000-0000-00000000000f','partially_filled'),
           ('7d000000-0000-0000-0000-000000000011','declined')$$,
  '(54) D6-24: all FOUR lanes resolve from the DISPENSE ROLLUP — pending / partially_filled / '
  'dispensed / declined. The lanes are a total partition of the 8-value status vocabulary, so no '
  'script this pharmacy holds can be invisible in its own work list');

-- 55. ══ THE D6-28 BOUNDARY ══ An UNCLAIMED script never appears — so its drug name is unreachable
--     through this DEFINER read. This is C2 in a new shape: the RLS boundary does not apply here, the
--     WHERE is. Asserted as ABSENCE, and 54 proves the read is not simply broken.
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(public.api_get_pharmacy_prescriptions()) r
    WHERE r ->> 'id' = '7d000000-0000-0000-0000-000000000010'),
  0,
  '(55) D6-28/D6-39 DENY: an UNCLAIMED script (accepted_by_org IS NULL) is absent from the my-work '
  'list — its drug name is structurally unreachable through this DEFINER read, whose accepted_by_org '
  'filter IS the boundary (RLS does not apply to a DEFINER read)');

-- 56. … and a RIVAL pharmacy's claimed script is absent too (…0007 is held by Pharmacy B).
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(public.api_get_pharmacy_prescriptions()) r
    WHERE r ->> 'id' = '7d000000-0000-0000-0000-000000000007'),
  0,
  '(56) DENY: a script held by Pharmacy B is absent from Pharmacy A''s my-work list — "my work" means '
  'MINE (the DF-49 bypass discipline)');

-- 57. The lane FILTER really filters (a filter that ignored p_filter would pass 54 identically).
SELECT ok(
  (SELECT bool_and(r ->> 'lane' = 'dispensed')
     FROM jsonb_array_elements(public.api_get_pharmacy_prescriptions(p_filter := 'dispensed')) r)
  AND (SELECT count(*) FROM jsonb_array_elements(
         public.api_get_pharmacy_prescriptions(p_filter := 'dispensed')) r) > 0,
  '(57) D6-24: p_filter=''dispensed'' returns ONLY dispensed-lane rows, and returns some — an ignored '
  'filter would pass a bool_and over an empty set vacuously');

-- 58. Search by App-ID narrows to that patient (the D5-31 App-ID-never-a-name convention).
SELECT ok(
  (SELECT count(*) FROM jsonb_array_elements(
     public.api_get_pharmacy_prescriptions(
       p_search := (SELECT pt.app_id FROM public.patients pt
                     WHERE pt.id = '7d000000-0000-0000-0000-0000000000b1'))) r) > 0,
  '(58) D6-24: search by patient App-ID returns that patient''s claimed scripts');

-- 59. DENY: a non-pharmacy caller (the prescribing doctor) → not_a_pharmacy_member, never a silent
--     empty list that reads as "you have no work".
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000d1","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_get_pharmacy_prescriptions()$$,
  'P0001', 'not_a_pharmacy_member',
  '(59) DENY: a non-pharmacy caller (a doctor) → not_a_pharmacy_member — a clear refusal, never a '
  'silent empty list');

-- ════════════════════════════════════════════════════════════════════════════
-- (k) 60-62 · D6-12 RESUME-A-PARTIAL DRAFT + the D6-01 pharmacy directory (…0106/…0107).
-- ════════════════════════════════════════════════════════════════════════════
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

-- 60. ALLOW: the holding pharmacy resumes …000f — 10 of 30 out, so the next dispense CONTINUES
--     episode 1 with a 20 balance (it must NOT open episode 2 and burn a refill — D6-12/H3).
SELECT results_eq(
  $$SELECT (r ->> 'fill_number_next')::int, (r ->> 'balance_this_fill')::numeric,
           (r ->> 'dispensed_this_fill')::numeric, (r ->> 'dispense_count')::int
      FROM (SELECT public.api_get_dispense_draft('7d000000-0000-0000-0000-00000000000f') AS r) s$$,
  $$VALUES (1, 20::numeric, 10::numeric, 1)$$,
  '(60) D6-12 resume: the draft reports the next dispense CONTINUES episode 1 with a 20 balance — a '
  'partial fill must not open episode 2 and burn a refill (H3''s whole point)');

-- 60b. ══ FILLS-WITH-IDS ══ The draft's `dispenses` array surfaces the holding pharmacy's own dispense
--      ROWS WITH their real ids — the substrate the D6-17 "Correct a dispense" affordance acts on (the
--      correction RPC takes a dispense_id, and this array is the ONLY place the pharmacist client
--      surfaces one; the aggregate counts carry none). Org-scoped: 61 denies a RIVAL the whole read, so
--      these ids never cross pharmacies. …000f has exactly one completed dispense by now (53's partial
--      10 of 30). ⚠ The id is resolved AS OWNER into a GUC because a pharmacist cannot SELECT its own
--      dispense row (p_medication_dispenses_select is patient-self) — inlining the lookup as the
--      pharmacist would yield NULL and pass vacuously (the 43/45 lesson, M-025).
RESET ROLE;
SELECT set_config('wumi.t_disp_0f',
  (SELECT d.id::text FROM public.medication_dispenses d
    WHERE d.medication_request_id = '7d000000-0000-0000-0000-00000000000f' LIMIT 1), true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

SELECT results_eq(
  $$SELECT e ->> 'id', e ->> 'status', (e ->> 'quantity_value')::numeric
      FROM jsonb_array_elements(
        public.api_get_dispense_draft('7d000000-0000-0000-0000-00000000000f') -> 'dispenses') e$$,
  $$VALUES (current_setting('wumi.t_disp_0f'), 'completed', 10::numeric)$$,
  '(60b) FILLS-WITH-IDS: api_get_dispense_draft''s `dispenses` array surfaces the holding pharmacy''s '
  'own dispense ROW with its REAL id (matched against the owner-resolved id) + status + quantity — the '
  'substrate the D6-17 correction affordance needs. The correction RPC is reachable end-to-end only '
  'because this id is surfaced; 61 proves the read (and so these ids) is org-scoped');

-- 60c. ══ PRESCRIBED UNIT ══ The draft carries the unit the prescriber wrote the dose in, so the
--      dispense screen never has to read medication_requests itself (RLS refuses that to a
--      pharmacist, which made every workstation dispense fail on `unit_mismatch`). The fixture
--      declares no dose unit, so the key must EXIST and be NULL — not absent, and not invented.
SELECT results_eq(
  $$SELECT (r ? 'prescribed_unit'), (r ->> 'prescribed_unit') IS NULL
      FROM (SELECT public.api_get_dispense_draft('7d000000-0000-0000-0000-00000000000f') AS r) s$$,
  $$VALUES (true, true)$$,
  '(60c) the draft exposes prescribed_unit (NULL when the script declares none) — the authorised '
  'source the workstation dispense form reads instead of the RLS-refused table read');

-- 61. DENY: a non-holding pharmacy cannot read the draft (bypass-tested, not just the happy path).
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_get_dispense_draft('7d000000-0000-0000-0000-00000000000f')$$,
  'P0001', 'not_authorized',
  '(61) DENY: pharmacist B cannot read the dispense draft of a script Pharmacy A holds — the SAME '
  'holding-org predicate …0105 dispenses with (D6-30)');

-- 62. The directory lists PHARMACIES only. A lab facility leaking into the pharmacy picker would let a
--     prescriber address a prescription to a lab, which no pharmacy would ever see.
SELECT ok(
  (SELECT count(*) FROM jsonb_array_elements(public.api_list_pharmacy_facilities()) f
    WHERE (f ->> 'id')::uuid IN ('7d000000-0000-0000-0000-0000000000f1',
                                 '7d000000-0000-0000-0000-0000000000f2')) = 2
  AND (SELECT count(*) FROM jsonb_array_elements(public.api_list_pharmacy_facilities()) f
        JOIN public.facilities fac ON fac.id = (f ->> 'id')::uuid
       WHERE fac.type <> 'pharmacy') = 0,
  '(62) D6-01 (…0107): the directory lists BOTH test pharmacies and ZERO non-pharmacy facilities — a '
  'lab leaking into the pharmacy picker would let a prescriber address a script nobody can fill');

-- ════════════════════════════════════════════════════════════════════════════
-- (l) 63-67 · D6-21 — THE DISPENSE, REFLECTED IN THE PATIENT'S RECORD (…0108). RX-04 SC3.
--     Read as the PATIENT (their own timeline), not as the pharmacy.
-- ════════════════════════════════════════════════════════════════════════════
-- ⚠ WHICH OF THESE ACTUALLY MEASURE THE BRANCH — MEASURED, NOT ASSUMED. Reverting api_get_my_timeline
--   to its …0073 definition (the …0108 branch removed; confirmed gone in pg_proc) turns 63, 64 and 67
--   RED — and leaves 65 and 66 GREEN. That is not a flaw, it is the shape of the thing: 65 ("a
--   corrected dispense is absent") and 66 ("a vault-blocked dispense is absent") are ABSENCE
--   assertions, and everything is absent when the branch does not exist. So 63/64/67 are their
--   ANTI-VACUITY PARTNERS — without them, 65/66 would pass forever on a projection that never shipped
--   (the 06-05 guard-23b lesson, M-025). Stated rather than implied.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);

-- 63. A COMPLETED dispense surfaces, typed 'medication_dispense'. p_types is exercised too, so the
--     new entry_type round-trips through the RPC's own filter (the client sends it for the type chips).
SELECT ok(
  (SELECT count(*) FROM jsonb_array_elements(
      public.api_get_my_timeline(p_types := ARRAY['medication_dispense'], p_limit := 200)) e
    WHERE e ->> 'entry_type' = 'medication_dispense') > 0,
  '(63) D6-21/SC3: a dispensed medication surfaces in the patient''s OWN timeline as a '
  '''medication_dispense'' entry — and the new entry_type round-trips through the p_types filter');

-- 64. ══ THE ONE THAT MADE THIS BRANCH NECESSARY ══ A PARTIAL fill surfaces even though its script is
--     still `active`. …0073 UNIONs medication_requestS, not dispenseS, so before …0108 a patient who
--     collected 10 of their 30 tablets saw NOTHING saying so — the script's status-flip never fires on
--     a partial fill (D6-12/H3), so the fill was invisible until (and unless) the script completed.
SELECT results_eq(
  $$SELECT (SELECT mr.status FROM public.medication_requests mr
             WHERE mr.id = '7d000000-0000-0000-0000-00000000000f'),
           (SELECT count(*)::int FROM jsonb_array_elements(
              public.api_get_my_timeline(p_types := ARRAY['medication_dispense'], p_limit := 200)) e
             JOIN public.medication_dispenses d ON d.id = (e ->> 'resource_id')::uuid
            WHERE d.medication_request_id = '7d000000-0000-0000-0000-00000000000f')$$,
  $$VALUES ('active', 1)$$,
  '(64) D6-12+D6-21: a PARTIAL-fill dispense surfaces while its prescription is STILL `active` — the '
  'reason a medication_dispenses projection source is needed at all (the script''s own status-flip '
  'never fires on a partial fill, so the fill would otherwise be invisible in the record)');

-- 65. D6-17: a CORRECTED dispense NEVER surfaces. …000d and …000e each carry an entered-in-error row
--     (corrected at 45 and 50); neither may appear. The row still EXISTS (46) — it just leaves the
--     record, which is exactly what a correction is for.
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(
      public.api_get_my_timeline(p_types := ARRAY['medication_dispense'], p_limit := 200)) e
    WHERE (e ->> 'resource_id')::uuid IN (current_setting('wumi.t_disp_0d')::uuid,
                                          current_setting('wumi.t_disp_0e')::uuid)),
  0,
  '(65) D6-17: an ENTERED-IN-ERROR dispense never surfaces in the patient''s record — the row and its '
  'audit trail stay in the table (46), but the corrected claim leaves the record');

-- 66-67. ══ PARENT-VAULT PARITY (D6-11/31, T-06-37) ══ A dispense is not vaultable in its own right,
--        so it inherits its PARENT prescription's masking. Without this, vaulting a prescription would
--        hide the script while its dispense still announced the drug in the same list — defeating the
--        Vault for exactly the records patients vault. 67 is 66's DISCRIMINATOR: "the row is absent"
--        passes identically if the read is simply broken (M-025 — the 06-05 guard-23b lesson).
RESET ROLE;
INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
VALUES ('7d000000-0000-0000-0000-0000000000b1','medication_request','7d000000-0000-0000-0000-00000000000f');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);

SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(
      public.api_get_my_timeline(p_types := ARRAY['medication_dispense'], p_limit := 200)) e
     JOIN public.medication_dispenses d ON d.id = (e ->> 'resource_id')::uuid
    WHERE d.medication_request_id = '7d000000-0000-0000-0000-00000000000f'),
  0,
  '(66) T-06-37 DENY: once the PARENT prescription is vaulted (and locked), its dispense DISAPPEARS '
  'from the timeline — a dispense inherits its parent''s masking, so vaulting a script cannot leave '
  'the fill announcing the drug beside it');

-- 67. …and a live Vault grant resolves it in place — proving 66 measured the MASK, not a broken read.
RESET ROLE;
INSERT INTO public.vault_grants (patient_id, expires_at)
VALUES ('7d000000-0000-0000-0000-0000000000b1', now() + interval '10 minutes');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);

SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(
      public.api_get_my_timeline(p_types := ARRAY['medication_dispense'], p_limit := 200)) e
     JOIN public.medication_dispenses d ON d.id = (e ->> 'resource_id')::uuid
    WHERE d.medication_request_id = '7d000000-0000-0000-0000-00000000000f'),
  1,
  '(67) …and once the patient UNLOCKS the Vault the dispense resolves in place — the discriminator '
  'for 66 (an absence proves nothing if the read was broken); masking, not deletion');

-- ════════════════════════════════════════════════════════════════════════════
-- (m) 68-70 · THE FAIL-CLOSED CONTRACT — PROVEN BY MUTATION, NOT ASSERTED.
-- ════════════════════════════════════════════════════════════════════════════
-- Kept LAST (the rename is destructive; ROLLBACK undoes it). THIS is the assertion that catches a
-- future edit which "hardens" this gate into an `EXCEPTION WHEN OTHERS THEN <dispense anyway>`:
-- every other test in this file would still pass, because the dispense would simply proceed on a
-- cheerful all_clear over a check that NEVER RAN. …0104/…0111 has no exception handler BY DESIGN so
-- that this RPC can catch the propagation and REFUSE; 69 proves the refusal is real, and 70 proves
-- the refusal did not quietly write anyway.
--
-- 68 is the anti-vacuity partner: without it, 69 could pass for the wrong reason — a call that was
-- already broken raises too, and would tell us nothing (the 06-05 "guard 23b" lesson, M-025).
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

-- …000b is the only script still carrying a dispensable balance by this point (15 of 30 out; every
-- other fixture is completed, refill-exhausted or corrected). Both 68 and 69 use it, so 69 breaks
-- EXACTLY the call 63 just proved green — same script, same quantity, same actor. Only the reference
-- layer moves.
SELECT is(
  (public.api_dispense_medication(
     p_medication_request_id := '7d000000-0000-0000-0000-00000000000b',
     p_quantity_value := 5, p_quantity_unit := 'tablet',
     p_idempotency_key := 'idem-7d-0b-anti', p_stepup_password := 'DispenseA9!') ->> 'dispensed'),
  'true',
  '(68) anti-vacuity for 69: with the reference layer INTACT this exact call DISPENSES');

RESET ROLE;
ALTER TABLE public.drug_interactions RENAME TO drug_interactions_mutated;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7d000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);

-- 69. ══ THE PROOF ══ With drug_interactions gone the safety compute CANNOT run: it raises 42P01,
--     which PROPAGATES (it has no handler), and this RPC converts it into a REFUSAL. It does NOT
--     dispense. The deliberate inverse of the Phase-4 fail-OPEN bug (e02d71f).
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '7d000000-0000-0000-0000-00000000000b',
      p_quantity_value := 5, p_quantity_unit := 'tablet',
      p_idempotency_key := 'idem-7d-0b-mutated', p_stepup_password := 'DispenseA9!')$$,
  'P0001', 'safety_check_failed',
  '(69) ══ FAIL-CLOSED PROOF (mutation) ══ break the reference layer and the dispense REFUSES — it '
  'never dispenses blind on an all_clear from a check that could not run');

-- 70. … and the refusal wrote NOTHING. A gate that raises but has already inserted is not a gate.
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.medication_dispenses
    WHERE idempotency_key = 'idem-7d-0b-mutated'),
  0,
  '(70) … and the fail-closed refusal wrote NO dispense row (asserted RLS-bypassed)');

SELECT * FROM finish();

ROLLBACK;
