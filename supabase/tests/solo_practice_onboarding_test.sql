-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- pgTAP — 20261207000263_solo_practice_onboarding.sql (Wave 13 · Track 3)
-- A specialist doctor or dentist registers a solo practice: credential upload → submission with a PMDC
-- specialty → super-admin review with recorded register evidence → atomic provisioning → profile and
-- practice setup → moderation hand-off → suspension and the credential-expiry sweep.
-- Every refusal is asserted by its contract code (WAVE13-CONTRACTS.md §3.3). Fixtures are synthetic.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(78);

-- ── Fixtures ──────────────────────────────────────────────────────────────────────────────────────
-- on_signup turns requested_role='doctor' into a pending doctor request (role patient, status pending).
INSERT INTO auth.users (instance_id, id, aud, role, email, raw_user_meta_data) VALUES
  ('00000000-0000-0000-0000-000000000000','a3000000-0000-0000-0000-000000000001','authenticated','authenticated','t3_sa1@test.wumi','{}'),
  ('00000000-0000-0000-0000-000000000000','a3000000-0000-0000-0000-000000000002','authenticated','authenticated','t3_sa2@test.wumi','{}'),
  ('00000000-0000-0000-0000-000000000000','a3000000-0000-0000-0000-000000000010','authenticated','authenticated','t3_cardio@test.wumi','{"requested_role":"doctor","display_name":"Sana Iqbal"}'),
  ('00000000-0000-0000-0000-000000000000','a3000000-0000-0000-0000-000000000011','authenticated','authenticated','t3_ortho@test.wumi','{"requested_role":"doctor","display_name":"Bilal Ahmed"}'),
  ('00000000-0000-0000-0000-000000000000','a3000000-0000-0000-0000-000000000012','authenticated','authenticated','t3_patient@test.wumi','{"display_name":"Hina Patient"}'),
  ('00000000-0000-0000-0000-000000000000','a3000000-0000-0000-0000-000000000013','authenticated','authenticated','t3_reject@test.wumi','{"requested_role":"doctor","display_name":"Rejected Applicant"}'),
  ('00000000-0000-0000-0000-000000000000','a3000000-0000-0000-0000-000000000014','authenticated','authenticated','t3_twoperson@test.wumi','{"requested_role":"doctor","display_name":"Two Person"}');
UPDATE authz.user_coarse_roles SET role = 'super_admin', status = 'active'
 WHERE user_id IN ('a3000000-0000-0000-0000-000000000001','a3000000-0000-0000-0000-000000000002');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('a3000000-0000-0000-0000-000000000001', NULL, 'super_admin'),
  ('a3000000-0000-0000-0000-000000000002', NULL, 'super_admin');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('b3000000-0000-0000-0000-000000000012','a3000000-0000-0000-0000-000000000012', authz.issue_app_id(),
   'Hina','Patient','female','1992-05-01');

CREATE TEMP TABLE _t3 (k text PRIMARY KEY, v text);
GRANT ALL ON _t3 TO authenticated;
CREATE FUNCTION pg_temp._as(p_uid text, p_aal text DEFAULT 'aal1') RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)::text, true)::text IS NULL; $$;
CREATE FUNCTION pg_temp._v(p_k text) RETURNS text LANGUAGE sql AS $$ SELECT v FROM _t3 WHERE k = p_k $$;
-- Issue an upload target as the current caller and "upload" the object to exactly that path.
CREATE FUNCTION pg_temp._upload(p_key text, p_kind text) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE t jsonb;
BEGIN
  t := public.api_create_credential_upload_target(p_kind, 'application/pdf', 2048, gen_random_uuid());
  INSERT INTO storage.objects (bucket_id, name) VALUES ('practitioner-credentials', t ->> 'path');
  INSERT INTO _t3 VALUES (p_key, t ->> 'document_id');
  RETURN (t ->> 'document_id')::uuid;
END $$;
CREATE FUNCTION pg_temp._evidence(p_specs jsonb, p_shot text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('register_checked_at', now(), 'register_url', 'https://pmdc.pk/',
    'register_screenshot_document_id', p_shot, 'registration_status_seen', 'Valid',
    'registration_valid_until', (current_date + 400)::text, 'name_and_father_name_match', true,
    'specialties', p_specs, 'attestation', true); $$;
CREATE FUNCTION pg_temp._payload(p_type text, p_specs jsonb, p_docs jsonb) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('practice_type', p_type, 'pmdc_registration_no', '12345-P',
    'registration_category', 'full', 'name_on_register', 'Sana Iqbal', 'father_name_on_register', 'Iqbal Ahmed',
    'cnic', '35202-1234567-1', 'specialties', p_specs, 'document_ids', p_docs); $$;
CREATE FUNCTION pg_temp._spec(p_code text, p_cert text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_object('code', p_code, 'qualification',
    jsonb_build_object('degree', 'FCPS', 'institution', 'CPSP', 'year', '2015'), 'certificate_document_id', p_cert); $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated;

-- ── 1. Schema shape ───────────────────────────────────────────────────────────────────────────────
SELECT has_table('authz', 'practitioner_verification_requests', '(1) verification request table exists');
SELECT has_table('public', 'practitioner_profiles', '(2) practitioner profile table exists');
SELECT throws_ok($$INSERT INTO public.organizations (name, kind) VALUES ('No Reg Group', 'facility_group')$$,
  '23514', NULL, '(3) a facility_group still needs a legal registration number');
SELECT lives_ok($$INSERT INTO public.organizations (name, kind) VALUES ('Solo Without Reg', 'solo_practice')$$,
  '(4) a solo_practice needs no legal registration number');
SELECT is((SELECT enabled FROM authz.feature_flags WHERE key = 'practitioner_two_person_approval'), false,
  '(5) two-person approval flag is seeded off');
SELECT ok(NOT has_table_privilege('authenticated', 'public.practitioners', 'UPDATE'),
  '(6) clients can no longer UPDATE practitioners (suspension relies on active)');
SELECT ok(NOT has_function_privilege('authenticated', 'authz.sweep_expiring_practitioner_credentials(boolean)', 'EXECUTE'),
  '(7) the expiry sweep is worker-only');

-- ── 2. Credential upload targets ──────────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000012');
SELECT throws_ok($$SELECT public.api_create_credential_upload_target('degree','application/pdf',100,gen_random_uuid())$$,
  'P0001', 'not_pending_practitioner', '(8) an ordinary patient cannot upload practitioner credentials');
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000010');
SELECT throws_ok($$SELECT public.api_create_credential_upload_target('selfie','application/pdf',100,gen_random_uuid())$$,
  'P0001', 'invalid_document_kind', '(9) unknown document kind is refused');
SELECT throws_ok($$SELECT public.api_create_credential_upload_target('degree','application/zip',100,gen_random_uuid())$$,
  'P0001', 'unsupported_mime', '(10) unsupported file type is refused');
SELECT throws_ok($$SELECT public.api_create_credential_upload_target('degree','application/pdf',20000000,gen_random_uuid())$$,
  'P0001', 'file_too_large', '(11) files over 10 MB are refused');
INSERT INTO _t3 VALUES ('rid', 'c3000000-0000-0000-0000-000000000001');
INSERT INTO _t3 SELECT 'target', public.api_create_credential_upload_target('pmdc_certificate','application/pdf',2048,
  'c3000000-0000-0000-0000-000000000001')::text;
SELECT ok((pg_temp._v('target')::jsonb ->> 'path') LIKE 'a3000000-0000-0000-0000-000000000010/%',
  '(12) the upload path sits in the caller''s own folder');
SELECT is(public.api_create_credential_upload_target('pmdc_certificate','application/pdf',2048,
  'c3000000-0000-0000-0000-000000000001') ->> 'document_id', pg_temp._v('target')::jsonb ->> 'document_id',
  '(13) replaying the same request id returns the same target');
SELECT lives_ok($$INSERT INTO storage.objects (bucket_id, name)
  VALUES ('practitioner-credentials', pg_temp._v('target')::jsonb ->> 'path')$$,
  '(14) the applicant can upload to the issued path');
SELECT throws_ok($$INSERT INTO storage.objects (bucket_id, name)
  VALUES ('practitioner-credentials', 'a3000000-0000-0000-0000-000000000010/not-issued.pdf')$$,
  '42501', NULL, '(15) a path that was never issued is refused by storage policy');
INSERT INTO _t3 VALUES ('a_pmdc', pg_temp._v('target')::jsonb ->> 'document_id');
SELECT pg_temp._upload('a_degree', 'degree');
SELECT pg_temp._upload('a_cert1', 'specialty_certificate');
SELECT pg_temp._upload('a_cert2', 'specialty_certificate');

-- ── 3. Submission ─────────────────────────────────────────────────────────────────────────────────
SELECT throws_ok($$SELECT public.api_submit_practitioner_verification(pg_temp._payload('medical', '[]',
  jsonb_build_array(pg_temp._v('a_pmdc'), pg_temp._v('a_degree'))), gen_random_uuid())$$,
  'P0001', 'specialty_required', '(16) a submission without a PMDC specialty is refused');
SELECT throws_ok($$SELECT public.api_submit_practitioner_verification(pg_temp._payload('medical',
  jsonb_build_array(pg_temp._spec('general-practice', pg_temp._v('a_cert1'))),
  jsonb_build_array(pg_temp._v('a_pmdc'), pg_temp._v('a_degree'))), gen_random_uuid())$$,
  'P0001', 'specialty_not_bookable', '(17) a code outside the bookable PMDC catalogue is refused');
SELECT throws_ok($$SELECT public.api_submit_practitioner_verification(pg_temp._payload('dental',
  jsonb_build_array(pg_temp._spec('cardiology', pg_temp._v('a_cert1'))),
  jsonb_build_array(pg_temp._v('a_pmdc'), pg_temp._v('a_degree'))), gen_random_uuid())$$,
  'P0001', 'dental_specialty_required', '(18) a dental practice needs a dental specialty');
SELECT throws_ok($$SELECT public.api_submit_practitioner_verification(pg_temp._payload('medical',
  jsonb_build_array(pg_temp._spec('orthodontics', pg_temp._v('a_cert1'))),
  jsonb_build_array(pg_temp._v('a_pmdc'), pg_temp._v('a_degree'))), gen_random_uuid())$$,
  'P0001', 'medical_specialty_required', '(19) a medical practice needs a medical specialty');
SELECT throws_ok($$SELECT public.api_submit_practitioner_verification(pg_temp._payload('medical',
  jsonb_build_array(jsonb_build_object('code', 'cardiology')),
  jsonb_build_array(pg_temp._v('a_pmdc'), pg_temp._v('a_degree'))), gen_random_uuid())$$,
  'P0001', 'qualification_evidence_required', '(20) a specialty without its qualification evidence is refused');
SELECT throws_ok($$SELECT public.api_submit_practitioner_verification(pg_temp._payload('medical',
  jsonb_build_array(pg_temp._spec('cardiology', pg_temp._v('a_cert1'))),
  jsonb_build_array(pg_temp._v('a_degree'))), gen_random_uuid())$$,
  'P0001', 'qualification_evidence_required', '(21) the PMDC certificate is required');
SELECT throws_ok($$SELECT public.api_submit_practitioner_verification(pg_temp._payload('medical',
  jsonb_build_array(pg_temp._spec('cardiology', pg_temp._v('a_cert1'))),
  jsonb_build_array(pg_temp._v('a_pmdc'), pg_temp._v('a_degree'))) || '{"pmdc_registration_no":"ABC"}', gen_random_uuid())$$,
  'P0001', 'invalid_registration_number', '(22) a malformed registration number is refused');
INSERT INTO _t3 SELECT 'a_req', public.api_submit_practitioner_verification(pg_temp._payload('medical',
  jsonb_build_array(pg_temp._spec('cardiology', pg_temp._v('a_cert1')), pg_temp._spec('dermatology', pg_temp._v('a_cert2'))),
  jsonb_build_array(pg_temp._v('a_pmdc'), pg_temp._v('a_degree'))), 'c3000000-0000-0000-0000-000000000002') ->> 'verification_request_id';
SELECT is(public.api_get_my_practitioner_onboarding() ->> 'status', 'submitted', '(23) a valid submission is submitted');
SELECT is(public.api_submit_practitioner_verification('{}'::jsonb, 'c3000000-0000-0000-0000-000000000002') ->> 'verification_request_id',
  pg_temp._v('a_req'), '(24) replaying the submission returns the same request');
SELECT throws_ok($$SELECT public.api_submit_practitioner_verification(pg_temp._payload('medical',
  jsonb_build_array(pg_temp._spec('cardiology', pg_temp._v('a_cert1'))),
  jsonb_build_array(pg_temp._v('a_pmdc'), pg_temp._v('a_degree'))), gen_random_uuid())$$,
  'P0001', 'duplicate_open_request', '(25) a second open request is refused');
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000012');
SELECT throws_ok($$SELECT public.api_submit_practitioner_verification('{}'::jsonb, gen_random_uuid())$$,
  'P0001', 'not_pending_practitioner', '(26) a patient account cannot submit');
RESET ROLE;
SELECT ok(NOT EXISTS (SELECT 1 FROM authz.practitioner_verification_requests r WHERE row_to_json(r)::text ~ '3520212345671|35202-1234567-1')
  AND NOT EXISTS (SELECT 1 FROM authz.audit_log a WHERE COALESCE(a.new_data::text, '') ~ '3520212345671|35202-1234567-1'),
  '(27) the CNIC is never stored in plaintext, in the request or the audit log');

-- ── 4. Reviewer authority ─────────────────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000010', 'aal2');
SELECT throws_ok($$SELECT public.api_list_practitioner_verifications(NULL, NULL, 25)$$,
  'P0001', 'not_authorized', '(28) an applicant cannot list the queue');
SELECT throws_ok($$SELECT public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'start_review', NULL, NULL, gen_random_uuid())$$,
  'P0001', 'not_authorized', '(29) a non-super-admin cannot review');
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000001', 'aal1');
SELECT throws_ok($$SELECT public.api_list_practitioner_verifications(NULL, NULL, 25)$$,
  'P0001', 'aal2_required', '(30) a super-admin without MFA is refused');
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000001', 'aal2');
SELECT is(jsonb_array_length(public.api_list_practitioner_verifications(NULL, NULL, 25) -> 'items'), 1,
  '(31) the queue lists the open request');
SELECT is(public.api_get_practitioner_verification(pg_temp._v('a_req')::uuid) ->> 'cnic_on_file', 'true',
  '(32) the review view confirms a CNIC is on file without returning it');
SELECT pg_temp._upload('shot1', 'register_screenshot');
SELECT throws_ok($$SELECT public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'approve',
  pg_temp._evidence('[{"code":"cardiology","verified":true,"qualification_seen":"FCPS"}]', pg_temp._v('shot1')), NULL, gen_random_uuid())$$,
  'P0001', 'illegal_verification_transition', '(33) approval straight from submitted is refused');
SELECT is(public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'start_review', NULL, NULL, gen_random_uuid()) ->> 'status',
  'in_review', '(34) start_review moves the request into review');
SELECT throws_ok($$SELECT public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'approve', NULL, NULL, gen_random_uuid())$$,
  'P0001', 'evidence_required', '(35) approval without evidence is refused');
SELECT throws_ok($$SELECT public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'approve',
  pg_temp._evidence('[{"code":"cardiology","verified":true,"qualification_seen":"FCPS"},{"code":"dermatology","verified":false}]',
  gen_random_uuid()::text), NULL, gen_random_uuid())$$,
  'P0001', 'evidence_required', '(36) approval without the reviewer''s register screenshot is refused');
SELECT throws_ok($$SELECT public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'approve',
  pg_temp._evidence('[{"code":"cardiology","verified":true,"qualification_seen":"FCPS"}]', pg_temp._v('shot1')), NULL, gen_random_uuid())$$,
  'P0001', 'evidence_required', '(37) every claimed specialty must be answered one by one');
SELECT throws_ok($$SELECT public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'request_info', NULL, NULL, gen_random_uuid())$$,
  'P0001', 'reason_required', '(38) asking for more information needs a reason');
SELECT is(public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'approve',
  pg_temp._evidence('[{"code":"cardiology","verified":false},{"code":"dermatology","verified":false}]', pg_temp._v('shot1')),
  NULL, gen_random_uuid()) ->> 'status', 'needs_info', '(39) approval with no verified specialty goes to needs_info, never approved');
RESET ROLE;
SELECT ok(NOT EXISTS (SELECT 1 FROM public.organizations o WHERE o.submitted_by = 'a3000000-0000-0000-0000-000000000010')
  AND NOT EXISTS (SELECT 1 FROM public.practitioners p WHERE p.user_id = 'a3000000-0000-0000-0000-000000000010'),
  '(40) a needs_info outcome provisions nothing');

-- Self-review: a super-admin's own request (planted directly; a super-admin cannot be a pending applicant).
INSERT INTO authz.practitioner_verification_requests (id, user_id, practice_type, pmdc_registration_no,
  registration_category, name_on_register, cnic_blind_index, specialty_codes, specialty_claims, status)
VALUES ('c3000000-0000-0000-0000-0000000000ff', 'a3000000-0000-0000-0000-000000000001', 'medical', '99999-P', 'full',
        'Self Reviewer', '\x00', ARRAY['cardiology'], '[]', 'submitted');
SET LOCAL ROLE authenticated;
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000001', 'aal2');
SELECT throws_ok($$SELECT public.api_review_practitioner_verification('c3000000-0000-0000-0000-0000000000ff', 'start_review', NULL, NULL, gen_random_uuid())$$,
  'P0001', 'self_review_forbidden', '(41) a reviewer cannot review their own request');

-- ── 5. Resubmission and approval ──────────────────────────────────────────────────────────────────
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000010');
SELECT is(public.api_submit_practitioner_verification(pg_temp._payload('medical',
  jsonb_build_array(pg_temp._spec('cardiology', pg_temp._v('a_cert1')), pg_temp._spec('dermatology', pg_temp._v('a_cert2'))),
  jsonb_build_array(pg_temp._v('a_pmdc'), pg_temp._v('a_degree'))), gen_random_uuid()) ->> 'verification_request_id',
  pg_temp._v('a_req'), '(42) after needs_info the applicant resubmits the same request');
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000001', 'aal2');
SELECT public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'start_review', NULL, NULL, gen_random_uuid());
INSERT INTO _t3 SELECT 'a_appr', public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'approve',
  pg_temp._evidence('[{"code":"cardiology","verified":true,"qualification_seen":"FCPS Cardiology"},{"code":"dermatology","verified":false}]',
  pg_temp._v('shot1')), NULL, 'c3000000-0000-0000-0000-000000000003')::text;
SELECT is(pg_temp._v('a_appr')::jsonb ->> 'status', 'approved', '(43) approval with evidence succeeds');
SELECT is(public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'approve', NULL, NULL,
  'c3000000-0000-0000-0000-000000000003'), pg_temp._v('a_appr')::jsonb, '(44) replaying the approval returns the same result');
SELECT throws_ok($$SELECT public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'approve',
  pg_temp._evidence('[{"code":"cardiology","verified":true,"qualification_seen":"FCPS"},{"code":"dermatology","verified":false}]',
  pg_temp._v('shot1')), NULL, gen_random_uuid())$$,
  'P0001', 'illegal_verification_transition', '(45) a second approval with a new request id is refused');
RESET ROLE;
INSERT INTO _t3 SELECT 'a_fac', pg_temp._v('a_appr')::jsonb -> 'provisioned' ->> 'facility_id';
INSERT INTO _t3 SELECT 'a_prac', pg_temp._v('a_appr')::jsonb -> 'provisioned' ->> 'practitioner_id';
SELECT is((SELECT count(*)::int FROM public.organizations o
           WHERE o.submitted_by = 'a3000000-0000-0000-0000-000000000010' AND o.kind = 'solo_practice'
             AND o.legal_registration_no IS NULL), 1, '(46) exactly one solo_practice organization is provisioned');
SELECT is((SELECT count(*)::int FROM public.facilities f JOIN public.organizations o ON o.id = f.organization_id
           WHERE o.submitted_by = 'a3000000-0000-0000-0000-000000000010' AND f.type = 'clinic' AND f.status = 'active'),
  1, '(47) exactly one active clinic facility is provisioned');
SELECT results_eq($$SELECT role FROM public.facility_memberships WHERE user_id = 'a3000000-0000-0000-0000-000000000010'$$,
  ARRAY['doctor'], '(48) exactly one membership, as doctor, at the solo practice');
SELECT is((SELECT identifier_system || '|' || identifier_value || '|' || active::text FROM public.practitioners
           WHERE user_id = 'a3000000-0000-0000-0000-000000000010'), 'urn:wumi:pmdc-registration|12345-P|true',
  '(49) the practitioner row carries the PMDC identifier');
SELECT results_eq($$SELECT specialty_code FROM public.practitioner_specialties WHERE practitioner_id = pg_temp._v('a_prac')::uuid$$,
  ARRAY['cardiology'], '(50) only the verified specialty is written; the unverified one is dropped');
SELECT is((SELECT role || '|' || status FROM authz.user_coarse_roles WHERE user_id = 'a3000000-0000-0000-0000-000000000010'),
  'doctor|active', '(51) the coarse role becomes an active doctor');
SELECT is((SELECT count(*)::int FROM authz.user_permission_overrides
           WHERE user_id = 'a3000000-0000-0000-0000-000000000010' AND facility_id = pg_temp._v('a_fac')::uuid AND effect = 'grant'
             AND permission IN ('availability.write', 'staff.manage', 'billing.manage')),
  3, '(52) practice-admin authority is three facility-scoped grants');
SELECT ok(NOT EXISTS (SELECT 1 FROM authz.permissions WHERE permission = 'directory.profile.manage')
          OR EXISTS (SELECT 1 FROM authz.user_permission_overrides
                     WHERE user_id = 'a3000000-0000-0000-0000-000000000010' AND facility_id = pg_temp._v('a_fac')::uuid
                       AND permission = 'directory.profile.manage' AND effect = 'grant'),
  '(52b) the practitioner may edit the practice directory page once Track 4''s permission exists');
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000010');
SELECT ok(authz.has_permission('availability.write', pg_temp._v('a_fac')::uuid)
          AND authz.has_permission('staff.manage', pg_temp._v('a_fac')::uuid)
          AND authz.has_permission('encounter.write', pg_temp._v('a_fac')::uuid),
  '(53) the practitioner has doctor and practice-admin permissions at their practice');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_set_practitioner_specialties(NULL, ARRAY['cardiology','dermatology'], 'cardiology', NULL)$$,
  'P0001', 'not_authorized', '(54) a solo practitioner cannot self-add an unverified specialty');

-- ── 6. Profile, practice details, publication ─────────────────────────────────────────────────────
SELECT throws_ok($$SELECT public.api_update_my_practitioner_profile('{"bio":"The best cardiologist in Lahore"}',
  (public.api_get_my_practitioner_onboarding() ->> 'profile_version')::int, gen_random_uuid())$$,
  'P0001', 'prohibited_claim', '(55) quality claims are refused (PMDC Code of Ethics reg. 31)');
SELECT throws_ok($$SELECT public.api_update_my_practitioner_profile('{"bio":"Heart care"}', 999, gen_random_uuid())$$,
  'P0001', 'version_conflict', '(56) a stale version is refused');
SELECT throws_ok($$SELECT public.api_update_my_practitioner_profile('{"rating":5}',
  (public.api_get_my_practitioner_onboarding() ->> 'profile_version')::int, gen_random_uuid())$$,
  'P0001', 'invalid_profile_field', '(57) unknown profile fields are refused');
SELECT throws_ok($$SELECT public.api_submit_profile_for_publication(gen_random_uuid())$$,
  'P0001', 'profile_incomplete', '(58) an incomplete profile cannot go to moderation');
SELECT is((public.api_update_my_practitioner_profile('{"bio":"Consultant cardiologist. Heart checks and follow-up.","languages":["English","Urdu"],"gender":"female"}',
  (public.api_get_my_practitioner_onboarding() ->> 'profile_version')::int, gen_random_uuid()) ->> 'publish_status'),
  'draft', '(59) a valid profile update saves as draft');
SELECT throws_ok($$SELECT public.api_set_my_practice_details('{"parking":true}',
  (public.api_get_my_practitioner_onboarding() ->> 'profile_version')::int, gen_random_uuid())$$,
  'P0001', 'invalid_practice_field', '(60) unknown practice fields are refused');
SELECT ok((public.api_set_my_practice_details(
  '{"practice_name":"Iqbal Heart Clinic","address":{"line1":"12 Main Boulevard","area":"Gulberg","city":"Lahore","province":"Punjab"},"consultation_modes":["in_person"],"fee_minor":300000,"services":["ECG","Echocardiography"]}',
  (public.api_get_my_practitioner_onboarding() ->> 'profile_version')::int, gen_random_uuid()) ->> 'version') IS NOT NULL,
  '(61) practice details save');
SELECT public.api_upsert_availability_template(pg_temp._v('a_prac')::uuid, pg_temp._v('a_fac')::uuid, 1,
  '09:00', '13:00', 20, current_date, NULL, true, NULL);
SELECT is(public.api_submit_profile_for_publication(gen_random_uuid()) ->> 'publish_status', 'pending_review',
  '(62) a complete profile moves to pending_review (T4 publishes)');
RESET ROLE;
SELECT is((SELECT name || '|' || (address ->> 'city') FROM public.facilities WHERE id = pg_temp._v('a_fac')::uuid),
  'Iqbal Heart Clinic|Lahore', '(63) the practice name and address land on the facility');

-- ── 7. Dentist path ───────────────────────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000011');
SELECT pg_temp._upload('d_pmdc', 'pmdc_certificate');
SELECT pg_temp._upload('d_degree', 'degree');
SELECT pg_temp._upload('d_cert', 'specialty_certificate');
INSERT INTO _t3 SELECT 'd_req', public.api_submit_practitioner_verification(pg_temp._payload('dental',
  jsonb_build_array(pg_temp._spec('orthodontics', pg_temp._v('d_cert'))),
  jsonb_build_array(pg_temp._v('d_pmdc'), pg_temp._v('d_degree'))) || '{"pmdc_registration_no":"4321-D","name_on_register":"Bilal Ahmed"}',
  gen_random_uuid()) ->> 'verification_request_id';
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000002', 'aal2');
SELECT pg_temp._upload('shot2', 'register_screenshot');
SELECT public.api_review_practitioner_verification(pg_temp._v('d_req')::uuid, 'start_review', NULL, NULL, gen_random_uuid());
INSERT INTO _t3 SELECT 'd_fac', public.api_review_practitioner_verification(pg_temp._v('d_req')::uuid, 'approve',
  pg_temp._evidence('[{"code":"orthodontics","verified":true,"qualification_seen":"MOrth"}]', pg_temp._v('shot2')),
  NULL, gen_random_uuid()) -> 'provisioned' ->> 'facility_id';
RESET ROLE;
SELECT is((SELECT type FROM public.facilities WHERE id = pg_temp._v('d_fac')::uuid), 'dental',
  '(64) a dentist''s practice is a dental facility');
SELECT ok(authz.dental_enabled(pg_temp._v('d_fac')::uuid), '(65) dentist approval enables dental features');

-- ── 8. Rejection ──────────────────────────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000013');
SELECT pg_temp._upload('r_pmdc', 'pmdc_certificate');
SELECT pg_temp._upload('r_degree', 'degree');
SELECT pg_temp._upload('r_cert', 'specialty_certificate');
INSERT INTO _t3 SELECT 'r_req', public.api_submit_practitioner_verification(pg_temp._payload('medical',
  jsonb_build_array(pg_temp._spec('dermatology', pg_temp._v('r_cert'))),
  jsonb_build_array(pg_temp._v('r_pmdc'), pg_temp._v('r_degree'))), gen_random_uuid()) ->> 'verification_request_id';
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000001', 'aal2');
SELECT is(public.api_review_practitioner_verification(pg_temp._v('r_req')::uuid, 'reject', NULL,
  'Registration not found on the PMDC register', gen_random_uuid()) ->> 'status', 'rejected', '(66) a request can be rejected with a reason');
RESET ROLE;
SELECT ok(NOT EXISTS (SELECT 1 FROM public.organizations WHERE submitted_by = 'a3000000-0000-0000-0000-000000000013')
  AND NOT EXISTS (SELECT 1 FROM public.practitioners WHERE user_id = 'a3000000-0000-0000-0000-000000000013')
  AND (SELECT status FROM authz.user_coarse_roles WHERE user_id = 'a3000000-0000-0000-0000-000000000013') = 'pending',
  '(67) rejection provisions nothing and grants no role');

-- ── 9. Suspension ─────────────────────────────────────────────────────────────────────────────────
INSERT INTO public.appointments (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES ('e3000000-0000-0000-0000-000000000001', 'b3000000-0000-0000-0000-000000000012', pg_temp._v('a_fac')::uuid,
        pg_temp._v('a_prac')::uuid, 'booked', timestamptz '2054-09-07 09:00:00+05', timestamptz '2054-09-07 09:20:00+05', 'Asia/Karachi');
SET LOCAL ROLE authenticated;
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000001', 'aal2');
SELECT is(public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'suspend', NULL,
  'Complaint under PMDC investigation', gen_random_uuid()) ->> 'status', 'suspended', '(68) a practitioner can be suspended');
RESET ROLE;
SELECT ok((SELECT NOT active FROM public.practitioners WHERE id = pg_temp._v('a_prac')::uuid)
  AND (SELECT publish_status FROM public.practitioner_profiles WHERE practitioner_id = pg_temp._v('a_prac')::uuid) = 'suspended'
  AND NOT EXISTS (SELECT 1 FROM public.practitioner_availability WHERE practitioner_id = pg_temp._v('a_prac')::uuid AND active)
  AND NOT authz.is_bookable_window(pg_temp._v('a_prac')::uuid, pg_temp._v('a_fac')::uuid,
        timestamptz '2054-09-14 09:00:00+05', timestamptz '2054-09-14 09:20:00+05'),
  '(69) suspension unpublishes, switches hours off and blocks new bookings');
SET LOCAL ROLE authenticated;
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000012');
SELECT is(public.api_get_appointment_labels(ARRAY['e3000000-0000-0000-0000-000000000001'::uuid])
  -> 'e3000000-0000-0000-0000-000000000001' ->> 'practitioner_notice', 'practitioner_unavailable',
  '(70) the patient still sees the existing appointment, with a notice');
RESET ROLE;

-- ── 9b. Reinstatement needs fresh evidence ────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000001', 'aal2');
SELECT throws_ok($$SELECT public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'reinstate', NULL, NULL, gen_random_uuid())$$,
  'P0001', 'evidence_required', '(73) reinstatement without new evidence is refused');
SELECT is(public.api_review_practitioner_verification(pg_temp._v('a_req')::uuid, 'reinstate',
  pg_temp._evidence('[{"code":"cardiology","verified":true,"qualification_seen":"FCPS"},{"code":"dermatology","verified":false}]',
  pg_temp._v('shot1')), NULL, gen_random_uuid()) ->> 'status', 'approved', '(74) reinstatement with evidence restores approval');
RESET ROLE;
SELECT ok((SELECT active FROM public.practitioners WHERE id = pg_temp._v('a_prac')::uuid)
  AND (SELECT publish_status FROM public.practitioner_profiles WHERE practitioner_id = pg_temp._v('a_prac')::uuid) = 'unpublished'
  AND (SELECT count(*) FROM public.organizations WHERE submitted_by = 'a3000000-0000-0000-0000-000000000010') = 1,
  '(75) reinstatement reactivates without a second practice and returns the profile to moderation');

-- ── 9c. Two-person approval (flag on) ─────────────────────────────────────────────────────────────
UPDATE authz.feature_flags SET enabled = true WHERE key = 'practitioner_two_person_approval';
SET LOCAL ROLE authenticated;
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000014');
SELECT pg_temp._upload('t_pmdc', 'pmdc_certificate');
SELECT pg_temp._upload('t_degree', 'degree');
SELECT pg_temp._upload('t_cert', 'specialty_certificate');
INSERT INTO _t3 SELECT 't_req', public.api_submit_practitioner_verification(pg_temp._payload('medical',
  jsonb_build_array(pg_temp._spec('dermatology', pg_temp._v('t_cert'))),
  jsonb_build_array(pg_temp._v('t_pmdc'), pg_temp._v('t_degree'))) || '{"pmdc_registration_no":"55555-P"}', gen_random_uuid()) ->> 'verification_request_id';
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000001', 'aal2');
SELECT public.api_review_practitioner_verification(pg_temp._v('t_req')::uuid, 'start_review', NULL, NULL, gen_random_uuid());
INSERT INTO _t3 SELECT 't_first', public.api_review_practitioner_verification(pg_temp._v('t_req')::uuid, 'approve',
  pg_temp._evidence('[{"code":"dermatology","verified":true,"qualification_seen":"FCPS"}]', pg_temp._v('shot1')), NULL, gen_random_uuid())::text;
SELECT throws_ok($$SELECT public.api_review_practitioner_verification(pg_temp._v('t_req')::uuid, 'approve',
  pg_temp._evidence('[{"code":"dermatology","verified":true,"qualification_seen":"FCPS"}]', pg_temp._v('shot1')), NULL, gen_random_uuid())$$,
  'P0001', 'self_review_forbidden', '(76) with two-person approval on, the first approver cannot also give the second');
SELECT pg_temp._as('a3000000-0000-0000-0000-000000000002', 'aal2');
SELECT ok((pg_temp._v('t_first')::jsonb ->> 'awaiting_second_approval') = 'true'
  AND (public.api_review_practitioner_verification(pg_temp._v('t_req')::uuid, 'approve',
       pg_temp._evidence('[{"code":"dermatology","verified":true,"qualification_seen":"FCPS"}]', pg_temp._v('shot2')),
       NULL, gen_random_uuid()) ->> 'status') = 'approved',
  '(77) the first approval waits; a second, different super-admin completes it');
RESET ROLE;

-- ── 10. Expiry sweep (dentist, still approved) ────────────────────────────────────────────────────
UPDATE authz.practitioner_verification_requests SET expires_at = current_date + 20 WHERE id = pg_temp._v('d_req')::uuid;
SELECT ok((SELECT (authz.sweep_expiring_practitioner_credentials(true) ->> 'warned_30')::int) = 1
  AND (SELECT expiry_warning_days FROM authz.practitioner_verification_requests WHERE id = pg_temp._v('d_req')::uuid) IS NULL
  AND NOT EXISTS (SELECT 1 FROM public.notifications WHERE recipient_uid = 'a3000000-0000-0000-0000-000000000011')
  AND NOT EXISTS (SELECT 1 FROM authz.practitioner_credential_sweep_runs),
  '(71) a dry run reports the warning and writes nothing');
UPDATE authz.practitioner_verification_requests SET expires_at = current_date - 1 WHERE id = pg_temp._v('d_req')::uuid;
INSERT INTO _t3 SELECT 'sweep1', authz.sweep_expiring_practitioner_credentials(false)::text;
INSERT INTO _t3 SELECT 'sweep2', authz.sweep_expiring_practitioner_credentials(false)::text;
SELECT ok((pg_temp._v('sweep1')::jsonb ->> 'expired')::int = 1 AND (pg_temp._v('sweep2')::jsonb ->> 'expired')::int = 0
  AND (SELECT status FROM authz.practitioner_verification_requests WHERE id = pg_temp._v('d_req')::uuid) = 'expired'
  AND (SELECT publish_status FROM public.practitioner_profiles p JOIN public.practitioners pr ON pr.id = p.practitioner_id
       WHERE pr.user_id = 'a3000000-0000-0000-0000-000000000011') IN ('draft', 'unpublished'),
  '(72) the sweep expires the credential once and is idempotent on re-run');

SELECT * FROM finish();
ROLLBACK;
