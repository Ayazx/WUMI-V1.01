-- Run as the database owner on the demo database after migration 0221.
BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL TIME ZONE 'UTC';
SELECT pg_catalog.pg_advisory_xact_lock(221, 1);

DO $seed$
DECLARE
  v_patient CONSTANT uuid := 'e0000000-0000-0000-0000-0000000000d1';
  v_clinic CONSTANT uuid := '00000000-0000-0000-0000-0000000000c1';
  v_user uuid;
  v_refill_note CONSTANT text := '3 days remaining before next follow-up visit';
  v_delayed_note CONSTANT text := 'Demo diary: I took this dose later than planned.';
  v_rx uuid;
  v_request_needed boolean;
BEGIN
  SELECT m.id, p.user_id INTO v_rx, v_user
  FROM public.medication_requests AS m
  JOIN public.patients AS p ON p.id = m.patient_id
  WHERE p.id = v_patient AND p.user_id IS NOT NULL AND p.merged_into IS NULL
    AND m.organization_id = v_clinic AND m.status = 'active'
  ORDER BY EXISTS (
    SELECT 1 FROM public.prescription_refill_requests AS r
    WHERE r.medication_request_id = m.id AND r.status = 'requested'
  ) DESC, m.id
  LIMIT 1 FOR UPDATE OF m;
  IF NOT FOUND THEN RETURN; END IF;

  -- The encrypted demo diary entry identifies the whole, atomic seed across dates
  -- and prescriptions, even after someone approves, declines or cancels the refill.
  IF EXISTS (
    SELECT 1 FROM public.medication_adherence_logs AS l
    WHERE l.patient_id = v_patient AND l.logged_by = v_user AND l.status = 'delayed'
      AND l.note_cipher IS NOT NULL AND authz.decrypt_phi(l.note_cipher) = v_delayed_note
  ) THEN RETURN; END IF;

  SELECT NOT EXISTS (
    SELECT 1 FROM public.prescription_refill_requests AS r
    WHERE r.medication_request_id = v_rx
      AND (r.status = 'requested' OR (r.requested_by = v_user
           AND r.patient_note_cipher IS NOT NULL AND authz.decrypt_phi(r.patient_note_cipher) = v_refill_note))
  ) INTO v_request_needed;

  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', v_user, 'role', 'authenticated', 'aal', 'aal1'
  )::text, true);
  IF v_request_needed THEN
    PERFORM public.api_request_prescription_refill(v_rx, v_refill_note);
  END IF;

  PERFORM public.api_log_medication_adherence(v_rx, 'delayed', now() - interval '4 days', v_delayed_note);
  FOR days_ago IN 0..3 LOOP
    PERFORM public.api_log_medication_adherence(v_rx, 'taken', now() - days_ago * interval '1 day');
  END LOOP;
END;
$seed$;

COMMIT;
