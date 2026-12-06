BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(31);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','da410000-0000-0000-0000-000000000001','authenticated','authenticated','access-patient@example.test'),
  ('00000000-0000-0000-0000-000000000000','da410000-0000-0000-0000-000000000002','authenticated','authenticated','access-doctor@example.test'),
  ('00000000-0000-0000-0000-000000000000','da410000-0000-0000-0000-000000000003','authenticated','authenticated','access-desk@example.test'),
  ('00000000-0000-0000-0000-000000000000','da410000-0000-0000-0000-000000000004','authenticated','authenticated','access-guardian@example.test');

INSERT INTO public.facilities (id, name, timezone) VALUES
  ('da410000-0000-0000-0000-000000000011','Patient-access test clinic','Asia/Karachi'),
  ('da410000-0000-0000-0000-000000000012','Patient-access other clinic','Asia/Karachi');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('da410000-0000-0000-0000-000000000002','da410000-0000-0000-0000-000000000011','doctor'),
  ('da410000-0000-0000-0000-000000000003','da410000-0000-0000-0000-000000000011','clinic_admin'),
  ('da410000-0000-0000-0000-000000000003','da410000-0000-0000-0000-000000000012','clinic_admin');

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('da410000-0000-0000-0000-000000000021','da410000-0000-0000-0000-000000000002','Care','Clinician');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, birth_date, gender) VALUES
  ('da410000-0000-0000-0000-000000000031','da410000-0000-0000-0000-000000000001',authz.issue_app_id(),'First','Subject','1993-02-10','female'),
  ('da410000-0000-0000-0000-000000000032',NULL,authz.issue_app_id(),'Proxy','Subject','2019-02-10','female');
INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status) VALUES
  ('da410000-0000-0000-0000-000000000032','da410000-0000-0000-0000-000000000004','parent','active');
INSERT INTO public.practitioner_availability (
  organization_id, practitioner_id, weekday, starts_at_local, ends_at_local, slot_minutes, effective_from, created_by
) VALUES (
  'da410000-0000-0000-0000-000000000011', 'da410000-0000-0000-0000-000000000021',
  extract(isodow FROM date '2054-12-07')::integer, '09:00', '12:00', 30, '2054-12-07',
  'da410000-0000-0000-0000-000000000002'
);

INSERT INTO public.appointments (
  id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone, description
)
SELECT 'da410000-0000-0000-0000-000000000041','da410000-0000-0000-0000-000000000031',
       'da410000-0000-0000-0000-000000000011','da410000-0000-0000-0000-000000000021',
       'booked', local_start, local_start + interval '30 minutes','Asia/Karachi','Withheld reason'
FROM (
  SELECT date_trunc('day', now() AT TIME ZONE 'Asia/Karachi') AT TIME ZONE 'Asia/Karachi' AS local_start
) AS schedule;

-- A different open draft must never be attached to the booked visit.
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES (
  'da410000-0000-0000-0000-000000000051','da410000-0000-0000-0000-000000000031',
  'da410000-0000-0000-0000-000000000011','in-progress','AMB',now() - interval '1 day',
  'da410000-0000-0000-0000-000000000002'
);

CREATE FUNCTION pg_temp.book_access(
  p_request uuid DEFAULT 'da410000-0000-0000-0000-000000000061',
  p_start timestamptz DEFAULT '2054-12-07 09:00:00+05',
  p_patient uuid DEFAULT 'da410000-0000-0000-0000-000000000031',
  p_description text DEFAULT 'Test booking'
) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_book_patient_appointment(
    p_patient, 'da410000-0000-0000-0000-000000000021', 'da410000-0000-0000-0000-000000000011',
    p_start, p_start + interval '30 minutes', p_request, p_description
  )
$$;

CREATE FUNCTION pg_temp.arrive_access(
  p_confirmed boolean,
  p_site uuid DEFAULT 'da410000-0000-0000-0000-000000000011',
  p_patient uuid DEFAULT 'da410000-0000-0000-0000-000000000031'
) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_transition_reception_appointment(
    p_site,'da410000-0000-0000-0000-000000000041',p_patient,'arrive',p_confirmed
  )
$$;

CREATE FUNCTION pg_temp.open_access() RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_open_arrived_consultation(
    'da410000-0000-0000-0000-000000000011','da410000-0000-0000-0000-000000000041',
    'da410000-0000-0000-0000-000000000031'
  )
$$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"da410000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT set_config('wumi.test_booking_receipt',pg_temp.book_access()::text,true);
SELECT is(current_setting('wumi.test_booking_receipt')::jsonb->>'booked','true','patient books a canonical published slot');
SELECT is(
  pg_temp.book_access()->>'id', current_setting('wumi.test_booking_receipt')::jsonb->>'id',
  'same operation returns the original appointment receipt'
);
SELECT is(pg_temp.book_access()->>'reused','true','retry does not book again');
SELECT is(
  pg_temp.book_access(p_description := 'Changed reason')->>'reason','request_changed',
  'changed payload cannot reuse a previously committed operation key'
);
SELECT is(
  pg_temp.book_access('da410000-0000-0000-0000-000000000062')->>'reason','slot_taken',
  'a different operation competing for the time gets an authoritative slot conflict'
);
SELECT throws_ok(
  $$SELECT pg_temp.book_access(p_patient := 'da410000-0000-0000-0000-000000000032')$$,
  'P0001','not_authorized','a patient cannot use another chart to book or replay'
);
SELECT is(
  public.api_cancel_appointment((current_setting('wumi.test_booking_receipt')::jsonb->>'id')::uuid)->>'cancelled',
  'true','patient can cancel the committed appointment'
);
SELECT is(pg_temp.book_access()->>'reason','booking_no_longer_current','cancelled receipts cannot be mistaken for a new confirmation');
SELECT throws_ok($$SELECT pg_temp.arrive_access(true)$$,'P0001','not_authorized','patient cannot mark arrival');

SELECT set_config('request.jwt.claims','{"sub":"da410000-0000-0000-0000-000000000004","role":"authenticated"}',true);
SELECT is(
  pg_temp.book_access('da410000-0000-0000-0000-000000000063','2054-12-07 10:00:00+05',
                      'da410000-0000-0000-0000-000000000032')->>'via','proxy',
  'an active guardian can book for a dependent'
);
RESET ROLE;
UPDATE public.patient_relationships SET status = 'inactive'
WHERE patient_id = 'da410000-0000-0000-0000-000000000032';
SET LOCAL ROLE authenticated;
SELECT throws_ok(
  $$SELECT pg_temp.book_access('da410000-0000-0000-0000-000000000063','2054-12-07 10:00:00+05',
                             'da410000-0000-0000-0000-000000000032')$$,
  'P0001','not_authorized','revoked guardian cannot replay an earlier receipt'
);

SELECT set_config('request.jwt.claims','{"sub":"da410000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT set_config(
  'wumi.test_move_original',
  pg_temp.book_access('da410000-0000-0000-0000-000000000064','2054-12-07 11:00:00+05')->>'id',
  true
);
SELECT is(
  public.api_reschedule_patient_appointment(
    current_setting('wumi.test_move_original')::uuid, '2054-12-07 11:00:00+05', '2054-12-07 11:30:00+05',
    'da410000-0000-0000-0000-000000000065'
  )->>'reason','request_unchanged','original window is not a new time'
);
SELECT is(
  public.api_reschedule_patient_appointment(
    current_setting('wumi.test_move_original')::uuid, '2054-12-07 10:00:00+05', '2054-12-07 10:30:00+05',
    'da410000-0000-0000-0000-000000000065'
  )->>'reason','slot_taken','move checks canonical capacity'
);
SELECT is(
  (SELECT status FROM public.appointments WHERE id = current_setting('wumi.test_move_original')::uuid),
  'booked','failed move leaves the original appointment booked'
);
SELECT set_config('wumi.test_move_receipt', public.api_reschedule_patient_appointment(
  current_setting('wumi.test_move_original')::uuid, '2054-12-07 10:30:00+05', '2054-12-07 11:00:00+05',
  'da410000-0000-0000-0000-000000000065'
)::text,true);
SELECT is(current_setting('wumi.test_move_receipt')::jsonb->>'rescheduled','true','available replacement commits');
SELECT is(
  (SELECT status FROM public.appointments WHERE id = current_setting('wumi.test_move_original')::uuid),
  'cancelled','old appointment is cancelled after the replacement commits'
);
SELECT is(
  public.api_reschedule_patient_appointment(
    current_setting('wumi.test_move_original')::uuid, '2054-12-07 10:30:00+05', '2054-12-07 11:00:00+05',
    'da410000-0000-0000-0000-000000000065'
  )->>'id',current_setting('wumi.test_move_receipt')::jsonb->>'id','move retry reports the same replacement'
);
SELECT is(
  pg_temp.book_access('da410000-0000-0000-0000-000000000065','2054-12-07 10:30:00+05')->>'reason',
  'request_changed','moving and booking cannot silently share the same request key'
);

SELECT set_config('request.jwt.claims','{"sub":"da410000-0000-0000-0000-000000000003","role":"authenticated"}',true);
SELECT results_eq(
  $$SELECT id::text, status, practitioner_label FROM public.api_reception_check_in_slots(
    'da410000-0000-0000-0000-000000000011','da410000-0000-0000-0000-000000000031')$$,
  $$VALUES ('da410000-0000-0000-0000-000000000041'::text,'booked'::text,'Care Clinician'::text)$$,
  'reception sees the selected patient’s booked appointment on the facility-local day'
);
SELECT is(pg_temp.arrive_access(false)->>'reason','arrival_identity_confirmation_required','arrival needs explicit verification');
SELECT is(pg_temp.arrive_access(true,'da410000-0000-0000-0000-000000000012')->>'reason',
          'appointment_context_changed','multi-site staff cannot apply the active site to another site’s appointment');
SELECT is(pg_temp.arrive_access(true,p_patient := 'da410000-0000-0000-0000-000000000032')->>'reason',
          'appointment_context_changed','patient and appointment have to match');
SELECT is(pg_temp.arrive_access(true)->>'arrived','true','verified arrival updates the operational queue');
SELECT is(pg_temp.arrive_access(true)->>'reused','true','repeated arrival produces the same result');
SELECT throws_ok($$SELECT pg_temp.open_access()$$,'P0001','not_authorized',
                 'desk cannot open the treating clinician’s consultation');

RESET ROLE;
SELECT is(
  (SELECT count(*) FROM public.encounters WHERE appointment_id = 'da410000-0000-0000-0000-000000000041'),
  0::bigint,'check-in does not create or link a clinical encounter'
);
SELECT is(
  (SELECT count(*) FROM authz.audit_log WHERE new_data->>'op' = 'arrive'
   AND new_data->>'appointment_id' = 'da410000-0000-0000-0000-000000000041'),
  1::bigint,'check-in records one explicit identity attestation'
);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"da410000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SELECT set_config('wumi.test_consult_open',pg_temp.open_access()::text,true);
SELECT is(current_setting('wumi.test_consult_open')::jsonb->>'opened','true','assigned clinician opens exact arrived appointment');
SELECT is(pg_temp.open_access()->>'encounter_id',current_setting('wumi.test_consult_open')::jsonb->>'encounter_id',
          'repeat consultation open reuses the appointment-specific draft');
RESET ROLE;
SELECT is(
  (SELECT appointment_id FROM public.encounters WHERE id = 'da410000-0000-0000-0000-000000000051'),
  NULL::uuid,'existing unrelated draft is not relinked'
);
SELECT is(
  (SELECT appointment_id FROM public.encounters
   WHERE id = (current_setting('wumi.test_consult_open')::jsonb->>'encounter_id')::uuid),
  'da410000-0000-0000-0000-000000000041'::uuid,'new consultation is linked to the verified booking'
);

SELECT * FROM finish();
ROLLBACK;
