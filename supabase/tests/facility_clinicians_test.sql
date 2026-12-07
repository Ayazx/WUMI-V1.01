-- api_list_facility_clinicians (migration …0271): only this facility's clinicians, readable names.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(4);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','d2710000-0000-0000-0000-000000000001','authenticated','authenticated','fc-nurse@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2710000-0000-0000-0000-000000000002','authenticated','authenticated','fc-doc@example.test'),
  ('00000000-0000-0000-0000-000000000000','d2710000-0000-0000-0000-000000000003','authenticated','authenticated','fc-otherdoc@example.test');
INSERT INTO public.facilities (id, name, timezone) VALUES
  ('d2710000-0000-0000-0000-000000000011','FC clinic','Asia/Karachi'),
  ('d2710000-0000-0000-0000-000000000012','FC other clinic','Asia/Karachi');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d2710000-0000-0000-0000-000000000001','d2710000-0000-0000-0000-000000000011','nurse'),
  ('d2710000-0000-0000-0000-000000000002','d2710000-0000-0000-0000-000000000011','doctor'),
  ('d2710000-0000-0000-0000-000000000003','d2710000-0000-0000-0000-000000000012','doctor');
INSERT INTO authz.user_coarse_roles (user_id, role, status) VALUES
  ('d2710000-0000-0000-0000-000000000001','nurse','active'),
  ('d2710000-0000-0000-0000-000000000002','doctor','active'),
  ('d2710000-0000-0000-0000-000000000003','doctor','active')
  ON CONFLICT (user_id) DO UPDATE SET status = 'active';
-- The invited doctor has no practitioner name; only the profile display name.
INSERT INTO public.practitioners (id, user_id) VALUES
  ('d2710000-0000-0000-0000-000000000021','d2710000-0000-0000-0000-000000000002'),
  ('d2710000-0000-0000-0000-000000000022','d2710000-0000-0000-0000-000000000003');
INSERT INTO public.profiles (id, display_name) VALUES ('d2710000-0000-0000-0000-000000000002', 'Dr Fixture')
  ON CONFLICT (id) DO UPDATE SET display_name = EXCLUDED.display_name;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d2710000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT is(
  (SELECT jsonb_agg(c->>'id') FROM jsonb_array_elements(public.api_list_facility_clinicians('d2710000-0000-0000-0000-000000000011')) c),
  '["d2710000-0000-0000-0000-000000000021"]'::jsonb,
  'reception sees only the doctor at its own facility'
);
SELECT is(
  public.api_list_facility_clinicians('d2710000-0000-0000-0000-000000000011')->0->>'label',
  'Dr Fixture',
  'a doctor without a practitioner name is labelled with the profile display name'
);
SELECT throws_ok(
  $$SELECT public.api_list_facility_clinicians('d2710000-0000-0000-0000-000000000012')$$,
  'P0001', 'not_authorized',
  'another facility''s clinician list is refused'
);
SELECT throws_ok(
  $$SELECT public.api_list_facility_clinicians(NULL)$$,
  'P0001', 'invalid_arguments',
  'a missing facility is refused'
);

SELECT * FROM finish();
ROLLBACK;
