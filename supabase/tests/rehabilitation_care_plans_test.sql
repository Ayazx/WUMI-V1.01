BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT no_plan();

INSERT INTO auth.users (id,instance_id,aud,role,email) VALUES
 ('b2470000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','rehab-clinician@test.wumi'),
 ('b2470000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','rehab-patient@test.wumi'),
 ('b2470000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000000','authenticated','authenticated','rehab-peer@test.wumi');
INSERT INTO public.facilities(id,name,type) VALUES
 ('b2470000-0000-0000-0000-000000000010','Synthetic rehabilitation service','clinic'),
 ('b2470000-0000-0000-0000-000000000011','Separate synthetic clinic','clinic');
INSERT INTO public.facility_memberships(user_id,facility_id,role) VALUES
 ('b2470000-0000-0000-0000-000000000001','b2470000-0000-0000-0000-000000000010','doctor'),
 ('b2470000-0000-0000-0000-000000000003','b2470000-0000-0000-0000-000000000010','doctor');
INSERT INTO public.patients(id,user_id,app_id,given_name,family_name,gender,birth_date,managing_organization) VALUES
 ('b2470000-0000-0000-0000-000000000020','b2470000-0000-0000-0000-000000000002',
   authz.issue_app_id(),'Synthetic','Rehab Patient','unknown','1992-01-01','b2470000-0000-0000-0000-000000000010');
INSERT INTO public.encounters(id,patient_id,organization_id,status,class_code,period_start,recorded_by) VALUES
 ('b2470000-0000-0000-0000-000000000030','b2470000-0000-0000-0000-000000000020','b2470000-0000-0000-0000-000000000010',
   'in-progress','AMB',now(),'b2470000-0000-0000-0000-000000000001');

SELECT set_config('rehab.facility','b2470000-0000-0000-0000-000000000010',true);
SELECT set_config('rehab.visit','b2470000-0000-0000-0000-000000000030',true);
SELECT set_config('rehab.init','b2470000-0000-0000-0000-000000000041',true);
SELECT set_config('rehab.progress','b2470000-0000-0000-0000-000000000042',true);
SELECT set_config('rehab.close','b2470000-0000-0000-0000-000000000043',true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"b2470000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
SELECT throws_ok($$SELECT api_get_rehabilitation_workspace(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid)$$,
 'P0001','not_authorized','Ordinary clinical role does not grant rehabilitation documentation');
RESET ROLE;

INSERT INTO authz.user_permission_overrides (user_id,permission,effect,facility_id,reason) VALUES
 ('b2470000-0000-0000-0000-000000000001','rehabilitation.plan.write','grant',
   'b2470000-0000-0000-0000-000000000010','Synthetic credential review'),
 ('b2470000-0000-0000-0000-000000000003','rehabilitation.plan.write','grant',
   'b2470000-0000-0000-0000-000000000010','Synthetic credential review');
SET LOCAL ROLE authenticated;
SELECT is(api_get_rehabilitation_workspace(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid)
  ->>'editable','true','A credentialed clinician can document their open visit');
SELECT set_config('rehab.plan',api_create_rehabilitation_plan(current_setting('rehab.facility')::uuid,
  current_setting('rehab.visit')::uuid,current_setting('rehab.init')::uuid,
  'Synthetic mobility goal','Private baseline statement','Walking distance','30 meters',
  'Bring the activity log to your review.',current_date+14)->>'plan_id',true);
SELECT is(api_create_rehabilitation_plan(current_setting('rehab.facility')::uuid,
  current_setting('rehab.visit')::uuid,current_setting('rehab.init')::uuid,
  'Synthetic mobility goal','Private baseline statement','Walking distance','30 meters',
  'Bring the activity log to your review.',current_date+14)->>'plan_id',current_setting('rehab.plan'),
  'Opening a plan twice with the same request retains one plan');
SELECT throws_ok($$SELECT api_create_rehabilitation_plan(current_setting('rehab.facility')::uuid,
  current_setting('rehab.visit')::uuid,current_setting('rehab.init')::uuid,
  'Synthetic mobility goal','Changed private baseline','Walking distance','30 meters',
  'Bring the activity log to your review.',current_date+14)$$,'P0001','request_conflict','Changed baseline cannot reuse the initial request');
SELECT is(api_get_rehabilitation_workspace(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid)
  #>>'{plans,0,journal,0,content,baseline}','Private baseline statement','Treating clinician can review the attributed baseline');
SELECT throws_ok($$SELECT api_update_care_plan(current_setting('rehab.plan')::uuid,
  current_setting('rehab.facility')::uuid,'completed')$$,'P0001','not_authorized','The generic care-plan API cannot bypass the discharge journal');
SELECT is(api_record_rehabilitation_update(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid,
  current_setting('rehab.plan')::uuid,current_setting('rehab.progress')::uuid,1,
  'progress','Private progress statement','15 meters',current_date+21)->>'version','2','Progress updates the summary and adds an attributed record');
SELECT is(api_record_rehabilitation_update(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid,
  current_setting('rehab.plan')::uuid,current_setting('rehab.progress')::uuid,1,
  'progress','Private progress statement','15 meters',current_date+21)->>'version','2','An exact progress retry returns the saved version');
SELECT throws_ok($$SELECT api_record_rehabilitation_update(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid,
  current_setting('rehab.plan')::uuid,gen_random_uuid(),1,'progress','Conflicting stale note','12 meters',current_date+10)$$,
  'P0001','stale_rehabilitation_plan','A stale progress action cannot overwrite a newer entry');
SELECT throws_ok($$SELECT api_record_rehabilitation_update(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid,
  current_setting('rehab.plan')::uuid,current_setting('rehab.close')::uuid,2,
  'discharge','Private discharge note','30 meters')$$,'P0001','invalid_argument','Discharge needs disposition and patient instructions');
SELECT is(api_record_rehabilitation_update(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid,
  current_setting('rehab.plan')::uuid,current_setting('rehab.close')::uuid,2,
  'discharge','Private discharge note','30 meters',NULL,'goals_met','Contact the service with questions about your plan.')
  ->>'version','3','Discharge saves distinct patient instructions and closes the plan');
SELECT throws_ok($$SELECT api_record_rehabilitation_update(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid,
  current_setting('rehab.plan')::uuid,gen_random_uuid(),3,'progress','Unexpected follow-up retry','31 meters',current_date+10)$$,
  'P0001','rehabilitation_plan_closed','A closed plan cannot be reopened by progress');
SELECT is(jsonb_array_length(api_get_rehabilitation_workspace(current_setting('rehab.facility')::uuid,
  current_setting('rehab.visit')::uuid)#>'{plans,0,journal}'),3,'Baseline, progress and discharge retain independent history');

SELECT set_config('request.jwt.claims','{"sub":"b2470000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}',true);
SELECT throws_ok($$SELECT api_get_rehabilitation_workspace(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid)$$,
 'P0001','not_authorized','A credentialed peer cannot use another clinician’s visit to read the private journal');
SELECT set_config('request.jwt.claims','{"sub":"b2470000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal1"}',true);
SELECT is(api_list_my_care_plans()#>>'{0,care_instructions}','Contact the service with questions about your plan.',
  'Patient sees the authorized discharge instructions in the existing care-plan projection');
SELECT ok((api_list_my_care_plans()::text NOT LIKE '%Private%')
  AND jsonb_path_exists(api_list_my_care_plans(),'$[*] ? (@.status == "completed" && @.category == "rehabilitation")'),
  'The patient summary reports discharge without private journal entries');
SELECT throws_ok($$SELECT api_get_rehabilitation_workspace(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid)$$,
 'P0001','not_authorized','Patient cannot call the treating clinician’s journaling API');
RESET ROLE;
SELECT ok(NOT has_table_privilege('authenticated','authz.rehabilitation_journal','SELECT'),
  'Private journal resists direct authenticated table reads');

UPDATE public.encounters SET status='finished',period_end=now() WHERE id = current_setting('rehab.visit')::uuid;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"b2470000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
SELECT throws_ok($$SELECT api_get_rehabilitation_workspace(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid)$$,
  'P0001','not_authorized','Finishing the encounter ends implicit access to the private journal');
RESET ROLE;
INSERT INTO public.consents(patient_id,grantee_type,grantee_user_id,scope,category,status) VALUES
 ('b2470000-0000-0000-0000-000000000020','provider','b2470000-0000-0000-0000-000000000001','category','encounters','active');
SET LOCAL ROLE authenticated;
SELECT is(api_get_rehabilitation_workspace(current_setting('rehab.facility')::uuid,current_setting('rehab.visit')::uuid)
  ->>'editable','false','Continued authorized access permits review of a signed visit without editing');
SELECT throws_ok($$SELECT api_create_rehabilitation_plan(current_setting('rehab.facility')::uuid,
  current_setting('rehab.visit')::uuid,gen_random_uuid(),'Attempt to use signed encounter','Baseline',
  'Walking distance','30 meters','Bring your activity log.',current_date+14)$$,'P0001','rehabilitation_visit_not_editable',
  'A signed visit cannot receive a new rehabilitation baseline');

SELECT * FROM finish();
ROLLBACK;
