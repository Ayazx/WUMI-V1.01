-- api_get_patient_health_analytics (migration …0273): a dispensed course is a current medicine until it ends.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(3);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','d2730000-0000-0000-0000-000000000001','authenticated','authenticated','dc-patient@example.test');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name) VALUES
  ('d2730000-0000-0000-0000-000000000011','d2730000-0000-0000-0000-000000000001','WMH-DC273TST','Dc','Fixture');
INSERT INTO public.medication_requests (id, patient_id, status, intent, duration_days) VALUES
  ('d2730000-0000-0000-0000-000000000021','d2730000-0000-0000-0000-000000000011','active','order',5),     -- not yet dispensed
  ('d2730000-0000-0000-0000-000000000022','d2730000-0000-0000-0000-000000000011','completed','order',5),  -- dispensed today
  ('d2730000-0000-0000-0000-000000000023','d2730000-0000-0000-0000-000000000011','completed','order',5);  -- course ended
INSERT INTO public.medication_dispenses (patient_id, medication_request_id, status, handed_over_at) VALUES
  ('d2730000-0000-0000-0000-000000000011','d2730000-0000-0000-0000-000000000022','completed', now()),
  ('d2730000-0000-0000-0000-000000000011','d2730000-0000-0000-0000-000000000023','completed', now() - interval '10 days');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d2730000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT is(
  (public.api_get_patient_health_analytics(NULL, 90)->'summary'->>'active_medications_count')::int,
  2,
  'an active prescription and a course dispensed today count; a finished course does not'
);
SELECT lives_ok(
  $$SELECT public.api_log_medication_adherence('d2730000-0000-0000-0000-000000000022', 'taken', now(), NULL)$$,
  'a dose can be logged for a course dispensed today'
);
SELECT throws_ok(
  $$SELECT public.api_log_medication_adherence('d2730000-0000-0000-0000-000000000023', 'taken', now(), NULL)$$,
  'P0001', 'invalid_state',
  'a finished course takes no more dose logs'
);

SELECT * FROM finish();
ROLLBACK;
