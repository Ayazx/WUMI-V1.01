BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(27);

INSERT INTO auth.users (instance_id, id, aud, role, email, phone, phone_confirmed_at) VALUES
 ('00000000-0000-0000-0000-000000000000', '02290000-0000-0000-0000-000000000001', 'authenticated','authenticated','wa-patient@example.test','12025550119',now()),
 ('00000000-0000-0000-0000-000000000000', '02290000-0000-0000-0000-000000000002', 'authenticated','authenticated','wa-staff@example.test',NULL,NULL);

INSERT INTO public.facilities (id,name,type,timezone)
SELECT 'f2290000-0000-0000-0000-000000000001', 'Synthetic reminder clinic', 'clinic', name
FROM pg_catalog.pg_timezone_names WHERE name LIKE 'Etc/GMT%'
  AND (now() AT TIME ZONE name)::time >= '11:00' AND (now() AT TIME ZONE name)::time < '12:00'
ORDER BY name LIMIT 1;

INSERT INTO public.facility_memberships (user_id, facility_id, role)
VALUES ('02290000-0000-0000-0000-000000000002','f2290000-0000-0000-0000-000000000001','clinic_admin');

INSERT INTO public.patients (id,user_id,app_id,given_name,family_name,gender,birth_date)
VALUES ('b2290000-0000-0000-0000-000000000001','02290000-0000-0000-0000-000000000001',
  authz.issue_app_id(),'Synthetic','Reminder','unknown','1990-01-01');

INSERT INTO public.practitioners (id,user_id,given_name,family_name)
VALUES ('d2290000-0000-0000-0000-000000000001','02290000-0000-0000-0000-000000000002','Synthetic','Staff');

INSERT INTO authz.dental_enabled_facilities (organization_id)
VALUES ('f2290000-0000-0000-0000-000000000001');

INSERT INTO public.dental_resources (id,organization_id,kind,label) VALUES
 ('c2290000-0000-0000-0000-000000000001','f2290000-0000-0000-0000-000000000001','chair','Chair 1'),
 ('a2290000-0000-0000-0000-000000000001','f2290000-0000-0000-0000-000000000001','assistant','Assistant 1');

INSERT INTO public.appointments (id,patient_id,organization_id,practitioner_id, status,
 start_time,end_time,timezone)
SELECT 'a2290000-0000-0000-0000-000000000002','b2290000-0000-0000-0000-000000000001',id,
  'd2290000-0000-0000-0000-000000000001','booked',
  now() + interval '4 hours',now() + interval '4h 30m',timezone
FROM public.facilities WHERE id = 'f2290000-0000-0000-0000-000000000001';

INSERT INTO public.dental_reservations (id,organization_id,practitioner_id,chair_id,assistant_id,occupied,active)
SELECT id,organization_id,practitioner_id,'c2290000-0000-0000-0000-000000000001','a2290000-0000-0000-0000-000000000001',
  tstzrange(start_time,end_time,'[)'),true
FROM public.appointments WHERE id = 'a2290000-0000-0000-0000-000000000002';

INSERT INTO authz.dental_whatsapp_connections (organization_id,account_id,number_id,enabled)
VALUES ('f2290000-0000-0000-0000-000000000001','10022901','10022902',true);

SET LOCAL ROLE service_role;
SELECT is(public.worker_claim_dental_whatsapp('10022901','10022902'), NULL::jsonb,
  'A verified phone alone cannot authorize dispatch');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"02290000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
SELECT is(public.api_my_dental_whatsapp_preferences()->0->>'phone_verified','true', 'Patient sees verified eligibility');
SELECT is(public.api_set_my_dental_whatsapp_preference(
  'f2290000-0000-0000-0000-000000000001','b2290000-0000-0000-0000-000000000001',true
), true, 'The patient can explicitly opt in for the practice');
SELECT throws_ok($$SELECT public.worker_claim_dental_whatsapp('10022901','10022902')$$,
  '42501',NULL,'An authenticated patient cannot extract reminder recipients using worker RPC');
SELECT is(public.api_list_dental_whatsapp_followups('f2290000-0000-0000-0000-000000000001'),
  NULL::jsonb, 'The patient cannot open the staff queue');
RESET ROLE;

SET LOCAL ROLE service_role;
SELECT is(public.worker_claim_dental_whatsapp('10022901','10022903'),NULL::jsonb,'Unmapped sender gets no work');
SELECT set_config('wumi.test_whatsapp_claim',coalesce(public.worker_claim_dental_whatsapp('10022901','10022902')::text, '{}'),true);
SELECT is(current_setting('wumi.test_whatsapp_claim')::jsonb->>'recipient','12025550119','Worker claim returns the verified current recipient');
SELECT is(public.worker_claim_dental_whatsapp('10022901','10022902'),NULL::jsonb,'Duplicate worker claim is suppressed');
SELECT is(public.worker_record_dental_whatsapp('10022901','10022903',
  (current_setting('wumi.test_whatsapp_claim')::jsonb->>'intent_id')::uuid,'wamid.delivery','delivered'),
  false,'A delivery event for another number cannot claim the matching intent');
SELECT is(public.worker_record_dental_whatsapp('10022901','10022902',
  (current_setting('wumi.test_whatsapp_claim')::jsonb->>'intent_id')::uuid,'wamid.delivery','delivered'),
  true,'A signed receipt correlation may arrive before the API acknowledgement');
SELECT is(public.worker_record_dental_whatsapp('10022901','10022902',
  (current_setting('wumi.test_whatsapp_claim')::jsonb->>'intent_id')::uuid,'wamid.delivery','accepted'),
  true,'A late acknowledgement can attach to the same provider ID');
SELECT is(public.worker_dental_whatsapp_reply('10022901','10022902','wamid.wrong-sender','wamid.delivery','12025550118','callback'),
  false,'Wrong sender cannot create a callback task');
SELECT is(public.worker_dental_whatsapp_reply('10022901','10022902','wamid.callback','wamid.delivery','12025550119','callback'),
  true,'Verified reply attaches a callback to the original appointment');
SELECT is(public.worker_dental_whatsapp_reply('10022901','10022902','wamid.callback','wamid.delivery','12025550119','callback'),
  false,'Callback webhook replay cannot add a duplicate');
SELECT is(public.worker_dental_whatsapp_reply('10022901','10022902','wamid.stop',NULL,'12025550119','stop'),
  true,'STOP revokes reminders for this verified recipient and sender');
RESET ROLE;
SELECT is((SELECT state FROM authz.dental_whatsapp_dispatches WHERE provider_message_id='wamid.delivery'),
  'delivered','A late API acknowledgement cannot regress a delivered status');
SELECT is((SELECT opted_in FROM authz.dental_whatsapp_preferences WHERE patient_id='b2290000-0000-0000-0000-000000000001'),
  false,'STOP persisted the choice');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"02290000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}',true);
SELECT is(public.api_list_dental_whatsapp_followups('f2290000-0000-0000-0000-000000000001')->0->>'kind',
  'callback','Reception can see the matching appointment callback');
SELECT is(public.api_complete_dental_followup(
  'f2290000-0000-0000-0000-000000000001','a2290000-0000-0000-0000-000000000002','callback','patient_reached'
),true,'Reception records its disposition');
SELECT is(public.api_complete_dental_followup(
  'f2290000-0000-0000-0000-000000000001','a2290000-0000-0000-0000-000000000002','callback','unable_to_reach'
),false,'A finished callback cannot be overwritten');
SELECT is(public.api_mark_noshow('a2290000-0000-0000-0000-000000000002')->>'marked',
  'true','Staff can mark a missed dental appointment through the canonical operation');
SELECT is(public.api_list_dental_whatsapp_followups('f2290000-0000-0000-0000-000000000001')->0->>'kind',
  'noshow','The missed appointment enters the queue without automated patient contact');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"02290000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
SELECT is(public.api_set_my_dental_whatsapp_preference(
  'f2290000-0000-0000-0000-000000000001','b2290000-0000-0000-0000-000000000001',true
), true, 'A fresh opt-in re-enables appointment reminders');
RESET ROLE;
SET LOCAL ROLE service_role;
SELECT is(public.worker_dental_whatsapp_reply('10022901','10022902','wamid.stop',NULL,'12025550119','stop'),
  false,'Replay of the previous STOP cannot undo a newer opt-in');
RESET ROLE;
UPDATE auth.users SET phone = '12025550117', phone_confirmed_at = now() + interval '1 second'
WHERE id = '02290000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT is(public.api_my_dental_whatsapp_preferences()->0->>'opted_in',
  'false','An explicitly changed verified phone requires fresh purpose-specific opt-in');
SELECT public.api_set_my_dental_whatsapp_preference(
  'f2290000-0000-0000-0000-000000000001','b2290000-0000-0000-0000-000000000001',true
);
RESET ROLE;
UPDATE authz.dental_whatsapp_connections SET enabled = false WHERE account_id = '10022901';
SET LOCAL ROLE service_role;
SELECT is(public.worker_dental_whatsapp_reply('10022901','10022902','wamid.stop-paused',NULL,'12025550117','stop'),
  true,'A paused practice still honors STOP for its current sender');
RESET ROLE;
SELECT is((SELECT opted_in FROM authz.dental_whatsapp_preferences WHERE patient_id='b2290000-0000-0000-0000-000000000001'),
  false,'Pausing sender preserves subsequent STOP consent changes');
SELECT * FROM finish();
ROLLBACK;
