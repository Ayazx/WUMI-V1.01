-- ════════════════════════════════════════════════════════════════════════════
-- Phase-5 Labs Vertical — ONE-SIDED reference-range auto-interpretation (LAB-03,
-- D5-09) · migration …0089. Regression for the bug found on-device 2026-07-13: a
-- one-sided clinical range (triglycerides <150, LDL <100, HDL >=40, CRP <5) never
-- auto-flagged because the compute required BOTH a low AND a high bound, so the
-- entire lipid panel stored interpretation=NULL ("Pending"). See the incident log.
--
-- Proves BOTH layers: the shared helper authz.result_auto_interpretation directly
-- (pure logic, incl. the two-sided + unit-guard cases that must still hold), AND
-- the public wrapper api_upsert_result_observation STORING the one-sided flag
-- (the incident log 2026-07-12 "invoke the wrapper" lesson). Transaction-wrapped.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(13);

-- ── (a) The shared helper — one-sided-aware, unit-guarded (the core fix) ─────────
-- Called in the superuser context (authz is internal; the DEFINER RPCs reach it as owner).
SELECT is(authz.result_auto_interpretation(200, NULL, 150, 'mg/dL', 'mg/dL'), 'H',
  '(1) one-sided HIGH: 200 > 150 with low NULL -> H (the bug: was NULL)');
SELECT is(authz.result_auto_interpretation(100, NULL, 150, 'mg/dL', 'mg/dL'), 'N',
  '(2) one-sided within the upper bound: 100 <= 150 -> N');
SELECT is(authz.result_auto_interpretation(30, 40, NULL, 'mg/dL', 'mg/dL'), 'L',
  '(3) one-sided LOW: 30 < 40 with high NULL -> L (HDL-style lower-bound-only)');
SELECT is(authz.result_auto_interpretation(50, 40, NULL, 'mg/dL', 'mg/dL'), 'N',
  '(4) one-sided within the lower bound: 50 >= 40 -> N');
SELECT is(authz.result_auto_interpretation(20, 5, 15, 'x', 'x'), 'H',
  '(5) two-sided STILL works: 20 > 15 -> H');
SELECT is(authz.result_auto_interpretation(2, 5, 15, 'x', 'x'), 'L',
  '(6) two-sided STILL works: 2 < 5 -> L');
SELECT is(authz.result_auto_interpretation(10, 5, 15, 'x', 'x'), 'N',
  '(7) two-sided within -> N');
SELECT is(authz.result_auto_interpretation(200, NULL, 150, 'mg/dL', 'mmol/L'), NULL,
  '(8) UNIT MISMATCH short-circuits -> NULL (footguns guard preserved)');
SELECT is(authz.result_auto_interpretation(200, NULL, NULL, 'mg/dL', 'mg/dL'), NULL,
  '(9) NO bound at all -> NULL');
SELECT is(authz.result_auto_interpretation(NULL, NULL, 150, 'mg/dL', 'mg/dL'), NULL,
  '(10) NULL value -> NULL');

-- ── (b) The public wrapper STORES the one-sided flag (invoke-the-wrapper) ────────
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','3a000000-0000-0000-0000-000000000001','authenticated','authenticated','onesided_lab@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES
  ('3f000000-0000-0000-0000-000000000001','One-sided Test Lab','lab');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('3a000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000001','lab_technician');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('3b000000-0000-0000-0000-000000000001', NULL, authz.issue_app_id(), 'One', 'Sided', 'male', '1985-01-01');
INSERT INTO public.service_requests
  (id, patient_id, organization_id, status, intent, code_display,
   fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('30000000-0000-0000-0000-000000000001','3b000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000001','active','order','Lipid 1996 panel',
   'lab','global','3a000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000001', now());
INSERT INTO public.diagnostic_reports (id, patient_id, organization_id, service_request_id, status) VALUES
  ('3e000000-0000-0000-0000-000000000001','3b000000-0000-0000-0000-000000000001','3f000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','registered');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"3a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- HIGH triglyceride (real seeded LOINC 2571-8) with the ONE-SIDED range (high=150, low NULL).
SELECT set_config('wumi.obs', public.api_upsert_result_observation(
  '30000000-0000-0000-0000-000000000001', '3e000000-0000-0000-0000-000000000001',
  'http://loinc.org', '2571-8', 'Triglyceride',
  'quantity', 200, NULL, NULL, NULL, NULL, NULL, NULL,
  'mg/dL', NULL, 150, 'mg/dL', false, NULL, NULL)::text, true);
RESET ROLE;

-- 11. The stored interpretation is 'H' (was NULL before …0089 — the on-device bug).
SELECT is(
  (SELECT interpretation FROM public.observations WHERE id = current_setting('wumi.obs')::uuid),
  'H', '(11) wrapper STORES H for a one-sided triglyceride 200 > 150 (was NULL pre-0089)');

-- 12. Re-upsert a within-bound value → 'N'.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"3a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_upsert_result_observation(
  '30000000-0000-0000-0000-000000000001', '3e000000-0000-0000-0000-000000000001',
  'http://loinc.org', '2571-8', 'Triglyceride',
  'quantity', 100, NULL, NULL, NULL, NULL, NULL, NULL,
  'mg/dL', NULL, 150, 'mg/dL', false, NULL, NULL);
RESET ROLE;
SELECT is(
  (SELECT interpretation FROM public.observations WHERE id = current_setting('wumi.obs')::uuid),
  'N', '(12) re-upsert within the one-sided bound (100 <= 150) -> N');

-- 13. A unit-mismatch upsert still short-circuits to NULL.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"3a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_upsert_result_observation(
  '30000000-0000-0000-0000-000000000001', '3e000000-0000-0000-0000-000000000001',
  'http://loinc.org', '2571-8', 'Triglyceride',
  'quantity', 200, NULL, NULL, NULL, NULL, NULL, NULL,
  'mg/dL', NULL, 150, 'mmol/L', false, NULL, NULL);
RESET ROLE;
SELECT is(
  (SELECT interpretation FROM public.observations WHERE id = current_setting('wumi.obs')::uuid),
  NULL, '(13) unit mismatch (mg/dL value vs mmol/L range) still short-circuits -> NULL');

SELECT * FROM finish();

ROLLBACK;
