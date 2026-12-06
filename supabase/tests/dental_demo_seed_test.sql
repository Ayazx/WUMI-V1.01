-- Dental demo smoke test. Requires both normal local seed files.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(13);
SELECT set_config('demo.facility','d2500000-0000-0000-0000-000000000000',true);
SELECT set_config('demo.patient','d2500000-0000-0000-0000-000000000101',true);

SELECT is((SELECT count(*) FROM public.patients WHERE managing_organization=current_setting('demo.facility')::uuid),6::bigint,
  'Dedicated dental facility has six synthetic patient records');
SELECT is((SELECT count(*) FROM public.dental_reservations WHERE organization_id=current_setting('demo.facility')::uuid),7::bigint,
  'All seeded dental appointments have resource reservations');
SELECT is((SELECT count(*) FROM public.appointments WHERE organization_id=current_setting('demo.facility')::uuid
  AND status IN ('arrived','booked','fulfilled','noshow','cancelled')),7::bigint,'Reception gets mixed appointment states');
SELECT ok(EXISTS (SELECT 1 FROM auth.users WHERE email='patient@wumihealth.dev'), 'Original medical demo login remains seeded');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}',true);
SELECT ok(jsonb_array_length(public.api_list_dental_followups(current_setting('demo.facility')::uuid)->'waitlist') = 1,
 'Dental receptionist sees the open waitlist entry');
SELECT is(public.api_list_dental_lab_cases(current_setting('demo.facility')::uuid)#>>'{cases,0,status}','dispatched',
 'Dental receptionist sees the lab case already sent to the lab');
SELECT is(public.api_list_dental_lab_cases(current_setting('demo.facility')::uuid)#>>'{cases,0,fitting_at_risk}','true',
 'Lab delivery after the fitting creates an actionable timing warning');

SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
SELECT is(jsonb_array_length(public.api_list_dental_chart(current_setting('demo.facility')::uuid,
 current_setting('demo.patient')::uuid)->'findings'),2,'Dentist sees the populated odontogram');
SELECT is(jsonb_array_length(public.api_list_dental_chart(current_setting('demo.facility')::uuid,
 current_setting('demo.patient')::uuid)->'periodontal'),1,'Dentist sees the periodontal reading');
SELECT is(jsonb_array_length(public.api_get_dental_plans(current_setting('demo.facility')::uuid,
 'd2500000-0000-0000-0000-000000000121')->'stages'),2,'Dentist sees both steps in the crown treatment plan');

SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000004","role":"authenticated","aal":"aal1"}',true);
SELECT is(jsonb_array_length(public.api_list_my_dental_stages()->'stages'),2,
 'Dental patient sees their own history and next treatment decision');

SELECT set_config('request.jwt.claims','{"sub":"d2500000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}',true);
SELECT ok(jsonb_path_exists(public.api_get_dental_stock(current_setting('demo.facility')::uuid),
 '$.purchases[*] ? (@.status == "part_received")'), 'Dental administrator sees a partially received purchase');

SELECT set_config('request.jwt.claims','{"sub":"d0000000-0000-0000-0000-000000000007","role":"authenticated","aal":"aal2"}',true);
SELECT throws_ok($$SELECT public.api_list_dental_lab_cases('d2500000-0000-0000-0000-000000000000')$$,
 'P0001','not_authorized','The medical clinic admin cannot read dental cases');
SELECT * FROM finish();
ROLLBACK;
