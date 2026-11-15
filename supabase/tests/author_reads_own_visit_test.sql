-- P-03 / G-84 — the author can read the visit they signed, and only that.
--
-- The DENY cases are the point: a colleague at the same facility must not inherit the author's access,
-- and the author must not inherit the chart. If either regresses, this door has become a whole-chart
-- grant wearing a different name.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(9);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','fa000000-0000-0000-0000-000000000001','authenticated','authenticated','au_author@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','fa000000-0000-0000-0000-000000000002','authenticated','authenticated','au_colleague@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','fa000000-0000-0000-0000-000000000003','authenticated','authenticated','au_other@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('fb000000-0000-0000-0000-000000000001','Author Test — Clinic','clinic'),
  ('fb000000-0000-0000-0000-000000000002','Author Test — Elsewhere','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('fa000000-0000-0000-0000-000000000001','fb000000-0000-0000-0000-000000000001','doctor'),
  ('fa000000-0000-0000-0000-000000000002','fb000000-0000-0000-0000-000000000001','doctor'),
  ('fa000000-0000-0000-0000-000000000003','fb000000-0000-0000-0000-000000000002','doctor');

INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization)
VALUES
  ('fc000000-0000-0000-0000-000000000001','AU-PATIENT','tok-au-1','Rabia','Malik','female','1994-03-08','fb000000-0000-0000-0000-000000000001'),
  ('fc000000-0000-0000-0000-000000000002','AU-SECOND','tok-au-2','Tariq','Baig','male','1970-12-01','fb000000-0000-0000-0000-000000000001');

-- A SIGNED visit: this is the shape that closes the chart, and therefore the one that was unreadable.
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, period_end,
                               recorded_by, note_cipher, diagnosis_display)
VALUES
  ('fd000000-0000-0000-0000-000000000001','fc000000-0000-0000-0000-000000000001',
   'fb000000-0000-0000-0000-000000000001','finished','AMB', now() - interval '2 days', now() - interval '2 days',
   'fa000000-0000-0000-0000-000000000001',
   authz.encrypt_phi('Patient reports two days of fever, settled. No red flags.'), 'Viral fever'),
  -- A second patient the author has never treated, so "author for a different patient" is testable.
  ('fd000000-0000-0000-0000-000000000002','fc000000-0000-0000-0000-000000000002',
   'fb000000-0000-0000-0000-000000000001','finished','AMB', now() - interval '5 days', now() - interval '5 days',
   'fa000000-0000-0000-0000-000000000002',
   authz.encrypt_phi('Colleague note.'), 'Hypertension');

INSERT INTO public.encounter_addenda (encounter_id, patient_id, recorded_by, note_cipher)
VALUES ('fd000000-0000-0000-0000-000000000001','fc000000-0000-0000-0000-000000000001',
        'fa000000-0000-0000-0000-000000000001', authz.encrypt_phi('Addendum: culture negative.'));

-- ── (1)-(4) The author reads their own signed visit ──────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','fa000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  public.api_get_encounter_visit('fd000000-0000-0000-0000-000000000001') ->> 'note',
  'Patient reports two days of fever, settled. No red flags.',
  '(1) ALLOW: the author reads the note they wrote after signing it');

SELECT is(
  public.api_get_encounter_visit('fd000000-0000-0000-0000-000000000001') -> 'is_author',
  'true'::jsonb,
  '(2) the visit says whether the caller is its author, so a screen need not guess');

SELECT is(
  jsonb_array_length(public.api_get_encounter_visit('fd000000-0000-0000-0000-000000000001') -> 'addenda'),
  1,
  '(3) the addenda travel with the visit, so the append path has somewhere to render');

SELECT is(
  public.api_get_encounter_visit('fd000000-0000-0000-0000-000000000001') ->> 'diagnosis',
  'Viral fever',
  '(4) the structured diagnosis is part of the visit, not just the free text');

-- ── (5)-(8) The door is narrow ───────────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','fa000000-0000-0000-0000-000000000002')::text, true);

SELECT throws_ok(
  $$SELECT public.api_get_encounter_visit('fd000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(5) DENY: a colleague at the same facility does not inherit the author''s access');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','fa000000-0000-0000-0000-000000000001')::text, true);

SELECT throws_ok(
  $$SELECT public.api_get_encounter_visit('fd000000-0000-0000-0000-000000000002')$$,
  'P0001', 'not_authorized',
  '(6) DENY: the author cannot read a colleague''s visit for another patient');

SELECT throws_ok(
  $$SELECT public.api_get_patient_record('fc000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(7) DENY: the author still cannot open the whole chart — this is a visit, not a record grant');

SELECT is(
  authz.authored_encounter('fd000000-0000-0000-0000-000000000002'),
  false,
  '(8) the helper itself is per-visit, not per-patient');

-- ── (9) And the author can still append to what they wrote ───────────────────────────────────────
SELECT isnt(
  public.api_add_encounter_addendum('fd000000-0000-0000-0000-000000000001','Addendum: reviewed at follow-up.'),
  null::uuid,
  '(9) ALLOW: the author appends an addendum to their own signed visit');

SELECT * FROM finish();
ROLLBACK;
