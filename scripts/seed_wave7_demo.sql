-- Run as the local database owner after migration 0219 and the Wumi dev persona seed.
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT pg_catalog.pg_advisory_xact_lock(219, 1);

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
DO $seed$
DECLARE
  v_patient CONSTANT uuid := 'e0000000-0000-0000-0000-0000000000d1';
  v_clinic  CONSTANT uuid := '00000000-0000-0000-0000-0000000000c1';
  v_doctor  CONSTANT uuid := 'd0000000-0000-0000-0000-000000000002';
  v_cert record;
BEGIN
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_doctor, 'role', 'authenticated', 'aal', 'aal2'
  )::text, true);

  FOR v_cert IN
    SELECT * FROM (VALUES
      ('medical_fitness', 'Medical fitness for routine duties',
       'At today''s assessment the patient was fit to resume routine duties.',
       CURRENT_DATE, NULL::date),
      ('sick_leave', 'Three-day medical leave',
       'The patient was assessed and advised to take three calendar days of medical rest.',
       CURRENT_DATE - 3, CURRENT_DATE - 1)
    ) AS c(kind, title, summary, valid_from, valid_until)
  LOOP
    -- Preserve the original verification code, validity dates and any later revocation.
    IF NOT EXISTS (
      SELECT 1 FROM public.medical_certificates AS mc
      WHERE mc.patient_id = v_patient AND mc.facility_id = v_clinic
        AND mc.issued_by = v_doctor AND mc.certificate_type = v_cert.kind
        AND mc.title = v_cert.title AND mc.summary_text = v_cert.summary
    ) THEN
      PERFORM public.api_issue_medical_certificate(
        v_patient, v_clinic, v_cert.kind, v_cert.title, v_cert.summary,
        v_cert.valid_from, v_cert.valid_until
      );
    END IF;
  END LOOP;
END;
$seed$;

COMMIT;
