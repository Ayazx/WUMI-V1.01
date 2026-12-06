BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(12);

INSERT INTO auth.users(instance_id,id,aud,role,email)
SELECT '00000000-0000-0000-0000-000000000000',
       ('f2410000-0000-0000-0000-00000000000' || n)::uuid,
       'authenticated','authenticated','dental-scribe-' || n || '@test.example'
FROM generate_series(1,3) n;
INSERT INTO public.facilities(id,name,type) VALUES
 ('f2420000-0000-0000-0000-000000000001','Scribe fixture','clinic'),
 ('f2420000-0000-0000-0000-000000000002','Different site','clinic');
INSERT INTO public.facility_memberships(user_id,facility_id,role) VALUES
 ('f2410000-0000-0000-0000-000000000001','f2420000-0000-0000-0000-000000000001','doctor'),
 ('f2410000-0000-0000-0000-000000000001','f2420000-0000-0000-0000-000000000002','doctor'),
 ('f2410000-0000-0000-0000-000000000002','f2420000-0000-0000-0000-000000000001','doctor'),
 ('f2410000-0000-0000-0000-000000000003','f2420000-0000-0000-0000-000000000001','clinic_admin');
INSERT INTO public.practitioners(id,user_id,given_name) VALUES
 ('f2430000-0000-0000-0000-000000000001','f2410000-0000-0000-0000-000000000001','Test clinician'),
 ('f2430000-0000-0000-0000-000000000002','f2410000-0000-0000-0000-000000000002','Different clinician');
INSERT INTO public.patients(id,app_id,given_name,family_name) VALUES
 ('f2440000-0000-0000-0000-000000000001',authz.issue_app_id(),'Scribe','Fixture');
INSERT INTO public.encounters(id,patient_id,organization_id,status,recorded_by) VALUES
 ('f2450000-0000-0000-0000-000000000001','f2440000-0000-0000-0000-000000000001',
  'f2420000-0000-0000-0000-000000000001','in-progress','f2410000-0000-0000-0000-000000000001');

SELECT ok(NOT has_function_privilege('anon','public.api_authorize_dental_scribe(uuid,uuid,text,boolean)','EXECUTE'),
 'Anonymous session cannot invoke the scribe authorization API');
SELECT set_config('test.scribe_org','f2420000-0000-0000-0000-000000000001',true);
SELECT set_config('test.scribe_visit','f2450000-0000-0000-0000-000000000001',true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"f2410000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_authorize_dental_scribe(current_setting('test.scribe_org')::uuid,
 current_setting('test.scribe_visit')::uuid)$$,'P0001','scribe_unavailable','Dental facility enablement defaults off');

RESET ROLE;
INSERT INTO authz.dental_enabled_facilities(organization_id) VALUES
 ('f2420000-0000-0000-0000-000000000001'),('f2420000-0000-0000-0000-000000000002');
SET LOCAL ROLE authenticated;
SELECT is(public.api_authorize_dental_scribe(current_setting('test.scribe_org')::uuid,
 current_setting('test.scribe_visit')::uuid)->>'ok','true','Treating visit recorder can open the drafting page');

SELECT throws_ok($$SELECT public.api_authorize_dental_scribe('f2420000-0000-0000-0000-000000000002',
 current_setting('test.scribe_visit')::uuid,'draft',true)$$,'P0001','not_authorized','Other site membership does not authorize original visit');

SELECT throws_ok($$SELECT public.api_authorize_dental_scribe(current_setting('test.scribe_org')::uuid,
 current_setting('test.scribe_visit')::uuid,'draft',false)$$,'P0001','scribe_attestation_required','Draft needs consent attestation');

SELECT throws_ok($$SELECT public.api_authorize_dental_scribe(current_setting('test.scribe_org')::uuid,
 current_setting('test.scribe_visit')::uuid,'prescribe',true)$$,'P0001','scribe_attestation_required','Authority is limited to transcription or draft');

SELECT set_config('request.jwt.claims','{"sub":"f2410000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SELECT throws_ok($$SELECT public.api_authorize_dental_scribe(current_setting('test.scribe_org')::uuid,
 current_setting('test.scribe_visit')::uuid,'draft',true)$$,'P0001','not_authorized','Other dentist cannot authorize the recorder’s visit');

SELECT set_config('request.jwt.claims','{"sub":"f2410000-0000-0000-0000-000000000001","role":"authenticated"}',true);
SELECT is(public.api_authorize_dental_scribe(current_setting('test.scribe_org')::uuid,
 current_setting('test.scribe_visit')::uuid,'transcribe',true)->>'ok','true','Current recorder attests to audio authorization');

RESET ROLE;
SELECT is((SELECT new_data FROM authz.audit_log
 WHERE row_pk = current_setting('test.scribe_visit')::uuid AND new_data->>'op' = 'authorize_dental_scribe'),
 jsonb_build_object('op','authorize_dental_scribe','organization_id',current_setting('test.scribe_org'),
  'mode','transcribe','consent_attested',true),'Request audit stores only authorization metadata');
INSERT INTO public.vault_items(patient_id,resource_type,resource_id)
VALUES('f2440000-0000-0000-0000-000000000001','encounter',current_setting('test.scribe_visit')::uuid);
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_authorize_dental_scribe(current_setting('test.scribe_org')::uuid,
 current_setting('test.scribe_visit')::uuid,'draft',true)$$,'P0001','not_authorized','Vaulted visit refuses external drafting');

RESET ROLE;
DELETE FROM public.vault_items WHERE resource_id = current_setting('test.scribe_visit')::uuid;
INSERT INTO public.facility_freezes(organization_id,frozen,reason,frozen_by)
VALUES(current_setting('test.scribe_org')::uuid,true,'Synthetic incident','f2410000-0000-0000-0000-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_authorize_dental_scribe(current_setting('test.scribe_org')::uuid,
 current_setting('test.scribe_visit')::uuid,'draft',true)$$,'P0001','scribe_unavailable','Incident freeze blocks authorization');

RESET ROLE;
UPDATE public.facility_freezes SET frozen = false WHERE organization_id = current_setting('test.scribe_org')::uuid;
INSERT INTO public.rate_limit_counters (actor_uid,bucket,window_start,attempt_count)
VALUES ('f2410000-0000-0000-0000-000000000001','dental_scribe_requests',
        to_timestamp(floor(extract(epoch from now()) / 3600) * 3600),12)
ON CONFLICT (actor_uid,bucket,window_start) DO UPDATE SET attempt_count = 12;
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_authorize_dental_scribe(current_setting('test.scribe_org')::uuid,
 current_setting('test.scribe_visit')::uuid,'draft',true)$$,'P0001','rate_limited','Request limit shared across transcription and drafting');

SELECT * FROM finish();
ROLLBACK;
