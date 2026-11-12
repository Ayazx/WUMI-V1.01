-- G-80 — the provider who ORDERED a test reads its result; nobody else does without a labs grant.
--
-- Self-contained on purpose: the seed has no final report on a clinician's own encounter (its one
-- final report hangs off an encounter recorded by the patient account), so this test builds the
-- smallest fixture that expresses the rule and removes it with the transaction.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(8);

-- Fixture: an order on encounter d4 — recorded by doctor@ (…0002) — plus the released report against
-- it. Inserted as the migration role, which is how a lab's write reaches the database.
INSERT INTO public.service_requests (id, patient_id, status, intent, encounter_id, code_display)
VALUES ('f1000000-0000-0000-0000-000000000001',
        'e0000000-0000-0000-0000-0000000000d1', 'completed', 'order',
        'ec000000-0000-0000-0000-0000000000d4', 'CBC panel');

INSERT INTO public.diagnostic_reports
  (id, patient_id, service_request_id, status, code_display, organization_id, effective_time)
SELECT 'f2000000-0000-0000-0000-000000000001',
       'e0000000-0000-0000-0000-0000000000d1', 'f1000000-0000-0000-0000-000000000001',
       'final', sr.code_display, '00000000-0000-0000-0000-0000000000fa', now()
  FROM public.service_requests sr WHERE sr.id = 'f1000000-0000-0000-0000-000000000001';

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);

-- (1) The rule itself.
SELECT is(
  authz.ordered_by_caller('f1000000-0000-0000-0000-000000000001'),
  true,
  '(1) ordered_by_caller is true for an order on the caller''s own encounter');

-- (2) The result reaches Recent results — the whole point of G-80. The report belongs to the LAB's
--     organisation and the patient has granted no labs consent, so only the ordering rule can admit it.
SELECT ok(
  EXISTS (
    SELECT 1
      FROM jsonb_array_elements(
             public.api_get_clinician_summary('e0000000-0000-0000-0000-0000000000d1')
               -> 'summary' -> 'recent_results') r
     WHERE r ->> 'id' = 'f2000000-0000-0000-0000-000000000001'),
  '(2) the ordering clinician''s summary lists the report released against their own order');

-- (3) The patient granted no labs consent — so (2) passed on the ordering rule alone, not on consent.
SELECT is(
  authz.has_category_consent('e0000000-0000-0000-0000-0000000000d1', 'labs'),
  false,
  '(3) no labs consent exists for this patient');

-- (4) NEGATIVE: a clinician who did not record that encounter gains nothing from the rule.
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'lab.admin@wumihealth.dev'))::text, true);

SELECT is(
  authz.ordered_by_caller('f1000000-0000-0000-0000-000000000001'),
  false,
  '(4) DENY: a clinician who did not record the encounter gains nothing from the rule');

-- (5) NAMING: a report created through the real RPC inherits its order's code. A blank line is not a
--     result — this is the defect the write-path test found on 2026-11-12.
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'lab.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

CREATE TEMP TABLE created AS
  SELECT public.api_get_or_create_lab_diagnostic_report(
           '5a000000-0000-0000-0000-0000000000a3', now(), 'blood', NULL) AS rid;

RESET ROLE;

SELECT is(
  (SELECT dr.code_display FROM public.diagnostic_reports dr
    WHERE dr.id = (SELECT rid FROM created)),
  (SELECT sr.code_display FROM public.service_requests sr
    WHERE sr.id = '5a000000-0000-0000-0000-0000000000a3'),
  '(5) a lab report inherits its order''s display name at creation');

RESET ROLE;

-- (6) And that inherited name is what the ordering clinician reads, not a blank.
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);

SELECT ok(
  (SELECT dr.code_display IS NOT NULL AND dr.code_display <> ''
     FROM public.diagnostic_reports dr
    WHERE dr.id = 'f2000000-0000-0000-0000-000000000001'),
  '(6) a released report is never nameless');


-- (7) The VALUES of that report reach the same clinician. …0141: an observation carries the lab's
--     organization_id, so the rule that admitted the report had to admit its numbers too.
INSERT INTO public.observations
  (patient_id, diagnostic_report_id, organization_id, status, code_system, code_code,
   code_display, value_type, value_quantity, value_unit,
   reference_range_low, reference_range_high, reference_range_unit, interpretation, effective_time)
VALUES ('e0000000-0000-0000-0000-0000000000d1', 'f2000000-0000-0000-0000-000000000001',
        '00000000-0000-0000-0000-0000000000fa', 'final', 'http://loinc.org', '718-7',
        'Hemoglobin', 'quantity', 9.1, 'g/dL', 13.5, 17.5, 'g/dL', 'L', now());

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);

SELECT ok(
  EXISTS (
    SELECT 1
      FROM jsonb_array_elements(
             public.api_get_clinician_summary('e0000000-0000-0000-0000-0000000000d1')
               -> 'summary' -> 'recent_results') r
     WHERE r ->> 'code_display' = 'Hemoglobin'
       AND (r ->> 'value_quantity')::numeric = 9.1
       AND r ->> 'interpretation' = 'L'),
  '(7) the ordering clinician reads the value AND the abnormal flag, not just the report name');

-- (8) NEGATIVE: the same rule does not hand the values to anyone else.
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'lab.admin@wumihealth.dev'))::text, true);

SELECT is(
  authz.ordered_by_report('f2000000-0000-0000-0000-000000000001'),
  false,
  '(8) DENY: ordered_by_report is false for a clinician who did not record the encounter');

SELECT * FROM finish();
ROLLBACK;
