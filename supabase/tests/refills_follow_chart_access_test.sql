-- api_list_prescription_refills (migration …0276): a clinician who may open the chart
-- under break-glass gets an empty refill list, not not_authorized.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(2);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','d2760000-0000-0000-0000-000000000001','authenticated','authenticated','rf-doc@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2760000-0000-0000-0000-000000000002','authenticated','authenticated','rf-patient@example.test');
INSERT INTO public.facilities (id, name) VALUES ('d2760000-0000-0000-0000-0000000000f1','Refill Test Clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d2760000-0000-0000-0000-000000000001','d2760000-0000-0000-0000-0000000000f1','doctor');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name) VALUES
  ('d2760000-0000-0000-0000-000000000011','d2760000-0000-0000-0000-000000000002','WMH-RF276TST','Rf','Fixture');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d2760000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_list_prescription_refills('d2760000-0000-0000-0000-000000000011','d2760000-0000-0000-0000-0000000000f1',NULL)$$,
  'P0001', 'not_authorized',
  'without chart access the facility cannot list the patient''s refills'
);

RESET ROLE;
INSERT INTO public.break_glass_grants (patient_id, actor_user_id, facility_id, reason, reason_code, started_at, expires_at) VALUES
  ('d2760000-0000-0000-0000-000000000011','d2760000-0000-0000-0000-000000000001','d2760000-0000-0000-0000-0000000000f1',
   'Unresponsive on arrival; need medicines before treatment', 'patient_incapacitated', now(), now() + interval '1 hour');
SET LOCAL ROLE authenticated;

SELECT is(
  public.api_list_prescription_refills('d2760000-0000-0000-0000-000000000011','d2760000-0000-0000-0000-0000000000f1',NULL),
  '[]'::jsonb,
  'under break-glass the refill list is empty, not refused'
);

SELECT * FROM finish();
ROLLBACK;
