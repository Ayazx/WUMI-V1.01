BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(19);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','da440000-0000-0000-0000-000000000001','authenticated','authenticated','rooming-patient@example.test'),
  ('00000000-0000-0000-0000-000000000000','da440000-0000-0000-0000-000000000002','authenticated','authenticated','rooming-doctor@example.test'),
  ('00000000-0000-0000-0000-000000000000','da440000-0000-0000-0000-000000000003','authenticated','authenticated','rooming-desk@example.test'),
  ('00000000-0000-0000-0000-000000000000','da440000-0000-0000-0000-000000000004','authenticated','authenticated','rooming-guardian@example.test');

INSERT INTO public.facilities (id, name, timezone) VALUES
  ('da440000-0000-0000-0000-000000000011','Patient-access test clinic','Asia/Karachi'),
  ('da440000-0000-0000-0000-000000000012','Patient-access other clinic','Asia/Karachi');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('da440000-0000-0000-0000-000000000002','da440000-0000-0000-0000-000000000011','doctor'),
  ('da440000-0000-0000-0000-000000000003','da440000-0000-0000-0000-000000000011','clinic_admin'),
  ('da440000-0000-0000-0000-000000000003','da440000-0000-0000-0000-000000000012','clinic_admin');

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('da440000-0000-0000-0000-000000000021','da440000-0000-0000-0000-000000000002','Care','Clinician');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, birth_date, gender) VALUES
  ('da440000-0000-0000-0000-000000000031','da440000-0000-0000-0000-000000000001',authz.issue_app_id(),'First','Subject','1993-02-10','female'),
  ('da440000-0000-0000-0000-000000000032',NULL,authz.issue_app_id(),'Proxy','Subject','2019-02-10','female');
INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status) VALUES
  ('da440000-0000-0000-0000-000000000032','da440000-0000-0000-0000-000000000004','parent','active');
INSERT INTO public.practitioner_availability (
  organization_id, practitioner_id, weekday, starts_at_local, ends_at_local, slot_minutes, effective_from, created_by
) VALUES (
  'da440000-0000-0000-0000-000000000011', 'da440000-0000-0000-0000-000000000021',
  extract(isodow FROM date '2054-12-07')::integer, '09:00', '12:00', 30, '2054-12-07',
  'da440000-0000-0000-0000-000000000002'
);

INSERT INTO public.appointments (
  id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone, description
)
SELECT 'da440000-0000-0000-0000-000000000041','da440000-0000-0000-0000-000000000031',
       'da440000-0000-0000-0000-000000000011','da440000-0000-0000-0000-000000000021',
       'booked', local_start, local_start + interval '30 minutes','Asia/Karachi','Withheld reason'
FROM (
  SELECT date_trunc('day', now() AT TIME ZONE 'Asia/Karachi') AT TIME ZONE 'Asia/Karachi' AS local_start
) AS schedule;

-- A different open draft must never be attached to the booked visit.
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES (
  'da440000-0000-0000-0000-000000000051','da440000-0000-0000-0000-000000000031',
  'da440000-0000-0000-0000-000000000011','in-progress','AMB',now() - interval '1 day',
  'da440000-0000-0000-0000-000000000002'
);

CREATE FUNCTION pg_temp.record_rooming(
  p_values jsonb DEFAULT '{"systolic":120,"diastolic":80,"pulse":70}'::jsonb,
  p_patient uuid DEFAULT 'da440000-0000-0000-0000-000000000031',
  p_site uuid DEFAULT 'da440000-0000-0000-0000-000000000011',
  p_request uuid DEFAULT 'da440000-0000-0000-0000-000000000061',
  p_time timestamptz DEFAULT NULL
) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_record_appointment_rooming(
    p_site,'da440000-0000-0000-0000-000000000041',p_patient,p_request,p_values,'device',p_time
  )
$$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"da440000-0000-0000-0000-000000000003","role":"authenticated"}',true);
SELECT is(public.api_can_record_appointment_rooming('da440000-0000-0000-0000-000000000011'),false,
          'facility admin can delegate but does not have intake capture by default');
SELECT throws_ok($$SELECT pg_temp.record_rooming()$$,'P0001','not_authorized','grant is required to write');
SELECT public.api_admin_set_override(
  'da440000-0000-0000-0000-000000000003','rooming.vitals.write','grant',
  'da440000-0000-0000-0000-000000000011','Authorized synthetic intake training'
);
SELECT is(public.api_can_record_appointment_rooming('da440000-0000-0000-0000-000000000011'),true,
          'administrator can authorize an explicit facility member through the permission manager');
SELECT is(public.api_can_record_appointment_rooming('da440000-0000-0000-0000-000000000012'),false,
          'capture grant is scoped to one facility even for dual-site staff');
SELECT is(pg_temp.record_rooming()->>'reason','appointment_context_changed','booked patients must check in first');
SELECT is(public.api_transition_reception_appointment(
  'da440000-0000-0000-0000-000000000011','da440000-0000-0000-0000-000000000041',
  'da440000-0000-0000-0000-000000000031','arrive',true
)->>'arrived','true','identity-attested arrival unlocks rooming');

SELECT is(pg_temp.record_rooming('{"systolic":120,"pulse":70}')->>'reason','invalid_rooming_measurements',
          'invalid blood-pressure set rejects all fields atomically');
SELECT is(pg_temp.record_rooming('{"oxygen_saturation":105}')->>'reason','invalid_rooming_measurements',
          'fractional scales cannot be accidentally used beyond the supplied unit');
SELECT is(pg_temp.record_rooming(p_patient := 'da440000-0000-0000-0000-000000000032')->>'reason',
          'appointment_context_changed','rooming checks exact patient and appointment');
SELECT is(pg_temp.record_rooming(p_time := now() + interval '1 day')->>'reason',
          'invalid_rooming_time','rooming refuses a fabricated future measurement timestamp');
SELECT is(pg_temp.record_rooming()->>'saved','true','rooming captures a valid measured set');
SELECT is(pg_temp.record_rooming()->>'reused','true','same rooming submission is idempotent');
SELECT is(pg_temp.record_rooming('{"pulse":75}')->>'reason','request_changed','same operation ID cannot overwrite a measured set');
SELECT is(public.api_get_appointment_rooming('da440000-0000-0000-0000-000000000011','da440000-0000-0000-0000-000000000041')
          #>> '{batches,0,measurements,pulse}', '70', 'authorized intake can review saved values');

SELECT set_config('request.jwt.claims','{"sub":"da440000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SELECT throws_ok($$SELECT pg_temp.record_rooming()$$,'P0001','not_authorized','assigned clinician reads intake but requires opt-in for capture');
SELECT set_config('wumi.test_rooming_encounter',public.api_open_arrived_consultation(
  'da440000-0000-0000-0000-000000000011','da440000-0000-0000-0000-000000000041',
  'da440000-0000-0000-0000-000000000031'
)->>'encounter_id',true);
SELECT is(public.api_get_consultation_rooming('da440000-0000-0000-0000-000000000011',
          current_setting('wumi.test_rooming_encounter')::uuid) #>> '{batches,0,actor_role}', 'clinic_admin',
          'assigned clinician can see capture provenance inside the exact encounter');
SELECT is(public.api_get_consultation_rooming('da440000-0000-0000-0000-000000000011',
          'da440000-0000-0000-0000-000000000051') ->> 'found', 'false', 'unrelated encounters cannot disclose rooming values');

RESET ROLE;
SELECT is(
  (SELECT count(*) FROM public.observations WHERE encounter_id = current_setting('wumi.test_rooming_encounter')::uuid),
  0::bigint,'unsigned intake vitals are not promoted to signed observations');
SELECT is(
  (SELECT count(*) FROM authz.appointment_rooming_batches WHERE appointment_id = 'da440000-0000-0000-0000-000000000041'),
  1::bigint,'one atomic immutable batch exists after failed and repeated requests');
SELECT * FROM finish();
ROLLBACK;
