BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(31);

INSERT INTO auth.users(instance_id,id,aud,role,email)
SELECT '00000000-0000-0000-0000-000000000000',
       ('f2310000-0000-0000-0000-00000000000' || n)::uuid,
       'authenticated','authenticated','dental-chart-' || n || '@test.example'
FROM generate_series(1,4) n;

INSERT INTO public.facilities(id,name,type) VALUES
 ('f2320000-0000-0000-0000-000000000001','Dental chart facility A','clinic'),
 ('f2320000-0000-0000-0000-000000000002','Dental chart facility B','clinic');
INSERT INTO public.facility_memberships(user_id,facility_id,role) VALUES
 ('f2310000-0000-0000-0000-000000000001','f2320000-0000-0000-0000-000000000001','doctor'),
 ('f2310000-0000-0000-0000-000000000001','f2320000-0000-0000-0000-000000000002','doctor'),
 ('f2310000-0000-0000-0000-000000000002','f2320000-0000-0000-0000-000000000001','doctor'),
 ('f2310000-0000-0000-0000-000000000003','f2320000-0000-0000-0000-000000000001','clinic_admin');
INSERT INTO public.practitioners(id,user_id,given_name,family_name,qualification) VALUES
 ('f2330000-0000-0000-0000-000000000001','f2310000-0000-0000-0000-000000000001','Test','Dentist','BDS'),
 ('f2330000-0000-0000-0000-000000000002','f2310000-0000-0000-0000-000000000002','Test','Colleague','BDS');
INSERT INTO public.patients(id,user_id,app_id,given_name,family_name,birth_date) VALUES
 ('f2340000-0000-0000-0000-000000000001','f2310000-0000-0000-0000-000000000004',authz.issue_app_id(),
   'Test','Patient',current_date - interval '19 years'),
 ('f2340000-0000-0000-0000-000000000002',NULL,authz.issue_app_id(),'Another','Patient',current_date - interval '22 years');
INSERT INTO public.encounters(id,patient_id,organization_id,practitioner_id,status,class_code,recorded_by) VALUES
 ('f2350000-0000-0000-0000-000000000001','f2340000-0000-0000-0000-000000000001',
   'f2320000-0000-0000-0000-000000000001',NULL,'in-progress','AMB','f2310000-0000-0000-0000-000000000001'),
 ('f2350000-0000-0000-0000-000000000002','f2340000-0000-0000-0000-000000000001',
   'f2320000-0000-0000-0000-000000000002','f2330000-0000-0000-0000-000000000001','in-progress','AMB',NULL),
 ('f2350000-0000-0000-0000-000000000003','f2340000-0000-0000-0000-000000000002',
   'f2320000-0000-0000-0000-000000000001','f2330000-0000-0000-0000-000000000001','in-progress','AMB',NULL);
INSERT INTO authz.dental_enabled_facilities(organization_id) VALUES ('f2320000-0000-0000-0000-000000000001');

SELECT ok(NOT has_table_privilege('authenticated','public.dental_chart_entries','INSERT')
 AND NOT has_table_privilege('authenticated','public.dental_chart_entries','SELECT')
 AND NOT has_function_privilege('anon','public.api_list_dental_chart(uuid,uuid,boolean)','EXECUTE'),
 'Dental chart is RPC only');

SELECT set_config('test.chart_org','f2320000-0000-0000-0000-000000000001',true);
SELECT set_config('test.chart_other_org','f2320000-0000-0000-0000-000000000002',true);
SELECT set_config('test.chart_patient','f2340000-0000-0000-0000-000000000001',true);
SELECT set_config('test.chart_visit','f2350000-0000-0000-0000-000000000001',true);
SELECT set_config('test.chart_req',gen_random_uuid()::text,true);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"f2310000-0000-0000-0000-000000000001","role":"authenticated"}',true);

SELECT throws_ok($$SELECT public.api_record_dental_chart_finding(current_setting('test.chart_other_org')::uuid,
'f2350000-0000-0000-0000-000000000002','16','occlusal','caries',gen_random_uuid())$$,
'P0001','dental_not_enabled','Inactive site cannot begin chart entries even with a valid clinician');

SELECT throws_ok($$SELECT public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'59','occlusal','caries',gen_random_uuid())$$,
'P0001','invalid_arguments','Invalid primary tooth code is rejected');

SELECT set_config('test.chart_a',public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'54','occlusal','caries',current_setting('test.chart_req')::uuid)->>'entry_id',true);

SELECT is(public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'54','occlusal','caries',current_setting('test.chart_req')::uuid)->>'entry_id',
current_setting('test.chart_a'),'Idempotent API request returns the existing observation');

SELECT throws_ok($$SELECT public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'54','occlusal','sound',current_setting('test.chart_req')::uuid)$$,
'P0001','request_conflict','Changed payload cannot reuse an observation request');

SELECT throws_ok($$SELECT public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'55','distal','caries',gen_random_uuid(),
current_setting('test.chart_a')::uuid,'entry_error')$$,
'P0001','invalid_arguments','Only a site correction may change tooth or surface attribution');

SELECT set_config('test.chart_b',public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'55','distal','caries',gen_random_uuid(),
current_setting('test.chart_a')::uuid,'site_error')->>'entry_id',true);

SELECT is(public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid)->'findings'->0->>'tooth','55',
'Current chart shows the corrected primary tooth');

SELECT is(jsonb_array_length(public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid,true)->'findings'),2,
'History includes original and corrected entries');

SELECT throws_ok($$SELECT public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'54','occlusal','sound',gen_random_uuid(),
current_setting('test.chart_a')::uuid,'entry_error')$$,
'P0001','chart_entry_conflict','A correction cannot branch off a superseded entry');

SELECT throws_ok($$SELECT public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
'f2350000-0000-0000-0000-000000000003','55','distal','caries',gen_random_uuid(),
current_setting('test.chart_b')::uuid,'site_error')$$,
'P0001','not_authorized','Correction cannot cross charts between two authorized patients');

SELECT is(jsonb_array_length(public.api_list_dental_chart(current_setting('test.chart_other_org')::uuid,
current_setting('test.chart_patient')::uuid,true)->'findings'),0,
'Same patient and doctor in a different facility do not expose original records');

SELECT throws_ok($$SELECT public.api_record_dental_periodontal_measurement(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'16',ARRAY[2,3,4,2,3],gen_random_uuid())$$,
'P0001','invalid_arguments','All six sites are required');

SELECT throws_ok($$SELECT public.api_record_dental_periodontal_measurement(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'16',ARRAY[[2,3,4],[2,3,4]],gen_random_uuid())$$,
'P0001','invalid_arguments','Multidimensional depth input is refused');

SELECT throws_ok($$SELECT public.api_record_dental_periodontal_measurement(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'16',ARRAY[2,3,4,2,3,NULL],gen_random_uuid())$$,
'P0001','invalid_arguments','Missing individual depth is refused');

SELECT throws_ok($$SELECT public.api_record_dental_periodontal_measurement(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'16',ARRAY[2,3,4,2,3,21],gen_random_uuid())$$,
'P0001','invalid_arguments','Out-of-range depth is refused');

SELECT set_config('test.perio_a',public.api_record_dental_periodontal_measurement(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'16',ARRAY[2,3,4,2,3,4],gen_random_uuid())->>'entry_id',true);
SELECT set_config('test.perio_b',public.api_record_dental_periodontal_measurement(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'16',ARRAY[3,4,5,3,4,5],gen_random_uuid())->>'entry_id',true);
SELECT set_config('test.perio_c',public.api_record_dental_periodontal_measurement(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'16',ARRAY[2,3,4,3,3,4],gen_random_uuid(),
current_setting('test.perio_a')::uuid,'measurement_error')->>'entry_id',true);
SELECT is(public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid)->'periodontal'->0->>'id',current_setting('test.perio_b'),
'Correction of an earlier exam does not replace a newer observation');
SELECT is(public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid)->'periodontal'->0->'depths','[3,4,5,3,4,5]'::jsonb,
'All six values retain submitted order');

SELECT throws_ok($$SELECT public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'55','distal','sound',gen_random_uuid(),
current_setting('test.chart_b')::uuid,'entered_in_error')$$,
'P0001','invalid_arguments','Void requires original details rather than quietly rewriting data');

SELECT set_config('test.chart_void',public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'55','distal','caries',gen_random_uuid(),
current_setting('test.chart_b')::uuid,'entered_in_error')->>'entry_id',true);

SELECT is(jsonb_array_length(public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid)->'findings'),0,
'Voided finding disappears from the current chart');

SELECT is(jsonb_array_length(public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid,true)->'findings'),3,
'Voided entry and prior observations remain in complete history');

SELECT set_config('request.jwt.claims','{"sub":"f2310000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid,true)$$,
'P0001','not_authorized','Same-site dentist without treatment assignment cannot read chart');

SELECT set_config('request.jwt.claims','{"sub":"f2310000-0000-0000-0000-000000000003","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid,true)$$,
'P0001','not_authorized','Same-site cashier cannot read clinical chart');

SELECT set_config('request.jwt.claims','{"sub":"f2310000-0000-0000-0000-000000000004","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid,true)$$,
'P0001','not_authorized','Patient identity does not enter the staff chart API');

RESET ROLE;
SELECT throws_ok($$UPDATE public.dental_chart_entries SET finding = 'sound'
WHERE id = current_setting('test.chart_a')::uuid$$,
'P0001','dental_chart_is_append_only','Even an owner update cannot overwrite a recorded entry');
SELECT ok(NOT EXISTS (SELECT 1 FROM authz.audit_log
WHERE table_name='dental_chart_entries'
  AND (old_data IS NOT NULL OR new_data - ARRAY['op','organization_id'] <> '{}'::jsonb)),
'Chart audit omits the clinical payload');

INSERT INTO public.facility_freezes(organization_id,frozen,reason,frozen_by)
VALUES(current_setting('test.chart_org')::uuid,true,'Synthetic chart freeze check','f2310000-0000-0000-0000-000000000003');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"f2310000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'55','distal','sound',gen_random_uuid())$$,
'P0001','facility_frozen','Existing incident freeze prevents dental chart writes');
SELECT is(jsonb_array_length(public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid,true)->'findings'),3,
'Clinical history remains readable during a facility freeze');
RESET ROLE;
UPDATE public.facility_freezes SET frozen=false WHERE organization_id=current_setting('test.chart_org')::uuid;
DELETE FROM authz.dental_enabled_facilities WHERE organization_id=current_setting('test.chart_org')::uuid;
SET LOCAL ROLE authenticated;

SELECT throws_ok($$SELECT public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'55','distal','sound',gen_random_uuid())$$,
'P0001','dental_not_enabled','Removing site enablement blocks new observations');

SELECT ok((public.api_record_dental_periodontal_measurement(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'16',ARRAY[2,4,5,3,4,5],gen_random_uuid(),
current_setting('test.perio_b')::uuid,'measurement_error')->>'entry_id')::uuid IS NOT NULL,
'Existing chart can be corrected after module disablement while incident freeze is clear');

SELECT public.api_finalize_encounter(current_setting('test.chart_visit')::uuid);
SELECT is(public.api_list_dental_chart(current_setting('test.chart_org')::uuid,
current_setting('test.chart_patient')::uuid,true)->'findings'->0->>'recorded_by_name','Test Dentist',
'Original authorized recorder can inspect attributed history after encounter closes');
SELECT throws_ok($$SELECT public.api_record_dental_chart_finding(current_setting('test.chart_org')::uuid,
current_setting('test.chart_visit')::uuid,'55','distal','sound',gen_random_uuid())$$,
'P0001','not_authorized','Closed encounter cannot record a new clinical finding');

SELECT * FROM finish();
ROLLBACK;
