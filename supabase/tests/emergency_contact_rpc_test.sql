-- D51: the patient's own emergency-contact RPC saves, clears, refuses a non-phone, and audits without PHI.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(5);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ed000000-0000-0000-0000-000000000051','authenticated','authenticated','ec_patient@test.wumi');
INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, user_id)
VALUES ('ee000000-0000-0000-0000-000000000051','ECON-A','econ-tok-a','Rabia','Test','female','1990-01-01',
        'ed000000-0000-0000-0000-000000000051');

SELECT set_config('request.jwt.claims', '{"sub":"ed000000-0000-0000-0000-000000000051","role":"authenticated"}', true);

SELECT is(public.api_update_emergency_contact('Ali Test', '0300 1234567') ->> 'updated', 'true', '(1) a patient saves an emergency contact');
SELECT is((SELECT fhir_extensions -> 'emergency_contact' ->> 'phone' FROM public.patients WHERE id = 'ee000000-0000-0000-0000-000000000051'),
  '0300 1234567', '(2) the contact is stored where the Health Card reads it');
SELECT throws_ok($$SELECT public.api_update_emergency_contact('Ali Test', 'abc')$$, 'P0001', 'invalid_phone', '(3) a non-phone is refused by name');
SELECT is(public.api_update_emergency_contact('', '') ->> 'updated', 'true', '(4) both blank clears the contact');
SELECT ok(NOT EXISTS (SELECT 1 FROM authz.audit_log WHERE row_pk = 'ee000000-0000-0000-0000-000000000051'
                        AND new_data ->> 'op' = 'api_update_emergency_contact' AND new_data::text ~ 'Ali|0300'),
  '(5) the RPC''s own audit rows carry no contact name or number');

SELECT * FROM finish();
ROLLBACK;
