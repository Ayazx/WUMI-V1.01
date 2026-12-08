-- Cross-facility clinical referrals pgTAP suite (20261202000216_clinical_referrals.sql).
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(32);

-- ── Fixtures ──────────────────────────────────────────────────────────────────
-- Users:
--   cr_doc_a   (fa00...01): doctor at Facility A
--   cr_doc_b   (fa00...02): doctor at Facility B
--   cr_doc_c   (fa00...03): doctor at Facility C (foreign tenant)
--   cr_pat_u   (fa00...04): patient user linked to Patient 1
--   cr_nopat_u (fa00...05): authenticated user with NO patient row
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'cr_doc_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'cr_doc_b@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'cr_doc_c@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'cr_pat_u@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', 'fa000000-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 'cr_nopat@test.wumi');

UPDATE public.profiles SET display_name = 'Dr. Amina Khan' WHERE id = 'fa000000-0000-0000-0000-000000000001';

INSERT INTO public.facilities (id, name, type) VALUES
  ('fb000000-0000-0000-0000-000000000001', 'Referral Clinic A',   'clinic'),
  ('fb000000-0000-0000-0000-000000000002', 'Referral Hospital B', 'hospital'),
  ('fb000000-0000-0000-0000-000000000003', 'Foreign Clinic C',    'clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('fa000000-0000-0000-0000-000000000001', 'fb000000-0000-0000-0000-000000000001', 'doctor'),
  ('fa000000-0000-0000-0000-000000000002', 'fb000000-0000-0000-0000-000000000002', 'doctor'),
  ('fa000000-0000-0000-0000-000000000003', 'fb000000-0000-0000-0000-000000000003', 'doctor');

INSERT INTO public.practitioners (user_id, given_name, family_name, qualification) VALUES
  ('fa000000-0000-0000-0000-000000000001', 'Amina', 'Khan', 'MBBS, FCPS');

-- Patients:
--   p1 (fc00...01): linked to cr_pat_u, consented to Facility A + active encounter at A
--   p2 (fc00...02): NO consent/encounter with Facility A (unauthorized patient test)
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date, managing_organization) VALUES
  ('fc000000-0000-0000-0000-000000000001', 'fa000000-0000-0000-0000-000000000004', authz.issue_app_id(), 'Tariq', 'Jamil', 'male', '1984-05-11', 'fb000000-0000-0000-0000-000000000001'),
  ('fc000000-0000-0000-0000-000000000002', NULL,                                   authz.issue_app_id(), 'Nadia', 'Raza',  'female', '1992-08-22', 'fb000000-0000-0000-0000-000000000003');

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('fd000000-0000-0000-0000-000000000001', 'fc000000-0000-0000-0000-000000000001', 'fb000000-0000-0000-0000-000000000001', 'in-progress', 'AMB', now(), 'fa000000-0000-0000-0000-000000000001');

-- ── (1)-(4) Unauthenticated refusals & privilege checks ───────────────────────
SELECT ok(
  NOT has_function_privilege('anon',   'public.api_create_clinical_referral(uuid,uuid,text,text,text,uuid,uuid,text)', 'EXECUTE')
  AND NOT has_function_privilege('public', 'public.api_list_facility_referrals(uuid,text,text)', 'EXECUTE')
  AND NOT has_function_privilege('anon',   'public.api_list_my_referrals()', 'EXECUTE')
  AND NOT has_function_privilege('anon',   'public.api_update_referral_status(uuid,uuid,text,text)', 'EXECUTE'),
  '(1) PUBLIC/anon have zero EXECUTE privilege on all 4 referral RPCs'
);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{}', true);

SELECT throws_ok(
  $$SELECT public.api_create_clinical_referral(
      'fc000000-0000-0000-0000-000000000001',
      'fb000000-0000-0000-0000-000000000001',
      'Cardiology', 'Persistent chest discomfort on exertion')$$,
  'P0001', 'not_authenticated',
  '(2) unauthenticated api_create_clinical_referral raises not_authenticated'
);

SELECT throws_ok(
  $$SELECT public.api_list_facility_referrals('fb000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authenticated',
  '(3) unauthenticated api_list_facility_referrals raises not_authenticated'
);

SELECT throws_ok(
  $$SELECT public.api_list_my_referrals()$$,
  'P0001', 'not_authenticated',
  '(4) unauthenticated api_list_my_referrals raises not_authenticated'
);

SELECT throws_ok(
  $$SELECT public.api_update_referral_status(
      '99999999-9999-9999-9999-999999999999',
      'fb000000-0000-0000-0000-000000000001',
      'cancelled')$$,
  'P0001', 'not_authenticated',
  '(5) unauthenticated api_update_referral_status raises not_authenticated'
);

-- ── (6) Direct table write refusal ────────────────────────────────────────────
SELECT set_config('request.jwt.claims', '{"sub":"fa000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$INSERT INTO public.clinical_referrals (patient_id, from_facility_id, referring_user_id, target_specialty, reason_text)
    VALUES ('fc000000-0000-0000-0000-000000000001','fb000000-0000-0000-0000-000000000001','fa000000-0000-0000-0000-000000000001','Cardiology','Direct insert attempt should fail')$$,
  '42501', NULL,
  '(6) direct INSERT on clinical_referrals by authenticated fails with 42501'
);

-- ── (7)-(11) api_create_clinical_referral validation & authorization ──────────
SELECT throws_ok(
  $$SELECT public.api_create_clinical_referral(
      'fc000000-0000-0000-0000-000000000001',
      'fb000000-0000-0000-0000-000000000002',
      'Cardiology', 'Cross-tenant facility spoofing attempt')$$,
  'P0001', 'not_authorized',
  '(7) doctor at A cannot create referral from facility B'
);

SELECT throws_ok(
  $$SELECT public.api_create_clinical_referral(
      'fc000000-0000-0000-0000-000000000002',
      'fb000000-0000-0000-0000-000000000001',
      'Cardiology', 'Unauthorized patient without consent or encounter')$$,
  'P0001', 'not_authorized',
  '(8) doctor at A cannot create referral for patient without access'
);

SELECT throws_ok(
  $$SELECT public.api_create_clinical_referral(
      '99999999-9999-9999-9999-999999999999',
      'fb000000-0000-0000-0000-000000000001',
      'Cardiology', 'Non-existent patient id must be 0-leak')$$,
  'P0001', 'not_authorized',
  '(9) missing patient raises identical not_authorized (0-leak)'
);

SELECT throws_ok(
  $$SELECT public.api_create_clinical_referral(
      'fc000000-0000-0000-0000-000000000001',
      'fb000000-0000-0000-0000-000000000001',
      'Cardiology', 'Too short', 'routine')$$,
  'P0001', 'invalid_argument',
  '(10) reason_text shorter than 10 chars raises invalid_argument'
);

SELECT throws_ok(
  $$SELECT public.api_create_clinical_referral(
      'fc000000-0000-0000-0000-000000000001',
      'fb000000-0000-0000-0000-000000000001',
      'Cardiology', 'Valid clinical reason over ten characters', 'critical')$$,
  'P0001', 'invalid_argument',
  '(11) invalid priority raises invalid_argument'
);

-- Create 3 referrals from Facility A for Patient 1:
--   ref_stat:    directed A -> B, priority = stat
--   ref_urgent:  directed A -> B, priority = urgent (will be cancelled by A)
--   ref_open:    open A -> NULL,  priority = routine (will be completed by A)
SELECT set_config('test.ref_open',
  public.api_create_clinical_referral(
    'fc000000-0000-0000-0000-000000000001',
    'fb000000-0000-0000-0000-000000000001',
    'Endocrinology',
    'Routine diabetes management follow-up and insulin titration review.',
    'routine',
    NULL,
    'fd000000-0000-0000-0000-000000000001',
    'Latest HbA1c 7.9%'
  )::text, true);

SELECT set_config('test.ref_urgent',
  public.api_create_clinical_referral(
    'fc000000-0000-0000-0000-000000000001',
    'fb000000-0000-0000-0000-000000000001',
    'Nephrology',
    'Urgent nephrology consult for declining eGFR trend over two visits.',
    'urgent',
    'fb000000-0000-0000-0000-000000000002',
    'fd000000-0000-0000-0000-000000000001',
    NULL
  )::text, true);

SELECT set_config('test.ref_stat',
  public.api_create_clinical_referral(
    'fc000000-0000-0000-0000-000000000001',
    'fb000000-0000-0000-0000-000000000001',
    'Cardiology',
    'STAT cardiology consult for acute ST-T changes and chest pain.',
    'stat',
    'fb000000-0000-0000-0000-000000000002',
    'fd000000-0000-0000-0000-000000000001',
    'Troponin pending'
  )::text, true);

-- ── (12)-(15) api_list_facility_referrals ordering, joins & isolation ─────────
SELECT is(
  (SELECT array_agg(elem ->> 'priority')
     FROM jsonb_array_elements(
       public.api_list_facility_referrals('fb000000-0000-0000-0000-000000000001', 'outgoing', NULL)
     ) AS elem),
  ARRAY['stat', 'urgent', 'routine']::text[],
  '(12) api_list_facility_referrals orders by priority (stat -> urgent -> routine)'
);

SELECT ok(
  (SELECT (elem ->> 'full_name') = 'Tariq Jamil'
      AND (elem ->> 'from_facility_name') = 'Referral Clinic A'
      AND (elem ->> 'to_facility_name') = 'Referral Hospital B'
      AND (elem ->> 'referring_clinician_name') = 'Amina Khan'
      AND (elem ->> 'direction') = 'outgoing'
     FROM jsonb_array_elements(
       public.api_list_facility_referrals('fb000000-0000-0000-0000-000000000001', 'all', 'pending')
     ) AS elem
     WHERE elem ->> 'id' = current_setting('test.ref_stat')),
  '(13) api_list_facility_referrals returns joined patient, facility, clinician names and direction'
);

SELECT throws_ok(
  $$SELECT public.api_list_facility_referrals('fb000000-0000-0000-0000-000000000001', 'sideways', NULL)$$,
  'P0001', 'invalid_argument',
  '(14) invalid direction raises invalid_argument'
);

-- Doctor at Hospital B sees 2 incoming referrals directed to B
SELECT set_config('request.jwt.claims', '{"sub":"fa000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT is(
  jsonb_array_length(
    public.api_list_facility_referrals('fb000000-0000-0000-0000-000000000002', 'incoming', NULL)
  ),
  2,
  '(15) receiving facility B sees 2 incoming directed referrals'
);

-- Foreign doctor at Clinic C cannot list Facility A or see rows via RLS
SELECT set_config('request.jwt.claims', '{"sub":"fa000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_list_facility_referrals('fb000000-0000-0000-0000-000000000001', 'all', NULL)$$,
  'P0001', 'not_authorized',
  '(16) cross-tenant doctor C is refused access to Facility A referrals'
);

SELECT results_eq(
  $$SELECT count(*)::int FROM public.clinical_referrals
     WHERE patient_id = 'fc000000-0000-0000-0000-000000000001'$$,
  ARRAY[0],
  '(17) RLS fail-closed SELECT hides A->B referrals from foreign clinic C'
);

-- ── (18)-(22) api_update_referral_status lifecycle & transition authority ─────
-- Doctor A cannot accept a referral directed to Hospital B
SELECT set_config('request.jwt.claims', '{"sub":"fa000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  format($$SELECT public.api_update_referral_status('%s'::uuid, 'fb000000-0000-0000-0000-000000000001', 'accepted', 'Unauthorized self-accept')$$,
         current_setting('test.ref_stat')),
  'P0001', 'not_authorized',
  '(18) sending facility A cannot accept a referral directed to facility B'
);

-- Doctor A CAN cancel its own outgoing referral (ref_urgent) and complete open referral (ref_open)
SELECT is(
  public.api_update_referral_status(
    current_setting('test.ref_urgent')::uuid,
    'fb000000-0000-0000-0000-000000000001',
    'cancelled',
    'Patient rescheduled externally'
  ) ->> 'status',
  'cancelled',
  '(19) sending facility A cancels its outgoing referral'
);

SELECT is(
  public.api_update_referral_status(
    current_setting('test.ref_open')::uuid,
    'fb000000-0000-0000-0000-000000000001',
    'completed',
    'Outside endocrinology consult summary received'
  ) ->> 'status',
  'completed',
  '(20) sending facility A can complete an open referral (to_facility_id IS NULL)'
);

-- Receiving Hospital B cannot cancel ref_stat, CAN accept and then complete it; terminal update rejected
SELECT set_config('request.jwt.claims', '{"sub":"fa000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  format($$SELECT public.api_update_referral_status('%s'::uuid, 'fb000000-0000-0000-0000-000000000002', 'cancelled', 'Cannot cancel incoming')$$,
         current_setting('test.ref_stat')),
  'P0001', 'not_authorized',
  '(21) receiving facility B cannot cancel an incoming referral'
);

SELECT ok(
  (public.api_update_referral_status(
      current_setting('test.ref_stat')::uuid,
      'fb000000-0000-0000-0000-000000000002',
      'accepted',
      'Admitted to CCU workup'
    ) ->> 'status') = 'accepted'
  AND
  (public.api_update_referral_status(
      current_setting('test.ref_stat')::uuid,
      'fb000000-0000-0000-0000-000000000002',
      'completed',
      'Angiography completed, discharge summary sent'
    ) ->> 'status') = 'completed',
  '(22) receiving facility B transitions directed referral pending -> accepted -> completed'
);

SELECT set_config('test.response_at', (SELECT responded_at::text FROM public.clinical_referrals
  WHERE id = current_setting('test.ref_stat')::uuid), true);
SELECT throws_ok($$SELECT public.api_review_referral_response(
  'fb000000-0000-0000-0000-000000000002',current_setting('test.ref_stat')::uuid,
  current_setting('test.response_at')::timestamptz,'Receiving team cannot review on behalf of sender.')$$,
  'P0001','not_authorized','receiving facility cannot close the sending review');

SELECT set_config('request.jwt.claims', '{"sub":"fa000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is((SELECT r->>'response_reviewed_at' FROM
  jsonb_array_elements(public.api_list_referral_review_worklist('fb000000-0000-0000-0000-000000000001')) r
  WHERE r->>'id' = current_setting('test.ref_stat')), NULL::text, 'receiving completion leaves sending review pending');
SELECT throws_ok($$SELECT public.api_review_referral_response(
  'fb000000-0000-0000-0000-000000000001',current_setting('test.ref_stat')::uuid,
  current_setting('test.response_at')::timestamptz - interval '1 minute', 'Review of old clinical response.')$$,
  'P0001','referral_response_changed','stale response version is refused');
SELECT is(public.api_review_referral_response(
  'fb000000-0000-0000-0000-000000000001',current_setting('test.ref_stat')::uuid,
  current_setting('test.response_at')::timestamptz,'Discussed the receiving disposition and confirmed follow-up.') ->> 'reviewed',
  'true','sending clinician records the disposition');
SELECT is(public.api_review_referral_response(
  'fb000000-0000-0000-0000-000000000001',current_setting('test.ref_stat')::uuid,
  current_setting('test.response_at')::timestamptz,'A duplicate must not replace the first review.') ->> 'already_reviewed',
  'true','replay does not replace a confirmed review');
SELECT is((SELECT r->>'review_disposition' FROM
  jsonb_array_elements(public.api_list_referral_review_worklist('fb000000-0000-0000-0000-000000000001')) r
  WHERE r->>'id' = current_setting('test.ref_stat')),
  'Discussed the receiving disposition and confirmed follow-up.','sending clinician reads the original disposition');
SELECT ok((SELECT (r->>'withdrawn_by_sender')::boolean AND NOT (r->>'can_review_response')::boolean FROM
  jsonb_array_elements(public.api_list_referral_review_worklist('fb000000-0000-0000-0000-000000000001')) r
  WHERE r->>'id' = current_setting('test.ref_urgent')), 'a referral the sender cancelled asks for no sending review');
SELECT ok((SELECT NOT (r->>'withdrawn_by_sender')::boolean FROM
  jsonb_array_elements(public.api_list_referral_review_worklist('fb000000-0000-0000-0000-000000000001')) r
  WHERE r->>'id' = current_setting('test.ref_stat')), 'a receiving-team completion is not a sender withdrawal');

-- ── (23)-(24) Patient self-read (api_list_my_referrals) & audit trigger ───────
SELECT set_config('request.jwt.claims', '{"sub":"fa000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT ok(
  jsonb_array_length(public.api_list_my_referrals()) = 3
  AND (SELECT count(*)::int FROM public.clinical_referrals
        WHERE patient_id = 'fc000000-0000-0000-0000-000000000001') = 3,
  '(23) patient self-read via api_list_my_referrals and RLS SELECT returns all 3 own referrals'
);

SELECT set_config('request.jwt.claims', '{"sub":"fa000000-0000-0000-0000-000000000005","role":"authenticated"}', true);
SELECT is(
  public.api_list_my_referrals(),
  '[]'::jsonb,
  '(24) authenticated user without patient row receives empty JSONB array from api_list_my_referrals'
);

SELECT * FROM finish();

ROLLBACK;
