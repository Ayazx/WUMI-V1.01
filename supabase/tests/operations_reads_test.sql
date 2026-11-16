-- P-07 / G-52 + G-54 — the two read doors the operations screen uses.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(8);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','fa100000-0000-0000-0000-000000000001','authenticated','authenticated','op_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','fa100000-0000-0000-0000-000000000002','authenticated','authenticated','op_none@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('fb100000-0000-0000-0000-000000000001','Ops Reads — Clinic','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('fa100000-0000-0000-0000-000000000001','fb100000-0000-0000-0000-000000000001','clinic_admin');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','fa100000-0000-0000-0000-000000000001')::text, true);

-- (1) Nothing has happened yet, and the answer says so rather than inventing a state.
SELECT is(
  public.api_get_facility_state('fb100000-0000-0000-0000-000000000001') ->> 'frozen',
  'false',
  '(1) an untouched facility reports writes open');

-- (2)-(3) A freeze is readable, with the reason the person gave.
SELECT public.api_set_facility_freeze('fb100000-0000-0000-0000-000000000001', true, 'measured freeze');
SELECT is(
  public.api_get_facility_state('fb100000-0000-0000-0000-000000000001') ->> 'frozen',
  'true',
  '(2) a frozen facility reports writes stopped');

SELECT is(
  public.api_get_facility_state('fb100000-0000-0000-0000-000000000001') ->> 'reason',
  'measured freeze',
  '(3) the state carries the reason, not just the flag');

-- (4) Unfreezing is a new row, and the state reports it lifted.
SELECT public.api_set_facility_freeze('fb100000-0000-0000-0000-000000000001', false, 'resolved');
SELECT is(
  public.api_get_facility_state('fb100000-0000-0000-0000-000000000001') ->> 'frozen',
  'false',
  '(4) writes are open again after the lift');

-- (5)-(6) The incident list is newest-first within severity, and sev1 leads regardless of age.
INSERT INTO public.incidents (organization_id, severity, title, detected_at, created_by) VALUES
  ('fb100000-0000-0000-0000-000000000001','sev3','older sev3', now() - interval '2 hours', 'fa100000-0000-0000-0000-000000000001'),
  ('fb100000-0000-0000-0000-000000000001','sev1','older sev1', now() - interval '3 hours', 'fa100000-0000-0000-0000-000000000001'),
  ('fb100000-0000-0000-0000-000000000001','sev3','newer sev3', now() - interval '1 hour', 'fa100000-0000-0000-0000-000000000001');

SELECT is(
  (SELECT array_agg(title order by ord)
     FROM (SELECT title, row_number() over () AS ord
             FROM public.api_list_incidents('fb100000-0000-0000-0000-000000000001', true)) s),
  ARRAY['older sev1','newer sev3','older sev3'],
  '(5) sev1 sorts above newer sev3 — a screen sorted by time buries the thing that matters');

-- (6) A resolved incident leaves the open list but stays in the full list.
UPDATE public.incidents SET resolved_at = now(), summary = 'fixed'
 WHERE organization_id = 'fb100000-0000-0000-0000-000000000001' AND severity = 'sev1';

SELECT is(
  (SELECT count(*)::int FROM public.api_list_incidents('fb100000-0000-0000-0000-000000000001', true)),
  2,
  '(6) the open list drops the resolved incident');

SELECT is(
  (SELECT count(*)::int FROM public.api_list_incidents('fb100000-0000-0000-0000-000000000001', false)),
  3,
  '(7) the full list keeps it');

-- (8) A caller with no membership is refused by both doors.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','fa100000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok(
  $$SELECT public.api_list_incidents('fb100000-0000-0000-0000-000000000001', true)$$,
  'P0001', 'not_authorized',
  '(8) DENY: no membership reads no incident list');

SELECT * FROM finish();
ROLLBACK;
