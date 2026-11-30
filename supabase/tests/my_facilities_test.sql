-- C-7 / ADR-0016 — the active org comes from membership, never facilities.limit(1).
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(10);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000001','authenticated','authenticated','mf_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000002','authenticated','authenticated','mf_other@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000003','authenticated','authenticated','mf_super@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000004','authenticated','authenticated','mf_pending@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ea000000-0000-0000-0000-000000000005','authenticated','authenticated','mf_both@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('eb000000-0000-0000-0000-000000000001','My Facilities — A','clinic'),
  ('eb000000-0000-0000-0000-000000000002','My Facilities — B','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role, valid_from, valid_until) VALUES
  ('ea000000-0000-0000-0000-000000000001','eb000000-0000-0000-0000-000000000001','doctor', now() - interval '1 day', NULL),
  ('ea000000-0000-0000-0000-000000000001','eb000000-0000-0000-0000-000000000002','doctor', now() - interval '3 days', now() - interval '1 day'),
  ('ea000000-0000-0000-0000-000000000002','eb000000-0000-0000-0000-000000000002','nurse', now() - interval '1 day', NULL),
  ('ea000000-0000-0000-0000-000000000003', NULL, 'super_admin', now() - interval '1 day', NULL),
  ('ea000000-0000-0000-0000-000000000004','eb000000-0000-0000-0000-000000000001','nurse', now() - interval '1 day', NULL),
  ('ea000000-0000-0000-0000-000000000005', NULL, 'super_admin', now() - interval '1 day', NULL),
  ('ea000000-0000-0000-0000-000000000005','eb000000-0000-0000-0000-000000000002','doctor', now() - interval '1 day', NULL);

-- Account status is the signup-trigger source of truth; make one caller pending.
UPDATE authz.user_coarse_roles SET status = 'pending' WHERE user_id = 'ea000000-0000-0000-0000-000000000004';

SELECT set_config('wumi.facility_count', (SELECT count(*)::text FROM public.facilities), true);
GRANT USAGE ON SCHEMA authz TO authenticated;
SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  (SELECT jsonb_agg(jsonb_build_object('organization_id', organization_id, 'role', role) ORDER BY organization_id)
     FROM public.api_get_my_facilities()),
  jsonb_build_array(jsonb_build_object(
    'organization_id','eb000000-0000-0000-0000-000000000001','role','doctor')),
  '(1) a doctor gets exactly their active membership — one concrete org, with the role');

SELECT ok(
  not exists (
    select 1 from public.api_get_my_facilities()
     where organization_id = 'eb000000-0000-0000-0000-000000000002'
  ),
  '(2) a lapsed membership window is hidden, not offered as a switchable org');

SELECT ok(
  not exists (
    select 1 from public.api_get_my_facilities() where role = 'nurse'
  ),
  '(3) another caller''s membership is never returned');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea000000-0000-0000-0000-000000000004')::text, true);
SELECT is(
  (SELECT count(*)::int FROM public.api_get_my_facilities()),
  0,
  '(4) an inactive account fails closed to an empty switcher, not an error or a leaked row');

SELECT set_config('request.jwt.claims', '{}'::text, true);
SELECT throws_ok(
  $$SELECT * FROM public.api_get_my_facilities()$$,
  'P0001', 'not_authenticated',
  '(5) no caller identity is refused');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea000000-0000-0000-0000-000000000003')::text, true);
SELECT is(
  (SELECT count(*)::int FROM public.api_get_my_facilities()),
  current_setting('wumi.facility_count')::int,
  '(6) a global super_admin gets every facility as an explicit concrete org to choose from');
SELECT ok(
  not exists (select 1 from public.api_get_my_facilities() where organization_id is null),
  '(7) no NULL organization row — no implicit all-facilities view is exposed');

SELECT set_config('request.jwt.claims',
  json_build_object(
    'sub','ea000000-0000-0000-0000-000000000001',
    'app_metadata', json_build_object('role','super_admin')
  )::text, true);
SELECT is(
  (SELECT count(*)::int FROM public.api_get_my_facilities()),
  1,
  '(8) AC-02: a forged role claim cannot widen the switcher');

SELECT ok(
  not exists (
    select 1 from authz.rate_limit_unwired() where fn = 'api_get_my_facilities'
  ),
  '(9) the new read is inside the per-user read-limit coverage gate');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ea000000-0000-0000-0000-000000000005')::text, true);
SELECT is(
  (SELECT count(*)::int FROM public.api_get_my_facilities()
    WHERE organization_id = 'eb000000-0000-0000-0000-000000000002'),
  1,
  '(10) a global super_admin with a concrete membership gets ONE row per facility');

SELECT * FROM finish();
ROLLBACK;
