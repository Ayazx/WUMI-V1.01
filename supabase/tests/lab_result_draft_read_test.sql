-- ════════════════════════════════════════════════════════════════════════════
-- Phase-5 Labs Vertical — DRAFT RE-HYDRATION READ (LAB-03, migration …0090).
-- Proves public.api_get_lab_result_draft — the READ side that lets a re-opened draft survive a full
-- app restart: the holding lab reads back EXACTLY the observations it already entered (…0082), so the
-- grid re-hydrates its values / units / ranges / interpretations / DECRYPTED notes / coded answers.
--
-- Every ALLOW paired with its DENY/bypass (DF-49 "test the bypass, not the mechanism" — the
-- incident log 2026-07-12 lesson: INVOKE the PUBLIC wrapper, not the mechanism):
--   • ALLOW — the HOLDING lab reads its report's observations back (shape + typed values + the
--       per-analyte note DECRYPTED to plaintext + a coded answer).
--   • NO-REGRESSION — a fresh draft report with NO observations returns '[]' (never NULL, never an error).
--   • DENY — a lab NOT holding the report AND a non-lab caller are both refused (not_authorized) —
--       the SAME order-holding gate the …0082 upsert writes with.
--
-- Analog: result_entry_test.sql (the fixture cohort + JWT impersonation + the exact seeded codes) +
-- lab_order_detail_test.sql (the audited-read DENY shape). Transaction-wrapped (BEGIN/ROLLBACK) → safe
-- on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(8);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained; the exact cohort + seeded codes result_entry_test uses).
--   5a…01 Lab A tech @ Lab A (5f…01) — HOLDS orders o1 + o2 (the result-entry actor / reader)
--   5a…02 Lab B tech @ Lab B (5f…02) — does NOT hold o1 (order-holding DENY)
--   5d…01 ordering DOCTOR @ clinic (5f…09) — a non-lab caller (authority DENY)
--   5b…01 patient (user 5c…01) · order o1 (…a1) with entered results · order o2 (…a2) empty draft.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','5a000000-0000-0000-0000-000000000001','authenticated','authenticated','draftread_labA_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','5a000000-0000-0000-0000-000000000002','authenticated','authenticated','draftread_labB_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','5d000000-0000-0000-0000-000000000001','authenticated','authenticated','draftread_ordering_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','5c000000-0000-0000-0000-000000000001','authenticated','authenticated','draftread_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('5f000000-0000-0000-0000-000000000001','Draft-Read Test — Lab A','lab'),
  ('5f000000-0000-0000-0000-000000000002','Draft-Read Test — Lab B','lab'),
  ('5f000000-0000-0000-0000-000000000009','Draft-Read Test — Ordering Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001','lab_technician'),
  ('5a000000-0000-0000-0000-000000000002','5f000000-0000-0000-0000-000000000002','lab_technician'),
  ('5d000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','doctor');   -- NOT a lab member

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('5b000000-0000-0000-0000-000000000001','5c000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Draft', 'Reader', 'male', '1985-05-05');

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('5e000000-0000-0000-0000-000000000001','5b000000-0000-0000-0000-000000000001',
        '5f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),
        '5d000000-0000-0000-0000-000000000001');

-- o1 — a CMP ACCEPTED by Lab A (the report gets observations below).
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_system, code_code, code_display,
   reason_narrative_cipher, fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('55000000-0000-0000-0000-0000000000a1','5b000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','5e000000-0000-0000-0000-000000000001','active','order',
   'http://loinc.org','24323-8','Comprehensive metabolic 2000 panel',
   authz.encrypt_phi('Metabolic workup'),'lab','global','5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001', now() - interval '2 hours'),
-- o2 — a second CMP ACCEPTED by Lab A, whose draft report stays EMPTY (the no-regression case).
  ('55000000-0000-0000-0000-0000000000a2','5b000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','5e000000-0000-0000-0000-000000000001','active','order',
   'http://loinc.org','24323-8','Comprehensive metabolic 2000 panel',
   authz.encrypt_phi('Follow-up panel'),'lab','global','5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001', now() - interval '1 hour'),
-- o3 — HBsAg's own single-analyte panel. G-67 refuses an analyte the ordered panel does not
-- contain, and the metabolic panel has no codeable analyte.
  ('55000000-0000-0000-0000-0000000000a3','5b000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','5e000000-0000-0000-0000-000000000001','active','order',
   'http://loinc.org','5195-3','Hepatitis B surface antigen',
   authz.encrypt_phi('Hepatitis screen'),'lab','global','5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001', now() - interval '30 minutes');

-- ══════════════════════════════════════════════════════════════════════════════
-- Seed the draft: as Lab A, create both reports + enter TWO observations on o1's report
-- (a quantity WITH a per-analyte note + a coded HBsAg answer), leaving o2's report empty.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- o1 report id → wumi.rpt ; o2 report id → wumi.rpt2 (empty).
SELECT set_config('wumi.rpt',
  public.api_get_or_create_lab_diagnostic_report('55000000-0000-0000-0000-0000000000a1', NULL, NULL, NULL)::text, true);
SELECT set_config('wumi.rpt2',
  public.api_get_or_create_lab_diagnostic_report('55000000-0000-0000-0000-0000000000a2', NULL, NULL, NULL)::text, true);

-- Glucose 60 mg/dL (below 70–99 ⇒ auto interpretation L) WITH a per-analyte note (→ note_cipher).
SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.rpt')::uuid,
  'http://loinc.org','1558-6','Glucose', 'quantity', 60, NULL, NULL, NULL, NULL, NULL, NULL,
  'mg/dL', 70, 99, 'mg/dL', false, NULL, 'Repeat fasting glucose recommended');

-- HBsAg coded (value_type='codeable', the seeded 'reactive' answer) on its own order's report.
SELECT set_config('wumi.rpt3',
  public.api_get_or_create_lab_diagnostic_report('55000000-0000-0000-0000-0000000000a3', NULL, NULL, NULL)::text, true);
SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000a3', current_setting('wumi.rpt3')::uuid,
  'http://loinc.org','5195-3','HBsAg', 'codeable', NULL, NULL, NULL, NULL,
  'urn:wumi:lab-answer','reactive','Reactive',
  NULL, NULL, NULL, NULL, false, NULL, NULL);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) ALLOW — the HOLDING lab reads its draft observations back.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('wumi.draft',
  public.api_get_lab_result_draft(current_setting('wumi.rpt')::uuid)::text, true);
RESET ROLE;

-- 1. exactly the ONE entered observation comes back for this report (the grid re-hydrates its rows).
--    The coded HBsAg line lives on its own order's report (G-67), read in assertion 3.
SELECT is(
  jsonb_array_length(current_setting('wumi.draft')::jsonb),
  1,
  '(1) ALLOW: the holding lab reads back its entered draft observation');

-- 2. the glucose line re-hydrates fully: value 60, unit mg/dL, auto-interpretation L, and the
--    per-analyte note DECRYPTS to plaintext (the RPC decrypts note_cipher for the author).
SELECT ok(
  EXISTS (
    SELECT 1 FROM jsonb_array_elements(current_setting('wumi.draft')::jsonb) e
    WHERE e->>'code' = '1558-6'
      AND (e->>'value_quantity')::numeric = 60
      AND e->>'unit' = 'mg/dL'
      AND e->>'range_low' = '70' AND e->>'range_high' = '99' AND e->>'range_unit' = 'mg/dL'
      AND e->>'interpretation' = 'L'
      AND e->>'note' = 'Repeat fasting glucose recommended'
      AND e->>'status' = 'preliminary'
  ),
  '(2) the glucose line re-hydrates: 60 mg/dL, range 70–99, interp L, and note DECRYPTS to plaintext');

-- 3. the coded HBsAg line re-hydrates as codeable with its reactive answer (C15), from its own report.
SELECT ok(
  EXISTS (
    SELECT 1 FROM jsonb_array_elements(
      public.api_get_lab_result_draft(current_setting('wumi.rpt3')::uuid)) e
    WHERE e->>'code' = '5195-3'
      AND e->>'value_type' = 'codeable'
      AND e->>'value_codeable_system' = 'urn:wumi:lab-answer'
      AND e->>'value_codeable_code' = 'reactive'
      AND e->>'value_codeable_display' = 'Reactive'
  ),
  '(3) the coded HBsAg line re-hydrates as codeable with its seeded reactive answer (C15)');

-- 4. every returned row carries its observation id (a re-hydrated row can later amend, D5-18).
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(current_setting('wumi.draft')::jsonb) e
    WHERE (e->>'id') IS NULL
  ),
  '(4) every re-hydrated observation carries its id (enables a later amend)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) NO-REGRESSION — an empty draft report returns '[]' (never NULL, never an error).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(
  public.api_get_lab_result_draft(current_setting('wumi.rpt2')::uuid),
  '[]'::jsonb,
  '(5) NO-REGRESSION: a fresh draft report with no observations returns an empty array (not NULL/error)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) DENY — a non-holding lab AND a non-lab caller cannot read the draft (DF-49 bypass).
-- ══════════════════════════════════════════════════════════════════════════════
-- 6. Lab B (does NOT hold o1) → not_authorized.
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_lab_result_draft(current_setting('wumi.rpt')::uuid)$$,
  'P0001', 'not_authorized',
  '(6) DENY: a lab NOT holding the report cannot read its draft observations (order-holding gate, DF-49)');

-- 7. the ordering doctor (non-lab caller) → not_authorized.
SELECT set_config('request.jwt.claims',
  '{"sub":"5d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_lab_result_draft(current_setting('wumi.rpt')::uuid)$$,
  'P0001', 'not_authorized',
  '(7) DENY: a non-lab caller (ordering doctor) cannot read the draft observations');

-- 8. a bogus / non-existent report id → not_authorized (no existence oracle) — still as the doctor.
SELECT throws_ok(
  $$SELECT public.api_get_lab_result_draft('55000000-0000-0000-0000-0000000000ff'::uuid)$$,
  'P0001', 'not_authorized',
  '(8) DENY: an unknown report id yields not_authorized (no existence oracle, 0-leak)');

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
