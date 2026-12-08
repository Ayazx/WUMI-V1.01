-- Final Boss FB-D53 / FB-D54 (migrations 343, 344): a visit is readable only where the patient allows it.
--   D54: treating a patient at facility A does not open facility B's visits; an encounters consent does.
--   D53: a vaulted visit is refused even to the clinician who wrote it.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(7);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','fb150000-0000-0000-0000-000000000001','authenticated','authenticated','fb_doc_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','fb150000-0000-0000-0000-000000000002','authenticated','authenticated','fb_doc_b@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','fb150000-0000-0000-0000-000000000003','authenticated','authenticated','fb_patient@test.wumi');
INSERT INTO public.facilities (id, name) VALUES
  ('fb15f000-0000-0000-0000-00000000000a','FB Hospital A'),
  ('fb15f000-0000-0000-0000-00000000000b','FB Clinic B');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('fb150000-0000-0000-0000-000000000001','fb15f000-0000-0000-0000-00000000000a','doctor'),
  ('fb150000-0000-0000-0000-000000000002','fb15f000-0000-0000-0000-00000000000b','doctor');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name) VALUES
  ('fb15a000-0000-0000-0000-000000000001','fb150000-0000-0000-0000-000000000003', authz.issue_app_id(), 'Scope', 'Patient');
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('fb15e000-0000-0000-0000-00000000000a','fb15a000-0000-0000-0000-000000000001','fb15f000-0000-0000-0000-00000000000a',
   'in-progress','EMER', now() - interval '1 hour','fb150000-0000-0000-0000-000000000001'),
  ('fb15e000-0000-0000-0000-00000000000b','fb15a000-0000-0000-0000-000000000001','fb15f000-0000-0000-0000-00000000000b',
   'finished','AMB', now() - interval '3 days','fb150000-0000-0000-0000-000000000002');
GRANT USAGE ON SCHEMA authz TO authenticated;

-- Doctor A treats the patient at A.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', json_build_object('sub','fb150000-0000-0000-0000-000000000001')::text, true);

SELECT lives_ok($$SELECT public.api_get_encounter_visit('fb15e000-0000-0000-0000-00000000000a')$$,
  '(1) the treating facility reads its own visit');
SELECT throws_ok($$SELECT public.api_get_encounter_visit('fb15e000-0000-0000-0000-00000000000b')$$,
  'P0001', 'not_authorized', '(2) D54: treating at A does not open B''s visit note');
SELECT is((SELECT array_agg(id) FROM public.api_list_patient_encounters('fb15a000-0000-0000-0000-000000000001')),
  ARRAY['fb15e000-0000-0000-0000-00000000000a']::uuid[], '(3) D54: the chart lists only A''s visit');

-- The patient grants facility A an encounters-only consent.
RESET ROLE;
INSERT INTO public.consents (patient_id, grantee_type, grantee_facility_id, scope, category, status, expires_at) VALUES
  ('fb15a000-0000-0000-0000-000000000001','facility','fb15f000-0000-0000-0000-00000000000a','category','encounters','active', now() + interval '7 days');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', json_build_object('sub','fb150000-0000-0000-0000-000000000001')::text, true);
SELECT lives_ok($$SELECT public.api_get_encounter_visit('fb15e000-0000-0000-0000-00000000000b')$$,
  '(4) D54: an encounters consent opens B''s visit to A');
SELECT is((SELECT count(*)::int FROM public.api_list_patient_encounters('fb15a000-0000-0000-0000-000000000001')),
  2, '(5) D54: with the consent the chart lists both visits');

-- The patient vaults B's visit; its own author is refused.
RESET ROLE;
INSERT INTO public.vault_items (patient_id, resource_type, resource_id) VALUES
  ('fb15a000-0000-0000-0000-000000000001','encounter','fb15e000-0000-0000-0000-00000000000b');
INSERT INTO public.consents (patient_id, grantee_type, grantee_user_id, scope, status, expires_at) VALUES
  ('fb15a000-0000-0000-0000-000000000001','provider','fb150000-0000-0000-0000-000000000002','whole','active', now() + interval '7 days');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', json_build_object('sub','fb150000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok($$SELECT public.api_get_encounter_visit('fb15e000-0000-0000-0000-00000000000b')$$,
  'P0001', 'not_authorized', '(6) D53: the vault refuses the visit to its own author');

-- A live vault unlock (PIN, 0055) lifts the deny again.
RESET ROLE;
INSERT INTO public.vault_grants (patient_id, expires_at) VALUES ('fb15a000-0000-0000-0000-000000000001', now() + interval '10 minutes');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', json_build_object('sub','fb150000-0000-0000-0000-000000000002')::text, true);
SELECT lives_ok($$SELECT public.api_get_encounter_visit('fb15e000-0000-0000-0000-00000000000b')$$,
  '(7) D53: a live vault unlock lifts the deny');

SELECT * FROM finish();
ROLLBACK;
