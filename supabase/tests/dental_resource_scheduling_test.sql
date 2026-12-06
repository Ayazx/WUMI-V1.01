BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(38);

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

SELECT is(
  public.api_list_dental_resources('f5240000-0000-0000-0000-000000000002')->>'reason',
  'dental_not_enabled', 'A facility with staff authority still needs dental enablement');

SELECT is(jsonb_array_length(public.api_list_dental_resources(current_setting('wumi.test_org')::uuid)->'practitioners'),
  2, 'Resource list scopes practitioners to the facility');
SELECT is(public.api_add_dental_resource(current_setting('wumi.test_org')::uuid, 'chair', '  cHAIR 1')->>'reason',
  'duplicate_resource', 'Resource labels are case insensitive within a facility and kind');
SELECT is(public.api_add_dental_resource(current_setting('wumi.test_org')::uuid, 'chair', 'Chair 3')->>'ok',
  'true', 'Clinic admin can add a resource');
SELECT is(public.api_get_dental_slots(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_dentist')::uuid,
  'e5240000-0000-0000-0000-000000000005', current_setting('wumi.test_assistant')::uuid, '2054-12-09'
)->>'reason', 'invalid_resources', 'Foreign chair cannot enter the facility slot projection');
SELECT is(jsonb_array_length(public.api_get_dental_slots(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_dentist')::uuid,
  current_setting('wumi.test_chair')::uuid, current_setting('wumi.test_assistant')::uuid, '2054-12-09'
)->'slots'), 6, 'The canonical clinician grid projects six available combined slots');

SELECT set_config('wumi.test_book', public.api_book_dental_appointment(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid,
  current_setting('wumi.test_dentist')::uuid, current_setting('wumi.test_chair')::uuid,
  current_setting('wumi.test_assistant')::uuid, '2054-12-09 09:00+05', '2054-12-09 09:30+05',
  current_setting('wumi.test_request')::uuid
)::text, true);
SELECT is(current_setting('wumi.test_book')::jsonb->>'ok', 'true', 'Combined appointment commits');
SELECT is(public.api_book_dental_appointment(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid,
  current_setting('wumi.test_dentist')::uuid, current_setting('wumi.test_chair')::uuid,
  current_setting('wumi.test_assistant')::uuid, '2054-12-09 09:00+05', '2054-12-09 09:30+05',
  current_setting('wumi.test_request')::uuid
)->>'appointment_id', current_setting('wumi.test_book')::jsonb->>'appointment_id', 'Exact retry returns same appointment');
SELECT is(public.api_book_dental_appointment(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid,
  current_setting('wumi.test_dentist')::uuid, current_setting('wumi.test_chair')::uuid,
  current_setting('wumi.test_assistant')::uuid, '2054-12-09 09:30+05', '2054-12-09 10:00+05',
  current_setting('wumi.test_request')::uuid
)->>'reason', 'request_changed', 'A changed operation cannot reuse a request ID');

SELECT set_config('wumi.test_chair_conflict', public.api_book_dental_appointment(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid,
  'c5240000-0000-0000-0000-000000000002', current_setting('wumi.test_chair')::uuid,
  'e5240000-0000-0000-0000-000000000004', '2054-12-09 09:00+05', '2054-12-09 09:30+05',
  'a5240000-0000-0000-0000-000000000002'
)::text, true);
SELECT is(current_setting('wumi.test_chair_conflict')::jsonb->>'reason', 'slot_taken',
  'An independently free dentist and assistant cannot double book the chair');
SELECT is(current_setting('wumi.test_chair_conflict')::jsonb->'alternatives'->0->>'start_local', '09:30',
  'Chair conflict alternative matches all requested resources');
SELECT is(public.api_book_dental_appointment(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid,
  'c5240000-0000-0000-0000-000000000002', 'e5240000-0000-0000-0000-000000000003',
  current_setting('wumi.test_assistant')::uuid, '2054-12-09 09:00+05', '2054-12-09 09:30+05',
  'a5240000-0000-0000-0000-000000000003'
)->>'reason', 'slot_taken', 'An independently free chair and dentist cannot double book the assistant');

SELECT set_config('wumi.test_next', public.api_book_dental_appointment(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid,
  'c5240000-0000-0000-0000-000000000002', current_setting('wumi.test_chair')::uuid,
  'e5240000-0000-0000-0000-000000000004', '2054-12-09 09:30+05', '2054-12-09 10:00+05',
  'a5240000-0000-0000-0000-000000000002'
)::text, true);
SELECT is(current_setting('wumi.test_next')::jsonb->>'ok', 'true', 'Adjacent interval is available');
SELECT is(public.api_reschedule_appointment(
  (current_setting('wumi.test_book')::jsonb->>'appointment_id')::uuid, '2054-12-09 09:30+05', '2054-12-09 10:00+05'
)->>'reason', 'slot_taken', 'Canonical move respects the chair and assistant constraints');

RESET ROLE;
SELECT is((SELECT status FROM public.appointments
  WHERE id = (current_setting('wumi.test_book')::jsonb->>'appointment_id')::uuid), 'booked',
  'A refused move preserves the original appointment');
SELECT is((SELECT count(*) FROM public.appointments a
  WHERE a.organization_id = current_setting('wumi.test_org')::uuid), 2::bigint,
  'Refused chair and assistant bookings and the refused move leave no partial appointment');

SET LOCAL ROLE authenticated;
SELECT set_config('wumi.test_move', public.api_reschedule_appointment(
  (current_setting('wumi.test_book')::jsonb->>'appointment_id')::uuid, '2054-12-09 10:00+05', '2054-12-09 10:30+05'
)::text, true);
SELECT is(current_setting('wumi.test_move')::jsonb->>'rescheduled', 'true', 'Canonical move commits when resources are free');
SELECT is(public.api_cancel_appointment((current_setting('wumi.test_move')::jsonb->>'id')::uuid)->>'cancelled',
  'true', 'Canonical cancellation retains appointment history');

RESET ROLE;
SELECT is((SELECT jsonb_build_array(chair_id, assistant_id, active)::text FROM public.dental_reservations
  WHERE id = (current_setting('wumi.test_move')::jsonb->>'id')::uuid),
  jsonb_build_array(current_setting('wumi.test_chair')::uuid, current_setting('wumi.test_assistant')::uuid, false)::text,
  'Replacement inherited the original chair and assistant, then cancellation freed them');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"25240000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT is(public.api_list_dental_resources(current_setting('wumi.test_org')::uuid)->>'reason',
  'not_authorized', 'Patient cannot read the staff resource roster');
SELECT is(public.api_book_dental_appointment(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid,
  current_setting('wumi.test_dentist')::uuid, current_setting('wumi.test_chair')::uuid,
  current_setting('wumi.test_assistant')::uuid, '2054-12-09 10:00+05', '2054-12-09 10:30+05',
  'a5240000-0000-0000-0000-000000000004'
)->>'reason', 'not_authorized', 'Patient cannot book through the staff-only dental entry point');
SELECT ok(NOT has_table_privilege('authenticated', 'public.dental_reservations', 'INSERT'),
  'Clients cannot bypass resource reservations through direct writes');


SELECT is(public.api_set_dental_resource_hours(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_chair')::uuid,
  true, 127, NULL, NULL, 0
)->>'reason', 'not_authorized', 'Patient cannot configure chair hours');

SELECT set_config('request.jwt.claims',
  '{"sub":"25240000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(public.api_set_dental_resource_hours(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_chair')::uuid,
  true, 127, '09:00', '12:00', 15
)->>'ok', 'true', 'Scoped admin sets a chair cleanup buffer and hours');
SELECT is(public.api_set_dental_resource_hours(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_assistant')::uuid,
  true, 127, '09:30', '11:00', 0
)->>'ok', 'true', 'Scoped admin sets assistant hours');
SELECT is(jsonb_array_length(public.api_get_dental_slots(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_dentist')::uuid,
  current_setting('wumi.test_chair')::uuid, current_setting('wumi.test_assistant')::uuid, '2054-12-10'
)->'slots'), 3, 'Availability intersects clinician, chair, and assistant hours');
SELECT is(public.api_book_dental_appointment(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid,
  current_setting('wumi.test_dentist')::uuid, current_setting('wumi.test_chair')::uuid,
  current_setting('wumi.test_assistant')::uuid, '2054-12-10 09:00+05', '2054-12-10 09:30+05',
  'a5240000-0000-0000-0000-000000000010'
)->>'reason', 'slot_taken', 'Direct booking cannot bypass assistant hours');

SELECT set_config('wumi.test_waitlist', public.api_add_dental_waitlist(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid, '2054-12-10'
)::text, true);
SELECT is(current_setting('wumi.test_waitlist')::jsonb->>'ok',
  'true', 'A patient with facility history can enter the waitlist');
SELECT is(public.api_add_dental_waitlist(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid, '2054-12-10'
)->>'reason', 'already_waitlisted', 'Patient has one open entry per facility');
SELECT is(jsonb_array_length(public.api_list_dental_followups(current_setting('wumi.test_org')::uuid)->'waitlist'),
  1, 'Open waitlist is visible from the facility worklist');
SELECT is(public.api_book_dental_waitlist_appointment(
  current_setting('wumi.test_org')::uuid, (current_setting('wumi.test_waitlist')::jsonb->>'waitlist_id')::uuid,
  current_setting('wumi.test_dentist')::uuid, current_setting('wumi.test_chair')::uuid,
  current_setting('wumi.test_assistant')::uuid, '2054-12-09 11:00+05', '2054-12-09 11:30+05',
  'a5240000-0000-0000-0000-000000000011'
)->>'reason', 'waitlist_before_earliest_date', 'Booking honors the waitlisted minimum date');
SELECT set_config('wumi.test_waitlist_book', public.api_book_dental_waitlist_appointment(
  current_setting('wumi.test_org')::uuid, (current_setting('wumi.test_waitlist')::jsonb->>'waitlist_id')::uuid,
  current_setting('wumi.test_dentist')::uuid, current_setting('wumi.test_chair')::uuid,
  current_setting('wumi.test_assistant')::uuid, '2054-12-10 09:30+05', '2054-12-10 10:00+05',
  'a5240000-0000-0000-0000-000000000011'
)::text, true);
SELECT is(current_setting('wumi.test_waitlist_book')::jsonb->>'ok',
  'true', 'A waitlisted patient gets a canonical multi-resource booking');
SELECT is(jsonb_array_length(public.api_list_dental_followups(current_setting('wumi.test_org')::uuid)->'waitlist'),
  0, 'Successful booking resolves the waitlist');
SELECT is(public.api_book_dental_waitlist_appointment(
  current_setting('wumi.test_org')::uuid, (current_setting('wumi.test_waitlist')::jsonb->>'waitlist_id')::uuid,
  current_setting('wumi.test_dentist')::uuid, current_setting('wumi.test_chair')::uuid,
  current_setting('wumi.test_assistant')::uuid, '2054-12-10 09:30+05', '2054-12-10 10:00+05',
  'a5240000-0000-0000-0000-000000000011'
)->>'appointment_id', current_setting('wumi.test_waitlist_book')::jsonb->>'appointment_id',
  'Exact waitlist booking replay returns the same appointment');

SELECT is(public.api_book_dental_appointment(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_patient')::uuid,
  'c5240000-0000-0000-0000-000000000002', current_setting('wumi.test_chair')::uuid,
  'e5240000-0000-0000-0000-000000000004', '2054-12-10 10:00+05', '2054-12-10 10:30+05',
  'a5240000-0000-0000-0000-000000000012'
)->>'reason', 'slot_taken', 'Another dentist cannot start during chair cleanup');
SELECT is(public.api_set_dental_resource_hours(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_assistant')::uuid,
  false, 127, NULL, NULL, 0
)->>'ok', 'true', 'Scoping an assistant inactive saves the policy');
SELECT is(jsonb_array_length(public.api_get_dental_slots(
  current_setting('wumi.test_org')::uuid, current_setting('wumi.test_dentist')::uuid,
  current_setting('wumi.test_chair')::uuid, current_setting('wumi.test_assistant')::uuid, '2054-12-10'
)->'slots'), 0, 'Inactive assistant cannot appear in a new availability offer');

RESET ROLE;
SELECT is((
  SELECT upper(chair_occupied) - upper(occupied) FROM public.dental_reservations
  WHERE id = (current_setting('wumi.test_waitlist_book')::jsonb->>'appointment_id')::uuid AND active
), interval '15 minutes', 'Existing booking and its cleanup interval survive resource edits');

SELECT * FROM finish();
ROLLBACK;
