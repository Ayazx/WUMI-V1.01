BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(14);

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


INSERT INTO authz.dental_enabled_facilities(organization_id) VALUES ('f2020000-0000-0000-0000-000000000001');
SELECT set_config('test.org','f2020000-0000-0000-0000-000000000001',true);
SELECT set_config('test.patient','f2040000-0000-0000-0000-000000000002',true);
SELECT set_config('test.enc','f2060000-0000-0000-0000-000000000002',true);
SELECT set_config('test.req',gen_random_uuid()::text,true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT set_config('test.stageA',api_create_dental_stage(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  'f2070000-0000-0000-0000-000000000001','36','occlusal',NULL,gen_random_uuid())->>'stage_id',true);
SELECT set_config('test.stageB',api_create_dental_stage(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  'f2070000-0000-0000-0000-000000000001','16','occlusal',NULL,gen_random_uuid())->>'stage_id',true);
SELECT set_config('test.plan',api_create_dental_plan(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  'Synthetic restorative care',current_setting('test.req')::uuid)->>'plan_id',true);
SELECT is(api_create_dental_plan(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  'Synthetic restorative care',current_setting('test.req')::uuid)->>'plan_id',current_setting('test.plan'),'Plan retry is idempotent');
SELECT is(api_link_dental_plan_stage(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  current_setting('test.stageA')::uuid,current_setting('test.plan')::uuid,NULL)->>'ok','true','First stage can be grouped without an appointment');
SELECT is(api_link_dental_plan_stage(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  current_setting('test.stageB')::uuid,current_setting('test.plan')::uuid,NULL)->>'ok','true','Second stage joins the same treatment plan');
SELECT is(jsonb_array_length(api_get_dental_plans(current_setting('test.org')::uuid,current_setting('test.enc')::uuid)->'stages'),
  2,'Treating clinician sees the two planned stages');
SELECT throws_ok($$SELECT api_link_dental_plan_stage(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  current_setting('test.stageA')::uuid,current_setting('test.plan')::uuid,gen_random_uuid())$$,
  'P0001','invalid_planned_appointment','Unrelated or missing appointment cannot be attached');

SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000004","role":"authenticated"}',true);
SELECT api_decide_dental_stage(current_setting('test.org')::uuid,current_setting('test.stageA')::uuid,'approved');
SELECT api_decide_dental_stage(current_setting('test.org')::uuid,current_setting('test.stageB')::uuid,'approved');
SELECT throws_ok($$SELECT api_get_dental_plans(current_setting('test.org')::uuid,current_setting('test.enc')::uuid)$$,
  'P0001','not_authorized','Patient uses their own portal projection and cannot read the staff plan');

SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT api_complete_dental_stage(current_setting('test.org')::uuid,current_setting('test.stageA')::uuid);
SELECT api_complete_dental_stage(current_setting('test.org')::uuid,current_setting('test.stageB')::uuid);
SELECT throws_ok($$SELECT api_link_dental_plan_stage(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  current_setting('test.stageA')::uuid,current_setting('test.plan')::uuid,NULL)$$,
  'P0001','stage_not_editable','A signed stage cannot be reattached');

SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SELECT set_config('test.invoice',api_create_invoice(current_setting('test.patient')::uuid,current_setting('test.org')::uuid,
  current_setting('test.enc')::uuid)->>'id',true);
SELECT is(api_bill_dental_stage(current_setting('test.org')::uuid,current_setting('test.stageA')::uuid)->>'invoice_id',
  current_setting('test.invoice'),'Stage uses the existing checkout draft');
SELECT is(api_bill_dental_stage(current_setting('test.org')::uuid,current_setting('test.stageB')::uuid)->>'invoice_id',
  current_setting('test.invoice'),'Two stages use one draft');
SELECT is(api_get_invoice(current_setting('test.invoice')::uuid)->>'total','2400.00','Invoice has both agreed charges');
SELECT is(api_void_invoice(current_setting('test.invoice')::uuid,'Synthetic correction')->>'voided','true','Unpaid draft can be voided');
SELECT set_config('test.reissue',api_bill_dental_stage(current_setting('test.org')::uuid,current_setting('test.stageA')::uuid)->>'invoice_id',true);
SELECT isnt(current_setting('test.reissue'),current_setting('test.invoice'),'Reissue preserves original void and creates a new draft');
SELECT api_bill_dental_stage(current_setting('test.org')::uuid,current_setting('test.stageB')::uuid);
SELECT api_issue_invoice(current_setting('test.reissue')::uuid);
SELECT api_record_payment(current_setting('test.reissue')::uuid, 500, 'cash', NULL, gen_random_uuid()::text);
SELECT is((api_dental_daily_billing(current_setting('test.org')::uuid,(now() AT TIME ZONE 'Asia/Karachi')::date)->'procedures'->0->>'issued_amount')::numeric,
  2400::numeric,'Daily report attributes two issued procedures to the signer');
SELECT is((api_dental_daily_billing(current_setting('test.org')::uuid,(now() AT TIME ZONE 'Asia/Karachi')::date)->'collections'->0->>'collected_amount')::numeric,
  500::numeric,'Daily report counts partial collections once even across two stages');
SELECT * FROM finish();
ROLLBACK;
