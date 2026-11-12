-- ════════════════════════════════════════════════════════════════════════════
-- Phase-5 Labs Vertical — RESULT ENTRY gate (LAB-03, D5-06/08/09/11/18) · GREENED 05-06.
-- Flipped from the Wave-0 skip stub (Plan 05-01) now that the per-observation range/
-- interpretation/link columns (…0080), the panel_components + lipid LOINCs + analyte_value_sets
-- (…0081), and the get-or-create-report + upsert + amend RPCs (…0082) exist.
--
-- Proves (every ALLOW paired with its DENY/bypass — DF-49 "test the bypass, not the mechanism"):
--   • C4 get-or-create — a held order gets EXACTLY ONE lab-owned draft report (idempotent: a 2nd
--       call returns the SAME id); a caller NOT holding the order (another lab) AND a non-lab caller
--       are both DENIED. The minimal specimen note round-trips ENCRYPTED (C12).
--   • INTERPRETATION (D5-09) — a unit-matched quantity computes H / L / N server-side.
--   • UNIT-MISMATCH GUARD (footguns, D5-11) — reference_range_unit <> value_unit ⇒ NO auto-flag
--       (interpretation stays NULL); an interpretation is never fabricated across incompatible units.
--   • CANONICAL CRITICAL MARKER (C11) — a manual critical stores DIRECTIONAL 'LL'/'HH' and the
--       result_critical predicate is TRUE; a bare 'A' (NOT overridden) is NOT critical.
--   • OVERRIDE (D5-09) — a lab override sets interpretation_overridden=true + the chosen code.
--   • p_note (C12) — a per-analyte note round-trips to observations.note_cipher (bytea).
--   • AMEND (D5-18) — flips the SAME row's value + status='amended' with an old→new UPDATE audit row
--       (never a new row, never a DELETE).
--   • CODED ANSWER (C15) — a value_type='codeable' observation written with a seeded
--       analyte_value_sets answer inserts cleanly (the composite FK resolves).
--   • AUTHORITY DENY — a non-holding lab AND a non-lab caller cannot write results (not_authorized).
--
-- Analog: clinical_write_rpc_test.sql (write-RPC harness + JWT switch + side-effect asserts) +
-- lab_claim_test.sql (fixed-UUID lab cohort). Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud
-- via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(25);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained). A bare auth.users insert fires the signup trigger → an ACTIVE
-- user_coarse_roles row, so is_active() is true for every fixture user.
--   5a…01 Lab A tech @ Lab A (5f…01) — HOLDS order o1 (the result-entry actor)
--   5a…02 Lab B tech @ Lab B (5f…02) — does NOT hold o1 (order-holding DENY)
--   5d…01 ordering DOCTOR @ clinic (5f…09) — a non-lab caller (authority DENY)
--   5b…01 patient (user 5c…01) · order o1 (55…a1) accepted by Lab A.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','5a000000-0000-0000-0000-000000000001','authenticated','authenticated','result_labA_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','5a000000-0000-0000-0000-000000000002','authenticated','authenticated','result_labB_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','5d000000-0000-0000-0000-000000000001','authenticated','authenticated','result_ordering_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','5c000000-0000-0000-0000-000000000001','authenticated','authenticated','result_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('5f000000-0000-0000-0000-000000000001','Result Test — Lab A','lab'),
  ('5f000000-0000-0000-0000-000000000002','Result Test — Lab B','lab'),
  ('5f000000-0000-0000-0000-000000000009','Result Test — Ordering Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001','lab_technician'),
  ('5a000000-0000-0000-0000-000000000002','5f000000-0000-0000-0000-000000000002','lab_technician'),
  ('5d000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','doctor');   -- NOT a lab member

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('5b000000-0000-0000-0000-000000000001','5c000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Result', 'Patient', 'male', '1985-05-05');

-- The ordering provider's encounter (recorded_by resolves the order's provider link).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('5e000000-0000-0000-0000-000000000001','5b000000-0000-0000-0000-000000000001',
        '5f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),
        '5d000000-0000-0000-0000-000000000001');

-- Order o1 — ACCEPTED by Lab A (a CMP so glucose/BUN/Na/ALT components are in the panel map).
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_system, code_code, code_display,
   reason_narrative_cipher, fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('55000000-0000-0000-0000-0000000000a1','5b000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','5e000000-0000-0000-0000-000000000001','active','order',
   'http://loinc.org','24323-8','Comprehensive metabolic 2000 panel',
   authz.encrypt_phi('Metabolic workup'),'lab','global','5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001', now() - interval '2 hours');

-- A second order, for the coded-value case below. G-67 refuses an analyte the panel does not contain,
-- and the metabolic panel has no codeable analyte: HBsAg is its own single-analyte panel (5195-3).
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_system, code_code, code_display,
   fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('55000000-0000-0000-0000-0000000000a2','5b000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','5e000000-0000-0000-0000-000000000001','active','order',
   'http://loinc.org','5195-3','Hepatitis B surface antigen',
   'lab','global','5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001', now() - interval '2 hours');

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) C4 — api_get_or_create_lab_diagnostic_report (idempotent draft + specimen + DENY).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;

-- ── As Lab A (holds o1): create the draft report (+ minimal specimen, C12). ──
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.rpt',
  public.api_get_or_create_lab_diagnostic_report(
    '55000000-0000-0000-0000-0000000000a1', now(), 'blood', 'Fasting sample; slight hemolysis noted')::text, true);

-- 1. ALLOW — a held order yields a draft report id.
SELECT ok(
  current_setting('wumi.rpt') IS NOT NULL AND current_setting('wumi.rpt') <> '',
  '(1) C4 ALLOW: a held order yields exactly one lab-owned draft diagnostic_reports id');

-- 2. IDEMPOTENT — a second call returns the SAME report id (never a duplicate).
SELECT is(
  public.api_get_or_create_lab_diagnostic_report('55000000-0000-0000-0000-0000000000a1', NULL, NULL, NULL)::text,
  current_setting('wumi.rpt'),
  '(2) C4 idempotent: a second get-or-create returns the SAME draft report id');

RESET ROLE;

-- 3. …and there is EXACTLY ONE report row for the order (not two).
SELECT is(
  (SELECT count(*)::int FROM public.diagnostic_reports WHERE service_request_id = '55000000-0000-0000-0000-0000000000a1'),
  1,
  '(3) C4 idempotent: exactly ONE diagnostic_reports row exists for the held order');

-- 4. C12 — the minimal specimen persisted; specimen_note is ENCRYPTED and decrypts back.
SELECT ok(
  (SELECT specimen_type FROM public.diagnostic_reports WHERE id = current_setting('wumi.rpt')::uuid) = 'blood'
  AND (SELECT authz.decrypt_phi(specimen_note_cipher) FROM public.diagnostic_reports WHERE id = current_setting('wumi.rpt')::uuid)
      = 'Fasting sample; slight hemolysis noted',
  '(4) C12: the report specimen_type persists and specimen_note round-trips ENCRYPTED (bytea)');

-- 4b (W-7). the specimen READS BACK via api_get_lab_specimen (draft survives restart, …0094): the type +
--     collected_at + the DECRYPTED note round-trip. Invoked as the holding lab (Lab A).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.spec',
  public.api_get_lab_specimen('55000000-0000-0000-0000-0000000000a1')::text, true);
RESET ROLE;
SELECT ok(
  (current_setting('wumi.spec')::jsonb ->> 'specimen_type') = 'blood'
  AND (current_setting('wumi.spec')::jsonb ->> 'specimen_note') = 'Fasting sample; slight hemolysis noted'
  AND (current_setting('wumi.spec')::jsonb ->> 'collected_at') IS NOT NULL
  AND (current_setting('wumi.spec')::jsonb ->> 'report_id') = current_setting('wumi.rpt'),
  '(4b) W-7: api_get_lab_specimen reads the specimen back — type + collected_at + the DECRYPTED note round-trip (draft survives restart)');

-- 5. DENY — Lab B does NOT hold o1 → get-or-create refused.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_or_create_lab_diagnostic_report('55000000-0000-0000-0000-0000000000a1', NULL, NULL, NULL)$$,
  'P0001', 'not_authorized',
  '(5) C4 DENY: a lab NOT holding the order cannot create/open its report (order-holding gate, DF-49)');

-- 6. DENY — the ordering doctor (non-lab caller) → get-or-create refused.
SELECT set_config('request.jwt.claims',
  '{"sub":"5d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_or_create_lab_diagnostic_report('55000000-0000-0000-0000-0000000000a1', NULL, NULL, NULL)$$,
  'P0001', 'not_authorized',
  '(6) C4 DENY: a non-lab caller (ordering doctor) cannot create/open the report');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) Interpretation compute (D5-09) + the footguns unit guard (D5-11).
--     As Lab A, upsert one result line per interpretation case (distinct component codes so each is
--     its own row) and capture the ids; assert the stored interpretation as superuser.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- BELOW range → 'L' (glucose 60 in 70–99 mg/dL) + a per-analyte note (C12, checked below).
SELECT set_config('wumi.obs_l',
  public.api_upsert_result_observation(
    '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
    'http://loinc.org','1558-6','Glucose', 'quantity', 60, NULL, NULL, NULL, NULL, NULL, NULL,
    'mg/dL', 70, 99, 'mg/dL', false, NULL, 'Repeat fasting glucose recommended')::text, true);

-- ABOVE range → 'H' (ALT 90 in 7–56 U/L).
SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
  'http://loinc.org','1742-6','ALT', 'quantity', 90, NULL, NULL, NULL, NULL, NULL, NULL,
  'U/L', 7, 56, 'U/L', false, NULL, NULL);

-- WITHIN range → 'N' (sodium 140 in 135–145 mmol/L).
SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
  'http://loinc.org','2951-2','Sodium', 'quantity', 140, NULL, NULL, NULL, NULL, NULL, NULL,
  'mmol/L', 135, 145, 'mmol/L', false, NULL, NULL);

-- UNIT MISMATCH → NO auto-flag (potassium 4.0 mmol/L vs range unit mEq/L → NULL, not 'N').
SELECT set_config('wumi.obs_mismatch',
  public.api_upsert_result_observation(
    '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
    'http://loinc.org','2823-3','Potassium', 'quantity', 4.0, NULL, NULL, NULL, NULL, NULL, NULL,
    'mmol/L', 3.5, 5.1, 'mEq/L', false, NULL, NULL)::text, true);

-- MANUAL CRITICAL → directional 'LL' (BUN 5, manual critical, below 7–20 mg/dL).
SELECT set_config('wumi.obs_crit',
  public.api_upsert_result_observation(
    '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
    'http://loinc.org','3094-0','BUN', 'quantity', 5, NULL, NULL, NULL, NULL, NULL, NULL,
    'mg/dL', 7, 20, 'mg/dL', true, NULL, NULL)::text, true);

-- OVERRIDE → interpretation_overridden=true (AST 30 would be 'N' in 10–40 U/L; lab overrides to 'H').
SELECT set_config('wumi.obs_ovr',
  public.api_upsert_result_observation(
    '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
    'http://loinc.org','1920-8','AST', 'quantity', 30, NULL, NULL, NULL, NULL, NULL, NULL,
    'U/L', 10, 40, 'U/L', false, 'H', NULL)::text, true);

-- CODED (C15) → HBsAg value_type='codeable' with the seeded urn:wumi:lab-answer 'reactive' answer.
-- It rides its own order (5195-3) because HBsAg is not an analyte of the metabolic panel (G-67).
SELECT set_config('wumi.rpt_coded',
  public.api_get_or_create_lab_diagnostic_report(
    '55000000-0000-0000-0000-0000000000a2', NULL, NULL, NULL)::text, true);
SELECT set_config('wumi.obs_coded',
  public.api_upsert_result_observation(
    '55000000-0000-0000-0000-0000000000a2', current_setting('wumi.rpt_coded')::uuid,
    'http://loinc.org','5195-3','HBsAg', 'codeable', NULL, NULL, NULL, NULL,
    'urn:wumi:lab-answer','reactive','Reactive',
    NULL, NULL, NULL, NULL, false, NULL, NULL)::text, true);

RESET ROLE;

SELECT is(
  (SELECT interpretation FROM public.observations WHERE id = current_setting('wumi.obs_l')::uuid),
  'L',
  '(7) a unit-matched quantity BELOW its range computes interpretation L');

SELECT is(
  (SELECT interpretation FROM public.observations
     WHERE diagnostic_report_id = current_setting('wumi.rpt')::uuid AND code_code = '1742-6' LIMIT 1),
  'H',
  '(8) a unit-matched quantity ABOVE its range computes interpretation H');

SELECT is(
  (SELECT interpretation FROM public.observations
     WHERE diagnostic_report_id = current_setting('wumi.rpt')::uuid AND code_code = '2951-2' LIMIT 1),
  'N',
  '(9) a unit-matched quantity WITHIN its range computes interpretation N');

-- 10. UNIT-MISMATCH GUARD (the genuine negative) — the flag is NULL, NOT a fabricated 'N'.
SELECT is(
  (SELECT interpretation FROM public.observations WHERE id = current_setting('wumi.obs_mismatch')::uuid),
  NULL::text,
  '(10) UNIT MISMATCH (range mEq/L vs value mmol/L) → NO auto-flag (interpretation NULL, footguns short-circuit)');

-- 11. MANUAL CRITICAL → directional 'LL'.
SELECT is(
  (SELECT interpretation FROM public.observations WHERE id = current_setting('wumi.obs_crit')::uuid),
  'LL',
  '(11) a manual critical below range stores the DIRECTIONAL critical code LL (never a bare A)');

-- 12. CANONICAL result_critical (C11) is TRUE for the LL row.
SELECT ok(
  (SELECT (interpretation IN ('LL','HH') OR (interpretation_overridden AND interpretation = 'A'))
     FROM public.observations WHERE id = current_setting('wumi.obs_crit')::uuid),
  '(12) C11 canonical marker: interpretation IN (LL,HH) OR (overridden AND A) is TRUE for the critical row');

-- 13. OVERRIDE sets interpretation_overridden=true + stores the chosen code.
SELECT ok(
  (SELECT interpretation_overridden AND interpretation = 'H'
     FROM public.observations WHERE id = current_setting('wumi.obs_ovr')::uuid),
  '(13) a lab override sets interpretation_overridden=true and stores the chosen code');

-- 14. BARE 'A' (NOT overridden) is NOT critical (C11) — insert one directly and assert the predicate is FALSE.
INSERT INTO public.observations (id, patient_id, status, code_system, code_code, code_display,
  value_type, value_quantity, value_unit, interpretation, interpretation_overridden)
VALUES ('50000000-0000-0000-0000-0000000000aa','5b000000-0000-0000-0000-000000000001','preliminary',
  'http://loinc.org','1988-5','CRP','quantity',8,'mg/L','A', false);
SELECT ok(
  NOT (SELECT (interpretation IN ('LL','HH') OR (interpretation_overridden AND interpretation = 'A'))
         FROM public.observations WHERE id = '50000000-0000-0000-0000-0000000000aa'),
  '(14) C11: a bare A (interpretation_overridden=false) is abnormal but NOT critical');

-- 15. p_note → note_cipher (C12): the glucose line carried a note; it decrypts back (bytea round-trip).
SELECT ok(
  (SELECT note_cipher IS NOT NULL AND authz.decrypt_phi(note_cipher) = 'Repeat fasting glucose recommended'
     FROM public.observations WHERE id = current_setting('wumi.obs_l')::uuid),
  '(15) C12: a per-analyte p_note round-trips to observations.note_cipher (encrypted bytea)');

-- 16. CODED (C15) — the codeable observation inserted cleanly with the seeded answer (FK resolved).
SELECT ok(
  (SELECT value_type = 'codeable' AND value_codeable_system = 'urn:wumi:lab-answer' AND value_codeable_code = 'reactive'
     FROM public.observations WHERE id = current_setting('wumi.obs_coded')::uuid),
  '(16) C15: a value_type=codeable observation with a seeded analyte_value_sets answer inserts cleanly (FK resolves)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) AMEND (D5-18) — in-place value flip → status='amended' + an old→new UPDATE audit row.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_amend_observation(current_setting('wumi.obs_l')::uuid, 95, NULL, NULL, NULL, NULL, NULL, NULL);
RESET ROLE;

-- 17. the SAME row's value is flipped + status='amended'.
SELECT ok(
  (SELECT value_quantity = 95 AND status = 'amended'
     FROM public.observations WHERE id = current_setting('wumi.obs_l')::uuid),
  '(17) AMEND flips the SAME observation''s value (60→95) + status=amended (in place)');

-- 18. the amend produced an old→new UPDATE audit row AND the row still exists exactly once (no new row, no DELETE).
SELECT ok(
  EXISTS (
    SELECT 1 FROM authz.audit_log
    WHERE table_name = 'observations' AND row_pk = current_setting('wumi.obs_l')::uuid AND action = 'UPDATE'
      AND old_data->>'status' <> 'amended' AND new_data->>'status' = 'amended'
      AND old_data->>'value_quantity' <> new_data->>'value_quantity'
  )
  AND (SELECT count(*)::int FROM public.observations WHERE id = current_setting('wumi.obs_l')::uuid) = 1,
  '(18) AMEND wrote an old→new UPDATE audit row and left exactly ONE observation row (not a new row, not a DELETE)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c2) W-3 — AMEND must RECOMPUTE the interpretation (the 90→900 missed-critical guard), while PRESERVING
--      a manual override + directional criticals. Sodium was 140 → 'N' (test 9); obs_ovr is overridden 'H'.
-- ══════════════════════════════════════════════════════════════════════════════
-- Capture sodium's id (superuser, RLS-bypassed), amend it UP to 900 (>145) as Lab A → must flip to 'H'.
SELECT set_config('wumi.obs_na',
  (SELECT id::text FROM public.observations
     WHERE diagnostic_report_id = current_setting('wumi.rpt')::uuid AND code_code = '2951-2' LIMIT 1), true);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_amend_observation(current_setting('wumi.obs_na')::uuid, 900, NULL, NULL, NULL, NULL, NULL, NULL);
RESET ROLE;

-- 18b. AMEND recomputes: Na 140 (N) amended to 900 (>145) flips to 'H' — NOT the stale 'N' (missed critical).
SELECT is(
  (SELECT interpretation FROM public.observations WHERE id = current_setting('wumi.obs_na')::uuid),
  'H',
  '(18b) W-3: AMEND recomputes interpretation — Na 140(N) amended to 900 (>145) flips to H, not stale N');

-- 18c. AMEND PRESERVES a manual override: obs_ovr (AST overridden 'H') amended to 25 (auto would be 'N' in
--      10–40) STAYS 'H' with interpretation_overridden=true — a lab override is never auto-clobbered.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_amend_observation(current_setting('wumi.obs_ovr')::uuid, 25, NULL, NULL, NULL, NULL, NULL, NULL);
RESET ROLE;
SELECT ok(
  (SELECT interpretation = 'H' AND interpretation_overridden
     FROM public.observations WHERE id = current_setting('wumi.obs_ovr')::uuid),
  '(18c) W-3: AMEND preserves a manual override — an overridden H stays H (not recomputed to N)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) AUTHORITY DENY — a non-holding lab AND a non-lab caller cannot write results (DF-49).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;

-- 19. Lab B (does NOT hold o1) upsert → not_authorized (order-holding + observation.write gate).
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_upsert_result_observation(
      '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
      'http://loinc.org','1558-6','Glucose','quantity', 88, NULL, NULL, NULL, NULL, NULL, NULL,
      'mg/dL', 70, 99, 'mg/dL', false, NULL, NULL)$$,
  'P0001', 'not_authorized',
  '(19) DENY: a lab NOT holding the order cannot upsert a result (not_authorized)');

-- 20. the ordering doctor (non-lab, no observation.write at the lab org) upsert → not_authorized.
SELECT set_config('request.jwt.claims',
  '{"sub":"5d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_upsert_result_observation(
      '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
      'http://loinc.org','1558-6','Glucose','quantity', 88, NULL, NULL, NULL, NULL, NULL, NULL,
      'mg/dL', 70, 99, 'mg/dL', false, NULL, NULL)$$,
  'P0001', 'not_authorized',
  '(20) DENY: a non-lab caller (ordering doctor) cannot upsert a result at the lab org');

RESET ROLE;

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) I-9 + I-4 — free-text dedupe on re-save + the per-order report UNIQUE.
-- ══════════════════════════════════════════════════════════════════════════════
-- I-9: a free-text (NULL code) line DEDUPES on re-save (keyed on its stable display) — two saves, ONE row.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
  NULL, NULL, 'Manual visual inspection', 'string', NULL, 'clear', NULL, NULL, NULL, NULL, NULL,
  NULL, NULL, NULL, NULL, false, NULL, NULL);
SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
  NULL, NULL, 'Manual visual inspection', 'string', NULL, 'clear and colorless', NULL, NULL, NULL, NULL, NULL,
  NULL, NULL, NULL, NULL, false, NULL, NULL);
RESET ROLE;

-- 21. exactly ONE free-text row for that display (the re-save UPDATEd, it did not append a duplicate).
SELECT is(
  (SELECT count(*)::int FROM public.observations
     WHERE diagnostic_report_id = current_setting('wumi.rpt')::uuid
       AND code_code IS NULL AND code_display = 'Manual visual inspection'),
  1,
  '(21) I-9: a free-text (NULL code) line re-saved with the same display UPDATEs the same row (deduped, not appended)');

-- 22. I-4 — a DIRECT insert of a SECOND report for the same (order, org) is rejected by the partial UNIQUE
--     (the get-or-create is idempotent; this proves a bypass cannot create a duplicate per-order draft).
SELECT throws_ok(
  $$INSERT INTO public.diagnostic_reports (patient_id, organization_id, service_request_id, status)
      VALUES ('5b000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001','55000000-0000-0000-0000-0000000000a1','registered')$$,
  '23505', NULL,
  '(22) I-4: a duplicate (service_request_id, organization_id) diagnostic_reports insert is rejected by the partial UNIQUE');

SELECT * FROM finish();

ROLLBACK;
