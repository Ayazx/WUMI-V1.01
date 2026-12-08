BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(69);

\set a 25100000-0000-0000-0000-000000000002
\set b 25100000-0000-0000-0000-000000000003
\set bed 25100000-0000-0000-0000-000000000004
\set pid e0000000-0000-0000-0000-0000000000d1
\set other c9000000-0000-0000-0000-000000000001
\set visit 25100000-0000-0000-0000-000000000005
\set rx 25100000-0000-0000-0000-000000000006
\set bad_rx 25100000-0000-0000-0000-000000000007
\set report 25100000-0000-0000-0000-000000000008
\set alert 25100000-0000-0000-0000-000000000009
\set pre_rx 25100000-0000-0000-0000-000000000010
SELECT id AS doctor FROM auth.users WHERE email='doctor@wumihealth.dev' \gset
SELECT id AS nurse_a FROM auth.users WHERE email='nurse@wumihealth.dev' \gset
SELECT id AS nurse_b FROM auth.users WHERE email='dental.reception@wumihealth.dev' \gset

INSERT INTO public.organizations(id,name,legal_registration_no,verification_status)
VALUES ('25100000-0000-0000-0000-000000000001','Synthetic MAR operator','SYNTHETIC-251','verified');
INSERT INTO public.facilities(id,name,type,organization_id)
VALUES (:'a','Synthetic MAR A','hospital','25100000-0000-0000-0000-000000000001'),
       (:'b','Synthetic MAR B','hospital','25100000-0000-0000-0000-000000000001');
INSERT INTO public.facility_memberships(user_id,facility_id,role) VALUES
  (:'doctor',:'a','doctor'),(:'nurse_a',:'a','nurse'),(:'nurse_b',:'a','nurse');
INSERT INTO authz.user_permission_overrides(user_id,permission,effect,facility_id) VALUES
  (:'doctor','inpatient.operate','grant',:'a'),(:'doctor','inpatient.mar.administer','grant',:'a'),
  (:'nurse_a','inpatient.mar.administer','grant',:'a'),(:'nurse_a','inpatient.handover.sign','grant',:'a'),
  (:'nurse_b','inpatient.handover.sign','grant',:'a');
INSERT INTO authz.inpatient_beds(id,facility_id,ward,label) VALUES (:'bed',:'a','Medicine','A01');
INSERT INTO public.encounters(id,patient_id,organization_id,status,class_code,period_start,recorded_by)
VALUES (:'visit',:'pid',:'a','in-progress','AMB',now()-interval '1 day',:'doctor');
INSERT INTO public.medication_requests(id,patient_id,organization_id,encounter_id,status,intent,
  medication_code_display,dose_quantity,dose_unit,route,authored_on)
VALUES (:'pre_rx',:'pid',:'a',:'visit','active','order','Synthetic pre-admission medication',5,'mg','oral',now()-interval '1 day');

CREATE FUNCTION pg_temp.actor(uid uuid) RETURNS text LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims',jsonb_build_object('sub',uid)::text,true)
$$;
CREATE FUNCTION pg_temp.facility() RETURNS uuid LANGUAGE sql AS $$
  SELECT current_setting('wumi.hospital')::uuid
$$;
CREATE FUNCTION pg_temp.stay() RETURNS uuid LANGUAGE sql AS $$
  SELECT current_setting('wumi.stay')::uuid
$$;
CREATE FUNCTION pg_temp.mars() RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_list_stay_mar(pg_temp.facility(),pg_temp.stay())
$$;
CREATE FUNCTION pg_temp.ready() RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_verify_discharge_readiness(pg_temp.facility(),pg_temp.stay())
$$;
CREATE FUNCTION pg_temp.schedule(v_order uuid, due timestamptz, request uuid DEFAULT gen_random_uuid())
RETURNS jsonb LANGUAGE sql AS $$
 SELECT public.api_schedule_inpatient_mar_slot(pg_temp.facility(),pg_temp.stay(),v_order,due,request)
$$;
CREATE FUNCTION pg_temp.outcome(status text DEFAULT 'administered',patient boolean DEFAULT true,
  product boolean DEFAULT true,dose_check boolean DEFAULT true,route_check boolean DEFAULT true,time_check boolean DEFAULT true,
  dose numeric DEFAULT 5,units text DEFAULT 'mg',route text DEFAULT 'oral',reason text DEFAULT NULL,
  slot uuid DEFAULT current_setting('wumi.slot')::uuid,request uuid DEFAULT gen_random_uuid(),amend uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_record_mar_administration(pg_temp.facility(),pg_temp.stay(),slot,request,status,
    patient,product,dose_check,route_check,time_check,dose,units,route,reason,amend)
$$;
CREATE FUNCTION pg_temp.send(nurse uuid, sbar jsonb DEFAULT '{"situation":"Synthetic situation","background":"Synthetic background",
    "assessment":"Synthetic assessment","recommendation":"Synthetic recommendation","open_actions":"Review synthetic follow-up"}',
  request uuid DEFAULT gen_random_uuid(), supersedes uuid DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_create_shift_handover(pg_temp.facility(),pg_temp.stay(),nurse,'Evening nursing handover',sbar,request,supersedes)
$$;
CREATE FUNCTION pg_temp.ack(status text,reason text DEFAULT NULL,hand uuid DEFAULT current_setting('wumi.handover')::uuid,
  request uuid DEFAULT gen_random_uuid()) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_acknowledge_shift_handover(pg_temp.facility(),pg_temp.stay(),hand,status,reason,request)
$$;
CREATE FUNCTION pg_temp.medrec(complete boolean DEFAULT true, reviewed boolean DEFAULT true,request uuid DEFAULT gen_random_uuid())
RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_record_discharge_med_reconciliation(pg_temp.facility(),pg_temp.stay(),
    CASE WHEN complete THEN jsonb_build_object(
      current_setting('wumi.rx'),jsonb_build_object('action','new','rationale','Synthetic new inpatient order'),
      current_setting('wumi.pre_rx'),jsonb_build_object('action','continue','rationale','Synthetic verified home drug'))
    ELSE '{}'::jsonb END,reviewed,request)
$$;
SELECT set_config('wumi.hospital',:'a',true);
SELECT set_config('wumi.rx',:'rx',true);
SELECT set_config('wumi.pre_rx',:'pre_rx',true);
SELECT set_config('wumi.due',date_trunc('minute',now()-interval '10 minutes')::text,true);
SELECT pg_temp.actor(:'doctor');
SET LOCAL ROLE authenticated;
SELECT set_config('wumi.stay',public.api_apply_inpatient_transition(:'a','admit',gen_random_uuid(),
  :'visit',NULL,:'bed',NULL,true)->>'id',true);
SELECT set_config('wumi.inpatient',public.api_get_inpatient_board(:'a')#>>'{beds,0,stay,encounter_id}',true);
RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
UPDATE authz.inpatient_stays SET admitted_at=now()-interval '1 hour' WHERE id=pg_temp.stay();
INSERT INTO public.medication_requests(id,patient_id,organization_id,encounter_id,status,intent,
  medication_code_display,dose_quantity,dose_unit,route)
VALUES (:'rx',:'pid',:'a',current_setting('wumi.inpatient')::uuid,'active','order','Synthetic inpatient medication',5,'mg','oral'),
  (:'bad_rx',:'other',:'a',current_setting('wumi.inpatient')::uuid,'active','order','Synthetic wrong patient medication',5,'mg','oral');

SELECT pg_temp.actor(:'doctor');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format('SELECT public.api_list_stay_mar(%L,pg_temp.stay())',:'b'),'P0001','not_authorized','MAR cannot be read across hospitals');
SELECT throws_ok(format('SELECT pg_temp.schedule(%L,current_setting(%L)::timestamptz)',:'bad_rx','wumi.due'),
  'P0001','mar_order_mismatch','Reject an order for another patient even with the same encounter');
SELECT throws_ok(format('SELECT pg_temp.schedule(%L,current_setting(%L)::timestamptz)',:'pre_rx','wumi.due'),
  'P0001','mar_order_mismatch','Pre-admission order cannot be given as an inpatient order');
SELECT throws_ok($$SELECT pg_temp.schedule(current_setting('wumi.rx')::uuid,now()-interval '2 hours')$$,
  'P0001','mar_schedule_outside_stay','Cannot schedule before admission');
SELECT set_config('wumi.schedule_request',gen_random_uuid()::text,true);
SELECT set_config('wumi.slot',pg_temp.schedule(:'rx',current_setting('wumi.due')::timestamptz,current_setting('wumi.schedule_request')::uuid)->>'id',true);
SELECT is(pg_temp.schedule(:'rx',current_setting('wumi.due')::timestamptz,current_setting('wumi.schedule_request')::uuid)->>'id',
  current_setting('wumi.slot'),'Schedule retry returns the same dose slot');
SELECT throws_ok($$SELECT pg_temp.schedule(current_setting('wumi.rx')::uuid,current_setting('wumi.due')::timestamptz)$$,
  'P0001','mar_slot_already_exists','Distinct request cannot double schedule a dose');
SELECT is(pg_temp.mars()#>>'{slots,0,product}','Synthetic inpatient medication','Schedule displays canonical product');
SELECT is(pg_temp.ready()->>'undocumented_due_doses','true','Unrecorded due doses block discharge');
SELECT is(pg_temp.ready()->>'unsigned_discharge_note','true','Unsigned discharge note remains visible');
SELECT is(pg_temp.ready()->>'missing_med_reconciliation','true','Medication reconciliation is required');
SELECT throws_ok($$SELECT pg_temp.medrec(false)$$,'P0001','reconciliation_complete_decisions_required','Cannot omit known pre-admission or inpatient medication orders');
SELECT throws_ok($$SELECT pg_temp.medrec(true,false)$$,'P0001','reconciliation_review_required','Prescriber must confirm medication history review');
SELECT set_config('wumi.future_slot',pg_temp.schedule(:'rx',date_trunc('minute',now()+interval '1 hour'))->>'id',true);
SELECT throws_ok($$SELECT pg_temp.outcome(slot=>current_setting('wumi.future_slot')::uuid)$$,'P0001','mar_dose_not_due','Cannot give a future slot early');
SELECT throws_ok($$SELECT pg_temp.send(auth.uid())$$,'P0001','not_authorized','Doctor administration permission confers no nursing sign-off rights');

RESET ROLE;
SELECT pg_temp.actor(:'nurse_a');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT pg_temp.schedule(current_setting('wumi.rx')::uuid,date_trunc('minute',now()))$$,
  'P0001','not_authorized','A MAR-authorized nurse cannot create dose schedules');
SELECT throws_ok($$SELECT pg_temp.outcome(patient=>false)$$,'P0001','mar_five_rights_required','Right patient attestation required');
SELECT throws_ok($$SELECT pg_temp.outcome(product=>false)$$,'P0001','mar_five_rights_required','Right medication attestation required');
SELECT throws_ok($$SELECT pg_temp.outcome(dose_check=>false)$$,'P0001','mar_five_rights_required','Right dose attestation required');
SELECT throws_ok($$SELECT pg_temp.outcome(route_check=>false)$$,'P0001','mar_five_rights_required','Right route attestation required');
SELECT throws_ok($$SELECT pg_temp.outcome(time_check=>false)$$,'P0001','mar_five_rights_required','Right time attestation required');
SELECT throws_ok($$SELECT pg_temp.outcome(slot=>gen_random_uuid())$$,'P0001','mar_order_mismatch','Arbitrary dose slot cannot be entered');
SELECT throws_ok($$SELECT pg_temp.outcome(dose=>6)$$,'P0001','mar_dose_route_mismatch','Actual given dose must equal the structured order');
SELECT throws_ok($$SELECT pg_temp.outcome(units=>'g')$$,'P0001','mar_dose_route_mismatch','Actual dose unit must match');
SELECT throws_ok($$SELECT pg_temp.outcome(route=>'intravenous')$$,'P0001','mar_dose_route_mismatch','Actual route must match');
SELECT throws_ok($$SELECT pg_temp.outcome('omitted',dose=>NULL,units=>NULL,route=>NULL)$$,
  'P0001','mar_reason_required','Omitted dose requires an explanation');
SELECT throws_ok($$SELECT pg_temp.outcome('refused')$$,'P0001','mar_reason_required','Refused dose requires an explanation');
SELECT throws_ok($$SELECT pg_temp.send(auth.uid())$$,'P0001','handover_distinct_nurses_required','An outgoing nurse cannot assign to themselves');
SELECT throws_ok(format('SELECT pg_temp.send(%L)',:'doctor'),'P0001','handover_recipient_unavailable','A physician cannot be the receiving nurse');
SELECT throws_ok(format('SELECT pg_temp.send(%L,%L)',:'nurse_b','{"situation":"Incomplete"}'),'P0001','invalid_sbar','Incomplete SBAR cannot be signed');

RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
INSERT INTO public.medication_safety_holds(medication_request_id,patient_id,organization_id,findings,result_digest,placed_by)
  VALUES (:'rx',:'pid',:'a','[{"severity":"major"}]','synthetic',:'doctor');
SELECT pg_temp.actor(:'nurse_a');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT pg_temp.outcome()$$,'P0001','mar_safety_hold','Major safety hold blocks administration');
SELECT set_config('wumi.outcome_request',gen_random_uuid()::text,true);
SELECT set_config('wumi.outcome',pg_temp.outcome('held',dose=>NULL,units=>NULL,route=>NULL,reason=>'Synthetic hold reason',
  request=>current_setting('wumi.outcome_request')::uuid)->>'id',true);
SELECT is(pg_temp.outcome('held',dose=>NULL,units=>NULL,route=>NULL,reason=>'Synthetic hold reason',
  request=>current_setting('wumi.outcome_request')::uuid)->>'id',current_setting('wumi.outcome'),'MAR retry returns original outcome');
SELECT throws_ok($$SELECT pg_temp.outcome('held',dose=>NULL,units=>NULL,route=>NULL,reason=>'Changed reason',
  request=>current_setting('wumi.outcome_request')::uuid)$$,'P0001','idempotency_conflict','MAR replay rejects altered rationale');
SELECT throws_ok($$SELECT pg_temp.outcome()$$,'P0001','mar_duplicate_administration','A second outcome cannot bypass amendment');
SELECT throws_ok($$SELECT pg_temp.outcome('held',dose=>NULL,units=>NULL,route=>NULL,reason=>'Another reason',
  amend=>current_setting('wumi.outcome')::uuid)$$,'P0001','mar_override_not_authorized','Original staff cannot authorize a duplicate outcome');
SELECT set_config('wumi.hand_request',gen_random_uuid()::text,true);
SELECT set_config('wumi.handover',pg_temp.send(:'nurse_b',request=>current_setting('wumi.hand_request')::uuid)->>'id',true);
SELECT is(pg_temp.send(:'nurse_b',request=>current_setting('wumi.hand_request')::uuid)->>'id',
  current_setting('wumi.handover'),'Handover send retry returns original signature');
SELECT throws_ok($$SELECT pg_temp.ack('acknowledged')$$,'P0001','not_authorized','Sending nurse cannot acknowledge');

SELECT pg_temp.actor(:'nurse_b');
SELECT throws_ok($$SELECT pg_temp.mars()$$,'P0001','not_authorized','Handover-only nurse receives no MAR access');
SELECT is(public.api_list_shift_handovers(:'a',pg_temp.stay())#>>'{handovers,0,sbar,situation}',
  'Synthetic situation','Receiving nurse can open the signed SBAR');
SELECT is(public.api_list_shift_handovers(:'a',pg_temp.stay())#>>'{handovers,0,incoming_id}',
  :'nurse_b'::text,'Handover feed names the receiving nurse so a correction can keep them');
SELECT throws_ok($$SELECT pg_temp.ack('disputed')$$,'P0001','invalid_argument','Disputes need a reason');
SELECT is(pg_temp.ack('disputed','Synthetic correction requested')->>'status','disputed','Receiving nurse can dispute');
SELECT throws_ok($$SELECT pg_temp.ack('acknowledged')$$,'P0001','conflict','A disputed record cannot be overwritten as acknowledged');

SELECT pg_temp.actor(:'doctor');
SELECT is(pg_temp.ready()->>'unacknowledged_handover','true','Unresolved disputed SBAR blocks discharge');
SELECT is(pg_temp.mars()#>>'{slots,0,outcomes,0,reason}','Synthetic hold reason','Authorized MAR feed decrypts the hold rationale');
RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
UPDATE public.medication_safety_holds SET status='released',resolved_at=now() WHERE medication_request_id=:'rx';
SELECT pg_temp.actor(:'doctor');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT pg_temp.outcome(amend=>current_setting('wumi.outcome')::uuid)$$,
  'P0001','mar_reason_required','A prescriber change after a hold needs a reason');
SELECT set_config('wumi.administered',pg_temp.outcome(reason=>'Synthetic authorization after hold released',
  amend=>current_setting('wumi.outcome')::uuid)->>'id',true);
SELECT is(pg_temp.mars()#>>'{slots,0,outcomes,0,outcome}','administered','A separate authorized prescriber can record administration after the hold clears');
SELECT is(jsonb_array_length(pg_temp.mars()#>'{slots,0,outcomes}'),2,'The original held record remains in the MAR');
SELECT throws_ok($$SELECT pg_temp.outcome(reason=>'Repeat',amend=>current_setting('wumi.administered')::uuid)$$,
  'P0001','mar_override_not_authorized','No repeat administration against an already-administered slot');
SELECT is(pg_temp.ready()->>'undocumented_due_doses','false','Recorded MAR outcome satisfies due-dose check');
SELECT lives_ok($$SELECT public.api_cancel_inpatient_mar_slot(pg_temp.facility(),pg_temp.stay(),current_setting('wumi.future_slot')::uuid,gen_random_uuid())$$,
  'Prescriber can cancel an unrecorded future dose');

SELECT pg_temp.actor(:'nurse_a');
SELECT set_config('wumi.corrected',pg_temp.send(:'nurse_b',supersedes=>current_setting('wumi.handover')::uuid)->>'id',true);
SELECT pg_temp.actor(:'nurse_b');
SELECT set_config('wumi.ack_request',gen_random_uuid()::text,true);
SELECT is(pg_temp.ack('acknowledged',hand=>current_setting('wumi.corrected')::uuid,request=>current_setting('wumi.ack_request')::uuid)->>'status',
  'acknowledged','Incoming nurse can sign the corrected handover');
SELECT is(pg_temp.ack('acknowledged',hand=>current_setting('wumi.corrected')::uuid,request=>current_setting('wumi.ack_request')::uuid)->>'status',
  'acknowledged','Acknowledgement retries are idempotent');

RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
INSERT INTO public.diagnostic_reports(id,patient_id,organization_id,status) VALUES (:'report',:'pid',:'a','final');
INSERT INTO public.lab_critical_alerts(id,diagnostic_report_id,patient_id,organization_id,ack_due_at)
  VALUES (:'alert',:'report',:'pid',:'a',now()+interval '1 hour');
SELECT pg_temp.actor(:'doctor');
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.ready()->>'unacknowledged_handover','false','Acknowledged correction resolves the old disputed handover');
SELECT is(pg_temp.ready()->>'unresolved_critical_labs','true','Open critical result appears in discharge readiness');
SELECT throws_ok($$SELECT pg_temp.medrec()$$,'P0001','discharge_critical_labs_unresolved','Critical lab blocks medication reconciliation sign-off');
RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
UPDATE public.lab_critical_alerts SET status='acknowledged',acknowledged_at=now(),acknowledged_by=:'doctor',
  ack_action_cipher=authz.encrypt_phi('Synthetic reviewed alert') WHERE id=:'alert';
SELECT pg_temp.actor(:'doctor');
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.ready()->>'unresolved_critical_labs','true','Acknowledgement without clinical follow-up still blocks discharge');
RESET ROLE;
INSERT INTO authz.critical_result_follow_ups(alert_id,recorded_by,action_cipher)
VALUES (:'alert',:'doctor',authz.encrypt_phi_bound('Synthetic follow-up recorded','critical_result_follow_ups:'||:'alert'));
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.ready()->>'unresolved_critical_labs','false','Documented critical result follow-up clears the blocker');
SELECT set_config('wumi.rec_request',gen_random_uuid()::text,true);
SELECT set_config('wumi.rec',pg_temp.medrec(request=>current_setting('wumi.rec_request')::uuid)->>'id',true);
SELECT is(pg_temp.medrec(request=>current_setting('wumi.rec_request')::uuid)->>'id',current_setting('wumi.rec'),'Reconciliation sign-off replays safely');
SELECT is(pg_temp.ready()->>'missing_med_reconciliation','false','Signed current medication reconciliation clears blocker');
RESET ROLE;
SELECT set_config('request.jwt.claims','{}',true);
UPDATE public.medication_requests SET dose_quantity=10,updated_at=clock_timestamp() WHERE id=:'pre_rx';
SELECT pg_temp.actor(:'doctor');
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.ready()->>'missing_med_reconciliation','true','Medication changes invalidate prior sign-off');
SELECT public.api_save_encounter(p_patient_id=>:'pid',p_organization_id=>:'a',p_class_code=>'IMP',
  p_note=>'Synthetic provider discharge note',p_encounter_id=>current_setting('wumi.inpatient')::uuid);
SELECT public.api_finalize_encounter(current_setting('wumi.inpatient')::uuid);
SELECT throws_ok($$SELECT public.api_apply_inpatient_transition(pg_temp.facility(),'discharge',gen_random_uuid(),
  NULL,pg_temp.stay(),NULL,1,true)$$,'P0001','inpatient_discharge_requirements_pending','Original discharge API cannot bypass readiness');
SELECT lives_ok($$SELECT pg_temp.medrec()$$,'Prescriber signs an updated reconciliation after the order change');
SELECT is(pg_temp.ready()->>'ready','true','All discharge prerequisites now satisfied');
SELECT lives_ok($$SELECT public.api_apply_inpatient_transition(pg_temp.facility(),'discharge',gen_random_uuid(),
  NULL,pg_temp.stay(),NULL,1,true)$$,'Original discharge API releases the bed after safety gates pass');
SELECT is(public.api_get_inpatient_board(:'a')#>>'{beds,0,occupied}','false','Successful discharge frees the ward bed');
SELECT throws_ok($$SELECT pg_temp.outcome('held',dose=>NULL,units=>NULL,route=>NULL,reason=>'After discharge')$$,
  'P0001',NULL,'Closed chart rejects an administration write');
SELECT throws_ok($$SELECT * FROM authz.inpatient_shift_handovers$$,'42501',NULL,'Staff have no direct SBAR table access');
RESET ROLE;
SELECT ok(NOT EXISTS (SELECT 1 FROM authz.audit_log WHERE table_name IN ('inpatient_shift_handovers','inpatient_mar_administrations',
  'discharge_med_reconciliations') AND new_data::text LIKE '%Synthetic%'),'Clinical text is absent from hospital audit payloads');
SELECT ok(NOT has_function_privilege('anon','public.api_list_stay_mar(uuid,uuid)','EXECUTE'),'Anonymous execution is denied');
SELECT * FROM finish();
ROLLBACK;
