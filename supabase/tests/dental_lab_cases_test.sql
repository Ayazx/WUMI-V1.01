BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(21);

INSERT INTO auth.users (instance_id, id, aud, role, email)
SELECT '00000000-0000-0000-0000-000000000000', actor, 'authenticated', 'authenticated',
       'dental-fixture-' || i || '@test.wumi'
FROM (VALUES
  (1, '25240000-0000-0000-0000-000000000001'::uuid),
  (2, '25240000-0000-0000-0000-000000000002'::uuid),
  (3, '25240000-0000-0000-0000-000000000003'::uuid),
  (4, '25240000-0000-0000-0000-000000000004'::uuid)
) AS identities(i, actor);

INSERT INTO public.facilities (id, name, type) VALUES
  ('f5240000-0000-0000-0000-000000000001', 'Synthetic dental booking clinic', 'clinic'),
  ('f5240000-0000-0000-0000-000000000002', 'Independent dental booking clinic', 'clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('25240000-0000-0000-0000-000000000001', 'f5240000-0000-0000-0000-000000000001', 'clinic_admin'),
  ('25240000-0000-0000-0000-000000000001', 'f5240000-0000-0000-0000-000000000002', 'clinic_admin'),
  ('25240000-0000-0000-0000-000000000002', 'f5240000-0000-0000-0000-000000000001', 'doctor'),
  ('25240000-0000-0000-0000-000000000003', 'f5240000-0000-0000-0000-000000000001', 'doctor');

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('c5240000-0000-0000-0000-000000000001', '25240000-0000-0000-0000-000000000002', 'Synthetic', 'One'),
  ('c5240000-0000-0000-0000-000000000002', '25240000-0000-0000-0000-000000000003', 'Synthetic', 'Two');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b5240000-0000-0000-0000-000000000001', '25240000-0000-0000-0000-000000000004',
        authz.issue_app_id(), 'Synthetic', 'Patient', 'unknown', '1990-01-01');

INSERT INTO public.practitioner_availability
  (practitioner_id, organization_id, weekday, starts_at_local, ends_at_local, slot_minutes, effective_from)
SELECT p.id, 'f5240000-0000-0000-0000-000000000001', g, time '09:00', time '12:00', 30, date '2026-01-01'
FROM generate_series(0,6) g
CROSS JOIN (VALUES ('c5240000-0000-0000-0000-000000000001'::uuid),
                   ('c5240000-0000-0000-0000-000000000002'::uuid)) AS p(id);

INSERT INTO authz.dental_enabled_facilities (organization_id) VALUES
  ('f5240000-0000-0000-0000-000000000001');

INSERT INTO public.dental_resources (id, organization_id, kind, label) VALUES
  ('e5240000-0000-0000-0000-000000000001', 'f5240000-0000-0000-0000-000000000001', 'chair', 'Chair 1'),
  ('e5240000-0000-0000-0000-000000000002', 'f5240000-0000-0000-0000-000000000001', 'assistant', 'Assistant 1'),
  ('e5240000-0000-0000-0000-000000000003', 'f5240000-0000-0000-0000-000000000001', 'chair', 'Chair 2'),
  ('e5240000-0000-0000-0000-000000000004', 'f5240000-0000-0000-0000-000000000001', 'assistant', 'Assistant 2'),
  ('e5240000-0000-0000-0000-000000000005', 'f5240000-0000-0000-0000-000000000002', 'chair', 'Other clinic chair');

SELECT set_config('wumi.test_org', 'f5240000-0000-0000-0000-000000000001', true);
SELECT set_config('wumi.test_patient', 'b5240000-0000-0000-0000-000000000001', true);
SELECT set_config('wumi.test_dentist', 'c5240000-0000-0000-0000-000000000001', true);
SELECT set_config('wumi.test_chair', 'e5240000-0000-0000-0000-000000000001', true);
SELECT set_config('wumi.test_assistant', 'e5240000-0000-0000-0000-000000000002', true);
SELECT set_config('wumi.test_request', 'a5240000-0000-0000-0000-000000000001', true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"25240000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT ok(NOT has_table_privilege('authenticated','public.dental_lab_cases','INSERT')
  AND NOT has_function_privilege('anon','public.api_list_dental_lab_cases(uuid)','EXECUTE'),
  'Case rows and anonymous queue access are restricted');

SELECT set_config('wumi.test_book', public.api_book_dental_appointment(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid,
  current_setting('wumi.test_dentist')::uuid, current_setting('wumi.test_chair')::uuid,
  current_setting('wumi.test_assistant')::uuid, '2054-12-09 09:00+05', '2054-12-09 09:30+05',
  current_setting('wumi.test_request')::uuid
)::text, true);
SELECT is(current_setting('wumi.test_book')::jsonb->>'ok','true','An authorized dental fitting is booked');
SELECT set_config('wumi.lab_fitting',current_setting('wumi.test_book')::jsonb->>'appointment_id',true);
SELECT throws_ok($$SELECT public.api_create_dental_lab_case(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.lab_fitting')::uuid,
  'Fixture laboratory','CROWN-001','2054-12-09 09:30',current_setting('wumi.test_request')::uuid,
  gen_random_uuid()
)$$,'P0001','dental_case_link_unavailable','Missing stage cannot be attached to the fitting');

SELECT throws_ok($$SELECT public.api_create_dental_lab_case(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.lab_fitting')::uuid,
  'Fixture laboratory','CROWN-000','2020-12-09 09:30',gen_random_uuid()
)$$,'P0001','dental_case_due_in_past','A new lab case cannot already be overdue');

SELECT set_config('wumi.lab_case', public.api_create_dental_lab_case(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.lab_fitting')::uuid,
  'Fixture laboratory','CROWN-001','2054-12-09 09:30',current_setting('wumi.test_request')::uuid
)->>'id',true);
SELECT is(public.api_create_dental_lab_case(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.lab_fitting')::uuid,
  'Fixture laboratory','CROWN-001','2054-12-09 09:30',current_setting('wumi.test_request')::uuid
)->>'id',current_setting('wumi.lab_case'),'Exact retry retains one case');

SELECT is(public.api_list_dental_lab_cases(current_setting('wumi.test_org')::uuid)
  ->'cases'->0->>'fitting_at_risk','true','Due after fitting raises a timing exception');
SELECT is((public.api_list_dental_lab_cases(current_setting('wumi.test_org')::uuid)
  ->'cases'->0->>'due_at')::timestamptz,'2054-12-09 04:30Z'::timestamptz,
  'Due time is saved using the facility timezone');
SELECT throws_ok($$SELECT public.api_list_dental_lab_cases('f5240000-0000-0000-0000-000000000002')$$,
  'P0001','not_authorized','Membership does not bypass dental enablement');
SELECT throws_ok($$SELECT public.api_update_dental_lab_case(
  current_setting('wumi.test_org')::uuid,current_setting('wumi.lab_case')::uuid,1,'received'
)$$,'P0001','invalid_dental_case_transition','Receive cannot skip dispatch');
SELECT is(public.api_update_dental_lab_case(
  current_setting('wumi.test_org')::uuid,current_setting('wumi.lab_case')::uuid,1,'dispatched'
)->>'status','dispatched','Staff record dispatch');
SELECT throws_ok($$SELECT public.api_update_dental_lab_case(
  current_setting('wumi.test_org')::uuid,current_setting('wumi.lab_case')::uuid,1,'received'
)$$,'P0001','stale_dental_case','Stale update cannot overwrite a later version');
SELECT is(public.api_update_dental_lab_case(
  current_setting('wumi.test_org')::uuid,current_setting('wumi.lab_case')::uuid,2,'received'
)->>'status','received','Dispatched case can be received');
SELECT is(public.api_list_dental_lab_cases(current_setting('wumi.test_org')::uuid)
  ->'cases'->0->>'fitting_at_risk','false','Receipt clears the due-time fitting warning');
SELECT throws_ok($$SELECT public.api_update_dental_lab_case(
  current_setting('wumi.test_org')::uuid,current_setting('wumi.lab_case')::uuid,3,'remake'
)$$,'P0001','dental_case_due_required','Remake requires a new due time');
SELECT throws_ok($$SELECT public.api_update_dental_lab_case(
  current_setting('wumi.test_org')::uuid,current_setting('wumi.lab_case')::uuid,3,'remake','2020-12-09 10:30'
)$$,'P0001','dental_case_due_in_past','A remake cannot be due in the past');
SELECT is(public.api_update_dental_lab_case(
  current_setting('wumi.test_org')::uuid,current_setting('wumi.lab_case')::uuid,3,'remake','2054-12-09 10:30'
)->>'status','remake','Remake records a revised due time');
SELECT throws_ok($$SELECT public.api_create_dental_lab_case(
  current_setting('wumi.test_org')::uuid,current_setting('wumi.lab_fitting')::uuid,
  'Fixture laboratory','CROWN-001','2054-12-09 10:30',current_setting('wumi.test_request')::uuid
)$$,'P0001','request_conflict','Retry compares the original due time after a remake');
SELECT set_config('wumi.lab_move',public.api_reschedule_appointment(
  current_setting('wumi.lab_fitting')::uuid,'2054-12-09 10:00+05','2054-12-09 10:30+05'
)->>'id',true);
SELECT is(public.api_list_dental_lab_cases(current_setting('wumi.test_org')::uuid)
  ->'cases'->0->>'fitting_id',current_setting('wumi.lab_move'),'Lab case follows canonical fitting replacement');
SELECT public.api_cancel_appointment(current_setting('wumi.lab_move')::uuid);
SELECT is(public.api_list_dental_lab_cases(current_setting('wumi.test_org')::uuid)
  ->'cases'->0->>'needs_fitting','true','Cancelled fitting appears as an exception');

RESET ROLE;
INSERT INTO public.facility_freezes (organization_id, frozen, reason, frozen_by)
VALUES (current_setting('wumi.test_org')::uuid, true, 'Synthetic freeze',
  '25240000-0000-0000-0000-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_update_dental_lab_case(
  current_setting('wumi.test_org')::uuid,current_setting('wumi.lab_case')::uuid,4,'dispatched'
)$$,'P0001','facility_frozen','Site freeze stops case writes');

SELECT set_config('request.jwt.claims',
  '{"sub":"25240000-0000-0000-0000-000000000004","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_list_dental_lab_cases(current_setting('wumi.test_org')::uuid)$$,
  'P0001','not_authorized','Patient cannot read the staff case queue');
SELECT * FROM finish();
ROLLBACK;
