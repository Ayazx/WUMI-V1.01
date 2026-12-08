-- Full synthetic dental fitting scenario over the normal RPCs.
-- Run after the medical and dental demo seeds in a fresh local database.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
-- These fixtures book far-future slots and check them in. FB-D48 (migration 340) allows arrival only on the
-- appointment's own local date; stub that one helper for this transaction (rolled back with it).
CREATE OR REPLACE FUNCTION authz.appointment_is_today(p_appt public.appointments)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$ SELECT true $$;
SET LOCAL search_path = public, extensions;
SELECT no_plan();

SELECT set_config('fitting.org','d2500000-0000-0000-0000-000000000000',true);
SELECT set_config('fitting.patient','d2500000-0000-0000-0000-000000000101',true);
SELECT set_config('fitting.visit','d2500000-0000-0000-0000-000000000121',true);
SELECT set_config('fitting.original','d2500000-0000-0000-0000-000000000111',true);
SELECT set_config('fitting.case',(SELECT id::text FROM public.dental_lab_cases
  WHERE organization_id = current_setting('fitting.org')::uuid AND reference = 'DEMO-CROWN-016'),true);
SELECT set_config('fitting.stage',(SELECT stage_id::text FROM public.dental_lab_cases
  WHERE id = current_setting('fitting.case')::uuid),true);
SELECT set_config('fitting.plan',(SELECT plan_id::text FROM public.dental_stages
  WHERE id = current_setting('fitting.stage')::uuid),true);
SELECT set_config('fitting.new_start',(SELECT (start_time + interval '2 hours')::text FROM public.appointments
  WHERE id = current_setting('fitting.original')::uuid),true);
SELECT set_config('fitting.new_end',(SELECT (end_time + interval '2 hours')::text FROM public.appointments
  WHERE id = current_setting('fitting.original')::uuid),true);
SELECT set_config('fitting.delayed',(SELECT (start_time AT TIME ZONE timezone + interval '3 hours')::text
  FROM public.appointments WHERE id = current_setting('fitting.original')::uuid),true);
SELECT set_config('fitting.cement',(SELECT id::text FROM public.dental_stock_lots
  WHERE organization_id = current_setting('fitting.org')::uuid AND batch = 'CEMENT-DEMO-1'),true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000004","role":"authenticated","aal":"aal1"}',true);
SELECT throws_ok($$SELECT api_acknowledge_dental_estimate(current_setting('fitting.org')::uuid,
  current_setting('fitting.stage')::uuid,11000,'PKR')$$,'P0001','dental_estimate_changed',
  'Patient cannot acknowledge a different amount from the stage quote');
SELECT set_config('fitting.estimate_ack',api_acknowledge_dental_estimate(current_setting('fitting.org')::uuid,
  current_setting('fitting.stage')::uuid,12000,'PKR')->>'acknowledged_at',true);
SELECT is(api_acknowledge_dental_estimate(current_setting('fitting.org')::uuid,current_setting('fitting.stage')::uuid,
  12000,'PKR')->>'acknowledged_at',current_setting('fitting.estimate_ack'),'Exact estimate acknowledgement replay is safe');
SELECT ok(jsonb_path_exists(api_list_my_dental_stages(),'$.stages[*] ? (@.service_label == "Crown fitting"
  && @.estimate_acknowledged_at != null && @.decision == "pending")'),
  'Acknowledging the price leaves the clinical approval pending');
SELECT is(api_decide_dental_stage(current_setting('fitting.org')::uuid,current_setting('fitting.stage')::uuid,'approved')
  ->>'decision','approved','Patient independently accepts the fitting stage');
SELECT ok(NOT jsonb_path_exists(api_list_my_dental_stages(),'$.stages[*].lab_cases'),
  'Patient stage projection leaves internal lab logistics out');

SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
SELECT ok(jsonb_path_exists(api_get_dental_plans(current_setting('fitting.org')::uuid,current_setting('fitting.visit')::uuid),
  '$.stages[*].lab_cases[*] ? (@.reference == "DEMO-CROWN-016" && @.status == "dispatched")'),
  'Dentist sees the existing linked lab case in the plan');
SELECT throws_ok($$SELECT api_complete_dental_stage(current_setting('fitting.org')::uuid,current_setting('fitting.stage')::uuid)$$,
  'P0001','dental_lab_acceptance_required','Patient approval alone cannot sign a fitting with outstanding lab work');
SELECT throws_ok($$SELECT api_accept_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.visit')::uuid,
  current_setting('fitting.case')::uuid,2)$$,'P0001','dental_case_not_received','Dentist cannot accept before receipt');
SELECT throws_ok($$SELECT api_link_dental_plan_stage(current_setting('fitting.org')::uuid,current_setting('fitting.visit')::uuid,
  current_setting('fitting.stage')::uuid,current_setting('fitting.plan')::uuid,NULL)$$,
  'P0001','dental_case_fitting_mismatch','Existing lab custody prevents silently unlinking the fitting');

SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}',true);
SELECT throws_ok($$SELECT api_acknowledge_dental_estimate(current_setting('fitting.org')::uuid,current_setting('fitting.stage')::uuid,
  12000,'PKR')$$,'P0001','not_authorized','Reception cannot acknowledge the estimate on the patient’s behalf');
SELECT is(api_update_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.case')::uuid,2,'dispatched',
  current_setting('fitting.delayed')::timestamp)->>'version','3','Reception records a delay without changing custody status');
SELECT set_config('fitting.moved',api_reschedule_appointment(current_setting('fitting.original')::uuid,
  current_setting('fitting.new_start')::timestamptz,current_setting('fitting.new_end')::timestamptz)->>'id',true);
SELECT isnt(current_setting('fitting.moved'),current_setting('fitting.original'),'Appointment reschedule creates a replacement');
SELECT is(api_list_dental_lab_cases(current_setting('fitting.org')::uuid)#>>'{cases,0,fitting_id}',
  current_setting('fitting.moved'),'Existing lab case follows the replacement appointment');
SELECT is(api_reassign_dental_chair(current_setting('fitting.org')::uuid,current_setting('fitting.moved')::uuid,1,
  'd2500000-0000-0000-0000-000000000023')->>'version','2','Reception changes the chair on the same appointment');
SELECT is(api_reassign_dental_chair(current_setting('fitting.org')::uuid,current_setting('fitting.moved')::uuid,1,
  'd2500000-0000-0000-0000-000000000023')->>'version','2','Same chair change can be retried without rewriting');
SELECT throws_ok($$SELECT api_reassign_dental_chair(current_setting('fitting.org')::uuid,current_setting('fitting.moved')::uuid,
  1,'d2500000-0000-0000-0000-000000000021')$$,'P0001','stale_dental_chair','Older chair revision cannot overwrite the change');
SELECT is(api_list_dental_lab_cases(current_setting('fitting.org')::uuid)#>>'{cases,0,chair_name}',
  'Operatory 2','Existing lab work remains attached to the reassigned fitting');
SELECT is((api_list_dental_lab_cases(current_setting('fitting.org')::uuid)#>>'{cases,0,fitting_at}')::timestamptz,
  current_setting('fitting.new_start')::timestamptz,'Changing the chair leaves the replacement appointment time intact');
SELECT throws_ok($$SELECT api_accept_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.visit')::uuid,
  current_setting('fitting.case')::uuid,3)$$,'P0001','not_authorized','Reception cannot perform clinical acceptance');
SELECT is(api_update_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.case')::uuid,3,'received')
  ->>'version','4','Reception records the first delivery');

SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
SELECT throws_ok($$SELECT api_complete_dental_stage(current_setting('fitting.org')::uuid,current_setting('fitting.stage')::uuid)$$,
  'P0001','dental_lab_acceptance_required','Receipt alone cannot sign a fitting');
SELECT is(api_accept_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.visit')::uuid,
  current_setting('fitting.case')::uuid,4)->>'version','5','Treating dentist accepts received lab work');
SELECT is(api_accept_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.visit')::uuid,
  current_setting('fitting.case')::uuid,4)->>'version','5','An acceptance request can be retried before changes');

SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}',true);
SELECT is(api_update_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.case')::uuid,5,'remake',
  current_setting('fitting.delayed')::timestamp + interval '1 hour')->>'version','6','Remake reopens clinical acceptance');
SELECT is(api_list_dental_lab_cases(current_setting('fitting.org')::uuid)#>>'{cases,0,accepted_at}',NULL::text,
  'The previous acceptance does not transfer to the remade item');
SELECT api_update_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.case')::uuid,6,'dispatched');
SELECT api_update_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.case')::uuid,7,'received');
SELECT is(api_transition_reception_appointment(current_setting('fitting.org')::uuid,current_setting('fitting.moved')::uuid,
  current_setting('fitting.patient')::uuid,'arrive',true)->>'arrived','true','Reception verifies and checks in the second visit');

SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
SELECT set_config('fitting.completion_visit',api_open_arrived_consultation(current_setting('fitting.org')::uuid,
  current_setting('fitting.moved')::uuid,current_setting('fitting.patient')::uuid)->>'encounter_id',true);
SELECT isnt(current_setting('fitting.completion_visit'),current_setting('fitting.visit'),
  'Dentist opens the actual fitting consultation separately from preparation');
SELECT throws_ok($$SELECT api_complete_dental_stage(current_setting('fitting.org')::uuid,current_setting('fitting.stage')::uuid,
  current_setting('fitting.completion_visit')::uuid)$$,
  'P0001','dental_lab_acceptance_required','Second receipt still requires a fresh acceptance');
SELECT is(api_accept_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.completion_visit')::uuid,
  current_setting('fitting.case')::uuid,8)->>'version','9','Dentist accepts the received remake');
SELECT throws_ok($$SELECT api_complete_dental_stage(current_setting('fitting.org')::uuid,current_setting('fitting.stage')::uuid)$$,
  'P0001','dental_fitting_encounter_required','The preparing encounter cannot sign the later fitting');
SELECT is(api_complete_dental_stage(current_setting('fitting.org')::uuid,current_setting('fitting.stage')::uuid,
  current_setting('fitting.completion_visit')::uuid)
  ->>'ok','true','Approved treatment can be signed after clinician acceptance');
SELECT is(api_close_dental_recall(current_setting('fitting.org')::uuid,current_setting('fitting.stage')::uuid)
  ->>'ok','true','The fitting clinician can close the completed stage recall');

SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}',true);
SELECT throws_ok($$SELECT api_update_dental_lab_case(current_setting('fitting.org')::uuid,current_setting('fitting.case')::uuid,
  9,'remake',current_setting('fitting.delayed')::timestamp + interval '2 hours')$$,
  'P0001','stage_completed','Completed treatment preserves its linked custody record');

SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}',true);
SELECT set_config('fitting.invoice',api_bill_dental_stage(current_setting('fitting.org')::uuid,current_setting('fitting.stage')::uuid)
  ->>'invoice_id',true);
SELECT is(api_get_invoice(current_setting('fitting.invoice')::uuid)->>'total','12000.00','Checkout bills the agreed fitting stage amount');
SELECT api_issue_invoice(current_setting('fitting.invoice')::uuid);
SELECT api_record_payment(current_setting('fitting.invoice')::uuid,3000,'cash',NULL,gen_random_uuid()::text);
SELECT is((SELECT sum(amount) FROM public.payments WHERE invoice_id = current_setting('fitting.invoice')::uuid),
  3000::numeric,'Partial fitting payment leaves a separately reconcilable balance');
SELECT is(api_use_dental_stock(current_setting('fitting.org')::uuid,current_setting('fitting.cement')::uuid,1,
  'procedure',gen_random_uuid())->>'ok','true','The synthetic facility records a separate cement consumption event');
RESET ROLE;
SELECT is((SELECT appointment_id::text FROM public.encounters
  WHERE id = current_setting('fitting.completion_visit')::uuid),current_setting('fitting.moved'),
  'The signed fitting is attributed to the canonical rescheduled appointment');
SELECT is((SELECT remaining FROM public.dental_stock_lots WHERE id = current_setting('fitting.cement')::uuid),
  3,'Cement stock is decremented once');
SELECT * FROM finish();
ROLLBACK;
