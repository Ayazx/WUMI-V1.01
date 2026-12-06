-- Wave 6 care messaging and immunizations. All fixtures and writes roll back.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(90);

-- The shared clinic sees patients A and B. Clinic C treats only patient C.
-- A third clinic gets consent from A but has no encounter with A.
CREATE TEMP TABLE w6 ON COMMIT DROP AS SELECT
  gen_random_uuid() AS patient_account, gen_random_uuid() AS other_account,
  gen_random_uuid() AS doctor_a, gen_random_uuid() AS doctor_c,
  gen_random_uuid() AS clinic_a, gen_random_uuid() AS clinic_c,
  gen_random_uuid() AS consent_clinic, gen_random_uuid() AS patient_a,
  gen_random_uuid() AS patient_b, gen_random_uuid() AS patient_c,
  gen_random_uuid() AS missing_id, gen_random_uuid() AS other_parent,
  NULL::uuid AS patient_msg, NULL::uuid AS staff_msg, NULL::uuid AS consent_msg,
  NULL::uuid AS consent_id, NULL::uuid AS vaccine_id;
GRANT SELECT, UPDATE ON pg_temp.w6 TO authenticated;

INSERT INTO auth.users (instance_id, id, aud, role, email)
SELECT '00000000-0000-0000-0000-000000000000', u.id, 'authenticated', 'authenticated', u.email
FROM pg_temp.w6 f CROSS JOIN LATERAL (VALUES
  (f.patient_account,'w6_patient@test.wumi'), (f.other_account,'w6_other@test.wumi'),
  (f.doctor_a,'w6_doc_a@test.wumi'), (f.doctor_c,'w6_doc_c@test.wumi')
) u(id,email);
UPDATE public.profiles p SET display_name = 'Test Clinician' FROM pg_temp.w6 f WHERE p.id = f.doctor_a;
UPDATE public.profiles p SET display_name = 'Test Patient' FROM pg_temp.w6 f WHERE p.id = f.patient_account;

INSERT INTO public.facilities (id,name,type)
SELECT s.id,s.name,'clinic' FROM pg_temp.w6 f CROSS JOIN LATERAL (VALUES
  (f.clinic_a,'Wave Six Clinic A'), (f.clinic_c,'Wave Six Clinic C'),
  (f.consent_clinic,'Wave Six Consent Clinic')
) s(id,name);
INSERT INTO public.facility_memberships (user_id,facility_id,role)
SELECT m.uid,m.facility,'doctor' FROM pg_temp.w6 f CROSS JOIN LATERAL (VALUES
  (f.doctor_a,f.clinic_a), (f.doctor_c,f.clinic_c)
) m(uid,facility);
INSERT INTO public.practitioners (user_id,given_name,family_name,qualification)
SELECT p.uid,'Test',p.surname,'MBBS' FROM pg_temp.w6 f CROSS JOIN LATERAL (VALUES
  (f.doctor_a,'Clinician'), (f.doctor_c,'Provider')
) p(uid,surname);
INSERT INTO public.patients (id,user_id,app_id,given_name,family_name,gender,birth_date,managing_organization)
SELECT p.id,p.uid,authz.issue_app_id(),'Test',p.surname,'female',DATE '1990-01-01',p.facility
FROM pg_temp.w6 f CROSS JOIN LATERAL (VALUES
  (f.patient_a,f.patient_account,'Patient',f.clinic_a),
  (f.patient_b,f.other_account,'Other',f.clinic_a),
  (f.patient_c,NULL::uuid,'Separate',f.clinic_c)
) p(id,uid,surname,facility);
INSERT INTO public.encounters (id,patient_id,organization_id,status,class_code,period_start,recorded_by)
SELECT gen_random_uuid(),e.pid,e.facility,'in-progress','AMB',now(),e.uid
FROM pg_temp.w6 f CROSS JOIN LATERAL (VALUES
  (f.patient_a,f.clinic_a,f.doctor_a), (f.patient_b,f.clinic_a,f.doctor_a),
  (f.patient_c,f.clinic_c,f.doctor_c)
) e(pid,facility,uid);

-- One neighboring conversation and a long thread with distinct timestamps.
INSERT INTO public.care_messages (id,patient_id,facility_id,sender_user_id,sender_role,body,read_by_patient_at)
SELECT other_parent,patient_b,clinic_a,other_account,'patient','Other patient question',now() FROM pg_temp.w6;
INSERT INTO public.care_messages (patient_id,facility_id,sender_user_id,sender_role,body,created_at,read_by_facility_at)
SELECT f.patient_c,f.clinic_c,f.doctor_c,'clinician','Historical message ' || n,
       now() - interval '1 day' + n * interval '1 second',now()
FROM pg_temp.w6 f CROSS JOIN generate_series(1,201) n;
INSERT INTO public.patient_immunizations (patient_id,facility_id,recorded_by,vaccine_code,vaccine_name,dose_number,administered_on)
SELECT patient_c,clinic_c,doctor_c,'CVX-19','BCG',1,CURRENT_DATE - 60 FROM pg_temp.w6;

SELECT columns_are('public','care_messages',ARRAY[
  'id','patient_id','facility_id','sender_user_id','sender_role','category','body','reply_to_id',
  'read_by_patient_at','read_by_facility_at','created_at'], 'message table matches the locked columns');
SELECT columns_are('public','patient_immunizations',ARRAY[
  'id','patient_id','facility_id','recorded_by','vaccine_code','vaccine_name','dose_number',
  'administered_on','lot_number','site','next_due_date','notes','status','created_at','updated_at',
  -- wave13:T2 (migration …262, contract §9 item 3): patient-reported vaccine provenance.
  'asserter','verification_status','date_precision','derived_from_reported_id','reviewed_by','reviewed_at',
  'intake_item_key'],
  'immunization table matches the locked columns');
SELECT ok(bool_and(relrowsecurity AND relforcerowsecurity), 'both tables enable and force RLS')
FROM pg_catalog.pg_class WHERE oid IN ('public.care_messages'::regclass,'public.patient_immunizations'::regclass);
SELECT ok(bool_and(
  has_table_privilege('authenticated',oid,'SELECT')
  AND NOT has_table_privilege('authenticated',oid,'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  AND NOT has_table_privilege('anon',oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
), 'only authenticated clients get table SELECT and no client gets direct write privileges')
FROM pg_catalog.pg_class WHERE oid IN ('public.care_messages'::regclass,'public.patient_immunizations'::regclass);
SELECT ok(bool_and(
  EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t WHERE t.tgrelid = c.oid AND NOT t.tgisinternal
    AND t.tgfoid = 'authz.audit_row()'::regprocedure AND t.tgenabled IN ('A','O') AND t.tgtype = 29)
  AND EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t WHERE t.tgrelid = c.oid AND NOT t.tgisinternal
    AND t.tgfoid = 'authz.rate_limit_write()'::regprocedure AND t.tgenabled IN ('A','O') AND t.tgtype = 23)
), 'both tables audit inserts, updates and deletes and rate-limit inserts and updates')
FROM pg_catalog.pg_class c WHERE oid IN ('public.care_messages'::regclass,'public.patient_immunizations'::regclass);

CREATE TEMP TABLE w6_rpc (fn regprocedure, result regtype, defaults int) ON COMMIT DROP;
INSERT INTO w6_rpc VALUES
  ('public.api_send_care_message(uuid,uuid,text,text,uuid)','uuid',2),
  ('public.api_list_care_messages(uuid,uuid,integer)','jsonb',3),
  ('public.api_mark_care_messages_read(uuid,uuid)','integer',0),
  ('public.api_record_immunization(uuid,uuid,text,text,integer,date,text,text,date,text)','uuid',4),
  ('public.api_list_patient_immunizations(uuid)','jsonb',1);
SELECT ok(bool_and(p.prorettype = r.result AND NOT p.proretset AND p.pronargdefaults = r.defaults
  AND p.provolatile = 'v' AND p.prosecdef AND l.lanname = 'plpgsql'
  AND EXISTS (SELECT 1 FROM unnest(p.proconfig) cfg WHERE cfg IN ('search_path=""','search_path='))
  AND p.prosrc ~* 'perform[[:space:]]+authz[.]rate_limit[[:space:]]*[(]'),
  'five locked signatures have declared defaults, return types, definer settings and direct limiters')
FROM w6_rpc r JOIN pg_catalog.pg_proc p ON p.oid = r.fn JOIN pg_catalog.pg_language l ON l.oid = p.prolang;
SELECT ok(bool_and(has_function_privilege('authenticated',p.oid,'EXECUTE')
  AND NOT has_function_privilege('anon',p.oid,'EXECUTE')
  AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a
                  WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')),
  'authenticated can execute each RPC and PUBLIC and anon cannot') FROM w6_rpc r JOIN pg_proc p ON p.oid = r.fn;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{}',true);
SELECT throws_ok($$SELECT public.api_send_care_message(NULL,NULL,'Question')$$,
  'P0001','not_authenticated','send requires a JWT subject');
SELECT throws_ok($$SELECT public.api_list_care_messages()$$,
  'P0001','not_authenticated','message list requires a JWT subject');
SELECT throws_ok($$SELECT public.api_mark_care_messages_read(NULL,NULL)$$,
  'P0001','not_authenticated','mark-read requires a JWT subject');
SELECT throws_ok($$SELECT public.api_record_immunization(NULL,NULL,'CVX-19','BCG',1,CURRENT_DATE)$$,
  'P0001','not_authenticated','record requires a JWT subject');
SELECT throws_ok($$SELECT public.api_list_patient_immunizations()$$,
  'P0001','not_authenticated','registry list requires a JWT subject');

-- Patient A opens a conversation through an existing encounter.
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',patient_account,'role','authenticated')::text,true)
FROM pg_temp.w6;
SELECT throws_ok($$INSERT INTO public.care_messages DEFAULT VALUES$$,
  '42501',NULL,'direct message INSERT is refused');
SELECT throws_ok($$UPDATE public.patient_immunizations SET notes = 'changed'$$,
  '42501',NULL,'direct registry UPDATE is refused');
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,clinic_c,'Question') FROM pg_temp.w6$$,
  'P0001','not_authorized','patient cannot initiate messaging at an unrelated clinic');
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,missing_id,'') FROM pg_temp.w6$$,
  'P0001','not_authorized','unknown clinic returns the same refusal before text validation');
SELECT throws_ok($$SELECT public.api_send_care_message(patient_b,clinic_a,'Question') FROM pg_temp.w6$$,
  'P0001','not_authorized','patient cannot impersonate another patient');
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,clinic_a,' x ') FROM pg_temp.w6$$,
  'P0001','invalid_argument','message needs at least two non-padding characters');
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,clinic_a,repeat('x',2001)) FROM pg_temp.w6$$,
  'P0001','invalid_argument','message body above 2000 characters is refused');
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,clinic_a,'Question','private') FROM pg_temp.w6$$,
  'P0001','invalid_argument','unknown message category is refused');
UPDATE pg_temp.w6 SET patient_msg = public.api_send_care_message(patient_a,clinic_a,'When is my visit?');
SELECT ok(m.sender_user_id = f.patient_account AND m.sender_role = 'patient' AND m.category = 'general'
  AND m.read_by_patient_at IS NOT NULL AND m.read_by_facility_at IS NULL AND m.reply_to_id IS NULL,
  'self send returns its id, defaults to general and stamps only the patient receipt')
FROM pg_temp.w6 f LEFT JOIN public.care_messages m ON m.id = f.patient_msg;
SELECT is(public.api_mark_care_messages_read(patient_a,clinic_a),0,'patient marking their own message updates zero rows')
FROM pg_temp.w6;
SELECT is(public.api_list_care_messages(NULL,clinic_a) -> 0,
  jsonb_build_object('id',f.patient_msg,'patient_id',f.patient_a,'facility_id',f.clinic_a,
    'facility_name','Wave Six Clinic A','sender_user_id',f.patient_account,'sender_name','Test Patient',
    'sender_role','patient','category','general','body','When is my visit?','reply_to_id',NULL,
    'read_by_patient_at',m.read_by_patient_at,'read_by_facility_at',NULL,'is_mine',true,'created_at',m.created_at),
  'patient list resolves self and returns the exact message envelope, names, nulls and ownership')
FROM pg_temp.w6 f LEFT JOIN public.care_messages m ON m.id = f.patient_msg;

-- Establish and revoke a facility grant using the application's consent API.
UPDATE pg_temp.w6 SET consent_id = public.api_grant_consent(patient_a,'facility',p_grantee_facility_id => consent_clinic);
UPDATE pg_temp.w6 SET consent_msg = public.api_send_care_message(patient_a,consent_clinic,'Please confirm receipt.');
SELECT ok(consent_msg IS NOT NULL,'active facility consent allows a send without an encounter') FROM pg_temp.w6;
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,clinic_a,'Reply','general',consent_msg)
  FROM pg_temp.w6$$,'P0001','not_authorized','reply cannot cross clinics for the same patient');
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,clinic_a,'Reply','general',other_parent)
  FROM pg_temp.w6$$,'P0001','not_authorized','reply cannot cross patients within the same clinic');
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,clinic_a,'Reply','general',missing_id)
  FROM pg_temp.w6$$,'P0001','not_authorized','unknown reply parent gives the same refusal');
SELECT public.api_revoke_consent(consent_id) FROM pg_temp.w6;
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,consent_clinic,'New message') FROM pg_temp.w6$$,
  'P0001','not_authorized','revoking the only grant closes new patient sends at that clinic');

-- Clinician marks just the unread patient message at this clinic, then replies.
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',doctor_a,'role','authenticated')::text,true)
FROM pg_temp.w6;
SELECT throws_ok($$SELECT public.api_list_care_messages(patient_a) FROM pg_temp.w6$$,
  'P0001','not_authorized','staff must specify a clinic to list messages');
SELECT throws_ok($$SELECT public.api_list_care_messages(patient_a,consent_clinic) FROM pg_temp.w6$$,
  'P0001','not_authorized','staff cannot request another clinic for a patient they treat');
SELECT is(public.api_mark_care_messages_read(patient_a,clinic_a),1,
  'staff mark-read updates exactly one row for this patient and clinic') FROM pg_temp.w6;
SELECT is(public.api_mark_care_messages_read(patient_a,clinic_a),0,'staff mark-read is idempotent') FROM pg_temp.w6;
SELECT ok(m.read_by_facility_at IS NOT NULL AND m.read_by_patient_at IS NOT NULL,
  'staff receipt persists alongside the original patient receipt')
FROM pg_temp.w6 f LEFT JOIN public.care_messages m ON m.id = f.patient_msg;
SELECT ok(m.read_by_facility_at IS NULL,'another patient at the same clinic remains unread')
FROM pg_temp.w6 f LEFT JOIN public.care_messages m ON m.id = f.other_parent;
UPDATE pg_temp.w6 SET staff_msg = public.api_send_care_message(
  patient_a,clinic_a,'Your visit is on the calendar.','appointment',patient_msg);
SELECT ok(m.sender_role = 'clinician' AND m.sender_user_id = f.doctor_a AND m.reply_to_id = f.patient_msg
  AND m.category = 'appointment' AND m.read_by_facility_at IS NOT NULL AND m.read_by_patient_at IS NULL,
  'authorized clinician replies in-thread and stamps only the facility receipt')
FROM pg_temp.w6 f LEFT JOIN public.care_messages m ON m.id = f.staff_msg;
SELECT ok((SELECT bool_and((item->>'is_mine')::boolean = ((item->>'id')::uuid = f.staff_msg))
  FROM jsonb_array_elements(public.api_list_care_messages(f.patient_a,f.clinic_a)) item),
  'clinician list marks the clinician reply as mine and the patient message as incoming') FROM pg_temp.w6 f;
SELECT is(jsonb_array_length(public.api_list_care_messages(patient_a,clinic_a,0)),1,
  'a zero message limit clamps to one') FROM pg_temp.w6;

-- Staff with no authority on patient A receives identical refusals on foreign and missing records.
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',doctor_c,'role','authenticated')::text,true)
FROM pg_temp.w6;
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,clinic_a,'x') FROM pg_temp.w6$$,
  'P0001','not_authorized','foreign clinician cannot send even when input validation would fail');
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,clinic_c,'Question') FROM pg_temp.w6$$,
  'P0001','not_authorized','membership in the supplied clinic cannot replace patient access');
SELECT throws_ok($$SELECT public.api_mark_care_messages_read(patient_a,clinic_a) FROM pg_temp.w6$$,
  'P0001','not_authorized','foreign clinician cannot mark another clinic’s messages');
SELECT throws_ok($$SELECT public.api_list_care_messages(patient_a,clinic_c) FROM pg_temp.w6$$,
  'P0001','not_authorized','a clinic member cannot list an unrelated patient thread');
SELECT throws_ok($$SELECT public.api_list_care_messages(missing_id,clinic_c) FROM pg_temp.w6$$,
  'P0001','not_authorized','a missing patient has the same list refusal');
SELECT is((SELECT count(*) FROM public.care_messages m WHERE m.patient_id = f.patient_a),0::bigint,
  'RLS hides patient A’s messages from unrelated staff') FROM pg_temp.w6 f;
SELECT is(jsonb_array_length(public.api_list_care_messages(patient_c,clinic_c,999)),200,
  'a long thread is capped at 200 messages') FROM pg_temp.w6;
SELECT is(jsonb_array_length(public.api_list_care_messages(patient_c,clinic_c)),50,
  'default request returns 50 messages from a long thread') FROM pg_temp.w6;
SELECT ok((SELECT bool_and(prev IS NULL OR prev < ts) FROM (
  SELECT (item->>'created_at')::timestamptz AS ts,
         lag((item->>'created_at')::timestamptz) OVER (ORDER BY pos) AS prev
  FROM jsonb_array_elements(public.api_list_care_messages(f.patient_c,f.clinic_c,200))
    WITH ORDINALITY AS messages(item,pos)
) timeline), 'returned messages run chronologically from oldest to newest') FROM pg_temp.w6 f;
SELECT throws_ok($$SELECT public.api_record_immunization(patient_a,clinic_a,NULL,NULL,0,NULL)
  FROM pg_temp.w6$$,'P0001','not_authorized','foreign clinic registry write is denied before field validation');
SELECT throws_ok($$SELECT public.api_record_immunization(patient_a,clinic_c,'CVX-19','BCG',1,CURRENT_DATE)
  FROM pg_temp.w6$$,'P0001','not_authorized','registry write also requires access to the patient');
SELECT throws_ok($$SELECT public.api_list_patient_immunizations(patient_a) FROM pg_temp.w6$$,
  'P0001','not_authorized','unrelated clinician cannot use the treating-staff registry read');
SELECT throws_ok($$SELECT public.api_list_patient_immunizations(missing_id) FROM pg_temp.w6$$,
  'P0001','not_authorized','missing registry gives the same clinician refusal');

-- Registry validations and calendar boundaries are exercised against real RPC writes.
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',doctor_a,'role','authenticated')::text,true)
FROM pg_temp.w6;
SELECT throws_ok($$SELECT public.api_record_immunization(patient_a,clinic_a,'CVX-19','BCG',0,CURRENT_DATE)
  FROM pg_temp.w6$$,'P0001','invalid_argument','dose zero is invalid');
SELECT throws_ok($$SELECT public.api_record_immunization(patient_a,clinic_a,'CVX-19','BCG',11,CURRENT_DATE)
  FROM pg_temp.w6$$,'P0001','invalid_argument','dose eleven is invalid');
SELECT throws_ok($$SELECT public.api_record_immunization(patient_a,clinic_a,'CVX-19','BCG',1,CURRENT_DATE + 2)
  FROM pg_temp.w6$$,'P0001','invalid_argument','administration after tomorrow is invalid');
SELECT throws_ok($$SELECT public.api_record_immunization(patient_a,clinic_a,'CVX-19','BCG',1,CURRENT_DATE,
  p_next_due_date => CURRENT_DATE - 1) FROM pg_temp.w6$$,
  'P0001','invalid_argument','next due cannot precede administration');
SELECT throws_ok($$SELECT public.api_record_immunization(patient_a,clinic_a,'CVX-19','BCG',1,CURRENT_DATE,
  p_site => 'unknown') FROM pg_temp.w6$$,'P0001','invalid_argument','unknown administration site is invalid');
SELECT throws_ok($$SELECT public.api_record_immunization(patient_a,clinic_a,'   ','BCG',1,CURRENT_DATE)
  FROM pg_temp.w6$$,'P0001','invalid_argument','vaccine code cannot be blank');
SELECT throws_ok($$SELECT public.api_record_immunization(patient_a,clinic_a,'CVX-19','   ',1,CURRENT_DATE)
  FROM pg_temp.w6$$,'P0001','invalid_argument','vaccine name cannot be blank');
UPDATE pg_temp.w6 SET vaccine_id = public.api_record_immunization(
  p_patient_id => patient_a, p_facility_id => clinic_a, p_vaccine_code => 'CVX-08', p_vaccine_name => 'Hepatitis B',
  p_dose_number => 3, p_administered_on => CURRENT_DATE - 40, p_lot_number => 'TEST-018',
  p_site => 'left_deltoid', p_next_due_date => CURRENT_DATE, p_notes => 'Synthetic registry entry.');
SELECT ok(v.recorded_by = f.doctor_a AND v.status = 'completed',
  'record returns the stored id, attributes the dose to the caller and defaults to completed')
FROM pg_temp.w6 f LEFT JOIN public.patient_immunizations v ON v.id = f.vaccine_id;
SELECT is(public.api_list_patient_immunizations(f.patient_a),jsonb_build_array(jsonb_build_object(
  'id',f.vaccine_id,'patient_id',f.patient_a,'facility_id',f.clinic_a,'facility_name','Wave Six Clinic A',
  'recorded_by_name','Test Clinician','vaccine_code','CVX-08','vaccine_name','Hepatitis B','dose_number',3,
  'administered_on',CURRENT_DATE - 40,'lot_number','TEST-018','site','left_deltoid',
  'next_due_date',CURRENT_DATE,'notes','Synthetic registry entry.','status','completed',
  'is_due_soon',true,'is_overdue',false,'created_at',v.created_at)),
  'treating clinician sees the exact registry envelope and a dose due today is due soon')
FROM pg_temp.w6 f LEFT JOIN public.patient_immunizations v ON v.id = f.vaccine_id;

SELECT public.api_record_immunization(f.patient_a,f.clinic_a,s.code,s.name,1,s.given_on,p_next_due_date => s.next_due)
FROM pg_temp.w6 f CROSS JOIN (VALUES
  ('CVX-03','MMR',CURRENT_DATE - 90,CURRENT_DATE - 1),
  ('CVX-115','Tdap',CURRENT_DATE - 60,CURRENT_DATE + 30),
  ('CVX-141','Seasonal influenza',CURRENT_DATE - 50,CURRENT_DATE + 31),
  ('CVX-190','Typhoid',CURRENT_DATE + 1,NULL::date),
  ('CVX-19','BCG',CURRENT_DATE - 1,NULL::date)
) s(code,name,given_on,next_due);

-- No correction RPC is in the contract. Set the status of one isolated fixture as the owner.
RESET ROLE;
UPDATE public.patient_immunizations v SET status = 'entered-in-error'
FROM pg_temp.w6 f WHERE v.patient_id = f.patient_a AND v.vaccine_code = 'CVX-19';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',patient_account,'role','authenticated')::text,true)
FROM pg_temp.w6;
SELECT is(public.api_mark_care_messages_read(patient_a,clinic_a),1,
  'patient marks the single incoming clinician reply') FROM pg_temp.w6;
SELECT is(public.api_mark_care_messages_read(patient_a,clinic_a),0,'patient mark-read is idempotent') FROM pg_temp.w6;
SELECT ok(m.read_by_patient_at IS NOT NULL AND m.read_by_facility_at IS NOT NULL,
  'clinician reply now has both receipts') FROM pg_temp.w6 f LEFT JOIN public.care_messages m ON m.id = f.staff_msg;
SELECT ok(m.read_by_facility_at IS NULL,'receipt update at clinic A leaves the other clinic thread unread')
FROM pg_temp.w6 f LEFT JOIN public.care_messages m ON m.id = f.consent_msg;
SELECT is(jsonb_array_length(public.api_list_care_messages(NULL,clinic_a)),2,
  'patient facility filter includes only the two in-thread messages') FROM pg_temp.w6;
SELECT is(jsonb_array_length(public.api_list_care_messages()),3,'default self message list spans the patient’s clinics');
SELECT ok((SELECT bool_and((item->>'is_mine')::boolean = ((item->>'sender_user_id')::uuid = f.patient_account))
  FROM jsonb_array_elements(public.api_list_care_messages()) item),
  'patient sees ownership from their side of each conversation') FROM pg_temp.w6 f;
SELECT is((SELECT count(*) FROM public.care_messages m
  WHERE m.patient_id IN (f.patient_b,f.patient_c)),0::bigint,'patient SELECT policy hides other patients’ messages')
FROM pg_temp.w6 f;
SELECT throws_ok($$SELECT public.api_list_care_messages(patient_b,clinic_a) FROM pg_temp.w6$$,
  'P0001','not_authorized','a shared clinic does not give patients access to each other’s conversations');
SELECT throws_ok($$SELECT public.api_mark_care_messages_read(patient_b,clinic_a) FROM pg_temp.w6$$,
  'P0001','not_authorized','patient cannot mark a neighboring patient’s thread');
SELECT throws_ok($$SELECT public.api_record_immunization(patient_a,clinic_a,'CVX-19','BCG',1,CURRENT_DATE)
  FROM pg_temp.w6$$,'P0001','not_authorized','patient cannot record a clinician-authored immunization');
SELECT throws_ok($$SELECT public.api_list_patient_immunizations(patient_c) FROM pg_temp.w6$$,
  'P0001','not_authorized','patient cannot read an unrelated patient’s registry');
SELECT is(public.api_list_patient_immunizations(),public.api_list_patient_immunizations(patient_a),
  'default immunization read resolves the patient’s own chart') FROM pg_temp.w6;
SELECT is((SELECT array_agg(item->>'vaccine_code' ORDER BY n)
           FROM jsonb_array_elements(public.api_list_patient_immunizations()) WITH ORDINALITY AS result(item,n)),
  ARRAY['CVX-190','CVX-08','CVX-141','CVX-115','CVX-03'],
  'registry includes tomorrow’s administration, excludes entered-in-error and orders newest first');
SELECT ok((SELECT item @> '{"is_due_soon":false,"is_overdue":true}'::jsonb
  FROM jsonb_array_elements(public.api_list_patient_immunizations()) item WHERE item->>'vaccine_code' = 'CVX-03'),
  'yesterday’s due date is overdue and outside the due-soon window');
SELECT ok((SELECT item @> '{"is_due_soon":true,"is_overdue":false}'::jsonb
  FROM jsonb_array_elements(public.api_list_patient_immunizations()) item WHERE item->>'vaccine_code' = 'CVX-115'),
  'the final day of the thirty-day window is due soon');
SELECT ok((SELECT item @> '{"is_due_soon":false,"is_overdue":false}'::jsonb
  FROM jsonb_array_elements(public.api_list_patient_immunizations()) item WHERE item->>'vaccine_code' = 'CVX-141'),
  'day 31 has neither due flag');
SELECT ok((SELECT item @> '{"is_due_soon":false,"is_overdue":false,"next_due_date":null,"notes":null,
  "site":null,"lot_number":null}'::jsonb FROM jsonb_array_elements(public.api_list_patient_immunizations()) item
  WHERE item->>'vaccine_code' = 'CVX-190'), 'absent next due date leaves both booleans false and optional fields null');
SELECT is((SELECT count(*) FROM public.patient_immunizations v WHERE v.patient_id = f.patient_c),0::bigint,
  'patient RLS hides another patient’s dose') FROM pg_temp.w6 f;

SELECT set_config('request.jwt.claims',jsonb_build_object('sub',doctor_c,'role','authenticated')::text,true)
FROM pg_temp.w6;
SELECT is((SELECT count(*) FROM public.patient_immunizations v WHERE v.patient_id = f.patient_a),0::bigint,
  'registry RLS hides another clinic’s doses from unrelated staff') FROM pg_temp.w6 f;
SELECT is(public.api_list_care_messages(),'[]'::jsonb,'message self-read for a caller without a patient row is empty');
SELECT is(public.api_list_patient_immunizations(),'[]'::jsonb,'registry self-read for a caller without a patient row is empty');

RESET ROLE;
-- Isolate each eligibility rule at a distinct destination. None of these
-- facilities has a qualifying encounter with the canonical patient.
CREATE TEMP TABLE w6_links (
  scenario text PRIMARY KEY,
  clinic uuid NOT NULL DEFAULT gen_random_uuid()
) ON COMMIT DROP;
INSERT INTO w6_links (scenario) VALUES
  ('membership-ended'), ('membership-future'), ('error-encounter'), ('expired-grant'),
  ('proposed-grant'), ('revoked-grant'), ('alias-grant');
GRANT SELECT ON pg_temp.w6_links TO authenticated;
INSERT INTO public.facilities (id,name,type)
SELECT clinic,'Wave Six ' || scenario,'clinic' FROM pg_temp.w6_links;

-- The same provider has a current open-ended membership at clinic C,
-- a membership ending exactly now at one facility and a future one at another.
INSERT INTO public.facility_memberships (user_id,facility_id,role,valid_from,valid_until)
SELECT f.doctor_c,l.clinic,'doctor',
       CASE WHEN l.scenario = 'membership-ended' THEN now() - interval '2 days'
            ELSE now() + interval '1 day' END,
       CASE WHEN l.scenario = 'membership-ended' THEN now() END
FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l
WHERE l.scenario IN ('membership-ended','membership-future');

INSERT INTO public.facility_memberships (user_id,facility_id,role)
SELECT f.doctor_a,l.clinic,'doctor' FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l
WHERE l.scenario = 'error-encounter';
INSERT INTO public.encounters (id,patient_id,organization_id,status,class_code,period_start,recorded_by)
SELECT gen_random_uuid(),f.patient_a,l.clinic,'entered-in-error','AMB',now() - interval '1 day',f.doctor_a
FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l WHERE l.scenario = 'error-encounter';

INSERT INTO public.consents (
  patient_id,grantee_type,grantee_facility_id,scope,status,expires_at,revoked_at,granted_by,created_at
)
SELECT f.patient_a,'facility',l.clinic,'whole',
       CASE WHEN l.scenario = 'proposed-grant' THEN 'proposed' ELSE 'active' END,
       CASE WHEN l.scenario = 'expired-grant' THEN now() END,
       CASE WHEN l.scenario = 'revoked-grant' THEN now() - interval '1 day' END,
       f.patient_account,now() - interval '2 days'
FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l
WHERE l.scenario IN ('expired-grant','proposed-grant','revoked-grant');

-- Retain an old consent on a duplicate chart as it existed before the merge.
ALTER TABLE pg_temp.w6 ADD COLUMN alias_id uuid DEFAULT gen_random_uuid();
INSERT INTO public.patients (id,app_id,given_name,family_name,gender,birth_date,managing_organization)
SELECT alias_id,authz.issue_app_id(),'Test','Duplicate','female',DATE '1990-01-01',clinic_a FROM pg_temp.w6;
INSERT INTO public.consents (patient_id,grantee_type,grantee_facility_id,scope,status,granted_by)
SELECT f.alias_id,'facility',l.clinic,'whole','active',f.patient_account
FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l WHERE l.scenario = 'alias-grant';
UPDATE public.patients p SET merged_into = f.patient_a, merged_at = now(), merged_by = f.doctor_a FROM pg_temp.w6 f WHERE p.id = f.alias_id;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',patient_account,'role','authenticated')::text,true)
FROM pg_temp.w6;
UPDATE pg_temp.w6 SET consent_id = public.api_grant_consent(patient_a,'provider',p_grantee_user_id => doctor_c);
UPDATE pg_temp.w6 SET consent_msg = public.api_send_care_message(alias_id,clinic_c,'Please confirm clinic hours.');
SELECT ok(m.patient_id = f.patient_a AND m.facility_id = f.clinic_c AND m.sender_role = 'patient',
  'canonical provider grant plus current membership permits a send from a merged chart and stores the root')
FROM pg_temp.w6 f LEFT JOIN public.care_messages m ON m.id = f.consent_msg;

SELECT throws_ok($$SELECT public.api_send_care_message(f.patient_a,l.clinic,'Question')
  FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l WHERE l.scenario = 'membership-ended'$$,
  'P0001','not_authorized','a provider membership ending now cannot authorize a patient send');
SELECT throws_ok($$SELECT public.api_send_care_message(f.patient_a,l.clinic,'Question')
  FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l WHERE l.scenario = 'membership-future'$$,
  'P0001','not_authorized','a future provider membership cannot authorize a patient send');
SELECT throws_ok($$SELECT public.api_send_care_message(f.patient_a,l.clinic,'Question')
  FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l WHERE l.scenario = 'error-encounter'$$,
  'P0001','not_authorized','an entered-in-error encounter alone cannot authorize a patient send');
SELECT throws_ok($$SELECT public.api_send_care_message(f.patient_a,l.clinic,'Question')
  FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l WHERE l.scenario = 'expired-grant'$$,
  'P0001','not_authorized','a facility grant expiring now is outside the active period');
SELECT throws_ok($$SELECT public.api_send_care_message(f.patient_a,l.clinic,'Question')
  FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l WHERE l.scenario = 'proposed-grant'$$,
  'P0001','not_authorized','proposed consent cannot authorize a patient send');
SELECT throws_ok($$SELECT public.api_send_care_message(f.patient_a,l.clinic,'Question')
  FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l WHERE l.scenario = 'revoked-grant'$$,
  'P0001','not_authorized','a recorded revocation blocks a grant even when its status reads active');
SELECT throws_ok($$SELECT public.api_send_care_message(f.alias_id,l.clinic,'Question')
  FROM pg_temp.w6 f CROSS JOIN pg_temp.w6_links l WHERE l.scenario = 'alias-grant'$$,
  'P0001','not_authorized','consent on a merged duplicate cannot authorize messaging for its canonical patient');
SELECT public.api_revoke_consent(consent_id) FROM pg_temp.w6;
SELECT throws_ok($$SELECT public.api_send_care_message(patient_a,clinic_c,'Question') FROM pg_temp.w6$$,
  'P0001','not_authorized','revoking provider consent closes the thread to new sends despite current membership');

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
