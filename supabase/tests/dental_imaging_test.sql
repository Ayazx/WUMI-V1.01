BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(9);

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
SELECT set_config('test.enc','f2060000-0000-0000-0000-000000000002',true);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT set_config('test.link',api_link_dental_imaging_reference(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  'test-pacs','SYN-001','panoramic',current_date - 1)->>'id',true);
SELECT ok(current_setting('test.link') <> '', 'Clinician links a reference to the shared patient visit');
SELECT is(api_link_dental_imaging_reference(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  'test-pacs','SYN-001','panoramic',current_date - 1)->>'id',current_setting('test.link'),'Replay returns original link');
SELECT is(api_list_dental_imaging_references(current_setting('test.org')::uuid,current_setting('test.enc')::uuid)
  ->'studies'->0->>'external_reference','SYN-001','Clinician retrieves prior study reference');
SELECT throws_ok($$SELECT api_link_dental_imaging_reference(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  'test-pacs','SYN-001','cbct',current_date - 1)$$,'P0001','imaging_reference_conflict','Existing references cannot silently change modality');
SELECT throws_ok($$SELECT api_link_dental_imaging_reference(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  'test-pacs','SYN-002','cbct',current_date + 2)$$,'P0001','invalid_arguments','Future study cannot be recorded as acquired');
SELECT is(api_void_dental_imaging_reference(current_setting('test.org')::uuid,current_setting('test.enc')::uuid,
  current_setting('test.link')::uuid)->>'ok','true','Clinician can withdraw a wrong reference');
SELECT ok(api_list_dental_imaging_references(current_setting('test.org')::uuid,current_setting('test.enc')::uuid)
  ->'studies'->0->>'voided_at' IS NOT NULL,'Withdrawn link remains visible with date');
SELECT set_config('request.jwt.claims','{"sub":"f2010000-0000-0000-0000-000000000005","role":"authenticated"}',true);
SELECT throws_ok($$SELECT api_list_dental_imaging_references(current_setting('test.org')::uuid,current_setting('test.enc')::uuid)$$,
  'P0001','not_authorized','Other tenant cannot read study reference');
RESET ROLE;
SELECT ok(NOT has_table_privilege('authenticated','authz.dental_imaging_references','INSERT'),'Direct writes are unavailable to clients');
SELECT * FROM finish();
ROLLBACK;
