-- Uses existing synthetic development Wumi identities and Dev Clinic hours.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(18);
SELECT set_config('test.org','00000000-0000-0000-0000-0000000000c1',true);
SELECT set_config('test.patient','e0000000-0000-0000-0000-0000000000d1',true);
SELECT set_config('test.chair','f2350000-0000-0000-0000-000000000001',true);
SELECT set_config('test.assistant','f2350000-0000-0000-0000-000000000002',true);
SELECT set_config('test.practitioner',p.id::text,true) FROM public.practitioners p JOIN auth.users u ON u.id = p.user_id
  WHERE u.email = 'doctor@wumihealth.dev' AND p.active ORDER BY p.id LIMIT 1;
SELECT set_config('test.request',gen_random_uuid()::text,true);
INSERT INTO authz.dental_enabled_facilities (organization_id) VALUES (current_setting('test.org')::uuid)
ON CONFLICT DO NOTHING;

INSERT INTO public.dental_resources (id,organization_id,kind,label) VALUES
  (current_setting('test.chair')::uuid,current_setting('test.org')::uuid,'chair','Synthetic online chair'),
  (current_setting('test.assistant')::uuid,current_setting('test.org')::uuid,'assistant','Synthetic online assistant');
INSERT INTO authz.dental_online_team (organization_id,practitioner_id,chair_id,assistant_id,enabled)
VALUES (current_setting('test.org')::uuid,current_setting('test.practitioner')::uuid,current_setting('test.chair')::uuid,current_setting('test.assistant')::uuid,true);

SELECT set_config('request.jwt.claims',jsonb_build_object('sub',id,'role','authenticated','aal','aal2')::text,true)
FROM auth.users WHERE email='clinic.admin@wumihealth.dev';
SELECT set_config('test.date',d::date::text,true)
FROM generate_series(current_date + 1,current_date + 13,interval '1 day') d
WHERE jsonb_array_length(authz.dental_open_slots(current_setting('test.org')::uuid,current_setting('test.practitioner')::uuid,
  current_setting('test.chair')::uuid,current_setting('test.assistant')::uuid,d::date)) >= 2
ORDER BY d LIMIT 1;

SELECT ok(NOT has_function_privilege('anon','public.api_my_online_dental_calendar(uuid,date)','EXECUTE'),'Calendar is authenticated');
SELECT ok(NOT has_function_privilege('authenticated','public.worker_claim_whatsapp_portal_reply(text,text,text,text)','EXECUTE'),'Webhook claim is worker-only');

INSERT INTO authz.dental_whatsapp_connections(organization_id,account_id,number_id,enabled)
VALUES(current_setting('test.org')::uuid,'700035','800035',true);
SET LOCAL ROLE service_role;
SELECT is(worker_claim_whatsapp_portal_reply('700035','800035','synthetic-event',repeat('a',64))::text,current_setting('test.org'),'Verified connection returns only facility routing');
SELECT is(worker_claim_whatsapp_portal_reply('700035','800035','synthetic-event',repeat('a',64)),NULL::uuid,'Provider retry cannot send twice');
SELECT is(worker_claim_whatsapp_portal_reply('700035','wrong','synthetic-other',repeat('a',64)),NULL::uuid,'Wrong number cannot claim');
SELECT worker_claim_whatsapp_portal_reply('700035','800035','synthetic-'||n,repeat('b',64)) FROM generate_series(1,4) n;
SELECT is(worker_claim_whatsapp_portal_reply('700035','800035','synthetic-5',repeat('b',64)),NULL::uuid,'Sender reply budget prevents repetition');
RESET ROLE;

SELECT set_config('request.jwt.claims',jsonb_build_object('sub',id,'role','authenticated','aal','aal1')::text,true)
FROM auth.users WHERE email='patient@wumihealth.dev';
SET LOCAL ROLE authenticated;
SELECT set_config('test.online',api_my_online_dental_calendar(current_setting('test.org')::uuid,current_setting('test.date')::date)::text,true);
SELECT is((current_setting('test.online')::jsonb)->>'ok','true','Patient receives the approved team calendar');
SELECT ok(jsonb_array_length(current_setting('test.online')::jsonb->'slots') >= 2,'Calendar exposes joint slots');
SELECT set_config('test.start',current_setting('test.online')::jsonb->'slots'->0->>'start',true);
SELECT set_config('test.end',current_setting('test.online')::jsonb->'slots'->0->>'end',true);
SELECT set_config('test.start2',current_setting('test.online')::jsonb->'slots'->1->>'start',true);
SELECT set_config('test.end2',current_setting('test.online')::jsonb->'slots'->1->>'end',true);
SELECT is(api_book_dental_appointment(current_setting('test.org')::uuid,gen_random_uuid(),current_setting('test.practitioner')::uuid,
  current_setting('test.chair')::uuid,current_setting('test.assistant')::uuid,current_setting('test.start')::timestamptz,
  current_setting('test.end')::timestamptz,gen_random_uuid())->>'reason','not_authorized','Patient cannot book for another person');
SELECT is(api_book_dental_appointment(current_setting('test.org')::uuid,current_setting('test.patient')::uuid,current_setting('test.practitioner')::uuid,
  gen_random_uuid(),current_setting('test.assistant')::uuid,current_setting('test.start')::timestamptz,
  current_setting('test.end')::timestamptz,gen_random_uuid())->>'reason','not_authorized','Patient cannot choose an unauthorized chair');
SELECT set_config('test.book',api_commit_online_dental_slot(current_setting('test.org')::uuid,current_setting('test.start')::timestamptz,
  current_setting('test.end')::timestamptz,current_setting('test.request')::uuid)::text,true);
SELECT is(current_setting('test.book')::jsonb->>'ok','true','Patient booking commits');
SELECT is(api_commit_online_dental_slot(current_setting('test.org')::uuid,current_setting('test.start')::timestamptz,
  current_setting('test.end')::timestamptz,current_setting('test.request')::uuid)->>'appointment_id',
  current_setting('test.book')::jsonb->>'appointment_id','Booking retry returns the existing appointment');
SELECT is(api_commit_online_dental_slot(current_setting('test.org')::uuid,current_setting('test.start')::timestamptz,
  current_setting('test.end')::timestamptz,gen_random_uuid())->>'ok','false','Second request cannot reclaim the taken slot');
SELECT set_config('test.move',api_commit_online_dental_slot(current_setting('test.org')::uuid,current_setting('test.start2')::timestamptz,
  current_setting('test.end2')::timestamptz,gen_random_uuid(),(current_setting('test.book')::jsonb->>'appointment_id')::uuid)::text,true);
SELECT is(current_setting('test.move')::jsonb->>'ok','true','Patient moves the booking through the shared reschedule');
SELECT is(api_cancel_online_dental_appointment(gen_random_uuid(),(current_setting('test.move')::jsonb->>'id')::uuid)->>'ok','false','Wrong facility cannot cancel');
SELECT is(api_cancel_online_dental_appointment(current_setting('test.org')::uuid,(current_setting('test.move')::jsonb->>'id')::uuid)->>'ok','true','Patient cancels the replacement visit');
SELECT is(api_cancel_online_dental_appointment(current_setting('test.org')::uuid,(current_setting('test.move')::jsonb->>'id')::uuid)->>'ok','true','Cancellation retry returns success unchanged');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.dental_reservations WHERE id IN (
  (current_setting('test.book')::jsonb->>'appointment_id')::uuid,(current_setting('test.move')::jsonb->>'id')::uuid) AND active
),0::bigint,'Neither original nor moved resource is left occupied');
SELECT * FROM finish();
ROLLBACK;
