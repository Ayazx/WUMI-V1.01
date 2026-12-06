-- Fresh scoped lab, no shared seed assumptions. All writes roll back.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(13);

INSERT INTO auth.users (instance_id,id,aud,role,email) VALUES
  ('00000000-0000-0000-0000-000000000000','98000000-0000-0000-0000-000000000001','authenticated','authenticated','analytics-doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','98000000-0000-0000-0000-000000000002','authenticated','authenticated','analytics-lab@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','98000000-0000-0000-0000-000000000003','authenticated','authenticated','analytics-patient@test.wumi');

INSERT INTO public.facilities(id,name,type) VALUES
  ('98000000-0000-0000-0000-0000000000f1','Analytics ordering clinic','clinic'),
  ('98000000-0000-0000-0000-0000000000f2','Analytics receiving lab','lab');

INSERT INTO public.facility_memberships(user_id,facility_id,role) VALUES
  ('98000000-0000-0000-0000-000000000001','98000000-0000-0000-0000-0000000000f1','doctor'),
  ('98000000-0000-0000-0000-000000000002','98000000-0000-0000-0000-0000000000f2','lab_technician');

INSERT INTO public.patients(id,user_id,app_id,given_name,family_name) VALUES
  ('98000000-0000-0000-0000-0000000000b1','98000000-0000-0000-0000-000000000003',authz.issue_app_id(),'Synthetic','Patient');

CREATE FUNCTION pg_temp.metric(payload jsonb, metric_key text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT value FROM jsonb_array_elements(payload->'kpis') WHERE value->>'key' = metric_key
$$;
CREATE FUNCTION pg_temp.lab_data() RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_get_role_analytics('98000000-0000-0000-0000-0000000000f2','lab',14)
$$;
SELECT set_config('request.jwt.claims','{"sub":"98000000-0000-0000-0000-000000000002","role":"authenticated"}',true);
SET LOCAL ROLE authenticated;

SELECT is(pg_temp.metric(pg_temp.lab_data(),'sla_compliance_pct')->>'value',NULL::text,'zero releases have no SLA percentage');
SELECT is(pg_temp.metric(pg_temp.lab_data(),'avg_tat_minutes')->>'value',NULL::text,'zero releases have no mean turnaround');
SELECT ok(NOT has_function_privilege('authenticated','public.api_get_role_analytics_baseline(uuid,text,integer)','EXECUTE'),
  'baseline authorization helper is not executable by clients');

RESET ROLE;
INSERT INTO public.service_requests(id,patient_id,organization_id,status,intent,code_system,code_code,priority,fulfillment_actor,
  authored_on,accepted_by,accepted_by_org,accepted_at)
SELECT ('98000000-0000-0000-0000-00000000050'||i)::uuid,'98000000-0000-0000-0000-0000000000b1','98000000-0000-0000-0000-0000000000f1',
  CASE WHEN i IN (1,2) THEN 'completed' ELSE 'active' END,'order','http://loinc.org','58410-2','stat','lab',
  now()-interval '4 hours','98000000-0000-0000-0000-000000000002','98000000-0000-0000-0000-0000000000f2',now()-interval '3 hours'
FROM generate_series(1,3) AS id(i);

INSERT INTO public.diagnostic_reports(id,patient_id,organization_id,service_request_id,status,code_system,code_code,issued_at) VALUES
  ('98000000-0000-0000-0000-000000000601','98000000-0000-0000-0000-0000000000b1','98000000-0000-0000-0000-0000000000f2','98000000-0000-0000-0000-000000000501','final','http://loinc.org','58410-2',now()-interval '3 hours 30 minutes'),
  ('98000000-0000-0000-0000-000000000602','98000000-0000-0000-0000-0000000000b1','98000000-0000-0000-0000-0000000000f2','98000000-0000-0000-0000-000000000502','final','http://loinc.org','58410-2',now()-interval '5 hours');

SET LOCAL ROLE authenticated;
SELECT is(pg_temp.metric(pg_temp.lab_data(),'tests_ordered')->>'value','3','three lab orders in cohort');
SELECT is(pg_temp.metric(pg_temp.lab_data(),'reports_released')->>'value','1','one legitimate release');
SELECT is((pg_temp.metric(pg_temp.lab_data(),'sla_compliance_pct')->>'value')::numeric,100::numeric,'released-only rate has explicit cohort');
SELECT is((pg_temp.metric(pg_temp.lab_data(),'avg_tat_minutes')->>'value')::numeric,30::numeric,'negative turnaround excluded');
SELECT is(pg_temp.metric(pg_temp.lab_data(),'lab_invalid_release')->>'value','1','invalid release timestamp is visible');
SELECT is(pg_temp.metric(pg_temp.lab_data(),'lab_overdue')->>'value','1','unreleased overdue order counted independently');
SELECT is((SELECT sum((d->>'secondary')::int) FROM jsonb_array_elements(pg_temp.lab_data()->'daily_series') d),3::bigint,'daily order counts reconcile');
SELECT is((SELECT sum((d->>'primary')::int) FROM jsonb_array_elements(pg_temp.lab_data()->'daily_series') d),1::bigint,'daily release count reconciles');
SELECT is(pg_temp.lab_data()#>>'{breakdowns,lab_priorities,0,released}','1','priority denominator counts eligible releases');
SELECT throws_ok(
  $$SELECT public.api_get_role_analytics('98000000-0000-0000-0000-0000000000f1','lab',14)$$,
  'P0001','not_authorized','other facility refused with existing authorization');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
