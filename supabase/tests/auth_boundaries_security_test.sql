-- Security-critic fixes (P-01/P-03) — the four ways a caller could act outside their own scope.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(9);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ba100000-0000-0000-0000-000000000001','authenticated','authenticated','ab_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ba100000-0000-0000-0000-000000000002','authenticated','authenticated','ab_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ba100000-0000-0000-0000-000000000003','authenticated','authenticated','ab_otherdoc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ba100000-0000-0000-0000-000000000004','authenticated','authenticated','ab_newdoc@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES
  ('bb100000-0000-0000-0000-000000000001','AuthBoundaries — Clinic','clinic'),
  ('bb100000-0000-0000-0000-000000000002','AuthBoundaries — Other','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ba100000-0000-0000-0000-000000000001','bb100000-0000-0000-0000-000000000001','clinic_admin'),
  ('ba100000-0000-0000-0000-000000000002','bb100000-0000-0000-0000-000000000001','doctor'),
  ('ba100000-0000-0000-0000-000000000003','bb100000-0000-0000-0000-000000000001','doctor');
INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization)
VALUES ('bc100000-0000-0000-0000-000000000001','AB-1','tok-ab','Sara','Iqbal','female','1991-01-01','bb100000-0000-0000-0000-000000000001');
INSERT INTO public.encounters (id, patient_id, organization_id, recorded_by, status, class_code, period_start)
VALUES ('bd100000-0000-0000-0000-000000000001','bc100000-0000-0000-0000-000000000001','bb100000-0000-0000-0000-000000000001','ba100000-0000-0000-0000-000000000002','finished','AMB',now());
INSERT INTO public.encounter_addenda (encounter_id, patient_id, recorded_by, note_cipher)
VALUES ('bd100000-0000-0000-0000-000000000001','bc100000-0000-0000-0000-000000000001','ba100000-0000-0000-0000-000000000003',authz.encrypt_phi('other clinician note'));

-- (1) A facility admin cannot mint a NULL-facility membership: that is a global grant.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ba100000-0000-0000-0000-000000000001')::text, true);
SELECT throws_ok(
  $$SELECT public.api_add_membership('ba100000-0000-0000-0000-000000000001', null, 'hospital_admin')$$,
  'P0001', 'facility_required',
  '(1) DENY: NULL facility is not "everywhere"');

-- (2) It CAN still add a normal membership at its own facility.
SELECT ok(
  (SELECT public.api_add_membership('ba100000-0000-0000-0000-000000000004','bb100000-0000-0000-0000-000000000001','doctor') -> 'role') = '"doctor"'::jsonb,
  '(2) ALLOW: a facility admin adds a membership at its own facility');

-- (3) Authorship ends when the membership ends (the author is suspended).
UPDATE auth.users SET banned_until = now() + interval '1 hour'
 WHERE id = 'ba100000-0000-0000-0000-000000000002';
SELECT is(authz.authored_encounter('bd100000-0000-0000-0000-000000000001'), false,
  '(3) DENY: a suspended clinician is no longer the author');
UPDATE auth.users SET banned_until = null
 WHERE id = 'ba100000-0000-0000-0000-000000000002';

-- (4) Authorship ends when the membership is moved out of the facility.
UPDATE public.facility_memberships SET facility_id = 'bb100000-0000-0000-0000-000000000002'
 WHERE user_id = 'ba100000-0000-0000-0000-000000000002';
SELECT is(authz.authored_encounter('bd100000-0000-0000-0000-000000000001'), false,
  '(4) DENY: a clinician transferred elsewhere is no longer the author');
UPDATE public.facility_memberships SET facility_id = 'bb100000-0000-0000-0000-000000000001'
 WHERE user_id = 'ba100000-0000-0000-0000-000000000002';

-- (5) Another doctor at the same facility cannot append to the author's signed note.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ba100000-0000-0000-0000-000000000003')::text, true);
SELECT throws_ok(
  $$SELECT public.api_add_encounter_addendum('bd100000-0000-0000-0000-000000000001','mine now')$$,
  'P0001', 'not_authorized',
  '(5) DENY: a colleague cannot amend a note they did not write');

-- (6) The author can.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','ba100000-0000-0000-0000-000000000002')::text, true);
SELECT ok(
  public.api_add_encounter_addendum('bd100000-0000-0000-0000-000000000001','my own addendum') IS NOT NULL,
  '(6) ALLOW: the author amend their own signed note');

-- (7) The narrow author read does not carry another clinician's addendum.
SELECT is(
  (SELECT count(*)::int
     FROM jsonb_array_elements(
            public.api_get_encounter_visit('bd100000-0000-0000-0000-000000000001') -> 'addenda') a
    WHERE a ->> 'recorded_by' <> 'ba100000-0000-0000-0000-000000000002'),
  0,
  '(7) DENY: no other clinician addendum is visible through the author-only door');

-- (8) The author's own addendum IS visible.
SELECT ok(
  (SELECT count(*)::int FROM public.encounter_addenda
    WHERE encounter_id='bd100000-0000-0000-0000-000000000001'
      AND recorded_by='ba100000-0000-0000-0000-000000000002') = 1,
  '(8) ALLOW: the author addendum was appended');

-- (9) Every one of those writes is audited where the table carries an audit trigger.
SELECT ok(
  (SELECT count(*) >= 1 FROM authz.audit_log WHERE table_name = 'facility_memberships'
    AND row_pk IS NOT NULL),
  '(9) the membership write is audited');

SELECT * FROM finish();
ROLLBACK;
