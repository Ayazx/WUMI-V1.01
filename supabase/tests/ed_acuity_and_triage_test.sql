BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(53);

\set a 25000000-0000-0000-0000-000000000002
\set b 25000000-0000-0000-0000-000000000003
\set pid e0000000-0000-0000-0000-0000000000d1
\set episode 25000000-0000-0000-0000-000000000004
\set visit 25000000-0000-0000-0000-000000000005
\set visit_b 25000000-0000-0000-0000-000000000006

INSERT INTO public.organizations(id,name,legal_registration_no,verification_status)
VALUES ('25000000-0000-0000-0000-000000000001','Synthetic ED operator','SYNTHETIC-250','verified');
INSERT INTO public.facilities(id,name,type,organization_id)
VALUES (:'a','Synthetic ED A','hospital','25000000-0000-0000-0000-000000000001'),
       (:'b','Synthetic ED B','hospital','25000000-0000-0000-0000-000000000001');
INSERT INTO public.facility_memberships(user_id,facility_id,role)
SELECT id,:'a',CASE email WHEN 'doctor@wumihealth.dev' THEN 'doctor' ELSE 'hospital_admin' END
FROM auth.users WHERE email IN ('doctor@wumihealth.dev','hospital.admin@wumihealth.dev');
INSERT INTO public.episode_of_care(id,patient_id,organization_id,status,type_code)
VALUES (:'episode',:'pid',:'a','active','emergency');
INSERT INTO public.encounters(id,patient_id,organization_id,status,class_code,period_start,episode_of_care_id)
VALUES (:'visit',:'pid',:'a','in-progress','EMER',now(),:'episode'), (:'visit_b',:'pid',:'b','in-progress','EMER',now(),NULL);

CREATE FUNCTION pg_temp.provider(email_address text) RETURNS text LANGUAGE sql AS $$
 SELECT set_config('request.jwt.claims',jsonb_build_object('sub',id)::text,true) FROM auth.users WHERE email=email_address
$$;
CREATE FUNCTION pg_temp.register(acuity integer,alias text DEFAULT 'Synthetic alias',visit uuid DEFAULT NULL,
  request uuid DEFAULT gen_random_uuid(),vitals jsonb DEFAULT '{"heart_rate_bpm":82}') RETURNS jsonb LANGUAGE sql AS $$
 SELECT public.api_ed_register_and_triage(current_setting('wumi.hospital')::uuid,request,visit,alias,acuity,'Synthetic complaint',vitals)
$$;
CREATE FUNCTION pg_temp.board() RETURNS jsonb LANGUAGE sql AS $$
 SELECT public.api_get_ed_triage_board(current_setting('wumi.hospital')::uuid)
$$;
CREATE FUNCTION pg_temp.disposition(status text,version integer) RETURNS jsonb LANGUAGE sql AS $$
 SELECT public.api_ed_set_disposition(current_setting('wumi.hospital')::uuid,current_setting('wumi.case')::uuid,status,version,gen_random_uuid())
$$;
CREATE FUNCTION pg_temp.claim(episode uuid,case_id uuid,payer text,request uuid DEFAULT gen_random_uuid())
RETURNS jsonb LANGUAGE sql AS $$
 SELECT public.api_record_hospital_claim_check(current_setting('wumi.hospital')::uuid,episode,case_id,payer,request)
$$;
CREATE FUNCTION pg_temp.transfer(status text,task uuid DEFAULT NULL,version integer DEFAULT NULL,
  service text DEFAULT NULL,clinician text DEFAULT NULL,fallback text DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
 SELECT public.api_record_inpatient_escalation(current_setting('wumi.hospital')::uuid,gen_random_uuid(),NULL,
  current_setting('wumi.case')::uuid,task,version,status,
  CASE WHEN task IS NULL THEN 'NEWS2' END,CASE WHEN task IS NULL THEN 8 END,
  CASE WHEN task IS NULL THEN 'Synthetic deterioration' END,CASE WHEN task IS NULL THEN 'Synthetic specialty' END,service,clinician,fallback)
$$;
SELECT set_config('wumi.hospital',:'a',true);
SELECT set_config('wumi.visit',:'visit',true);
SELECT set_config('wumi.episode',:'episode',true);
SELECT pg_temp.provider('doctor@wumihealth.dev');

SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT pg_temp.board()$$,'P0001','not_authorized','A hospital doctor has no default ED chart access');
SELECT throws_ok($$SELECT pg_temp.register(2)$$,'P0001','not_authorized','ED writes require a facility grant');
RESET ROLE;
INSERT INTO authz.user_permission_overrides(user_id,permission,effect,facility_id)
SELECT u.id,p,'grant',:'a' FROM auth.users u CROSS JOIN unnest(ARRAY['ed.triage.write','inpatient.transfer.external','inpatient.operate']) p
WHERE u.email='doctor@wumihealth.dev';

SELECT pg_temp.provider('hospital.admin@wumihealth.dev');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT pg_temp.board()$$,'P0001','not_authorized','Hospital administration receives no ED board access');
RESET ROLE;
SELECT pg_temp.provider('doctor@wumihealth.dev');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format('SELECT public.api_get_ed_triage_board(%L)',:'b'),'P0001','not_authorized','Cross-hospital board denied');
SELECT throws_ok(format('SELECT pg_temp.register(3,NULL,%L)',:'visit_b'),'P0001','not_authorized','Cross-hospital encounter cannot be registered');
SELECT throws_ok($$SELECT pg_temp.register(0)$$,'P0001','invalid_argument','Acuity lower bound');
SELECT throws_ok($$SELECT pg_temp.register(6)$$,'P0001','invalid_argument','Acuity upper bound');
SELECT throws_ok($$SELECT pg_temp.register(NULL)$$,'P0001','invalid_argument','Acuity is required');
SELECT throws_ok($$SELECT pg_temp.register(2,' ')$$,'P0001','invalid_argument','Emergency provisional alias is required');
SELECT throws_ok($$SELECT pg_temp.register(2,'Synthetic',NULL,gen_random_uuid(),'{"spo2_percent":102}')$$,
  'P0001','invalid_vitals','SpO2 cannot exceed 100 percent');
SELECT throws_ok($$SELECT pg_temp.register(2,'Synthetic',NULL,gen_random_uuid(),'{"heart_rate_bpm":500}')$$,
  'P0001','invalid_vitals','A heart rate of 500 is a typing error');
SELECT throws_ok($$SELECT pg_temp.register(2,'Synthetic',NULL,gen_random_uuid(),'{"temperature_c":98.6}')$$,
  'P0001','invalid_vitals','Fahrenheit typed into the Celsius field is refused');
SELECT throws_ok($$SELECT pg_temp.register(2,'Synthetic',NULL,gen_random_uuid(),'{"spo2_percent":"82"}')$$,
  'P0001','invalid_vitals','Vitals must be numeric');
SELECT throws_ok($$SELECT pg_temp.register(2,'Synthetic',NULL,gen_random_uuid(),'{"free_text":"x"}')$$,
  'P0001','invalid_vitals','Undeclared fields are rejected');
SELECT set_config('wumi.request',gen_random_uuid()::text,true);
SELECT set_config('wumi.case',pg_temp.register(2,request=>current_setting('wumi.request')::uuid)->>'id',true);
SELECT is(pg_temp.register(2,request=>current_setting('wumi.request')::uuid)->>'id',current_setting('wumi.case'),'Same request returns original ED case');
SELECT throws_ok($$SELECT pg_temp.register(1,request=>current_setting('wumi.request')::uuid)$$,
  'P0001','idempotency_conflict','Altered acuity cannot reuse the request');
SELECT is(pg_temp.board()#>>'{cases,0,identity_status}','unverified_emergency','Provisional ED identity is visible');
SELECT is(pg_temp.board()#>>'{cases,0,alias}','Synthetic alias','Authorized board decrypts the temporary alias');
SELECT is(pg_temp.board()#>>'{cases,0,chief_complaint}','Synthetic complaint','Authorized board decrypts the complaint');
SELECT is(pg_temp.board()#>>'{cases,0,vitals,heart_rate_bpm}','82','Typed vital round trips');
SELECT is(pg_temp.board()#>>'{cases,0,acuity_level}','2','Urgent acuity remains explicit');
SELECT throws_ok($$SELECT pg_temp.disposition('discharged',1)$$,'P0001','ed_identity_reconciliation_required','Provisional patient cannot be discharged');
SELECT throws_ok($$SELECT pg_temp.disposition('admitted',1)$$,'P0001','ed_identity_reconciliation_required','Provisional identity cannot be admitted under another record');
SELECT throws_ok($$SELECT pg_temp.claim(current_setting('wumi.episode')::uuid,current_setting('wumi.case')::uuid,'PAYER')$$,
  'P0001','ed_identity_reconciliation_required','Provisional ED cannot enter claim reconciliation');
SELECT throws_ok($$SELECT pg_temp.disposition('in_bay',0)$$,'P0001','conflict','Stale disposition fails');
SELECT is(pg_temp.disposition('in_bay',1)->>'version','2','Provisional patient can move immediately to treatment');
SELECT throws_ok($$SELECT pg_temp.disposition('transferred_external',2)$$,'P0001','ed_transfer_departure_required','External disposition needs confirmed departure');
SELECT set_config('wumi.task',pg_temp.transfer('requested')->>'id',true);
SELECT throws_ok($$SELECT pg_temp.transfer('departed',current_setting('wumi.task')::uuid,1)$$,
  'P0001','transfer_invalid_transition','Transfer cannot skip acceptance');
SELECT throws_ok($$SELECT pg_temp.transfer('accepted',current_setting('wumi.task')::uuid,1,'Receiving hospital')$$,
  'P0001','transfer_acceptance_required','Receiving clinician required');
SELECT throws_ok($$SELECT pg_temp.transfer('no_service_available',current_setting('wumi.task')::uuid,1)$$,
  'P0001','transfer_fallback_required','No accepting service needs a fallback protocol');
SELECT is(pg_temp.transfer('no_service_available',current_setting('wumi.task')::uuid,1,fallback=>'Continue monitored care')->>'version','2','Fallback protocol can be recorded');
SELECT is(pg_temp.board()#>>'{cases,0,escalations,0,fallback}','Continue monitored care','Fallback is visible to scoped clinicians');
SELECT set_config('wumi.task2',pg_temp.transfer('requested')->>'id',true);
SELECT is(pg_temp.transfer('accepted',current_setting('wumi.task2')::uuid,1,'Receiving hospital','Receiving clinician')->>'version','2','Accepting service and clinician recorded');
SELECT is(pg_temp.transfer('departed',current_setting('wumi.task2')::uuid,2)->>'version','3','Departure follows acceptance');
SELECT is(pg_temp.disposition('transferred_external',2)->>'version','3','Emergency transfer allowed while identity resolution is pending');
SELECT throws_ok(format('SELECT public.api_ed_reconcile_emergency_identity(%L,%L,%L,3,gen_random_uuid())',
  :'a',current_setting('wumi.case'),:'visit_b'),'P0001','not_authorized','Emergency identification cannot cross hospital walls');
SELECT set_config('wumi.reconcile',gen_random_uuid()::text,true);
SELECT is(public.api_ed_reconcile_emergency_identity(:'a',current_setting('wumi.case')::uuid,:'visit',3,current_setting('wumi.reconcile')::uuid)->>'version',
  '4','Transferred provisional record can be reconciled to a real ED encounter');
SELECT is(public.api_ed_reconcile_emergency_identity(:'a',current_setting('wumi.case')::uuid,:'visit',3,current_setting('wumi.reconcile')::uuid)->>'version',
  '4','Identity match replays even after the version advances');
SELECT is(pg_temp.board()#>>'{cases,0,identity_status}','reconciled','ED board shows the reconciliation state');
SELECT is(pg_temp.board()#>>'{cases,0,alias}',NULL,'Reconciled alias is not disclosed on the board');
SELECT throws_ok($$SELECT pg_temp.register(3,NULL,current_setting('wumi.visit')::uuid)$$,'P0001','ed_encounter_already_registered','Canonical ED encounter cannot be registered twice');
SELECT set_config('wumi.claim_request',gen_random_uuid()::text,true);
SELECT set_config('wumi.claim',pg_temp.claim(:'episode',current_setting('wumi.case')::uuid,'Payer-A',current_setting('wumi.claim_request')::uuid)->>'id',true);
SELECT is(pg_temp.claim(:'episode',current_setting('wumi.case')::uuid,'Payer-A',current_setting('wumi.claim_request')::uuid)->>'id',
  current_setting('wumi.claim'),'Reconciled identity may enter a replay-safe local payer check');
SELECT throws_ok($$SELECT pg_temp.claim(current_setting('wumi.episode')::uuid,current_setting('wumi.case')::uuid,'payer-a')$$,
  'P0001','hospital_claim_already_recorded','Case-normalized payer cannot get a second claim record for the episode');
SELECT throws_ok($$SELECT pg_temp.claim(current_setting('wumi.episode')::uuid,current_setting('wumi.case')::uuid,'Payer-B',current_setting('wumi.claim_request')::uuid)$$,
  'P0001','idempotency_conflict','Same claim request with a different payer is rejected');
SELECT throws_ok($$SELECT * FROM authz.ed_triage_episodes$$,'42501',NULL,'ED tables are inaccessible to authenticated direct readers');
RESET ROLE;
SELECT is((SELECT count(*) FROM authz.audit_log WHERE row_pk=current_setting('wumi.case')::uuid AND new_data->>'event'='urgent_triage_escalated'),
  1::bigint,'ESI 2 makes one durable urgent audit event on replay');
SELECT is((SELECT count(*) FROM public.notifications WHERE kind='ed_urgent_triage' AND resource_id=current_setting('wumi.case')::uuid),
  1::bigint,'Urgent notice is durable and limited to authorized facility staff');
SELECT ok(NOT EXISTS (SELECT 1 FROM authz.audit_log WHERE row_pk=current_setting('wumi.case')::uuid AND new_data::text LIKE '%Synthetic complaint%'),
  'ED audit does not contain the chief complaint');
SELECT is((SELECT patient_id FROM authz.ed_triage_episodes WHERE id=current_setting('wumi.case')::uuid),:'pid'::uuid,
  'Reconciliation persists the verified patient relationship');
SELECT pg_temp.provider('doctor@wumihealth.dev');
SET LOCAL ROLE authenticated;
SELECT set_config('wumi.esi1_case',pg_temp.register(3,'Synthetic reassessment')->>'id',true);
SELECT is(public.api_ed_register_and_triage(:'a',gen_random_uuid(),NULL,NULL,1,'Synthetic reassessment','{}',
  current_setting('wumi.esi1_case')::uuid,1)->>'version','2','Reassessment can escalate ESI 3 to ESI 1');
RESET ROLE;
SELECT is((SELECT count(*) FROM authz.audit_log WHERE row_pk=current_setting('wumi.esi1_case')::uuid
  AND new_data->>'event'='urgent_triage_escalated'),1::bigint,'ESI 1 escalation produces an urgent event');
SELECT is((SELECT count(*) FROM public.notifications WHERE kind='ed_urgent_triage'
  AND resource_id=current_setting('wumi.esi1_case')::uuid),1::bigint,'ESI 1 reassessment issues an urgent notification');
SELECT ok(NOT has_function_privilege('anon','public.api_get_ed_triage_board(uuid)','EXECUTE'),'Anonymous execution is denied');
SELECT * FROM finish();
ROLLBACK;
