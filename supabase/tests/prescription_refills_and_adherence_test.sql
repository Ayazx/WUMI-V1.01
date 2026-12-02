-- All synthetic records roll back. Local verification used PostgreSQL 17.12,
-- pgTAP 1.3.3 and test implementations of Wumi authorization and key handling.
-- On a migrated Wumi database this suite exercises its installed helpers.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public,extensions,pg_catalog;
SET LOCAL TIME ZONE 'UTC';
SELECT plan(65);

CREATE TEMP TABLE w9 ON COMMIT DROP AS SELECT
  gen_random_uuid() AS self_uid, gen_random_uuid() AS proxy_uid, gen_random_uuid() AS outsider,
  gen_random_uuid() AS pending_uid, gen_random_uuid() AS doctor, gen_random_uuid() AS pharmacist,
  gen_random_uuid() AS nurse, gen_random_uuid() AS foreign_doc, gen_random_uuid() AS lab_tech,
  gen_random_uuid() AS patient, gen_random_uuid() AS clinic, gen_random_uuid() AS other_clinic,
  gen_random_uuid() AS visit, gen_random_uuid() AS rx, gen_random_uuid() AS second_rx,
  gen_random_uuid() AS stopped_rx, gen_random_uuid() AS no_org_rx, gen_random_uuid() AS missing_id,
  NULL::jsonb AS first_request, NULL::jsonb AS second_request, NULL::jsonb AS open_request,
  NULL::jsonb AS reviewed, NULL::jsonb AS logged, NULL::jsonb AS summary;
GRANT SELECT,UPDATE ON pg_temp.w9 TO authenticated;
CREATE FUNCTION pg_temp.rx_sign_in(actor uuid) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.rx_sign_in(uuid) TO authenticated;

INSERT INTO auth.users (instance_id,id,aud,role,email)
SELECT '00000000-0000-0000-0000-000000000000',a.uid,'authenticated','authenticated',a.label || '@test.wumi'
FROM pg_temp.w9 f CROSS JOIN LATERAL (VALUES
  (f.self_uid,'w9_patient'),(f.proxy_uid,'w9_proxy'),(f.outsider,'w9_outsider'),(f.pending_uid,'w9_pending'),
  (f.doctor,'w9_doctor'),(f.pharmacist,'w9_pharmacist'),(f.nurse,'w9_nurse'),
  (f.foreign_doc,'w9_foreign'),(f.lab_tech,'w9_lab')
) AS a(uid,label);
UPDATE authz.user_coarse_roles r SET status = 'active' FROM pg_temp.w9 f
WHERE r.user_id IN (f.self_uid,f.proxy_uid,f.outsider,f.doctor,f.pharmacist,f.nurse,f.foreign_doc,f.lab_tech);
UPDATE authz.user_coarse_roles r SET status = 'pending' FROM pg_temp.w9 f WHERE r.user_id = f.pending_uid;
UPDATE public.profiles p SET display_name = a.label FROM pg_temp.w9 f
CROSS JOIN LATERAL (VALUES (f.self_uid,'Test Patient'),(f.proxy_uid,'Test Proxy'),
  (f.doctor,'Test Doctor'),(f.pharmacist,'Test Pharmacist')) a(uid,label)
WHERE p.id = a.uid;
INSERT INTO public.facilities (id,name,type)
SELECT c.id,c.label,'clinic' FROM pg_temp.w9 f CROSS JOIN LATERAL (VALUES
  (f.clinic,'Refill Clinic A'),(f.other_clinic,'Refill Clinic B')) c(id,label);
INSERT INTO public.facility_memberships (user_id,facility_id,role)
SELECT m.uid,m.site,m.role FROM pg_temp.w9 f CROSS JOIN LATERAL (VALUES
  (f.doctor,f.clinic,'doctor'),(f.pharmacist,f.clinic,'pharmacist'),(f.nurse,f.clinic,'nurse'),
  (f.foreign_doc,f.other_clinic,'doctor'),(f.lab_tech,f.clinic,'lab_technician')) m(uid,site,role);
-- Use the same UUID for the doctor's auth and practitioner identity.
DO $fixture$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='public.practitioners'::regclass
      AND attname='id' AND NOT attisdropped AND attgenerated='') THEN
    INSERT INTO public.practitioners (id,user_id,given_name,family_name,qualification)
    SELECT doctor,doctor,'Test','Doctor','MBBS' FROM pg_temp.w9;
  ELSE
    INSERT INTO public.practitioners (user_id,given_name,family_name,qualification)
    SELECT doctor,'Test','Doctor','MBBS' FROM pg_temp.w9;
  END IF;
END;
$fixture$;
INSERT INTO public.patients (id,user_id,app_id,given_name,family_name,gender,birth_date,managing_organization,record_sharing_posture)
SELECT patient,self_uid,authz.issue_app_id(),'Test','Patient','other',DATE '1990-04-01',clinic,'private' FROM pg_temp.w9;
INSERT INTO public.patient_relationships (patient_id,proxy_user_id,relationship,status)
SELECT patient,proxy_uid,'caregiver','active' FROM pg_temp.w9;
INSERT INTO public.encounters (id,patient_id,organization_id,status,class_code,period_start,recorded_by)
SELECT visit,patient,clinic,'in-progress','AMB',now(),doctor FROM pg_temp.w9;
INSERT INTO public.consents (patient_id,grantee_type,grantee_facility_id,scope,status,granted_by)
SELECT patient,'facility',clinic,'whole','active',self_uid FROM pg_temp.w9;
INSERT INTO public.medication_requests (id,patient_id,organization_id,encounter_id,prescriber_id,status,intent,
  medication_code_system,medication_code_code,medication_code_display,dose_quantity,dose_unit,route,frequency,
  duration_days,dispense_quantity,dispense_unit,refills_allowed,valid_until)
SELECT m.id,f.patient,m.site,f.visit,f.doctor,m.status,'order','http://www.nlm.nih.gov/research/umls/rxnorm',
  m.code,m.display,5,'mg','oral','Once daily',30,30,'tablet',2,CURRENT_DATE+30
FROM pg_temp.w9 f CROSS JOIN LATERAL (VALUES
  (f.rx,f.clinic,'active','161','Test tablet A'),(f.second_rx,f.clinic,'active','5640','Test tablet B'),
  (f.stopped_rx,f.clinic,'stopped','3355','Stopped tablet'),(f.no_org_rx,NULL::uuid,'active','1191','Unassigned tablet')
) m(id,site,status,code,display);

SELECT columns_are('public','prescription_refill_requests',ARRAY['id','medication_request_id','patient_id','facility_id',
  'requested_by','status','patient_note_cipher','reviewed_by','reviewed_at','decision_note_cipher','created_at','updated_at'],
  'refill table has exactly the locked columns');
SELECT columns_are('public','medication_adherence_logs',ARRAY['id','medication_request_id','patient_id','logged_by',
  'status','taken_at','note_cipher','created_at'],'adherence table has exactly the locked columns');
SELECT ok(EXISTS (SELECT 1 FROM pg_index i WHERE i.indexrelid=to_regclass('public.idx_prescription_refill_open_uq')
  AND i.indisunique AND i.indisvalid AND i.indnkeyatts=1 AND pg_get_indexdef(i.indexrelid,1,true)='medication_request_id'
  AND pg_get_expr(i.indpred,i.indrelid) LIKE '%status%''requested''%'), 'only one open request is allowed per prescription');
SELECT ok(bool_and(c.relrowsecurity AND c.relforcerowsecurity
  AND has_table_privilege('authenticated',c.oid,'SELECT')
  AND NOT has_table_privilege('authenticated',c.oid,'INSERT,UPDATE,DELETE,TRUNCATE')
  AND NOT has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE')),
  'both tables enforce RLS and grant client roles only authenticated SELECT')
FROM pg_class c WHERE c.oid IN ('public.prescription_refill_requests'::regclass,'public.medication_adherence_logs'::regclass);
SELECT ok(bool_and(EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid=c.oid AND t.tgenabled IN ('O','A')
  AND t.tgfoid='authz.audit_row()'::regprocedure AND t.tgtype=29)
  AND EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid=c.oid AND t.tgenabled IN ('O','A')
  AND t.tgfoid='authz.rate_limit_write()'::regprocedure AND t.tgtype=31)),
  'both tables run audit AFTER and write limits BEFORE each insert, update and delete')
FROM pg_class c WHERE c.oid IN ('public.prescription_refill_requests'::regclass,'public.medication_adherence_logs'::regclass);
CREATE TEMP TABLE w9_rpc (fn regprocedure, defaults int) ON COMMIT DROP;
INSERT INTO w9_rpc VALUES
  ('public.api_request_prescription_refill(uuid,text)',1),('public.api_list_prescription_refills(uuid,uuid,text)',3),
  ('public.api_review_prescription_refill(uuid,uuid,text,text)',1),('public.api_cancel_prescription_refill(uuid)',0),
  ('public.api_log_medication_adherence(uuid,text,timestamptz,text)',2),('public.api_get_medication_adherence_summary(uuid,int)',2);
SELECT ok(bool_and(p.prorettype='jsonb'::regtype AND NOT p.proretset AND p.pronargdefaults=r.defaults
  AND p.prosecdef AND p.provolatile='v' AND l.lanname='plpgsql'
  AND EXISTS (SELECT 1 FROM unnest(p.proconfig) cfg WHERE cfg IN ('search_path=""','search_path='))
  AND p.prosrc ~* 'perform[[:space:]]+authz[.]rate_limit[[:space:]]*[(]'),
  'all six RPCs have required defaults, return types, security settings and direct limiters')
FROM w9_rpc r JOIN pg_proc p ON p.oid=r.fn JOIN pg_language l ON l.oid=p.prolang;
SELECT ok(bool_and(has_function_privilege('authenticated',p.oid,'EXECUTE')
  AND NOT has_function_privilege('anon',p.oid,'EXECUTE')
  AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) a
    WHERE a.grantee=0 AND a.privilege_type='EXECUTE')),
  'authenticated may execute all six RPCs, PUBLIC and anon cannot') FROM w9_rpc r JOIN pg_proc p ON p.oid=r.fn;

SET LOCAL ROLE authenticated;
SELECT pg_temp.rx_sign_in(NULL);
SELECT throws_ok($$SELECT public.api_request_prescription_refill(NULL)$$,'P0001','not_authenticated','refill requires identity');
SELECT throws_ok($$SELECT public.api_list_prescription_refills()$$,'P0001','not_authenticated','list requires identity');
SELECT throws_ok($$SELECT public.api_review_prescription_refill(NULL,NULL,NULL)$$,'P0001','not_authenticated','review requires identity');
SELECT throws_ok($$SELECT public.api_cancel_prescription_refill(NULL)$$,'P0001','not_authenticated','cancellation requires identity');
SELECT throws_ok($$SELECT public.api_log_medication_adherence(NULL,NULL)$$,'P0001','not_authenticated','logging requires identity');
SELECT throws_ok($$SELECT public.api_get_medication_adherence_summary()$$,'P0001','not_authenticated','summary requires identity');
SELECT pg_temp.rx_sign_in(pending_uid) FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_request_prescription_refill(rx) FROM pg_temp.w9$$,
  'P0001','not_authorized','pending account cannot request a refill');
SELECT throws_ok($$SELECT public.api_get_medication_adherence_summary(patient) FROM pg_temp.w9$$,
  'P0001','not_authorized','pending account cannot read a clinical summary');
SELECT pg_temp.rx_sign_in(outsider) FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_request_prescription_refill(rx) FROM pg_temp.w9$$,
  'P0001','not_authorized','unrelated user cannot request a known prescription');
SELECT throws_ok($$SELECT public.api_request_prescription_refill(missing_id) FROM pg_temp.w9$$,
  'P0001','not_authorized','unknown and unrelated prescriptions give the same refusal');
SELECT throws_ok($$SELECT public.api_list_prescription_refills(patient) FROM pg_temp.w9$$,
  'P0001','not_authorized','unrelated user cannot list patient requests');
SELECT throws_ok($$SELECT public.api_log_medication_adherence(rx,'invalid') FROM pg_temp.w9$$,
  'P0001','not_authorized','adherence authorization precedes input validation');
SELECT throws_ok($$SELECT public.api_get_medication_adherence_summary(patient) FROM pg_temp.w9$$,
  'P0001','not_authorized','person outside the care team cannot read summary');

SELECT pg_temp.rx_sign_in(self_uid) FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_request_prescription_refill(stopped_rx) FROM pg_temp.w9$$,
  'P0001','invalid_state','stopped prescription cannot be refilled');
SELECT throws_ok($$SELECT public.api_request_prescription_refill(no_org_rx) FROM pg_temp.w9$$,
  'P0001','invalid_state','prescription without a destination clinic cannot be refilled');
SELECT throws_ok($$SELECT public.api_request_prescription_refill(rx,repeat('a',501)) FROM pg_temp.w9$$,
  'P0001','invalid_argument','refill note over 500 characters is refused');
UPDATE pg_temp.w9 SET first_request=public.api_request_prescription_refill(rx,'  Test patient note  ');
SELECT is(f.first_request,jsonb_build_object('id',r.id,'medication_request_id',f.rx,'patient_id',f.patient,
  'patient_name','Test Patient','facility_id',f.clinic,'facility_name','Refill Clinic A','medication_name','Test tablet A',
  'dose_summary','5 mg · Once daily','refills_allowed',2,'status','requested','patient_note','Test patient note',
  'decision_note',NULL,'requested_by',f.self_uid,'requested_by_name','Test Patient','reviewed_by',NULL,
  'reviewed_by_name',NULL,'reviewed_at',NULL,'created_at',r.created_at,'updated_at',r.updated_at),
  'patient request returns exactly the bare refill object with the joined labels and decrypted note')
FROM pg_temp.w9 f LEFT JOIN public.prescription_refill_requests r ON r.id=(f.first_request->>'id')::uuid;
SELECT throws_ok($$SELECT public.api_request_prescription_refill(rx) FROM pg_temp.w9$$,
  'P0001','already_requested','second open request for the same prescription is refused');
SELECT is(public.api_list_prescription_refills(),jsonb_build_array(first_request),
  'default patient list returns a bare array with only the caller’s request') FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_list_prescription_refills(p_status=>'missing')$$,
  'P0001','invalid_argument','invalid status filter is refused');

SELECT pg_temp.rx_sign_in(nurse) FROM pg_temp.w9;
SELECT is(public.api_list_prescription_refills(patient,clinic,'requested'),jsonb_build_array(first_request),
  'nurse can read the filtered queue at the prescribing clinic') FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_review_prescription_refill((first_request->>'id')::uuid,clinic,'approved') FROM pg_temp.w9$$,
  'P0001','not_authorized','nurse cannot approve');
SELECT pg_temp.rx_sign_in(lab_tech) FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_list_prescription_refills(NULL,clinic) FROM pg_temp.w9$$,
  'P0001','not_authorized','clinic membership in a non-queue role does not grant queue access');
SELECT pg_temp.rx_sign_in(foreign_doc) FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_review_prescription_refill((first_request->>'id')::uuid,other_clinic,'declined','x') FROM pg_temp.w9$$,
  'P0001','not_authorized','doctor cannot review a foreign refill using their own facility');
SELECT throws_ok($$SELECT public.api_review_prescription_refill(missing_id,other_clinic,'declined','x') FROM pg_temp.w9$$,
  'P0001','not_authorized','missing refill gives the same cross-tenant refusal');
SELECT pg_temp.rx_sign_in(doctor) FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_review_prescription_refill((first_request->>'id')::uuid,clinic,'cancelled') FROM pg_temp.w9$$,
  'P0001','invalid_argument','review accepts only approved or declined decisions');
SELECT throws_ok($$SELECT public.api_review_prescription_refill((first_request->>'id')::uuid,clinic,'declined','   no  ')
  FROM pg_temp.w9$$,'P0001','invalid_argument','decline needs at least five characters after trimming');
UPDATE pg_temp.w9 SET reviewed=public.api_review_prescription_refill((first_request->>'id')::uuid,clinic,
  'declined','  Test review note  ');
SELECT ok(reviewed @> jsonb_build_object('status','declined','reviewed_by',doctor,'reviewed_by_name','Test Doctor',
  'decision_note','Test review note','refills_allowed',2) AND reviewed->>'reviewed_at' IS NOT NULL,
  'doctor decline decrypts the reason, records the reviewer and leaves allowance unchanged') FROM pg_temp.w9;
SELECT pg_temp.rx_sign_in(self_uid) FROM pg_temp.w9;
UPDATE pg_temp.w9 SET second_request=public.api_request_prescription_refill(rx);
SELECT ok(second_request->>'id' <> first_request->>'id' AND second_request->>'status'='requested',
  'patient can re-request after a decline') FROM pg_temp.w9;
SELECT pg_temp.rx_sign_in(pharmacist) FROM pg_temp.w9;
UPDATE pg_temp.w9 SET reviewed=public.api_review_prescription_refill((second_request->>'id')::uuid,clinic,'approved');
SELECT ok(reviewed @> jsonb_build_object('status','approved','reviewed_by',pharmacist,
  'reviewed_by_name','Test Pharmacist','refills_allowed',3),'pharmacist approval returns the incremented allowance')
FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_review_prescription_refill((second_request->>'id')::uuid,clinic,'approved') FROM pg_temp.w9$$,
  'P0001','invalid_state','approval cannot be applied twice');
RESET ROLE;
SELECT is((SELECT m.refills_allowed::int FROM public.medication_requests m WHERE m.id=f.rx),3,
  'the prescription itself was incremented exactly once') FROM pg_temp.w9 f;
SELECT ok(r.patient_note_cipher IS NOT NULL AND r.decision_note_cipher IS NOT NULL
  AND position(convert_to('Test patient note','UTF8') IN r.patient_note_cipher)=0
  AND position(convert_to('Test review note','UTF8') IN r.decision_note_cipher)=0
  AND authz.decrypt_phi(r.patient_note_cipher)='Test patient note' AND authz.decrypt_phi(r.decision_note_cipher)='Test review note',
  'both refill notes are ciphertext at rest and decrypt to the original text')
FROM pg_temp.w9 f LEFT JOIN public.prescription_refill_requests r ON r.id=(f.first_request->>'id')::uuid;

SET LOCAL ROLE authenticated;
SELECT pg_temp.rx_sign_in(proxy_uid) FROM pg_temp.w9;
UPDATE pg_temp.w9 SET open_request=public.api_request_prescription_refill(second_rx,'Proxy request');
SELECT ok(open_request @> jsonb_build_object('requested_by',proxy_uid,'patient_id',patient,'status','requested'),
  'active proxy may request on the patient’s chart') FROM pg_temp.w9;
SELECT ok((public.api_list_prescription_refills(patient)->0->>'id')=open_request->>'id',
  'proxy sees the open request ahead of terminal requests') FROM pg_temp.w9;
SELECT pg_temp.rx_sign_in(outsider) FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_cancel_prescription_refill((open_request->>'id')::uuid) FROM pg_temp.w9$$,
  'P0001','not_authorized','a stranger cannot cancel a known open refill');
SELECT pg_temp.rx_sign_in(self_uid) FROM pg_temp.w9;
SELECT is(public.api_cancel_prescription_refill((open_request->>'id')::uuid)->>'status','cancelled',
  'patient can cancel a request opened by their proxy') FROM pg_temp.w9;
UPDATE pg_temp.w9 SET open_request=public.api_request_prescription_refill(second_rx);
SELECT is(public.api_cancel_prescription_refill((open_request->>'id')::uuid)->>'status','cancelled',
  'patient can cancel their own open request') FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_cancel_prescription_refill((open_request->>'id')::uuid) FROM pg_temp.w9$$,
  'P0001','invalid_state','double cancellation is refused');

SELECT throws_ok($$SELECT public.api_log_medication_adherence(rx,'missed') FROM pg_temp.w9$$,
  'P0001','invalid_argument','unsupported adherence status is refused');
SELECT throws_ok($$SELECT public.api_log_medication_adherence(rx,'taken',now()-interval '90 days 1 second')
  FROM pg_temp.w9$$,'P0001','invalid_argument','adherence time before the ninety-day boundary is refused');
SELECT throws_ok($$SELECT public.api_log_medication_adherence(rx,'taken',now()+interval '1 day 1 second')
  FROM pg_temp.w9$$,'P0001','invalid_argument','adherence time beyond tomorrow is refused');
SELECT throws_ok($$SELECT public.api_log_medication_adherence(rx,'taken',now(),repeat('x',301)) FROM pg_temp.w9$$,
  'P0001','invalid_argument','adherence note over three hundred characters is refused');
SELECT throws_ok($$SELECT public.api_log_medication_adherence(stopped_rx,'taken') FROM pg_temp.w9$$,
  'P0001','invalid_state','stopped prescription cannot receive adherence logs');
SELECT ok(public.api_get_medication_adherence_summary(NULL,1) @> '{"window_days":7,"total_logs":0,"adherence_rate_pct":0,
  "current_streak_days":0,"recent_logs":[]}'::jsonb
  AND public.api_get_medication_adherence_summary(NULL,100)->'window_days'='90'::jsonb,
  'empty summary has zero rate and streak and clamps the window to seven through ninety days');

-- There is no log today initially. Yesterday's delayed entry does not undo its taken dose.
DO $$BEGIN PERFORM public.api_log_medication_adherence(rx,'skipped',(CURRENT_DATE-3)+time '12:00') FROM pg_temp.w9; END;$$;
DO $$BEGIN PERFORM public.api_log_medication_adherence(rx,'taken',(CURRENT_DATE-2)+time '12:00') FROM pg_temp.w9; END;$$;
DO $$BEGIN PERFORM public.api_log_medication_adherence(rx,'delayed',(CURRENT_DATE-1)+time '11:00') FROM pg_temp.w9; END;$$;
SELECT pg_temp.rx_sign_in(proxy_uid) FROM pg_temp.w9;
UPDATE pg_temp.w9 SET logged=public.api_log_medication_adherence(rx,'taken',(CURRENT_DATE-1)+time '12:00','Test adherence note');
SELECT is(f.logged,jsonb_build_object('id',l.id,'medication_request_id',f.rx,'patient_id',f.patient,'status','taken',
  'taken_at',l.taken_at,'note','Test adherence note','created_at',l.created_at),
  'proxy log returns the bare seven-field payload with its timestamp and authorized note')
FROM pg_temp.w9 f LEFT JOIN public.medication_adherence_logs l ON l.id=(f.logged->>'id')::uuid;
UPDATE pg_temp.w9 SET summary=public.api_get_medication_adherence_summary(patient);
SELECT is(summary-ARRAY['per_medication','recent_logs'],jsonb_build_object('patient_id',patient,'window_days',30,
  'total_logs',4,'taken_count',2,'skipped_count',1,'delayed_count',1,'adherence_rate_pct',50,'current_streak_days',2),
  'overall summary computes taken divided by total and a two-day streak ending yesterday') FROM pg_temp.w9;
SELECT is((SELECT m FROM jsonb_array_elements(summary->'per_medication') m WHERE m->>'medication_request_id'=rx::text),
  jsonb_build_object('medication_request_id',rx,'medication_name','Test tablet A','total_logs',4,'taken_count',2,
    'skipped_count',1,'delayed_count',1,'adherence_rate_pct',50,'last_logged_at',logged->'taken_at','last_status','taken'),
  'per-medication counters, rate and latest event match the full item contract') FROM pg_temp.w9;
SELECT is((SELECT m FROM jsonb_array_elements(summary->'per_medication') m WHERE m->>'medication_request_id'=second_rx::text),
  jsonb_build_object('medication_request_id',second_rx,'medication_name','Test tablet B','total_logs',0,'taken_count',0,
    'skipped_count',0,'delayed_count',0,'adherence_rate_pct',0,'last_logged_at',NULL,'last_status',NULL),
  'an active prescription with zero logs is retained with zero counts and null last event') FROM pg_temp.w9;
SELECT ok(jsonb_array_length(summary->'recent_logs')=4 AND summary->'recent_logs'->0=jsonb_build_object(
  'id',logged->'id','medication_request_id',rx,'medication_name','Test tablet A','status','taken',
  'taken_at',logged->'taken_at','note','Test adherence note'),
  'recent logs are newest first and expose exactly the six requested fields') FROM pg_temp.w9;
SELECT pg_temp.rx_sign_in(self_uid) FROM pg_temp.w9;
DO $$BEGIN PERFORM public.api_log_medication_adherence(rx,'delayed') FROM pg_temp.w9; END;$$;
SELECT is(public.api_get_medication_adherence_summary()->'current_streak_days','0'::jsonb,
  'a delayed-only today cannot borrow yesterday’s streak');
DO $$BEGIN PERFORM public.api_log_medication_adherence(rx,'taken') FROM pg_temp.w9; END;$$;
SELECT is(public.api_get_medication_adherence_summary()->'current_streak_days','3'::jsonb,
  'taking a dose today extends the two consecutive preceding UTC days');
DO $$BEGIN PERFORM public.api_log_medication_adherence(rx,'skipped') FROM pg_temp.w9; END;$$;
SELECT ok(public.api_get_medication_adherence_summary() @> '{"total_logs":7,"adherence_rate_pct":43,"current_streak_days":0}'::jsonb,
  'a skipped dose breaks today’s streak even with a taken dose, and 3/7 rounds to 43 percent');
SELECT pg_temp.rx_sign_in(doctor) FROM pg_temp.w9;
SELECT ok(public.api_get_medication_adherence_summary(patient,7) @>
  jsonb_build_object('patient_id',patient,'window_days',7,'total_logs',7),
  'treating clinician with chart access can read the patient summary') FROM pg_temp.w9;
SELECT pg_temp.rx_sign_in(foreign_doc) FROM pg_temp.w9;
SELECT ok(NOT EXISTS (SELECT 1 FROM public.prescription_refill_requests r WHERE r.patient_id=f.patient)
  AND NOT EXISTS (SELECT 1 FROM public.medication_adherence_logs l WHERE l.patient_id=f.patient),
  'foreign clinician sees no direct refill or adherence rows for this chart') FROM pg_temp.w9 f;

RESET ROLE;
SELECT ok(l.logged_by=f.proxy_uid AND l.note_cipher IS NOT NULL
  AND position(convert_to('Test adherence note','UTF8') IN l.note_cipher)=0
  AND authz.decrypt_phi(l.note_cipher)='Test adherence note',
  'adherence note is encrypted at rest and its author is the actual proxy')
FROM pg_temp.w9 f LEFT JOIN public.medication_adherence_logs l ON l.id=(f.logged->>'id')::uuid;
SELECT ok((SELECT count(*) FROM authz.audit_log a WHERE a.table_name='patients' AND a.row_pk::text=f.patient::text
    AND a.action='READ' AND (a.actor_uid,a.new_data->>'op') IN (
      (f.nurse,'list_prescription_refills'),(f.proxy_uid,'list_prescription_refills'),
      (f.proxy_uid,'get_medication_adherence_summary'),(f.doctor,'get_medication_adherence_summary')))=4
  AND NOT EXISTS (SELECT 1 FROM authz.audit_log a WHERE a.actor_uid=f.self_uid AND a.action='READ'
    AND a.row_pk::text=f.patient::text AND a.new_data->>'op' IN ('list_prescription_refills','get_medication_adherence_summary')),
  'AUDIT-02 records the four cross-actor reads on the canonical patient and excludes self reads') FROM pg_temp.w9 f;
UPDATE public.patient_relationships r SET status='inactive',revoked_at=now(),revoked_by=f.self_uid
FROM pg_temp.w9 f WHERE r.patient_id=f.patient AND r.proxy_user_id=f.proxy_uid;
SET LOCAL ROLE authenticated;
SELECT pg_temp.rx_sign_in(proxy_uid) FROM pg_temp.w9;
SELECT throws_ok($$SELECT public.api_get_medication_adherence_summary(patient) FROM pg_temp.w9$$,
  'P0001','not_authorized','revoked proxy immediately loses summary and note access');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
