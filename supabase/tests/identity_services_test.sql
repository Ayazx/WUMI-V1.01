-- P-11 / G-77 — a screen may only offer a provider the database says is usable.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(4);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','fc100000-0000-0000-0000-000000000001','authenticated','authenticated','is_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','fc100000-0000-0000-0000-000000000002','authenticated','authenticated','is_none@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES
  ('fd100000-0000-0000-0000-000000000001','Identity Services — Clinic','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('fc100000-0000-0000-0000-000000000001','fd100000-0000-0000-0000-000000000001','doctor');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','fc100000-0000-0000-0000-000000000001')::text, true);

-- (1) Disabled providers are listed, so a screen can say "not configured" instead of hiding the fact.
SELECT ok(
  (SELECT count(*) >= 1 FROM public.api_list_identity_services('fd100000-0000-0000-0000-000000000001')
    WHERE NOT usable),
  '(1) a disabled provider is reported as unusable, not omitted');

-- (2) The usable flag is exactly the conjunction of both statuses.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM public.api_list_identity_services('fd100000-0000-0000-0000-000000000001') s
    WHERE s.usable <> (s.service_status = 'enabled' AND s.provider_status = 'enabled')
  ),
  '(2) usable means the service AND its provider are enabled');

-- (3) Usable services sort first, so a screen that offers one offers a working one.
SELECT is(
  (SELECT usable FROM public.api_list_identity_services('fd100000-0000-0000-0000-000000000001') LIMIT 1),
  true,
  '(3) the first row is a usable service');

-- (4) A caller without identity.verify is refused.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','fc100000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok(
  $$SELECT * FROM public.api_list_identity_services('fd100000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(4) DENY: no membership reads no provider list');

SELECT * FROM finish();
ROLLBACK;
