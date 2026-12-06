-- Run on a seeded isolated Supabase database with the dental demo fixture.
BEGIN;
SET LOCAL search_path = public, extensions;
SELECT plan(17);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal1"}',true);
SELECT is(public.api_workstation_account_access(),'staff_setup','staff before MFA can enroll but cannot edit');
SELECT throws_ok($$SELECT public.api_set_facility_branding('d2500000-0000-0000-0000-000000000000','sky','keep')$$,
  'P0001','not_authorized','low assurance cannot change branding');
SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
SELECT is(public.api_workstation_account_access(),'staff','verified dentist can edit their own account');
SELECT throws_ok($$SELECT public.api_read_workstation_security_report('d2500000-0000-0000-0000-000000000000')$$,
  'P0001','not_authorized','ordinary dentist cannot read admin report');
SELECT throws_ok($$SELECT public.api_set_facility_branding('d2500000-0000-0000-0000-000000000000','sky','keep')$$,
  'P0001','not_authorized','ordinary dentist cannot change facility branding');

RESET ROLE;
UPDATE auth.users SET phone_change='923001234567' WHERE id='d2500000-0000-0000-0000-000000000001';
SELECT is((SELECT count(*) FROM authz.workstation_security_events WHERE subject_id='d2500000-0000-0000-0000-000000000001' AND action='phone_changed'),0::bigint,
  'pending contact change is not reported as completed');
UPDATE auth.users SET email='test.dentist.updated@wumihealth.dev' WHERE id='d2500000-0000-0000-0000-000000000001';
SELECT is((SELECT count(*) FROM authz.workstation_security_events WHERE subject_id='d2500000-0000-0000-0000-000000000001' AND action='email_changed'),1::bigint,
  'authoritative contact update creates one record');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}',true);
SELECT throws_ok($$SELECT public.api_set_facility_branding('00000000-0000-0000-0000-0000000000c1','sky','keep')$$,
 'P0001','not_authorized','dental admin cannot change another site');
SELECT throws_ok($$SELECT public.api_read_workstation_security_report('00000000-0000-0000-0000-0000000000c1')$$,
 'P0001','not_authorized','dental admin cannot read another site report');
SELECT ok(public.api_get_facility_branding('00000000-0000-0000-0000-0000000000c1') IS NULL,'out-of-scope branding is absent');
SELECT throws_ok($$SELECT public.api_set_facility_branding('d2500000-0000-0000-0000-000000000000','<style>','keep')$$,
 'P0001','invalid_argument','only existing theme tokens are accepted');
SELECT throws_ok($$SELECT public.api_set_facility_branding('d2500000-0000-0000-0000-000000000000','sky','replace','PHN2Zz4=')$$,
 'P0001','invalid_argument','a non-PNG payload is rejected');
SELECT ok(public.api_set_facility_branding('d2500000-0000-0000-0000-000000000000','sky','keep') > 0,
 'authorized facility administrator can save theme');
SELECT is(public.api_get_facility_branding('d2500000-0000-0000-0000-000000000000')->>'theme','sky','theme is read back from same facility');
SELECT ok(public.api_read_workstation_security_report('d2500000-0000-0000-0000-000000000000') @> '[{"action":"email_changed","name":"Demo Dentist"}]'::jsonb,
 'facility admin sees history projected without contact destination');
SELECT set_config('request.jwt.claims','{"sub":"d0000000-0000-0000-0000-000000000009","role":"authenticated","aal":"aal2"}',true);
SELECT throws_ok($$SELECT public.api_read_workstation_security_report('d2500000-0000-0000-0000-000000000000')$$,
 'P0001','not_authorized','standing super admin cannot read a clinic without a facility grant');
RESET ROLE;
INSERT INTO authz.super_admin_access(actor_uid,organization_id,reason,ticket_ref,expires_at)
VALUES ('d0000000-0000-0000-0000-000000000009','d2500000-0000-0000-0000-000000000000',
  'Synthetic audit review','TEST-236',now()+interval '15 minutes');
SET LOCAL ROLE authenticated;
SELECT ok(public.api_read_workstation_security_report('d2500000-0000-0000-0000-000000000000') @> '[{"action":"branding_changed"}]'::jsonb,
 'super admin can review the same facility');
SELECT * FROM finish();
ROLLBACK;
