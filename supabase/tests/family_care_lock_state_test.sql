-- api_list_my_family_care (migration …0275): the teen's caregiver list carries the adolescent lock state.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(1);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','d2750000-0000-0000-0000-000000000001','authenticated','authenticated','fl-teen@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2750000-0000-0000-0000-000000000002','authenticated','authenticated','fl-parent@example.test');
INSERT INTO authz.user_coarse_roles (user_id, role, status) VALUES
  ('d2750000-0000-0000-0000-000000000001','patient','active')
  ON CONFLICT (user_id) DO UPDATE SET status = 'active';
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name) VALUES
  ('d2750000-0000-0000-0000-000000000011','d2750000-0000-0000-0000-000000000001','WMH-FL275TST','Teen','Fixture');
INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status, adolescent_confidentiality_lock) VALUES
  ('d2750000-0000-0000-0000-000000000011','d2750000-0000-0000-0000-000000000002','parent','active', true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d2750000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(
  (public.api_list_my_family_care()->'caregivers'->0->>'adolescent_confidentiality_lock')::boolean,
  true,
  'the caregiver entry says the lock is on'
);

SELECT * FROM finish();
ROLLBACK;
