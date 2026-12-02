-- Run as the local database owner after migration 0218 and the Wumi dev persona seed.
BEGIN ISOLATION LEVEL READ COMMITTED;
SELECT pg_catalog.pg_advisory_xact_lock(218, 1);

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
  v_patient      CONSTANT uuid := 'e0000000-0000-0000-0000-0000000000d1';
  v_clinic       CONSTANT uuid := '00000000-0000-0000-0000-0000000000c1';
  v_patient_user CONSTANT uuid := 'd0000000-0000-0000-0000-000000000001';
  v_doctor       CONSTANT uuid := 'd0000000-0000-0000-0000-000000000002';
  v_message record;
  v_vaccine record;
  v_parent_id uuid;
  v_message_id uuid;
BEGIN
  FOR v_message IN
    SELECT * FROM (VALUES
      (1, v_patient_user, 'follow_up', 'Should I bring my vaccination card to my follow-up visit?'),
      (2, v_doctor,       'follow_up', 'Yes, please bring your card. We can check it against your clinic record together.'),
      (3, v_patient_user, 'follow_up', 'Thank you. I found the card and will bring it to the clinic.')
    ) AS m(step, sender, category, body)
    ORDER BY m.step
  LOOP
    PERFORM set_config('request.jwt.claims', jsonb_build_object(
      'sub', v_message.sender, 'role', 'authenticated',
      'aal', CASE WHEN v_message.sender = v_doctor THEN 'aal2' ELSE 'aal1' END
    )::text, true);

    -- Recover each original reply target when this thread has already been seeded.
    SELECT id INTO v_message_id
    FROM public.care_messages
    WHERE patient_id = v_patient AND facility_id = v_clinic
      AND sender_user_id = v_message.sender AND body = v_message.body
      AND category = v_message.category AND reply_to_id IS NOT DISTINCT FROM v_parent_id
    ORDER BY created_at, id
    LIMIT 1;
    IF NOT FOUND THEN
      v_message_id := public.api_send_care_message(
        v_patient, v_clinic, v_message.body, v_message.category, v_parent_id
      );
    END IF;
    v_parent_id := v_message_id;
  END LOOP;

  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_doctor, 'role', 'authenticated', 'aal', 'aal2'
  )::text, true);

  FOR v_vaccine IN
    SELECT * FROM (VALUES
      ('CVX-08',  'Hepatitis B',         3, CURRENT_DATE - 720, 'WUMI-DEMO-HB-03',  'left_deltoid',  NULL::date),
      ('CVX-141', 'Seasonal Influenza',  1, CURRENT_DATE - 351, 'WUMI-DEMO-FLU-01', 'right_deltoid', CURRENT_DATE + 14),
      ('CVX-190', 'Typhoid TCV',         1, CURRENT_DATE - 120, 'WUMI-DEMO-TCV-01', 'left_deltoid',  NULL::date)
    ) AS v(code, name, dose, administered, lot, site, due)
  LOOP
    -- Fixed demo lots identify the original doses even after their due dates pass.
    IF NOT EXISTS (
      SELECT 1 FROM public.patient_immunizations
      WHERE patient_id = v_patient AND facility_id = v_clinic
        AND vaccine_code = v_vaccine.code AND dose_number = v_vaccine.dose
        AND lot_number = v_vaccine.lot
    ) THEN
      PERFORM public.api_record_immunization(
        v_patient, v_clinic, v_vaccine.code, v_vaccine.name, v_vaccine.dose,
        v_vaccine.administered, v_vaccine.lot, v_vaccine.site, v_vaccine.due
      );
    END IF;
  END LOOP;
END;
$seed$;

COMMIT;
