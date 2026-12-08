-- Matrix D70 (…0289): a visit lists its diagnoses, and a wrong one can be withdrawn while the visit is
-- open; its problem-list entry is kept as entered-in-error. Signed visits refuse.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(9);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000001','authenticated','authenticated','wd_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','a7000000-0000-0000-0000-000000000002','authenticated','authenticated','wd_other@test.wumi');
INSERT INTO public.facilities (id, name) VALUES
  ('f7000000-0000-0000-0000-000000000001','Withdraw Test A'), ('f7000000-0000-0000-0000-000000000002','Withdraw Test B');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a7000000-0000-0000-0000-000000000001','f7000000-0000-0000-0000-000000000001','doctor'),
  ('a7000000-0000-0000-0000-000000000002','f7000000-0000-0000-0000-000000000002','doctor');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b7000000-0000-0000-0000-000000000001', NULL, authz.issue_app_id(), 'Zara', 'Test', 'female', '1994-03-14');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('t.enc', public.api_save_encounter('b7000000-0000-0000-0000-000000000001','f7000000-0000-0000-0000-000000000001',
  'AMB','Review','Plan','Assessment',NULL,NULL,NULL)::text, true);
SELECT set_config('t.dx', public.api_add_encounter_diagnosis(current_setting('t.enc')::uuid,
  'http://hl7.org/fhir/sid/icd-10','I10','Essential (primary) hypertension',1,NULL)::text, true);

SELECT is(jsonb_array_length(public.api_list_encounter_diagnoses(current_setting('t.enc')::uuid)), 1, 'the visit lists its diagnosis');

SELECT set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok($$ SELECT public.api_withdraw_encounter_diagnosis(current_setting('t.dx')::uuid) $$, 'P0001', 'not_authorized',
  'a doctor at another facility cannot withdraw it');
SELECT throws_ok($$ SELECT public.api_list_encounter_diagnoses(current_setting('t.enc')::uuid) $$, 'P0001', 'not_authorized',
  'nor list it');

SELECT set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok($$ SELECT public.api_withdraw_encounter_diagnosis(current_setting('t.dx')::uuid) $$, 'the treating doctor withdraws it');
SELECT is(jsonb_array_length(public.api_list_encounter_diagnoses(current_setting('t.enc')::uuid)), 0, 'the visit no longer lists it');
RESET ROLE;
SELECT is((SELECT verification_status || '/' || clinical_status FROM public.conditions
            WHERE source_encounter_id = current_setting('t.enc')::uuid AND code_code = 'I10'),
          'entered-in-error/inactive', 'its problem-list entry is kept, marked entered in error');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('t.dx2', public.api_add_encounter_diagnosis(current_setting('t.enc')::uuid,
  'http://hl7.org/fhir/sid/icd-10','E11.9','Type 2 diabetes mellitus',1,NULL)::text, true);
RESET ROLE;
UPDATE public.encounters SET status = 'finished' WHERE id = current_setting('t.enc')::uuid;
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.api_withdraw_encounter_diagnosis(current_setting('t.dx2')::uuid) $$, 'P0001',
  'linked_encounter_locked_or_invalid', 'a signed visit refuses; corrections go in an addendum');
SELECT throws_ok($$ SELECT public.api_withdraw_encounter_diagnosis(gen_random_uuid()) $$, 'P0001', 'not_authorized',
  'an unknown diagnosis is refused without saying whether it exists');

SELECT is(public.api_get_encounter_visit(current_setting('t.enc')::uuid)->>'diagnosis', 'E11.9 Type 2 diabetes mellitus',
  'the signed visit shows its recorded diagnosis (Matrix D84)');
SELECT * FROM finish();
ROLLBACK;
