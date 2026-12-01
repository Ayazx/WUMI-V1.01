-- 20261201000212_pharmacy_safety_hold.sql pgTAP test suite:
-- api_place_medication_safety_hold, dispense blocked while hold active (both via RPC
-- and table-level backstop), api_override_medication_safety_hold bad password refusal +
-- short reason refusal + valid step-up override, api_list_medication_safety_holds, and
-- override consumption on dispense.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(13);

-- Fixtures (prefix 94...): Simvastatin (36567) + Clarithromycin (21212) = curated contraindicated DDI.
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-000000000000', '94000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'psh_pharm_a@test.wumi',
     extensions.crypt('HoldPharmA9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000', '94000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'psh_pharm_b@test.wumi',
     extensions.crypt('HoldPharmB9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000', '94000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'psh_doc@test.wumi', NULL),
  ('00000000-0000-0000-0000-000000000000', '94000000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'psh_pat@test.wumi', NULL);

INSERT INTO public.facilities (id, name, type) VALUES
  ('94000000-0000-0000-0000-0000000000f1', 'Safety Hold Pharmacy A', 'pharmacy'),
  ('94000000-0000-0000-0000-0000000000f2', 'Safety Hold Pharmacy B', 'pharmacy'),
  ('94000000-0000-0000-0000-0000000000f9', 'Safety Hold Clinic',     'clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('94000000-0000-0000-0000-000000000001', '94000000-0000-0000-0000-0000000000f1', 'pharmacist'),
  ('94000000-0000-0000-0000-000000000002', '94000000-0000-0000-0000-0000000000f2', 'pharmacist'),
  ('94000000-0000-0000-0000-000000000003', '94000000-0000-0000-0000-0000000000f9', 'doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('94000000-0000-0000-0000-0000000000b1', '94000000-0000-0000-0000-000000000004', authz.issue_app_id(), 'Hold', 'Patient', 'male', '1970-04-11');

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('94000000-0000-0000-0000-0000000000e1', '94000000-0000-0000-0000-0000000000b1', '94000000-0000-0000-0000-0000000000f9',
   'in-progress', 'AMB', now(), '94000000-0000-0000-0000-000000000003');

-- Patient is on active Simvastatin (36567); Pharmacy A claims Clarithromycin (21212)
INSERT INTO public.medication_requests (
  id, patient_id, organization_id, encounter_id, status, intent,
  medication_code_system, medication_code_code, medication_code_display,
  dispense_quantity, refills_allowed, accepted_by, accepted_by_org, accepted_at, authored_on
) VALUES
  ('94000000-0000-0000-0000-000000000101', '94000000-0000-0000-0000-0000000000b1', '94000000-0000-0000-0000-0000000000f9', '94000000-0000-0000-0000-0000000000e1',
   'active', 'order', 'http://www.nlm.nih.gov/research/umls/rxnorm', '36567', 'Simvastatin',
   30, 0, NULL, NULL, NULL, now() - interval '1 day'),
  ('94000000-0000-0000-0000-000000000102', '94000000-0000-0000-0000-0000000000b1', '94000000-0000-0000-0000-0000000000f9', '94000000-0000-0000-0000-0000000000e1',
   'active', 'order', 'http://www.nlm.nih.gov/research/umls/rxnorm', '21212', 'Clarithromycin',
   14, 0, '94000000-0000-0000-0000-000000000001', '94000000-0000-0000-0000-0000000000f1', now(), now());

-- (1) Non-holding Pharmacy B pharmacist cannot place a safety hold
SELECT set_config('request.jwt.claims', '{"sub":"94000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_place_medication_safety_hold('94000000-0000-0000-0000-000000000102', '94000000-0000-0000-0000-0000000000f2')$$,
  'P0001', 'not_authorized',
  '(1) non-holding pharmacist cannot place a safety hold'
);

-- Switch to holding Pharmacist A
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"94000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

-- (2) api_place_medication_safety_hold places active hold for contraindicated pair
SELECT set_config('test.hold_res',
  public.api_place_medication_safety_hold(
    '94000000-0000-0000-0000-000000000102',
    '94000000-0000-0000-0000-0000000000f1'
  )::text, true);

SELECT ok(
  (current_setting('test.hold_res')::jsonb ->> 'hold')::boolean = true
  AND (current_setting('test.hold_res')::jsonb ->> 'status') = 'active'
  AND (current_setting('test.hold_res')::jsonb ->> 'already_held')::boolean = false
  AND jsonb_array_length(current_setting('test.hold_res')::jsonb -> 'findings') >= 1,
  '(2) api_place_medication_safety_hold creates an active hold with contraindicated finding'
);

-- (3) Calling api_place_medication_safety_hold again is idempotent (already_held=true)
SELECT ok(
  (public.api_place_medication_safety_hold('94000000-0000-0000-0000-000000000102', '94000000-0000-0000-0000-0000000000f1') ->> 'already_held')::boolean = true,
  '(3) repeated api_place_medication_safety_hold reports already_held=true'
);

-- (4) Dispense via RPC is blocked while hold is active without override
SELECT throws_ok(
  $$SELECT public.api_dispense_medication(
      p_medication_request_id := '94000000-0000-0000-0000-000000000102',
      p_quantity_value := 14, p_quantity_unit := 'tablet',
      p_stepup_password := 'HoldPharmA9!')$$,
  'P0001', 'contraindicated_blocked',
  '(4) api_dispense_medication raises contraindicated_blocked without an override'
);

-- (5) Table-level trigger backstop blocks direct completed dispense while hold is active
RESET ROLE;
SELECT throws_ok(
  $$INSERT INTO public.medication_dispenses (patient_id, organization_id, medication_request_id, status, quantity_value, quantity_unit, fill_number)
    VALUES ('94000000-0000-0000-0000-0000000000b1', '94000000-0000-0000-0000-0000000000f1', '94000000-0000-0000-0000-000000000102', 'completed', 14, 'tablet', 1)$$,
  'P0001', 'safety_hold_active',
  '(5) table trigger blocks completed medication_dispenses insert while safety hold is active'
);

-- Switch back to Pharmacist A for override checks
SELECT set_config('request.jwt.claims', '{"sub":"94000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

-- (6) Bad step-up password refused (reauth_required)
SELECT throws_ok(
  $$SELECT public.api_override_medication_safety_hold(
      (current_setting('test.hold_res')::jsonb ->> 'hold_id')::uuid,
      '94000000-0000-0000-0000-0000000000f1',
      'prescriber_confirmed',
      'Spoke directly with Dr. Prescriber; statin held for 7 days during macrolide course.',
      'WrongPassword123!')$$,
  'P0001', 'reauth_required',
  '(6) bad step-up password raises reauth_required'
);

-- (7) Short written justification (< 20 chars) refused
SELECT throws_ok(
  $$SELECT public.api_override_medication_safety_hold(
      (current_setting('test.hold_res')::jsonb ->> 'hold_id')::uuid,
      '94000000-0000-0000-0000-0000000000f1',
      'prescriber_confirmed',
      'doctor said ok',
      'HoldPharmA9!')$$,
  'P0001', 'override_reason_required',
  '(7) override reason shorter than 20 chars raises override_reason_required'
);

-- (8) Invalid coded_reason refused
SELECT throws_ok(
  $$SELECT public.api_override_medication_safety_hold(
      (current_setting('test.hold_res')::jsonb ->> 'hold_id')::uuid,
      '94000000-0000-0000-0000-0000000000f1',
      'patient_insisted',
      'Spoke directly with Dr. Prescriber; statin held for 7 days during macrolide course.',
      'HoldPharmA9!')$$,
  'P0001', 'invalid_override_reason',
  '(8) invalid coded_reason raises invalid_override_reason'
);

-- (9) Valid step-up override succeeds
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_override_medication_safety_hold(
        (current_setting('test.hold_res')::jsonb ->> 'hold_id')::uuid,
        '94000000-0000-0000-0000-0000000000f1',
        'prescriber_confirmed',
        'Spoke directly with Dr. Prescriber; statin held for 7 days during macrolide course.',
        'HoldPharmA9!'
      ) AS j
    )
    SELECT (j ->> 'overridden')::boolean = true
       AND (j ->> 'override_expires_at')::timestamptz > now()
    FROM r
  ),
  '(9) valid step-up override transitions hold to overridden'
);

-- (10) api_list_medication_safety_holds lists overridden hold with decrypted reason
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_list_medication_safety_holds('94000000-0000-0000-0000-0000000000f1', 'open', 50) AS j
    )
    SELECT (j ->> 'count')::int = 1
       AND (j -> 'items' -> 0 ->> 'status') = 'overridden'
       AND (j -> 'items' -> 0 -> 'override' ->> 'coded_reason') = 'prescriber_confirmed'
       AND (j -> 'items' -> 0 -> 'override' ->> 'reason') = 'Spoke directly with Dr. Prescriber; statin held for 7 days during macrolide course.'
       AND (j -> 'items' -> 0 -> 'override' ->> 'usable')::boolean = true
    FROM r
  ),
  '(10) api_list_medication_safety_holds returns open overridden hold with decrypted reason'
);

-- (11) Non-member Pharmacy B pharmacist cannot list Pharmacy A holds
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"94000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_list_medication_safety_holds('94000000-0000-0000-0000-0000000000f1', 'open', 50)$$,
  'P0001', 'not_authorized',
  '(11) pharmacist from Pharmacy B cannot list Pharmacy A holds'
);

-- (12) With live override + interaction_ack, api_dispense_medication succeeds
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"94000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT ok(
  (
    WITH ack AS (
      SELECT jsonb_agg(jsonb_build_object('finding_id', f ->> 'finding_id', 'coded_reason', 'prescriber_reviewed')) AS a
      FROM jsonb_array_elements(current_setting('test.hold_res')::jsonb -> 'findings') f
    ),
    res AS (
      SELECT public.api_dispense_medication(
        p_medication_request_id     := '94000000-0000-0000-0000-000000000102',
        p_quantity_value            := 14,
        p_quantity_unit             := 'tablet',
        p_interaction_ack           := (SELECT a FROM ack),
        p_interaction_override_note := 'Statin paused for 7 days per prescriber confirmation.',
        p_stepup_password           := 'HoldPharmA9!'
      ) AS j
    )
    SELECT (j ->> 'dispense_id') IS NOT NULL
    FROM res
  ),
  '(12) api_dispense_medication succeeds after valid safety-hold override'
);

-- (13) Completing dispense consumes the override (status -> dispensed, dispense_id populated)
RESET ROLE;
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.medication_safety_holds h
    WHERE h.id = (current_setting('test.hold_res')::jsonb ->> 'hold_id')::uuid
      AND h.status = 'dispensed'
      AND h.dispense_id IS NOT NULL
      AND h.resolved_at IS NOT NULL
  ),
  '(13) trg_medication_dispenses_consume_override marks hold dispensed and links dispense_id'
);

SELECT * FROM finish();
ROLLBACK;
