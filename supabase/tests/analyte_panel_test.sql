-- G-67 — a result line must belong to the panel that was ordered.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(4);

INSERT INTO public.service_requests (id, patient_id, status, intent, encounter_id, code_system, code_code, code_display)
VALUES ('f3000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-0000000000d1',
        'active', 'order', 'ec000000-0000-0000-0000-0000000000d4',
        'http://loinc.org', '58410-2', 'CBC panel');

-- (1) An analyte the panel actually contains is accepted.
SELECT lives_ok(
  $$INSERT INTO public.observations
      (patient_id, organization_id, service_request_id, status, code_system, code_code,
       value_type, value_quantity, value_unit)
    VALUES ('e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000fa',
            'f3000000-0000-0000-0000-000000000001', 'preliminary', 'http://loinc.org', '718-7',
            'quantity', 9.1, 'g/dL')$$,
  '(1) ALLOW: hemoglobin belongs to the CBC panel');

-- (2) The point: a code the panel does not contain is refused, whatever wrote it.
SELECT throws_ok(
  $$INSERT INTO public.observations
      (patient_id, organization_id, service_request_id, status, code_system, code_code,
       value_type, value_quantity, value_unit)
    VALUES ('e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000fa',
            'f3000000-0000-0000-0000-000000000001', 'preliminary', 'http://loinc.org', '4548-4',
            'quantity', 5.4, '%')$$,
  'P0001', 'analyte_not_in_panel',
  '(2) DENY: HbA1c is not an analyte of the CBC panel');

-- (3) A free-text result line (no code) is untouched — a lab still has to be able to type a comment.
SELECT lives_ok(
  $$INSERT INTO public.observations
      (patient_id, organization_id, service_request_id, status, code_code, value_type, value_string)
    VALUES ('e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000fa',
            'f3000000-0000-0000-0000-000000000001', 'preliminary', NULL, 'string', 'sample haemolysed')$$,
  '(3) ALLOW: an uncoded free-text line still writes');

-- (4) An UNMAPPED panel accepts any code: refusing would make it unusable, and the product cannot
--     know what belongs there.
INSERT INTO public.service_requests (id, patient_id, status, intent, encounter_id, code_display)
VALUES ('f3000000-0000-0000-0000-000000000002', 'e0000000-0000-0000-0000-0000000000d1',
        'active', 'order', 'ec000000-0000-0000-0000-0000000000d4', 'Free-text lab test');

SELECT lives_ok(
  $$INSERT INTO public.observations
      (patient_id, organization_id, service_request_id, status, code_system, code_code,
       value_type, value_quantity, value_unit)
    VALUES ('e0000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000fa',
            'f3000000-0000-0000-0000-000000000002', 'preliminary', 'http://loinc.org', '4548-4',
            'quantity', 5.4, '%')$$,
  '(4) ALLOW: an order with no panel map is not constrained by one');

SELECT * FROM finish();
ROLLBACK;
