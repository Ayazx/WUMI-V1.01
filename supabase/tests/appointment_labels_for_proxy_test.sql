-- api_get_appointment_labels (migration …0274): a proxy sees the clinic on a dependent's appointment.
-- (Cancelled, so the fixture needs no live practitioner; labels do not filter on status.)
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(2);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','d2740000-0000-0000-0000-000000000001','authenticated','authenticated','al-parent@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2740000-0000-0000-0000-000000000002','authenticated','authenticated','al-stranger@example.test');
INSERT INTO authz.user_coarse_roles (user_id, role, status) VALUES
  ('d2740000-0000-0000-0000-000000000001','patient','active'),
  ('d2740000-0000-0000-0000-000000000002','patient','active')
  ON CONFLICT (user_id) DO UPDATE SET status = 'active';
INSERT INTO public.facilities (id, name, timezone) VALUES ('d2740000-0000-0000-0000-000000000011','AL clinic','Asia/Karachi');
INSERT INTO public.patients (id, app_id, given_name, family_name) VALUES
  ('d2740000-0000-0000-0000-000000000021','WMH-AL274TST','Child','Fixture');
INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status) VALUES
  ('d2740000-0000-0000-0000-000000000021','d2740000-0000-0000-0000-000000000001','child','active');
INSERT INTO public.appointments (id, patient_id, organization_id, status, start_time, end_time, timezone) VALUES
  ('d2740000-0000-0000-0000-000000000031','d2740000-0000-0000-0000-000000000021','d2740000-0000-0000-0000-000000000011','cancelled',
   now() + interval '2 days', now() + interval '2 days 20 minutes', 'Asia/Karachi');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d2740000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(
  public.api_get_appointment_labels(ARRAY['d2740000-0000-0000-0000-000000000031'::uuid])
    ->'d2740000-0000-0000-0000-000000000031'->>'facility_label',
  'AL clinic',
  'the parent proxy gets the clinic label for the child''s appointment'
);
SELECT set_config('request.jwt.claims', '{"sub":"d2740000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT is(
  public.api_get_appointment_labels(ARRAY['d2740000-0000-0000-0000-000000000031'::uuid]),
  '{}'::jsonb,
  'an unrelated patient gets nothing'
);

SELECT * FROM finish();
ROLLBACK;
