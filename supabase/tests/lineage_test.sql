-- P-12 / G-49 — a derived row can name where it came from.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(10);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','f1000000-0000-0000-0000-000000000001','authenticated','authenticated','ln_doc@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES ('f2000000-0000-0000-0000-000000000001','Lineage — Clinic','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('f1000000-0000-0000-0000-000000000001','f2000000-0000-0000-0000-000000000001','doctor');
INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization)
VALUES ('f3000000-0000-0000-0000-000000000001','LN-1','tok-ln','Zara','Ali','female','1993-05-05','f2000000-0000-0000-0000-000000000001');
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start)
VALUES ('f4000000-0000-0000-0000-000000000001','f3000000-0000-0000-0000-000000000001','f2000000-0000-0000-0000-000000000001','in-progress','AMB', now());
INSERT INTO public.service_requests (id, patient_id, organization_id, encounter_id, status, intent, code_system, code_code)
VALUES ('f5000000-0000-0000-0000-000000000001','f3000000-0000-0000-0000-000000000001','f2000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000001','active','order','http://loinc.org','58410-2');
INSERT INTO public.diagnostic_reports (id, patient_id, organization_id, service_request_id, status, code_system, code_code)
VALUES ('f6000000-0000-0000-0000-000000000001','f3000000-0000-0000-0000-000000000001','f2000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','final','http://loinc.org','58410-2');
INSERT INTO public.observations (id, patient_id, organization_id, diagnostic_report_id, status, code_system, code_code, value_type, value_quantity, value_unit, effective_time)
VALUES ('f7000000-0000-0000-0000-000000000001','f3000000-0000-0000-0000-000000000001','f2000000-0000-0000-0000-000000000001','f6000000-0000-0000-0000-000000000001','final','http://loinc.org','718-7','quantity',11.2,'g/dL',now());


-- Extra fixtures for the other three covered tables, an unlinked observation, and a second clinician.
INSERT INTO public.medication_requests (id, patient_id, organization_id, encounter_id, status, intent, medication_code_system, medication_code_code)
VALUES ('f8000000-0000-0000-0000-000000000001','f3000000-0000-0000-0000-000000000001','f2000000-0000-0000-0000-000000000001','f4000000-0000-0000-0000-000000000001','active','order','http://loinc.org','29463-7');
INSERT INTO public.observations (id, patient_id, organization_id, status, code_system, code_code, value_type, value_quantity, value_unit, effective_time)
VALUES ('f7000000-0000-0000-0000-000000000002','f3000000-0000-0000-0000-000000000001','f2000000-0000-0000-0000-000000000001','final','http://loinc.org','8867-4','quantity',72,'/min',now());
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','f1000000-0000-0000-0000-000000000002','authenticated','authenticated','ln_other@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES
  ('f2000000-0000-0000-0000-000000000002','Lineage — Other','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('f1000000-0000-0000-0000-000000000002','f2000000-0000-0000-0000-000000000002','doctor');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','f1000000-0000-0000-0000-000000000001')::text, true);

-- (1) A result walks up to the order that requested it.
SELECT ok(
  public.api_get_lineage('observations','f7000000-0000-0000-0000-000000000001') -> 'chain'
    @> jsonb_build_array(jsonb_build_object('table','service_requests','id','f5000000-0000-0000-0000-000000000001')),
  '(1) the chain names the order that produced the result');

-- (2) …and to the encounter the order belongs to.
SELECT ok(
  public.api_get_lineage('observations','f7000000-0000-0000-0000-000000000001') -> 'chain'
    @> jsonb_build_array(jsonb_build_object('table','encounters','id','f4000000-0000-0000-0000-000000000001')),
  '(2) the chain names the visit the order belongs to');

-- (3) The patient is named once, not repeated per step.
SELECT is(
  public.api_get_lineage('observations','f7000000-0000-0000-0000-000000000001') ->> 'patient',
  'f3000000-0000-0000-0000-000000000001',
  '(3) the walk resolves to one patient');

-- (4) An invented table name is an input error, not an empty answer.
SELECT throws_ok(
  $$SELECT public.api_get_lineage('diagnoses', 'f7000000-0000-0000-0000-000000000001')$$,
  'P0001', 'lineage_table_unknown',
  '(4) DENY: lineage is defined for the four tables that have a real FK chain');

-- (5) A row that does not exist is refused, not silently empty.
SELECT throws_ok(
  $$SELECT public.api_get_lineage('observations', 'f7000000-0000-0000-0000-00000000dead')$$,
  'P0001', 'row_not_found',
  '(5) DENY: a missing row is an error');


-- (6)-(8) The other three tables have real chains too, rather than being claimed in the doc only.
SELECT ok(
  public.api_get_lineage('diagnostic_reports','f6000000-0000-0000-0000-000000000001') -> 'chain'
    @> jsonb_build_array(jsonb_build_object('table','service_requests','id','f5000000-0000-0000-0000-000000000001')),
  '(6) a report walks up to its order');

SELECT ok(
  public.api_get_lineage('service_requests','f5000000-0000-0000-0000-000000000001') -> 'chain'
    @> jsonb_build_array(jsonb_build_object('table','encounters','id','f4000000-0000-0000-0000-000000000001')),
  '(7) an order walks up to its visit');

SELECT ok(
  public.api_get_lineage('medication_requests','f8000000-0000-0000-0000-000000000001') -> 'chain'
    @> jsonb_build_array(jsonb_build_object('table','encounters','id','f4000000-0000-0000-0000-000000000001')),
  '(8) a prescription walks up to its visit');

-- (9) A directly-entered observation has a shorter chain, not an invented one.
SELECT is(
  jsonb_array_length(public.api_get_lineage('observations','f7000000-0000-0000-0000-000000000002') -> 'chain'),
  1,
  '(9) an unlinked observation has a one-step chain — absent links are not filled in');

-- (10) A clinician with no chart access is refused.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','f1000000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok(
  $$SELECT public.api_get_lineage('observations','f7000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(10) DENY: no chart access gets no lineage');

SELECT * FROM finish();
ROLLBACK;
