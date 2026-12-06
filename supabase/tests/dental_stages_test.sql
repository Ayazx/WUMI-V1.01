BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(41);

INSERT INTO auth.users(instance_id,id,aud,role,email)
SELECT '00000000-0000-0000-0000-000000000000',
       ('f2010000-0000-0000-0000-00000000000' || n)::uuid,
       'authenticated','authenticated','dental-erp-' || n || '@test.example'
FROM generate_series(1,5) n;

INSERT INTO public.facilities(id,name,type) VALUES
  ('f2020000-0000-0000-0000-000000000001','Dental fixture','clinic'),
  ('f2020000-0000-0000-0000-000000000002','Another clinic','clinic');

INSERT INTO public.facility_memberships(user_id,facility_id,role) VALUES
  ('f2010000-0000-0000-0000-000000000001','f2020000-0000-0000-0000-000000000001','doctor'),
  ('f2010000-0000-0000-0000-000000000002','f2020000-0000-0000-0000-000000000001','clinic_admin'),
  ('f2010000-0000-0000-0000-000000000005','f2020000-0000-0000-0000-000000000002','clinic_admin');

INSERT INTO public.practitioners(id,user_id,given_name,family_name,qualification) VALUES
  ('f2030000-0000-0000-0000-000000000001','f2010000-0000-0000-0000-000000000001','Test','Dentist','BDS');

INSERT INTO public.patients(id,user_id,app_id,given_name,family_name,birth_date) VALUES
  ('f2040000-0000-0000-0000-000000000001',NULL,authz.issue_app_id(),'Test','Child',current_date - interval '9 years'),
  ('f2040000-0000-0000-0000-000000000002','f2010000-0000-0000-0000-000000000004',
    authz.issue_app_id(),'Test','Adult',current_date - interval '30 years');

INSERT INTO public.patient_relationships(id,patient_id,proxy_user_id,relationship,can_manage_consents)
VALUES ('f2050000-0000-0000-0000-000000000001','f2040000-0000-0000-0000-000000000001',
  'f2010000-0000-0000-0000-000000000003','child',true);

INSERT INTO public.encounters(id,patient_id,organization_id,practitioner_id,status,class_code,recorded_by)
VALUES
  ('f2060000-0000-0000-0000-000000000001','f2040000-0000-0000-0000-000000000001',
    'f2020000-0000-0000-0000-000000000001','f2030000-0000-0000-0000-000000000001','in-progress','AMB',NULL),
  ('f2060000-0000-0000-0000-000000000002','f2040000-0000-0000-0000-000000000002',
    'f2020000-0000-0000-0000-000000000001',NULL,'in-progress','AMB','f2010000-0000-0000-0000-000000000001');

INSERT INTO public.service_catalog(id,organization_id,code,display,category,unit_price)
VALUES ('f2070000-0000-0000-0000-000000000001','f2020000-0000-0000-0000-000000000001',
  'DENTAL-SYNTH','Fixture procedure','procedure',1200);

SELECT ok(NOT has_table_privilege('authenticated','public.dental_stages','UPDATE')
  AND NOT has_table_privilege('authenticated','public.dental_stage_decisions','INSERT')
  AND NOT has_function_privilege('anon','public.api_list_my_dental_stages()','EXECUTE'),
  'Direct write and anonymous read grants stay closed');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000001","role":"authenticated"}',true);

SELECT throws_ok($$SELECT public.api_create_dental_stage(
'f2020000-0000-0000-0000-000000000001','f2060000-0000-0000-0000-000000000001',
'f2070000-0000-0000-0000-000000000001','54','occlusal',current_date + 10,gen_random_uuid())$$,
'P0001','dental_not_enabled','Unlicensed facility cannot start a new dental stage');
RESET ROLE;
INSERT INTO authz.dental_enabled_facilities(organization_id) VALUES ('f2020000-0000-0000-0000-000000000001');
SET LOCAL ROLE authenticated;

SELECT throws_ok($$SELECT public.api_create_dental_stage(
'f2020000-0000-0000-0000-000000000001'::uuid,'f2060000-0000-0000-0000-000000000001',
'f2070000-0000-0000-0000-000000000001','59','occlusal',current_date + 10,gen_random_uuid())$$,
'P0001','invalid_arguments','Invalid FDI primary tooth is refused');

SELECT set_config('test.dental_org','f2020000-0000-0000-0000-000000000001',true);
SELECT set_config('test.dental_visit','f2060000-0000-0000-0000-000000000001',true);
SELECT set_config('test.dental_service','f2070000-0000-0000-0000-000000000001',true);
SELECT set_config('test.dental_req',gen_random_uuid()::text,true);
SELECT set_config('test.dental_a', public.api_create_dental_stage(
  current_setting('test.dental_org')::uuid,current_setting('test.dental_visit')::uuid,
  current_setting('test.dental_service')::uuid,'54','occlusal',current_date + 10,
  current_setting('test.dental_req')::uuid)->>'stage_id',true);
SELECT is(public.api_create_dental_stage(
  current_setting('test.dental_org')::uuid,current_setting('test.dental_visit')::uuid,
  current_setting('test.dental_service')::uuid,'54','occlusal',current_date + 10,
  current_setting('test.dental_req')::uuid)->>'stage_id',current_setting('test.dental_a'),
  'Same proposal request returns the original stage');

SELECT set_config('test.dental_b', public.api_create_dental_stage(
  current_setting('test.dental_org')::uuid,current_setting('test.dental_visit')::uuid,
  current_setting('test.dental_service')::uuid,'16','distal',NULL,gen_random_uuid())->>'stage_id',true);
SELECT set_config('test.dental_c', public.api_create_dental_stage(
  current_setting('test.dental_org')::uuid,'f2060000-0000-0000-0000-000000000002',
  current_setting('test.dental_service')::uuid,'18','distal',NULL,gen_random_uuid())->>'stage_id',true);

SELECT throws_ok($$SELECT public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid,'approved')$$,
  'P0001','not_authorized','Clinician cannot authorize own proposal on behalf of guardian');
SELECT throws_ok($$SELECT public.api_complete_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid)$$,
  'P0001','approval_required','Clinician cannot complete an unapproved stage');

SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000003","role":"authenticated"}',true);
SELECT is(jsonb_array_length(public.api_list_my_dental_stages()->'stages'),0,
  'Generic proxy cannot read dental plans');
SELECT throws_ok($$SELECT public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid,'approved')$$,
  'P0001','not_authorized','Generic proxy consent-management permission does not grant treatment authority');

SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SELECT set_config('test.dental_authority', public.api_verify_dental_guardian(
  current_setting('test.dental_org')::uuid,'f2050000-0000-0000-0000-000000000001',
  current_setting('test.dental_visit')::uuid,now() + interval '1 day')->>'authority_id',true);
SELECT ok(current_setting('test.dental_authority')::uuid IS NOT NULL,'Facility records time-scoped verified authority');

SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000003","role":"authenticated"}',true);
SELECT is(jsonb_array_length(public.api_list_my_dental_stages()->'stages'),2,
  'Verified guardian sees only the two stages of the linked child');
SELECT is(public.api_list_my_dental_stages()->'stages'->0->>'patient_name','Test Child',
  'Guardian can identify which child owns the proposal');
SELECT is(public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid,'approved')->>'decision','approved','Guardian approves the first stage');
SELECT is(public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_b')::uuid,'declined')->>'decision','declined','Guardian declines the other stage');
SELECT throws_ok($$SELECT public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_b')::uuid,'approved')$$,
  'P0001','stale_dental_decision','Stale delayed approval cannot replace the current decision');
SELECT throws_ok($$SELECT public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_c')::uuid,'approved')$$,
  'P0001','not_authorized','Guardian cannot approve an unrelated adult stage');

SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_complete_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid,'f2060000-0000-0000-0000-000000000002')$$,
  'P0001','not_authorized','Completion cannot use another patient encounter');
SELECT throws_ok($$SELECT public.api_complete_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_b')::uuid)$$,
  'P0001','approval_required','Declined stage remains unsigned');
SELECT is(public.api_complete_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid)->>'stage_id',current_setting('test.dental_a'),
  'Treating dentist signs the approved stage');
SELECT is(public.api_complete_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid)->>'stage_id',current_setting('test.dental_a'),
  'Repeat signature returns the same completed stage');
SELECT throws_ok($$SELECT public.api_bill_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid)$$,
  'P0001','not_authorized','Clinical signing does not grant billing permissions');

RESET ROLE;
UPDATE public.service_catalog SET unit_price = 1500 WHERE id = current_setting('test.dental_service')::uuid;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SELECT is(jsonb_array_length(public.api_list_dental_billable_stages(current_setting('test.dental_org')::uuid)->'stages'),1,
  'Finance queue contains the signed stage only');
SELECT ok(NOT ((public.api_list_dental_billable_stages(current_setting('test.dental_org')::uuid)->'stages'->0) ? 'tooth'),
  'Finance projection omits tooth data');
SELECT throws_ok($$SELECT public.api_bill_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_b')::uuid)$$,
  'P0001','stage_not_completed','Finance cannot post declined stage');
SELECT set_config('test.dental_invoice',public.api_bill_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid)->>'invoice_id',true);
SELECT is(public.api_bill_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid)->>'invoice_id',current_setting('test.dental_invoice'),
  'Bill retry recovers the original invoice reference');

RESET ROLE;
SELECT is((SELECT total FROM public.invoices WHERE id = current_setting('test.dental_invoice')::uuid),
  1200::numeric,'Draft invoice retains authorized price after catalog change');
SELECT is((SELECT count(*) FROM public.invoice_lines WHERE invoice_id = current_setting('test.dental_invoice')::uuid),
  1::bigint,'Exactly one line was posted');
SELECT ok((SELECT recall_due = current_date + 10 AND recall_owner_id = 'f2010000-0000-0000-0000-000000000001'
  FROM public.dental_stages WHERE id = current_setting('test.dental_a')::uuid),'Signed treatment keeps named recall owner');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000003","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid,'withdrawn')$$,
  'P0001','stage_completed','Recorded approval history survives completed treatment');
SELECT set_config('test.dental_b_decision',(SELECT row->>'decision_id'
  FROM jsonb_array_elements(public.api_list_my_dental_stages()->'stages') row
  WHERE row->>'id' = current_setting('test.dental_b')),true);
SELECT is(public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_b')::uuid,'approved',current_setting('test.dental_b_decision')::bigint)->>'decision',
  'approved','Guardian can make a fresh decision against the current revision');
SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SELECT is(public.api_revoke_dental_guardian(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_authority')::uuid)->>'ok','true','Site revokes verified guardian authority');
SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_complete_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_b')::uuid)$$,
  'P0001','approval_required','Revoked authority cannot support a new treatment completion');

SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000005","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_bill_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid)$$,
  'P0001','not_authorized','Other tenant cashier cannot post the stage');

SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000004","role":"authenticated"}',true);
SELECT is(public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_c')::uuid,'approved')->>'decision','approved',
  'Patient can authorize own stage from standard recorder-owned encounter');
SELECT set_config('test.dental_c_decision',public.api_list_my_dental_stages()->'stages'->0->>'decision_id',true);
RESET ROLE;
INSERT INTO public.facility_freezes(organization_id,frozen,reason,frozen_by)
  VALUES(current_setting('test.dental_org')::uuid,true,'Synthetic freeze acceptance',
    'f2010000-0000-0000-0000-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_c')::uuid,'withdrawn',current_setting('test.dental_c_decision')::bigint)$$,
  'P0001','facility_frozen','Decision selects record facility freeze even for patient without a facility membership');
SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_complete_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_c')::uuid)$$,
  'P0001','facility_frozen','Facility freeze blocks an otherwise eligible dental completion');
RESET ROLE;
UPDATE public.facility_freezes SET frozen=false WHERE organization_id=current_setting('test.dental_org')::uuid;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000004","role":"authenticated"}',true);
SELECT is(public.api_decide_dental_stage(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_c')::uuid,'withdrawn',current_setting('test.dental_c_decision')::bigint)->>'decision',
  'withdrawn','Patient can withdraw approval before completion');

SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_close_dental_recall(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_b')::uuid)$$,
  'P0001','recall_not_available','Missing or unfinished recall never reports successful closure');
SELECT is(public.api_close_dental_recall(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid)->>'ok','true','Named clinician closes the signed treatment recall');
SELECT is(public.api_close_dental_recall(current_setting('test.dental_org')::uuid,
  current_setting('test.dental_a')::uuid)->>'ok','true','Recall closure retry returns same success');
SELECT public.api_finalize_encounter(current_setting('test.dental_visit')::uuid);
SELECT is(jsonb_array_length(public.api_list_dental_stages(current_setting('test.dental_org')::uuid,
  'f2040000-0000-0000-0000-000000000001')->'stages'),2,
  'Original treating practitioner can still read their own stages after visit closes');

RESET ROLE;
SELECT ok(
  (SELECT count(*) FROM authz.audit_log WHERE row_pk=current_setting('test.dental_a')::uuid
    AND table_name IN ('dental_stages','dental_stage_decisions') AND action IN ('INSERT','UPDATE')) = 5
  AND NOT EXISTS (
    SELECT 1 FROM authz.audit_log WHERE row_pk=current_setting('test.dental_a')::uuid
      AND table_name IN ('dental_stages','dental_stage_decisions')
      AND (old_data IS NOT NULL OR new_data - ARRAY['op','organization_id'] <> '{}'::jsonb)
  ),
  'Dental stage audit retains write attribution without material clinical payload');
SELECT * FROM finish();
ROLLBACK;
