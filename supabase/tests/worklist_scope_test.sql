-- MASTER-007 / B — the worklist resolves one authoritative facility or refuses.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(6);

INSERT INTO auth.users (instance_id,id,aud,role,email) VALUES
 ('00000000-0000-0000-0000-000000000000','fa910000-0000-0000-0000-000000000001','authenticated','authenticated','ws_doc@test.wumi');
INSERT INTO public.facilities (id,name,type) VALUES
 ('fb910000-0000-0000-0000-000000000001','Worklist A','clinic'),
 ('fb910000-0000-0000-0000-000000000002','Worklist B','clinic');
INSERT INTO public.facility_memberships (user_id,facility_id,role,valid_from,valid_until) VALUES
 ('fa910000-0000-0000-0000-000000000001','fb910000-0000-0000-0000-000000000001','doctor',now()-interval '1 day',null);
GRANT USAGE ON SCHEMA authz TO authenticated;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  json_build_object('sub','fa910000-0000-0000-0000-000000000001')::text, true);

SELECT ok(
  public.api_get_clinician_worklist(NULL) ? 'counts',
  '(1) NULL with exactly one valid membership still resolves');
SELECT is(
  public.api_get_clinician_worklist('fb910000-0000-0000-0000-000000000001') ->> 'acting_facility',
  'fb910000-0000-0000-0000-000000000001',
  '(2) explicit owned facility is the acting facility, not a first-row pick');
SELECT throws_ok(
  $$SELECT public.api_get_clinician_worklist('fb910000-0000-0000-0000-000000000002')$$,
  'P0001','not_authorized',
  '(3) DENY: explicit unowned facility never falls back to the owned one');

RESET ROLE;
UPDATE public.facility_memberships SET valid_until = now() - interval '1 hour'
 WHERE user_id='fa910000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT throws_ok(
  $$SELECT public.api_get_clinician_worklist(NULL)$$,
  'P0001','not_authorized',
  '(4) DENY: expired membership is not a valid fallback scope');

RESET ROLE;
UPDATE public.facility_memberships SET valid_until = null
 WHERE user_id='fa910000-0000-0000-0000-000000000001';
INSERT INTO public.facility_memberships (user_id,facility_id,role,valid_from) VALUES
 ('fa910000-0000-0000-0000-000000000001','fb910000-0000-0000-0000-000000000002','doctor',now()-interval '1 day');
SET LOCAL ROLE authenticated;
SELECT throws_ok(
  $$SELECT public.api_get_clinician_worklist(NULL)$$,
  'P0001','facility_required',
  '(5) DENY: multiple valid memberships require an explicit facility, no first-row pick');
SELECT is(
  public.api_get_clinician_worklist('fb910000-0000-0000-0000-000000000002') ->> 'acting_facility',
  'fb910000-0000-0000-0000-000000000002',
  '(6) with multiple memberships the explicit choice, not the first row, is returned');

SELECT * FROM finish();
ROLLBACK;
