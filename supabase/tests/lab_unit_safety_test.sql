-- P-02a — DATABASE unit-safety gate for lab observations (patient safety).
--
-- Proves the real RPC path, not an application helper:
--   • a unitless / whitespace-unit quantity carrying a numeric reference range is REJECTED by the
--     observations trigger (invalid_unit), with NO row written;
--   • valid unit-matched quantities still compute N / H (control);
--   • the pre-existing D5-11 "unit mismatch ⇒ no fabricated flag" rule is PRESERVED.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) — safe on a local dev stack; never touches production.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(7);

-- Self-contained fixtures (fixed ids, rolled back at the end).
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','5a000000-0000-0000-0000-000000000011','authenticated','authenticated','unit_lab_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','5c000000-0000-0000-0000-000000000011','authenticated','authenticated','unit_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('5f000000-0000-0000-0000-000000000011','Unit Safety Lab','lab'),
  ('5f000000-0000-0000-0000-000000000019','Unit Safety Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('5a000000-0000-0000-0000-000000000011','5f000000-0000-0000-0000-000000000011','lab_technician');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('5b000000-0000-0000-0000-000000000011','5c000000-0000-0000-0000-000000000011', authz.issue_app_id(), 'Unit', 'Safety', 'male', '1980-01-01');

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('5e000000-0000-0000-0000-000000000011','5b000000-0000-0000-0000-000000000011',
        '5f000000-0000-0000-0000-000000000019','in-progress','AMB', now(),
        '5a000000-0000-0000-0000-000000000011');

INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_system, code_code, code_display,
   fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('55000000-0000-0000-0000-0000000000b1','5b000000-0000-0000-0000-000000000011','5f000000-0000-0000-0000-000000000019','5e000000-0000-0000-0000-000000000011','active','order',
   'http://loinc.org','24323-8','Comprehensive metabolic panel',
   'lab','global','5a000000-0000-0000-0000-000000000011','5f000000-0000-0000-0000-000000000011', now() - interval '2 hours');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000011","role":"authenticated"}', true);
SELECT set_config('wumi.rpt',
  public.api_get_or_create_lab_diagnostic_report('55000000-0000-0000-0000-0000000000b1', NULL, NULL, NULL)::text, true);

-- 1. CONTROL — unit-matched value inside range computes N.
SELECT is(
  (SELECT interpretation FROM public.observations
    WHERE diagnostic_report_id = current_setting('wumi.rpt')::uuid AND code_code = '2951-2'),
  NULL::text,
  '(1) control: no row yet for the within-range analyte');
SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000b1', current_setting('wumi.rpt')::uuid,
  'http://loinc.org','2951-2','Sodium','quantity',140,NULL,NULL,NULL,NULL,NULL,NULL,
  'mmol/L',135,145,'mmol/L',false,NULL,NULL);

-- 2. CONTROL — unit-matched value above range computes H.
SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000b1', current_setting('wumi.rpt')::uuid,
  'http://loinc.org','1742-6','ALT','quantity',90,NULL,NULL,NULL,NULL,NULL,NULL,
  'U/L',7,56,'U/L',false,NULL,NULL);

-- Read-back assertions run as superuser: authenticated RLS hides these rows by design.
RESET ROLE;
SELECT is(
  (SELECT interpretation FROM public.observations
    WHERE diagnostic_report_id = current_setting('wumi.rpt')::uuid AND code_code = '2951-2'),
  'N',
  '(2) VALID control: unit-matched value within range computes N');
SELECT is(
  (SELECT interpretation FROM public.observations
    WHERE diagnostic_report_id = current_setting('wumi.rpt')::uuid AND code_code = '1742-6'),
  'H',
  '(3) VALID control: unit-matched value above range computes H');

-- 3. NEGATIVE — NULL unit with a numeric range is rejected by the database trigger.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000011","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_upsert_result_observation(
    '55000000-0000-0000-0000-0000000000b1', current_setting('wumi.rpt')::uuid,
    'http://loinc.org','2823-3','Potassium','quantity',4.0,NULL,NULL,NULL,NULL,NULL,NULL,
    NULL,3.5,5.1,'mEq/L',false,NULL,NULL)$$,
  'P0001', 'invalid_unit',
  '(4) UNITLESS (NULL) quantity with a numeric range is REJECTED by the database');

-- 4. NEGATIVE — whitespace-only unit with a numeric range is rejected.
SELECT throws_ok(
  $$SELECT public.api_upsert_result_observation(
    '55000000-0000-0000-0000-0000000000b1', current_setting('wumi.rpt')::uuid,
    'http://loinc.org','3094-0','BUN','quantity',5,NULL,NULL,NULL,NULL,NULL,NULL,
    '   ',7,20,'mg/dL',false,NULL,NULL)$$,
  'P0001', 'invalid_unit',
  '(5) BLANK (whitespace) unit with a numeric range is REJECTED by the database');

-- 5. NEGATIVE (H-04) — incompatible units are REJECTED by the database trigger.
SELECT throws_ok(
  $$SELECT public.api_upsert_result_observation(
    '55000000-0000-0000-0000-0000000000b1', current_setting('wumi.rpt')::uuid,
    'http://loinc.org','2823-3','Potassium','quantity',4.0,NULL,NULL,NULL,NULL,NULL,NULL,
    'mmol/L',3.5,5.1,'mEq/L',false,NULL,NULL)$$,
  'P0001', 'unit_mismatch',
  '(6) H-04: unit mismatch (mmol/L vs mEq/L) is REJECTED with unit_mismatch');

RESET ROLE;

-- 6. No side effect from the three rejected writes: exactly the two accepted rows exist.
SELECT is(
  (SELECT count(*)::int FROM public.observations
    WHERE diagnostic_report_id = current_setting('wumi.rpt')::uuid),
  2,
  '(7) rejected unitless and mismatched writes left NO observation rows behind');

SELECT * FROM finish();
ROLLBACK;
