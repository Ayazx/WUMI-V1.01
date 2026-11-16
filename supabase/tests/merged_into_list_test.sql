-- P-04 / G-06 tail — the record can say what was merged into it, which is what makes an undo possible.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(5);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ab000000-0000-0000-0000-000000000001','authenticated','authenticated','mi_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ab000000-0000-0000-0000-000000000002','authenticated','authenticated','mi_outsider@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('ac100000-0000-0000-0000-000000000001','Merged Into — Clinic','clinic'),
  ('ac100000-0000-0000-0000-000000000002','Merged Into — Elsewhere','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ab000000-0000-0000-0000-000000000001','ac100000-0000-0000-0000-000000000001','doctor'),
  ('ab000000-0000-0000-0000-000000000002','ac100000-0000-0000-0000-000000000002','doctor');

INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization)
VALUES
  ('ac200000-0000-0000-0000-000000000001','MI-SURVIVOR','tok-mi-1','Hina','Shah','female','1991-07-07','ac100000-0000-0000-0000-000000000001'),
  ('ac200000-0000-0000-0000-000000000002','MI-DUP-A','tok-mi-2','Hina','Shah','female','1991-07-07','ac100000-0000-0000-0000-000000000001'),
  ('ac200000-0000-0000-0000-000000000003','MI-DUP-B','tok-mi-3','Hina','Shah','female','1991-07-07','ac100000-0000-0000-0000-000000000001');

INSERT INTO public.encounters (patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('ac200000-0000-0000-0000-000000000001','ac100000-0000-0000-0000-000000000001','in-progress','AMB', now(), 'ab000000-0000-0000-0000-000000000001');

UPDATE public.patients
   SET merged_into = 'ac200000-0000-0000-0000-000000000001', merged_at = now() - interval '2 days',
       merged_by = 'ab000000-0000-0000-0000-000000000001', merge_reason = 'same CNIC, name misspelt'
 WHERE id = 'ac200000-0000-0000-0000-000000000002';
UPDATE public.patients
   SET merged_into = 'ac200000-0000-0000-0000-000000000001', merged_at = now() - interval '1 day',
       merged_by = 'ab000000-0000-0000-0000-000000000001', merge_reason = 'duplicate registration at desk 2'
 WHERE id = 'ac200000-0000-0000-0000-000000000003';

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ab000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  (SELECT count(*)::int FROM public.api_list_merged_into('ac200000-0000-0000-0000-000000000001')),
  2,
  '(1) ALLOW: the survivor lists both records that were merged into it');

SELECT is(
  (SELECT app_id FROM public.api_list_merged_into('ac200000-0000-0000-0000-000000000001') LIMIT 1),
  'MI-DUP-B',
  '(2) the most recent merge is first, so an undo targets the last act');

SELECT is(
  (SELECT merge_reason FROM public.api_list_merged_into('ac200000-0000-0000-0000-000000000001') LIMIT 1),
  'duplicate registration at desk 2',
  '(3) the reason travels with the entry, which is what an undo has to justify itself with');

-- Asking a merged-away id resolves to the survivor: the answer is the same whichever id the caller holds.
SELECT is(
  (SELECT count(*)::int FROM public.api_list_merged_into('ac200000-0000-0000-0000-000000000002')),
  2,
  '(4) a merged id resolves to its survivor rather than reporting itself');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ab000000-0000-0000-0000-000000000002')::text, true);
SELECT throws_ok(
  $$SELECT * FROM public.api_list_merged_into('ac200000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(5) DENY: a clinician with no treatment relationship cannot enumerate the chart''s history');

SELECT * FROM finish();
ROLLBACK;
