-- Regression test for migration 0315: locked caregiver cannot read combined proxy intake,
-- while the adolescent self and authorized clinician retain access.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(7);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000', 'd3150000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'teen-0315@example.test'),
  ('00000000-0000-0000-0000-000000000000', 'd3150000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'parent-0315@example.test'),
  ('00000000-0000-0000-0000-000000000000', 'd3150000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'doc-0315@example.test');

INSERT INTO authz.user_coarse_roles (user_id, role, status) VALUES
  ('d3150000-0000-0000-0000-000000000001', 'patient', 'active'),
  ('d3150000-0000-0000-0000-000000000002', 'patient', 'active'),
  ('d3150000-0000-0000-0000-000000000003', 'doctor', 'active')
ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role, status = 'active';

INSERT INTO public.facilities (id, name, timezone) VALUES
  ('d3150000-0000-0000-0000-000000000020', 'Clinic 0315', 'Asia/Karachi');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d3150000-0000-0000-0000-000000000003', 'd3150000-0000-0000-0000-000000000020', 'doctor');

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('d3150000-0000-0000-0000-000000000030', 'd3150000-0000-0000-0000-000000000003', 'Doc', '0315');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, birth_date) VALUES
  ('d3150000-0000-0000-0000-000000000011', 'd3150000-0000-0000-0000-000000000001', 'WMH-FL315TST', 'Teen', 'Fixture', (current_date - interval '15 years')::date);

INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status, adolescent_confidentiality_lock) VALUES
  ('d3150000-0000-0000-0000-000000000011', 'd3150000-0000-0000-0000-000000000002', 'parent', 'active', true);

INSERT INTO public.patient_intake_submissions (patient_id, submitted_by, mode, section_summary, submitted_at) VALUES
  ('d3150000-0000-0000-0000-000000000011', 'd3150000-0000-0000-0000-000000000001', 'self', '{}'::jsonb, now());

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('d3150000-0000-0000-0000-000000000040', 'd3150000-0000-0000-0000-000000000011', 'd3150000-0000-0000-0000-000000000020', 'in-progress', 'AMB', now(), 'd3150000-0000-0000-0000-000000000003');

SELECT ok(
  EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND policyname = 'p_proxy_intake_confidentiality' AND tablename = 'patient_intake_submissions'),
  'RESTRICTIVE p_proxy_intake_confidentiality policy exists on patient_intake_submissions'
);
SELECT ok(
  EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND policyname = 'p_proxy_intake_confidentiality' AND tablename = 'reproductive_history_entries'),
  'RESTRICTIVE p_proxy_intake_confidentiality policy exists on reproductive_history_entries'
);
SELECT ok(
  EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND policyname = 'p_proxy_intake_confidentiality' AND tablename = 'social_history_entries'),
  'RESTRICTIVE p_proxy_intake_confidentiality policy exists on social_history_entries'
);

-- 1. Locked caregiver is denied combined proxy intake read AND direct table SELECT
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d3150000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_my_intake('d3150000-0000-0000-0000-000000000011'::uuid)$$,
  'P0001',
  'proxy_intake_locked',
  'Locked caregiver is denied combined proxy intake read with proxy_intake_locked'
);
SELECT is(
  (SELECT count(*)::int FROM public.patient_intake_submissions WHERE patient_id = 'd3150000-0000-0000-0000-000000000011'::uuid),
  0,
  'Locked caregiver sees 0 rows on direct patient_intake_submissions SELECT'
);

-- 2. Adolescent self retains access
SELECT set_config('request.jwt.claims', '{"sub":"d3150000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_get_my_intake('d3150000-0000-0000-0000-000000000011'::uuid)$$,
  'Adolescent self retains access to own intake'
);

-- 3. Authorized clinician retains access
SELECT set_config('request.jwt.claims', '{"sub":"d3150000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_get_patient_intake('d3150000-0000-0000-0000-000000000011'::uuid, 'd3150000-0000-0000-0000-000000000020'::uuid)$$,
  'Authorized clinician retains access to adolescent intake'
);

SELECT * FROM finish();
ROLLBACK;
