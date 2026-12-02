-- Run as the local database owner after migration 0220 and the dev persona seed.
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT pg_catalog.pg_advisory_xact_lock(220, 1);

DO $seed$
DECLARE
  v_parent CONSTANT uuid := 'd0000000-0000-0000-0000-000000000001';
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM auth.users AS u WHERE u.id = v_parent
  ) THEN
    RAISE EXCEPTION 'Expected Wumi dev patient fixture is required';
  END IF;

  -- The owner can see historical links even after the parent loses chart access.
  IF NOT EXISTS (
    SELECT 1 FROM public.patient_relationships AS r
    JOIN public.patients AS p ON p.id = r.patient_id
    WHERE r.proxy_user_id = v_parent AND r.relationship = 'child'
      AND p.given_name = 'Amina' AND p.family_name = 'Patient'
      AND p.birth_date = DATE '2021-05-14'
  ) THEN
    SET LOCAL ROLE authenticated;
    PERFORM set_config('request.jwt.claims', jsonb_build_object(
      'sub', v_parent, 'role', 'authenticated', 'aal', 'aal1'
    )::text, true);
    PERFORM public.api_create_dependent_patient(
      'Amina', 'Patient', 'female', DATE '2021-05-14', 'child'
    );
  END IF;
END;
$seed$;

COMMIT;
