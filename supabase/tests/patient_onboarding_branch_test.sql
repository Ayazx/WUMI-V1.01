-- ════════════════════════════════════════════════════════════════════════════
-- Wave 13 Track 1: patient entry branch and safe record claim (migration …0261)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves: the answer/path state machine and its refusals; enumeration safety of
-- api_find_clinic_record (not found, already claimed and rate-limited answer the same);
-- a claim second factor is always required and only for the record this account found;
-- OTP is off by default, single-use, expires and locks after 3 wrong codes; in-person
-- claims are facility-scoped and need evidence; defer needs minimum identity; the
-- untouched claim RPC bodies are byte-identical to baseline; a record ends identical
-- whichever path linked it. Run: `supabase test db`.
--
-- Fixed UUIDs (hex prefixes d1… users, d2… patients, d3… facilities; unused elsewhere):
--   d1…01 new patient (code claim)   d1…02 second user (wrong person)  d1…03 legacy account
--   d1…04 enumeration user           d1…05 OTP user                    d1…06 in-person user
--   d1…07 defer user                 d1…08 OTP expiry user             d1…09 OTP lock user
--   d1…0a self-onboard CNIC clash    d1…11 reception at d3…01          d1…12 admin at d3…02
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(75);

-- ── Fixtures ────────────────────────────────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email)
SELECT '00000000-0000-0000-0000-000000000000', u::uuid, 'authenticated', 'authenticated', 'w13t1-' || right(u, 2) || '@test.wumi'
FROM unnest(ARRAY[
  'd1000000-0000-0000-0000-000000000001','d1000000-0000-0000-0000-000000000002','d1000000-0000-0000-0000-000000000003',
  'd1000000-0000-0000-0000-000000000004','d1000000-0000-0000-0000-000000000005','d1000000-0000-0000-0000-000000000006',
  'd1000000-0000-0000-0000-000000000007','d1000000-0000-0000-0000-000000000008','d1000000-0000-0000-0000-000000000009',
  'd1000000-0000-0000-0000-00000000000a','d1000000-0000-0000-0000-000000000011','d1000000-0000-0000-0000-000000000012']) u;

INSERT INTO public.facilities (id, name, type) VALUES
  ('d3000000-0000-0000-0000-000000000001', 'W13 T1 Clinic One', 'clinic'),
  ('d3000000-0000-0000-0000-000000000002', 'W13 T1 Clinic Two', 'clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('d1000000-0000-0000-0000-000000000011', 'd3000000-0000-0000-0000-000000000001', 'clinic_admin'),
  ('d1000000-0000-0000-0000-000000000012', 'd3000000-0000-0000-0000-000000000002', 'clinic_admin');

-- Patients: 01 code claim, 02 already claimed by the legacy account, 03 OTP, 04 in person,
-- 05 at clinic two (out of scope for d1…11), 06 OTP expiry, 07 OTP lock, 08 CNIC clash.
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date, phone, managing_organization)
VALUES
  ('d2000000-0000-0000-0000-000000000001', NULL, authz.issue_app_id(), 'Claim', 'One', 'female', '1990-03-01', NULL, 'd3000000-0000-0000-0000-000000000001'),
  ('d2000000-0000-0000-0000-000000000002', 'd1000000-0000-0000-0000-000000000003', authz.issue_app_id(), 'Legacy', 'Two', 'male', '1980-01-01', NULL, 'd3000000-0000-0000-0000-000000000001'),
  ('d2000000-0000-0000-0000-000000000003', NULL, authz.issue_app_id(), 'Otp', 'Three', 'female', '1991-05-05', '0300-1234547', 'd3000000-0000-0000-0000-000000000001'),
  ('d2000000-0000-0000-0000-000000000004', NULL, authz.issue_app_id(), 'Desk', 'Fourth', 'male', '1975-07-07', NULL, 'd3000000-0000-0000-0000-000000000001'),
  ('d2000000-0000-0000-0000-000000000005', NULL, authz.issue_app_id(), 'Other', 'Five', 'male', '1970-02-02', NULL, 'd3000000-0000-0000-0000-000000000002'),
  ('d2000000-0000-0000-0000-000000000006', NULL, authz.issue_app_id(), 'Late', 'Six', 'female', '1999-09-09', '0301-7654321', 'd3000000-0000-0000-0000-000000000001'),
  ('d2000000-0000-0000-0000-000000000007', NULL, authz.issue_app_id(), 'Lock', 'Seven', 'female', '1998-08-08', '0302-7654398', 'd3000000-0000-0000-0000-000000000001'),
  ('d2000000-0000-0000-0000-000000000008', NULL, authz.issue_app_id(), 'Clash', 'Eight', 'male', '1985-04-04', NULL, 'd3000000-0000-0000-0000-000000000001');
INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
SELECT ('d2000000-0000-0000-0000-00000000000' || n)::uuid, 'cnic', 'https://nadra.gov.pk/fhir/identifier/cnic',
       authz.encrypt_phi('421010000000' || n), authz.cnic_blind_index('421010000000' || n)
FROM generate_series(1, 8) n;
INSERT INTO public.patient_claim_codes (patient_id, code_hash, kind, status)
SELECT ('d2000000-0000-0000-0000-00000000000' || n)::uuid, authz.claim_code_hash('W13-CODE-0' || n), 'printed_code', 'active'
FROM generate_series(1, 8) n;
UPDATE public.patients SET phone_verified_at = now(), phone_verified_method = 'test'
WHERE id IN ('d2000000-0000-0000-0000-000000000006', 'd2000000-0000-0000-0000-000000000007');

-- Snapshot every to-be-claimed row minus the columns a link (or this test's phone setup) changes.
CREATE TEMP TABLE t1_before ON COMMIT DROP AS
SELECT id, to_jsonb(p) - 'user_id' - 'updated_at' - 'phone_verified_at' - 'phone_verified_method' AS row FROM public.patients p
WHERE id IN ('d2000000-0000-0000-0000-000000000001','d2000000-0000-0000-0000-000000000003','d2000000-0000-0000-0000-000000000004');
GRANT SELECT ON t1_before TO PUBLIC;

-- OTP capture: replaces the "no sender" seam inside this transaction only.
CREATE TEMP TABLE t1_otp (patient_id uuid, code text) ON COMMIT DROP;
GRANT ALL ON t1_otp TO PUBLIC;
CREATE OR REPLACE FUNCTION authz.t1_capture_otp(p_patient_id uuid, p_code text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN INSERT INTO pg_temp.t1_otp VALUES (p_patient_id, p_code); RETURN true; END $$;

-- ── (a) Schema posture ──────────────────────────────────────────────────────
SELECT ok((SELECT bool_and(c.relrowsecurity AND c.relforcerowsecurity) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE n.nspname = 'authz' AND c.relname IN ('patient_onboarding_state','claim_assist_requests','onboarding_request_receipts')),
  '(1) the three new tables have RLS enabled and forced');
SELECT ok(NOT has_table_privilege('authenticated', 'authz.patient_onboarding_state', 'SELECT')
      AND NOT has_table_privilege('authenticated', 'authz.claim_assist_requests', 'SELECT')
      AND NOT has_table_privilege('anon', 'authz.claim_assist_requests', 'SELECT'),
  '(2) clients have no direct table access; everything goes through RPCs');
SELECT is((SELECT count(*)::int FROM pg_trigger t JOIN pg_proc p ON p.oid = t.tgfoid
           WHERE p.proname = 'audit_row' AND t.tgrelid IN ('authz.patient_onboarding_state'::regclass, 'authz.claim_assist_requests'::regclass)),
  2, '(3) both state tables carry the authz.audit_row trigger');
SELECT is((SELECT count(*)::int FROM authz.rate_limit_unwired() u WHERE u.fn IN (
            'api_get_my_onboarding_state','api_set_onboarding_answer','api_choose_onboarding_path','api_find_clinic_record',
            'api_mark_record_not_me','api_request_claim_otp','api_claim_with_otp','api_request_in_person_claim',
            'api_list_pending_in_person_claims','api_complete_in_person_claim')),
  0, '(4) every new RPC calls authz.rate_limit (G-18 coverage gate)');
SELECT ok(NOT has_function_privilege('anon', 'public.api_find_clinic_record(text, uuid)', 'EXECUTE')
      AND has_function_privilege('authenticated', 'public.api_find_clinic_record(text, uuid)', 'EXECUTE'),
  '(5) the record search is signed-in only');
SELECT results_eq(
  $$SELECT proname::text COLLATE "default", md5(prosrc COLLATE "default") FROM pg_proc WHERE proname IN ('api_probe_unclaimed_record','api_claim_with_code','api_save_patient_identity') ORDER BY 1$$,
  $$VALUES ('api_claim_with_code', '6cd2b8e7dae119645c4d7e3cddaa31b9'), ('api_probe_unclaimed_record', '21eae8f3a369c63088293ab1a5679cc8'), ('api_save_patient_identity', 'b82394cefa09d1d6d8dc54899f8f6879')$$,
  '(6) the existing probe, claim and identity bodies are byte-identical to baseline (H-10)');
SELECT is((SELECT enabled FROM authz.feature_flags WHERE key = 'claim_otp'), false, '(7) flag claim_otp is seeded off');

-- ── (b) State machine, new patient d1…01 ────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT is(public.api_get_my_onboarding_state() ->> 'next_step', 'answer_entry_question', '(8) a brand-new account starts at the branch question');
SELECT is(public.api_get_my_onboarding_state() ->> 'status', 'not_started', '(9) status not_started');
SELECT throws_ok($$SELECT public.api_set_onboarding_answer('maybe', 1, gen_random_uuid())$$, 'P0001', 'invalid_entry_answer', '(10) an unknown answer is refused');
SELECT throws_ok($$SELECT public.api_choose_onboarding_path('self_onboard', 1, gen_random_uuid())$$, 'P0001', 'illegal_onboarding_transition', '(11) a path cannot be chosen before the question is answered');
SELECT throws_ok($$SELECT public.api_set_onboarding_answer('visited_before', 99, gen_random_uuid())$$, 'P0001', 'version_conflict', '(12) a stale version is refused');
SELECT is(public.api_set_onboarding_answer('visited_before', 1, 'd9000000-0000-0000-0000-000000000001') ->> 'next_step', 'find_record', '(13) "yes" leads to the record search');
SELECT is(public.api_set_onboarding_answer('visited_before', 1, 'd9000000-0000-0000-0000-000000000001') ->> 'version', '2', '(14) a replayed request id returns the first answer and does not bump the version again');
SELECT throws_ok($$SELECT public.api_find_clinic_record('12345', gen_random_uuid())$$, 'P0001', 'invalid_identifier', '(15) a malformed CNIC is refused before any lookup');
SELECT is(public.api_find_clinic_record('42101-0000000-1', gen_random_uuid()),
  jsonb_build_object('result','match','patient_id','d2000000-0000-0000-0000-000000000001',
                     'masked', jsonb_build_object('initials','C. O.','birth_year',1990,'masked_identifier','42101-•••••••-•')),
  '(16) a match shows only initials, birth year and the masked CNIC');
SELECT is(public.api_get_my_onboarding_state() ->> 'next_step', 'confirm_match', '(17) next step is "Is this you?"');

-- A different account cannot use that patient id with any second factor.
SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_request_in_person_claim('d2000000-0000-0000-0000-000000000001', gen_random_uuid())$$, 'P0001', 'not_authorized',
  '(18) another account cannot ask for an in-person claim on a record it did not find');
SELECT is(public.api_claim_with_otp('d2000000-0000-0000-0000-000000000001', '000000', gen_random_uuid()),
  '{"linked": false, "status": "invalid_code"}'::jsonb, '(19) another account cannot claim it by OTP');
SELECT is(public.api_claim_with_code('d2000000-0000-0000-0000-000000000005', 'WRONG', NULL) ->> 'status', 'invalid_code', '(20) a wrong clinic code never links (existing path)');

SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(public.api_request_claim_otp('d2000000-0000-0000-0000-000000000001', gen_random_uuid()),
  '{"next": "in_person", "result": "unavailable"}'::jsonb, '(21) with the OTP flag off the lost-code path goes to the desk');
SELECT is(public.api_claim_with_code('d2000000-0000-0000-0000-000000000001', 'W13-CODE-01', NULL) ->> 'status', 'claimed', '(22) the clinic code still claims, unchanged');
SELECT is(public.api_get_my_onboarding_state() ->> 'next_step', 'done', '(23) after the code claim the branch is done');
SELECT is(public.api_get_my_onboarding_state() ->> 'patient_id', 'd2000000-0000-0000-0000-000000000001', '(24) and the state points at the claimed record');
SELECT throws_ok($$SELECT public.api_set_onboarding_answer('never_visited', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid())$$,
  'P0001', 'illegal_onboarding_transition', '(25) a finished branch cannot be restarted');

-- ── (c) Enumeration safety, d1…04 ───────────────────────────────────────────
SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT is(public.api_find_clinic_record('4210199999999', gen_random_uuid()), '{"result": "no_match"}'::jsonb, '(26) not found answers no_match');
SELECT is(public.api_find_clinic_record('4210100000002', gen_random_uuid()), '{"result": "no_match"}'::jsonb, '(27) an already-claimed record answers exactly the same');
SELECT public.api_find_clinic_record('4210199999998', gen_random_uuid());
SELECT public.api_find_clinic_record('4210199999997', gen_random_uuid());
SELECT public.api_find_clinic_record('4210199999996', gen_random_uuid());
SELECT is(public.api_find_clinic_record('4210100000004', gen_random_uuid()), '{"result": "no_match"}'::jsonb,
  '(28) a rate-limited search of a real unclaimed record answers exactly the same');
RESET ROLE;
SELECT ok((SELECT count(*) FROM authz.audit_log WHERE actor_uid = 'd1000000-0000-0000-0000-000000000004'
           AND new_data ->> 'op' = 'PROBE' AND new_data ->> 'outcome' = 'rate_limited') = 1,
  '(29) the rate-limited search still leaves its PROBE audit row');
SELECT is((SELECT count(*)::int FROM authz.audit_log WHERE actor_uid = 'd1000000-0000-0000-0000-000000000004' AND new_data ->> 'op' = 'PROBE'),
  6, '(30) every search attempt is audited');

-- ── (d) "Not me", d1…02 ─────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT public.api_set_onboarding_answer('not_sure', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid());
SELECT is(public.api_find_clinic_record('4210100000004', gen_random_uuid()) ->> 'result', 'match', '(31) "not sure" runs the same search');
SELECT is(public.api_mark_record_not_me('d2000000-0000-0000-0000-000000000004', gen_random_uuid()), '{"recorded": true}'::jsonb, '(32) "not me" is recorded');
SELECT is(public.api_mark_record_not_me(gen_random_uuid(), gen_random_uuid()), '{"recorded": true}'::jsonb, '(33) "not me" on any other id answers the same');
SELECT is(public.api_get_my_onboarding_state() ->> 'next_step', 'choose_path', '(34) after "not me" the patient chooses how to set up');
SELECT is(public.api_get_my_onboarding_state() -> 'candidate', 'null'::jsonb, '(35) the found record is forgotten');

-- ── (e) OTP path (flag on for this transaction), d1…05 and P3 ───────────────
RESET ROLE;
UPDATE authz.feature_flags SET enabled = true WHERE key = 'claim_otp';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000005","role":"authenticated"}', true);
SELECT public.api_set_onboarding_answer('visited_before', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid());
SELECT public.api_find_clinic_record('4210100000003', gen_random_uuid());
SELECT is(public.api_request_claim_otp('d2000000-0000-0000-0000-000000000003', gen_random_uuid()) ->> 'result', 'unavailable',
  '(36) a phone the clinic never verified never receives a code');
RESET ROLE;
UPDATE public.patients SET phone_verified_at = now(), phone_verified_method = 'test' WHERE id = 'd2000000-0000-0000-0000-000000000003';
SET LOCAL ROLE authenticated;
SELECT is(public.api_request_claim_otp('d2000000-0000-0000-0000-000000000003', gen_random_uuid()) ->> 'result', 'unavailable',
  '(37) with no sender wired the path stays unavailable, even with a verified phone [DESIGN ONLY]');
RESET ROLE;
ALTER FUNCTION authz.deliver_claim_otp(uuid, text) RENAME TO deliver_claim_otp_none;
ALTER FUNCTION authz.t1_capture_otp(uuid, text) RENAME TO deliver_claim_otp;
SET LOCAL ROLE authenticated;
SELECT is(public.api_request_claim_otp('d2000000-0000-0000-0000-000000000003', gen_random_uuid()) - 'expires_at',
  '{"result": "sent", "phone_hint": "••• •• 47"}'::jsonb, '(38) a code is sent and only the last two digits of the phone are shown');
SELECT is(public.api_get_my_onboarding_state() ->> 'next_step', 'claim_with_otp', '(39) next step is entering the code');
SELECT is(public.api_claim_with_otp('d2000000-0000-0000-0000-000000000003', '999999x', gen_random_uuid()),
  '{"linked": false, "status": "invalid_code"}'::jsonb, '(40) a wrong code does not link');
RESET ROLE;
SELECT is((SELECT otp_attempts FROM authz.claim_assist_requests WHERE patient_id = 'd2000000-0000-0000-0000-000000000003' AND status = 'pending'),
  1, '(41) the wrong attempt is persisted');
SELECT ok((SELECT otp_hash <> convert_to(code, 'UTF8') FROM authz.claim_assist_requests a JOIN pg_temp.t1_otp t USING (patient_id)
           WHERE a.patient_id = 'd2000000-0000-0000-0000-000000000003' AND a.status = 'pending'), '(42) the code is stored hashed');
SET LOCAL ROLE authenticated;
SELECT is(public.api_claim_with_otp('d2000000-0000-0000-0000-000000000003',
            (SELECT code FROM pg_temp.t1_otp WHERE patient_id = 'd2000000-0000-0000-0000-000000000003'), 'd9000000-0000-0000-0000-000000000005'),
  '{"linked": true, "patient_id": "d2000000-0000-0000-0000-000000000003"}'::jsonb, '(43) the right code links the record');
SELECT is(public.api_claim_with_otp('d2000000-0000-0000-0000-000000000003', 'ignored', 'd9000000-0000-0000-0000-000000000005'),
  '{"linked": true, "patient_id": "d2000000-0000-0000-0000-000000000003"}'::jsonb, '(44) a replay of the same request returns the same answer');
SELECT is(public.api_claim_with_otp('d2000000-0000-0000-0000-000000000003',
            (SELECT code FROM pg_temp.t1_otp WHERE patient_id = 'd2000000-0000-0000-0000-000000000003'), gen_random_uuid()),
  '{"linked": false, "status": "invalid_code"}'::jsonb, '(45) the code is single-use');
RESET ROLE;
SELECT is((SELECT status FROM public.patient_claim_codes WHERE patient_id = 'd2000000-0000-0000-0000-000000000003'), 'expired',
  '(46) the unused clinic code is retired when another factor links the record');

-- Expiry, d1…08 and P6.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000008","role":"authenticated"}', true);
SELECT public.api_set_onboarding_answer('visited_before', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid());
SELECT public.api_find_clinic_record('4210100000006', gen_random_uuid());
SELECT public.api_request_claim_otp('d2000000-0000-0000-0000-000000000006', gen_random_uuid());
RESET ROLE;
UPDATE authz.claim_assist_requests SET otp_expires_at = now() - interval '1 second' WHERE patient_id = 'd2000000-0000-0000-0000-000000000006';
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_claim_with_otp('d2000000-0000-0000-0000-000000000006',
                   (SELECT code FROM pg_temp.t1_otp WHERE patient_id = 'd2000000-0000-0000-0000-000000000006'), gen_random_uuid())$$,
  'P0001', 'otp_expired', '(47) an expired code is refused even when it is right');

-- Lock after three wrong codes, d1…09 and P7.
SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000009","role":"authenticated"}', true);
SELECT public.api_set_onboarding_answer('visited_before', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid());
SELECT public.api_find_clinic_record('4210100000007', gen_random_uuid());
SELECT public.api_request_claim_otp('d2000000-0000-0000-0000-000000000007', gen_random_uuid());
SELECT public.api_claim_with_otp('d2000000-0000-0000-0000-000000000007', 'bad1', gen_random_uuid());
SELECT public.api_claim_with_otp('d2000000-0000-0000-0000-000000000007', 'bad2', gen_random_uuid());
SELECT is(public.api_claim_with_otp('d2000000-0000-0000-0000-000000000007', 'bad3', gen_random_uuid()) ->> 'status', 'locked_admin_review',
  '(48) the third wrong code locks the OTP and goes to admin review');
SELECT is(public.api_request_claim_otp('d2000000-0000-0000-0000-000000000007', gen_random_uuid()) ->> 'result', 'unavailable',
  '(49) after the lock no new code is sent; the desk is the way on');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM authz.security_events WHERE event_type = 'claim_admin_review'
                  AND metadata ->> 'patient_id' = 'd2000000-0000-0000-0000-000000000007'), '(50) the lock raises the audited admin-review event');
SELECT ok((SELECT user_id IS NULL FROM public.patients WHERE id = 'd2000000-0000-0000-0000-000000000007'), '(51) the locked record stays unlinked');
ALTER FUNCTION authz.deliver_claim_otp(uuid, text) RENAME TO t1_capture_otp;
ALTER FUNCTION authz.deliver_claim_otp_none(uuid, text) RENAME TO deliver_claim_otp;

-- ── (f) In person at the desk, d1…06 and P4 ─────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000006","role":"authenticated"}', true);
SELECT public.api_set_onboarding_answer('visited_before', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid());
SELECT public.api_find_clinic_record('4210100000004', gen_random_uuid());
SELECT is(public.api_request_in_person_claim('d2000000-0000-0000-0000-000000000004', gen_random_uuid()) - 'claim_assist_id',
  '{"status": "pending", "what_to_bring": ["cnic_original"]}'::jsonb, '(52) the patient can ask to be verified at reception');
SELECT is(public.api_get_my_onboarding_state() ->> 'next_step', 'claim_in_person_pending', '(53) and waits for the desk');
SELECT throws_ok($$SELECT public.api_list_pending_in_person_claims('d3000000-0000-0000-0000-000000000001', NULL, 25)$$,
  'P0001', 'not_authorized', '(54) a patient cannot list desk claims');

SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000012","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_list_pending_in_person_claims('d3000000-0000-0000-0000-000000000001', NULL, 25)$$,
  'P0001', 'not_authorized', '(55) staff of another clinic cannot list them');
SELECT throws_ok($$SELECT public.api_complete_in_person_claim(
    (SELECT public.api_request_in_person_claim('d2000000-0000-0000-0000-000000000004', gen_random_uuid()) ->> 'claim_assist_id')::uuid,
    'd3000000-0000-0000-0000-000000000002', '{"documents_seen":["cnic_original"],"photo_match":true}', gen_random_uuid())$$,
  'P0001', 'not_authorized', '(56) staff of another clinic cannot complete it at their own clinic');

SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000011","role":"authenticated"}', true);
SELECT is(public.api_list_pending_in_person_claims('d3000000-0000-0000-0000-000000000001', NULL, 25) #>> '{items,0,display_name_masked}',
  'Desk F.', '(57) reception sees the pending claim with the family name masked');
SELECT throws_ok($$SELECT public.api_complete_in_person_claim(
    (public.api_list_pending_in_person_claims('d3000000-0000-0000-0000-000000000001', NULL, 25) #>> '{items,0,claim_assist_id}')::uuid,
    'd3000000-0000-0000-0000-000000000001', '{"documents_seen":["cnic_original"],"photo_match":false}', gen_random_uuid())$$,
  'P0001', 'evidence_required', '(58) no link without an original document and a photo match');
SELECT is(public.api_complete_in_person_claim(
    (public.api_list_pending_in_person_claims('d3000000-0000-0000-0000-000000000001', NULL, 25) #>> '{items,0,claim_assist_id}')::uuid,
    'd3000000-0000-0000-0000-000000000001', '{"documents_seen":["cnic_original"],"photo_match":true,"cnic":"4210100000004"}', gen_random_uuid()),
  '{"linked": true, "patient_id": "d2000000-0000-0000-0000-000000000004"}'::jsonb, '(59) reception links the record after checking the original CNIC');
RESET ROLE;
SELECT is((SELECT evidence FROM authz.claim_assist_requests WHERE patient_id = 'd2000000-0000-0000-0000-000000000004' AND status = 'completed'),
  '{"photo_match": true, "documents_seen": ["cnic_original"]}'::jsonb, '(60) only the evidence shape is kept; stray PHI keys are dropped');
SELECT ok(NOT EXISTS (
    SELECT 1 FROM t1_before b JOIN public.patients p ON p.id = b.id WHERE to_jsonb(p) - 'user_id' - 'updated_at' - 'phone_verified_at' - 'phone_verified_method' <> b.row)
  AND (SELECT count(*) FROM public.patients WHERE id IN (SELECT id FROM t1_before) AND user_id IS NOT NULL) = 3,
  '(61) code, OTP and in-person links leave the record identical apart from the owner');

-- ── (g) Defer to clinician, d1…07 ───────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000007","role":"authenticated"}', true);
SELECT public.api_set_onboarding_answer('never_visited', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid());
SELECT throws_ok($$SELECT public.api_choose_onboarding_path('claim', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid())$$,
  'P0001', 'illegal_onboarding_transition', '(62) "No" cannot take the claim path');

SELECT throws_ok($$SELECT public.api_choose_onboarding_path('defer_to_clinician', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid())$$,
  'P0001', 'minimum_identity_required', '(63) "my doctor will help" needs minimum identity first');
SELECT throws_ok($$SELECT public.api_choose_onboarding_path('later', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid())$$,
  'P0001', 'invalid_onboarding_path', '(64) an unknown path is refused');
SELECT public.api_save_patient_identity(NULL, NULL, NULL, NULL, 'Defer', 'Seven', 'female', '1995-06-06', 0);
SELECT public.api_complete_claim_info((SELECT id FROM public.patients WHERE user_id = 'd1000000-0000-0000-0000-000000000007'), NULL, NULL, NULL, '03001112233');
SELECT throws_ok($$SELECT public.api_choose_onboarding_path('defer_to_clinician', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid())$$,
  'P0001', 'minimum_identity_required', '(65) no ID document and no stated reason is still not minimum identity');
SELECT throws_ok($$SELECT public.api_choose_onboarding_path('defer_to_clinician', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid(), 'no_reason')$$,
  'P0001', 'invalid_argument', '(66) an unknown "no ID yet" reason is refused');
SELECT is(public.api_choose_onboarding_path('defer_to_clinician', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid(), 'will_show_at_visit') ->> 'next_step',
  'deferred_waiting_for_visit', '(67) with a stated reason the patient can wait for their doctor');
SELECT is(public.api_get_my_onboarding_state() ->> 'status', 'deferred', '(68) status is deferred (reception sees "intake requested at visit")');
SELECT is(public.api_choose_onboarding_path('self_onboard', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid()) ->> 'next_step',
  'intake', '(69) a deferred patient can still choose to set up now, straight to the intake');

-- ── (h) Existing accounts and the self-onboard CNIC clash ───────────────────
SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT is(public.api_get_my_onboarding_state() ->> 'next_step', 'done', '(70) an account linked before this wave is never sent through the branch');
SELECT is(public.api_find_clinic_record('4210100000001', gen_random_uuid()), '{"result": "no_match"}'::jsonb, '(71) an account with its own record cannot search for a second one');

SELECT set_config('request.jwt.claims', '{"sub":"d1000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
SELECT public.api_set_onboarding_answer('never_visited', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid());
SELECT public.api_choose_onboarding_path('self_onboard', (public.api_get_my_onboarding_state() ->> 'version')::int, gen_random_uuid());
SELECT is(public.api_get_my_onboarding_state() ->> 'next_step', 'minimum_identity', '(72) self-onboarding starts with minimum identity');
SELECT throws_ok($$SELECT public.api_save_patient_identity('cnic', '4210100000008', NULL, NULL, 'Clash', 'Eight', 'male', '1985-04-04', 0)$$,
  'P0001', 'cnic_matches_existing_record', '(73) a CNIC a clinic already registered is caught by the existing identity check');
SELECT is(public.api_find_clinic_record('4210100000008', gen_random_uuid()) ->> 'result', 'match', '(74) and the same account can then find that record to claim it');
SELECT is(public.api_get_my_onboarding_state() ->> 'path', 'claim', '(75) which moves it onto the claim path');

SELECT * FROM finish();
ROLLBACK;
