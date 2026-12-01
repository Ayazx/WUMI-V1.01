-- Run as the local database owner after migration 0217 and the dev persona seed.
-- psql -X -v ON_ERROR_STOP=1 -d "$LOCAL_DEMO_DATABASE_URL" -f scripts/seed_chronic_care_plans_demo.sql
BEGIN;

-- Check the fixture bindings before assuming the demo doctor's role.
DO $fixtures$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM public.patients AS p
    JOIN auth.users AS u ON u.id = p.user_id
    WHERE p.id = 'e0000000-0000-0000-0000-0000000000d1'
      AND public.patient_root(p.id) = p.id
      AND u.id = 'd0000000-0000-0000-0000-000000000001'
      AND u.email = 'patient@wumihealth.dev'
  ) OR NOT EXISTS (
    SELECT 1
    FROM public.facility_memberships AS m
    JOIN auth.users AS u ON u.id = m.user_id
    WHERE m.facility_id = '00000000-0000-0000-0000-0000000000c1'
      AND m.role = 'doctor'
      AND u.id = 'd0000000-0000-0000-0000-000000000002'
      AND u.email = 'doctor@wumihealth.dev'
  ) THEN
    RAISE EXCEPTION 'Expected Wumi dev patient, clinic, and doctor fixtures are required';
  END IF;
END;
$fixtures$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"d0000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);

-- Serialize invocations so two demo imports cannot create duplicate plans.
SELECT pg_catalog.pg_advisory_xact_lock(217, 1);
DO $seed$
DECLARE
  v_patient CONSTANT uuid := 'e0000000-0000-0000-0000-0000000000d1';
  v_clinic  CONSTANT uuid := '00000000-0000-0000-0000-0000000000c1';
  v_title   CONSTANT text := 'Demo diabetes follow-up';
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.chronic_care_plans
    WHERE patient_id = v_patient AND facility_id = v_clinic
      AND authored_by = (SELECT auth.uid()) AND title = v_title
  ) THEN
    PERFORM public.api_create_care_plan(
      p_patient_id        => v_patient,
      p_facility_id       => v_clinic,
      p_title             => v_title,
      p_category          => 'diabetes',
      p_target_metric     => 'HbA1c',
      p_target_value      => '< 7.0 %',
      p_care_instructions => 'Bring the glucose log to the next scheduled visit.',
      p_condition_code    => 'E11.9',
      p_current_value     => '7.4 %'
    );
  END IF;
END;
$seed$;

COMMIT;
