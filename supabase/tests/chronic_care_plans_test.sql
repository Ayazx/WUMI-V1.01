-- Chronic care plans (0217). All actors, plans and audit records roll back.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(47);

-- A and B treat the same patient. C treats a different patient.
CREATE TEMP TABLE cp_fixture ON COMMIT DROP AS SELECT
  'cc170100-0000-0000-0000-000000000001'::uuid AS doctor_a,
  'cc170100-0000-0000-0000-000000000002'::uuid AS doctor_b,
  'cc170100-0000-0000-0000-000000000003'::uuid AS doctor_c,
  'cc170100-0000-0000-0000-000000000004'::uuid AS patient_user,
  'cc170200-0000-0000-0000-000000000001'::uuid AS clinic_a,
  'cc170200-0000-0000-0000-000000000002'::uuid AS clinic_b,
  'cc170200-0000-0000-0000-000000000003'::uuid AS clinic_c,
  'cc170300-0000-0000-0000-000000000001'::uuid AS patient_a,
  'cc170300-0000-0000-0000-000000000002'::uuid AS patient_c,
  'cc170300-0000-0000-0000-000000000099'::uuid AS missing_id,
  NULL::uuid AS plan_a, NULL::uuid AS plan_b, NULL::uuid AS plan_c,
  NULL::jsonb AS last_update;
GRANT SELECT, UPDATE ON pg_temp.cp_fixture TO authenticated;

INSERT INTO auth.users (instance_id, id, aud, role, email)
SELECT '00000000-0000-0000-0000-000000000000', u.id,
       'authenticated', 'authenticated', u.email
FROM pg_temp.cp_fixture f
CROSS JOIN LATERAL (VALUES
  (f.doctor_a, 'cp_doctor_a@test.wumi'), (f.doctor_b, 'cp_doctor_b@test.wumi'),
  (f.doctor_c, 'cp_doctor_c@test.wumi'), (f.patient_user, 'cp_patient@test.wumi')
) u(id, email);

INSERT INTO public.facilities (id, name, type)
SELECT s.id, s.name, 'clinic' FROM pg_temp.cp_fixture f
CROSS JOIN LATERAL (VALUES
  (f.clinic_a, 'Care Plan Clinic A'), (f.clinic_b, 'Care Plan Clinic B'),
  (f.clinic_c, 'Care Plan Clinic C')
) s(id, name);

INSERT INTO public.facility_memberships (user_id, facility_id, role)
SELECT m.user_id, m.facility_id, 'doctor' FROM pg_temp.cp_fixture f
CROSS JOIN LATERAL (VALUES
  (f.doctor_a, f.clinic_a), (f.doctor_b, f.clinic_b), (f.doctor_c, f.clinic_c)
) m(user_id, facility_id);

INSERT INTO public.practitioners (user_id, given_name, family_name, qualification)
SELECT doctor_a, 'Test', 'Clinician', 'MBBS' FROM pg_temp.cp_fixture;

INSERT INTO public.patients
  (id, user_id, app_id, given_name, family_name, gender, birth_date, managing_organization)
SELECT p.id, p.user_id, authz.issue_app_id(), 'Test', p.surname,
       'female', DATE '1991-01-01', p.facility
FROM pg_temp.cp_fixture f
CROSS JOIN LATERAL (VALUES
  (f.patient_a, f.patient_user, 'Shared', f.clinic_a),
  (f.patient_c, NULL::uuid, 'Separate', f.clinic_c)
) p(id, user_id, surname, facility);

INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
SELECT gen_random_uuid(), e.patient_id, e.facility_id, 'in-progress', 'AMB', now(), e.doctor
FROM pg_temp.cp_fixture f
CROSS JOIN LATERAL (VALUES
  (f.patient_a, f.clinic_a, f.doctor_a), (f.patient_a, f.clinic_b, f.doctor_b),
  (f.patient_c, f.clinic_c, f.doctor_c)
) e(patient_id, facility_id, doctor);

-- Catalog and privileges
SELECT columns_are('public', 'chronic_care_plans', ARRAY[
  'id', 'patient_id', 'facility_id', 'authored_by', 'title', 'condition_code',
  'category', 'status', 'target_metric', 'target_value', 'current_value',
  'review_interval_days', 'next_review_date', 'care_instructions', 'created_at', 'updated_at'
], 'table exposes the locked care-plan columns');

SELECT ok(relrowsecurity AND relforcerowsecurity, 'RLS is enabled and forced')
FROM pg_catalog.pg_class WHERE oid = 'public.chronic_care_plans'::regclass;

SELECT ok(
  has_table_privilege('authenticated', 'public.chronic_care_plans', 'SELECT')
  AND NOT has_table_privilege('authenticated', 'public.chronic_care_plans',
                              'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  AND NOT has_table_privilege('anon', 'public.chronic_care_plans',
                              'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER'),
  'authenticated has read-only table access and anon has none');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_catalog.pg_trigger
  WHERE tgrelid = 'public.chronic_care_plans'::regclass AND NOT tgisinternal
    AND tgfoid = 'authz.audit_row()'::regprocedure AND tgenabled IN ('O','A')
    AND tgtype = 29 -- AFTER EACH ROW INSERT, UPDATE, DELETE
), 'all row mutations are audited');
SELECT ok(EXISTS (
  SELECT 1 FROM pg_catalog.pg_trigger
  WHERE tgrelid = 'public.chronic_care_plans'::regclass AND NOT tgisinternal
    AND tgfoid = 'authz.rate_limit_write()'::regprocedure AND tgenabled IN ('O','A')
    AND tgtype = 23 -- BEFORE EACH ROW INSERT, UPDATE
), 'writes are rate-limited by an enabled trigger');

CREATE TEMP TABLE cp_rpc (fn regprocedure, result regtype, defaults int) ON COMMIT DROP;
INSERT INTO cp_rpc VALUES
  ('public.api_create_care_plan(uuid,uuid,text,text,text,text,text,text,text,integer,date)', 'uuid', 4),
  ('public.api_list_patient_care_plans(uuid,uuid)', 'jsonb', 1),
  ('public.api_list_my_care_plans()', 'jsonb', 0),
  ('public.api_update_care_plan(uuid,uuid,text,text,date,text)', 'jsonb', 4);
SELECT ok(bool_and(
  p.prorettype = r.result AND NOT p.proretset AND p.pronargdefaults = r.defaults
  AND p.provolatile = 'v' AND p.prosecdef AND l.lanname = 'plpgsql'
  AND EXISTS (SELECT 1 FROM unnest(p.proconfig) cfg WHERE cfg IN ('search_path=""','search_path='))
  AND p.prosrc ~* 'perform[[:space:]]+authz[.]rate_limit[[:space:]]*[(]'
), 'all four RPCs have the required return types, defaults, security settings and direct limiter')
FROM cp_rpc r JOIN pg_catalog.pg_proc p ON p.oid = r.fn
JOIN pg_catalog.pg_language l ON l.oid = p.prolang;

SELECT ok(bool_and(
  has_function_privilege('authenticated', p.oid, 'EXECUTE')
  AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
  AND NOT EXISTS (
    SELECT 1 FROM aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
    WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'
  )
), 'only signed-in client roles may call the four RPCs')
FROM cp_rpc r JOIN pg_catalog.pg_proc p ON p.oid = r.fn;

-- Exercise the authentication checks inside each RPC as a granted role with no JWT subject.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{}', true);
SELECT throws_ok($$SELECT public.api_create_care_plan(NULL,NULL,'Goal','general','A','B','Follow up soon')$$,
  'P0001', 'not_authenticated', 'create requires a subject');
SELECT throws_ok($$SELECT public.api_list_patient_care_plans(NULL)$$,
  'P0001', 'not_authenticated', 'patient list requires a subject');
SELECT throws_ok($$SELECT public.api_list_my_care_plans()$$,
  'P0001', 'not_authenticated', 'self list requires a subject');
SELECT throws_ok($$SELECT public.api_update_care_plan(NULL,NULL)$$,
  'P0001', 'not_authenticated', 'update requires a subject');

-- Seed real peer plans via the write RPC under different doctor identities.
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', doctor_b, 'role','authenticated')::text, true)
FROM pg_temp.cp_fixture;
UPDATE pg_temp.cp_fixture SET plan_b = public.api_create_care_plan(
  patient_a, clinic_b, 'Clinic B goal', 'general', 'Score', 'Goal B', 'Review the recent log.');
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', doctor_c, 'role','authenticated')::text, true)
FROM pg_temp.cp_fixture;
UPDATE pg_temp.cp_fixture SET plan_c = public.api_create_care_plan(
  patient_c, clinic_c, 'Separate patient goal', 'general', 'Score', 'Goal C', 'Review the recent log.');

SELECT set_config('request.jwt.claims', jsonb_build_object('sub', doctor_a, 'role','authenticated')::text, true)
FROM pg_temp.cp_fixture;
SELECT throws_ok($$INSERT INTO public.chronic_care_plans DEFAULT VALUES$$,
  '42501', NULL, 'direct INSERT is denied to the clinician');
SELECT throws_ok($$SELECT public.api_create_care_plan(patient_a,clinic_b,'Shared goal','general',
    'Score','Goal','Review at next visit.') FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'clinician cannot create a plan for another clinic');
SELECT throws_ok($$SELECT public.api_create_care_plan(patient_c,clinic_a,'Unrelated goal','general',
    'Score','Goal','Review at next visit.') FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'staff membership does not grant write access to an unrelated patient');
SELECT throws_ok($$SELECT public.api_create_care_plan(missing_id,clinic_a,NULL,NULL,
    NULL,NULL,NULL) FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'missing patient gives the same refusal ahead of field validation');

SELECT throws_ok($$SELECT public.api_create_care_plan(patient_a,clinic_a,'Goal','unknown',
    'Score','Goal','Review at next visit.') FROM pg_temp.cp_fixture$$,
  'P0001', 'invalid_argument', 'unknown category is rejected');
SELECT throws_ok($$SELECT public.api_create_care_plan(patient_a,clinic_a,'Goal','general',
    'Score','Goal','Review at next visit.', p_review_interval_days => 6) FROM pg_temp.cp_fixture$$,
  'P0001', 'invalid_argument', 'review intervals below seven days are rejected');
SELECT throws_ok($$SELECT public.api_create_care_plan(patient_a,clinic_a,'Goal','general',
    'Score','Goal','Review at next visit.', p_review_interval_days => 366) FROM pg_temp.cp_fixture$$,
  'P0001', 'invalid_argument', 'review intervals above 365 days are rejected');
SELECT throws_ok($$SELECT public.api_create_care_plan(patient_a,clinic_a,'Goal','general',
    'Score','Goal','  short  ') FROM pg_temp.cp_fixture$$,
  'P0001', 'invalid_argument', 'care instructions must contain at least ten characters');

UPDATE pg_temp.cp_fixture SET plan_a = public.api_create_care_plan(
  p_patient_id => patient_a, p_facility_id => clinic_a, p_title => 'Glucose goal',
  p_category => 'diabetes', p_target_metric => 'HbA1c', p_target_value => '< 7.0 %',
  p_care_instructions => 'Record the latest value before review.', p_condition_code => 'E11.9',
  p_current_value => '7.5 %', p_review_interval_days => 7, p_next_review_date => CURRENT_DATE - 1);
SELECT ok(EXISTS (
  SELECT 1 FROM public.chronic_care_plans p WHERE p.id = f.plan_a
    AND p.patient_id = f.patient_a AND p.facility_id = f.clinic_a AND p.authored_by = f.doctor_a
), 'create returns the stored plan id and attributes the plan to the caller')
FROM pg_temp.cp_fixture f;

SELECT is((SELECT array_agg(p.id) FROM public.chronic_care_plans p
            WHERE p.id IN (f.plan_a, f.plan_b, f.plan_c)), ARRAY[f.plan_a],
  'direct SELECT admits only the clinician’s own clinic')
FROM pg_temp.cp_fixture f;
SELECT is(
  public.api_list_patient_care_plans(patient_a),
  public.api_list_patient_care_plans(patient_a, clinic_a),
  'unfiltered clinician list is scoped to the same permitted facility')
FROM pg_temp.cp_fixture;
SELECT is(jsonb_array_length(public.api_list_patient_care_plans(patient_a)), 1,
  'clinician list omits a second clinic’s plan for the same patient') FROM pg_temp.cp_fixture;

-- Compare the entire response. Any additional, missing, mistyped or mislabeled key fails.
SELECT is(public.api_list_patient_care_plans(f.patient_a, f.clinic_a) -> 0,
  jsonb_build_object(
    'id', f.plan_a, 'patient_id', f.patient_a, 'facility_id', f.clinic_a,
    'facility_name', 'Care Plan Clinic A', 'authored_by_name', 'Test Clinician',
    'title', 'Glucose goal', 'condition_code', 'E11.9', 'category', 'diabetes',
    'status', 'active', 'target_metric', 'HbA1c', 'target_value', '< 7.0 %',
    'current_value', '7.5 %', 'review_interval_days', 7, 'next_review_date', CURRENT_DATE - 1,
    'care_instructions', 'Record the latest value before review.', 'is_overdue', true,
    'created_at', p.created_at, 'updated_at', p.updated_at),
  'active overdue plan has the exact 18-key JSON envelope and joined names')
FROM pg_temp.cp_fixture f LEFT JOIN public.chronic_care_plans p ON p.id = f.plan_a;

SELECT throws_ok($$SELECT public.api_list_patient_care_plans(patient_a,clinic_b) FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'a treating clinician cannot request a foreign facility');
SELECT throws_ok($$SELECT public.api_list_patient_care_plans(patient_c) FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'unfiltered list refuses an unrelated patient');
SELECT throws_ok($$SELECT public.api_list_patient_care_plans(missing_id) FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'unfiltered list gives the same refusal for a missing patient');
SELECT throws_ok($$SELECT public.api_update_care_plan(plan_b,clinic_a,'nonsense') FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'foreign plan at caller-supplied local clinic is refused before validation');
SELECT throws_ok($$SELECT public.api_update_care_plan(missing_id,clinic_a,'nonsense') FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'unknown plan gets the same update refusal');
SELECT throws_ok($$SELECT public.api_update_care_plan(plan_b,clinic_b,'completed') FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'a treating clinician cannot update a plan at another facility');
SELECT throws_ok($$SELECT public.api_update_care_plan(plan_a,clinic_a,'paused') FROM pg_temp.cp_fixture$$,
  'P0001', 'invalid_argument', 'unknown status is rejected on an authorized plan');
SELECT throws_ok($$SELECT public.api_update_care_plan(plan_a,clinic_a,p_care_instructions => 'short')
    FROM pg_temp.cp_fixture$$,
  'P0001', 'invalid_argument', 'update enforces the care-instruction length');

-- Patch progress, then complete a plan whose review date is in the past.
UPDATE pg_temp.cp_fixture SET last_update = public.api_update_care_plan(
  plan_a, clinic_a, p_current_value => '7.1 %', p_next_review_date => CURRENT_DATE);
SELECT ok(last_update @> '{"status":"active","current_value":"7.1 %","is_overdue":false,
  "target_value":"< 7.0 %","care_instructions":"Record the latest value before review."}'::jsonb
  AND last_update ->> 'next_review_date' = CURRENT_DATE::text,
  'update preserves omitted fields and an active plan due today is not overdue')
FROM pg_temp.cp_fixture;
SELECT is(last_update, public.api_list_patient_care_plans(patient_a, clinic_a) -> 0,
  'update returns the full persisted plan in the list envelope') FROM pg_temp.cp_fixture;

UPDATE pg_temp.cp_fixture SET last_update = public.api_update_care_plan(
  plan_a, clinic_a, p_status => 'on_hold', p_next_review_date => CURRENT_DATE - 1);
SELECT ok(last_update @> '{"status":"on_hold","is_overdue":false}'::jsonb,
  'held plans are not overdue even after their review date') FROM pg_temp.cp_fixture;
UPDATE pg_temp.cp_fixture SET last_update = public.api_update_care_plan(plan_a, clinic_a, 'active');
SELECT ok(last_update @> '{"status":"active","is_overdue":true}'::jsonb,
  'resuming a past-due plan restores its overdue flag') FROM pg_temp.cp_fixture;
UPDATE pg_temp.cp_fixture SET last_update = public.api_update_care_plan(
  plan_a, clinic_a, p_status => 'completed', p_care_instructions => 'Keep the final progress log.');
SELECT ok(last_update @> '{"status":"completed","current_value":"7.1 %","is_overdue":false,
  "care_instructions":"Keep the final progress log."}'::jsonb,
  'completion retains progress, persists instructions and clears overdue') FROM pg_temp.cp_fixture;

-- Patient A can see both of their clinics, including the newly completed plan.
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', patient_user, 'role','authenticated')::text, true)
FROM pg_temp.cp_fixture;
SELECT is(
  (SELECT array_agg((item->>'id')::uuid ORDER BY (item->>'id')::uuid)
   FROM jsonb_array_elements(public.api_list_my_care_plans()) AS item),
  (SELECT array_agg(id ORDER BY id) FROM unnest(ARRAY[f.plan_a, f.plan_b]) AS id),
  'patient portal sees exactly their two plans across facilities') FROM pg_temp.cp_fixture f;
SELECT is(public.api_list_patient_care_plans(patient_a), public.api_list_my_care_plans(),
  'patient-scoped and portal lists agree for the patient') FROM pg_temp.cp_fixture;
SELECT is(public.api_list_patient_care_plans(patient_a, clinic_a), jsonb_build_array(last_update),
  'patient can filter by their clinic and sees the exact updated object') FROM pg_temp.cp_fixture;
SELECT ok((public.api_list_patient_care_plans(patient_a, clinic_b) -> 0) @> jsonb_build_object(
  'id', plan_b, 'review_interval_days', 30, 'next_review_date', CURRENT_DATE + 30,
  'current_value', NULL, 'condition_code', NULL, 'is_overdue', false),
  'create defaults schedule review in 30 days and serialize optional values as JSON null')
FROM pg_temp.cp_fixture;
SELECT is((SELECT count(*) FROM public.chronic_care_plans p WHERE p.id IN (f.plan_a, f.plan_b, f.plan_c)),
  2::bigint, 'patient RLS includes both their clinics and excludes the unrelated plan') FROM pg_temp.cp_fixture f;
SELECT throws_ok($$SELECT public.api_list_patient_care_plans(patient_c) FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'patient cannot list another patient’s plans');
SELECT throws_ok($$SELECT public.api_update_care_plan(plan_a,clinic_a,p_current_value => '8 %')
    FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'patient cannot use a clinician update on their own plan');
SELECT throws_ok($$SELECT public.api_create_care_plan(patient_a,clinic_a,'Goal','general',
    'Score','Goal','Review at next visit.') FROM pg_temp.cp_fixture$$,
  'P0001', 'not_authorized', 'patient cannot create a clinician-authored plan');

SELECT set_config('request.jwt.claims', jsonb_build_object('sub', doctor_b, 'role','authenticated')::text, true)
FROM pg_temp.cp_fixture;
SELECT is(public.api_list_my_care_plans(), '[]'::jsonb, 'an active caller without a patient row gets an empty array');

RESET ROLE;
SELECT ok(EXISTS (
  SELECT 1 FROM authz.audit_log a WHERE a.actor_uid = f.doctor_a
    AND a.action = 'READ' AND a.table_name = 'chronic_care_plans'
), 'cross-actor clinician reads leave an audit record') FROM pg_temp.cp_fixture f;
SELECT * FROM finish();
ROLLBACK;
