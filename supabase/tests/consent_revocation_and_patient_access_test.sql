BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(45);

-- ── 1. Schema, RLS & Privilege Hardening ─────────────────────────────────────
SELECT has_table('authz', 'consent_revocation_fences', 'consent_revocation_fences table exists');
SELECT has_table('authz', 'campaign_deep_links', 'campaign_deep_links table exists');
SELECT has_table('authz', 'account_recovery_requests', 'account_recovery_requests table exists');
SELECT has_table('authz', 'patient_feedback_entries', 'patient_feedback_entries table exists');
SELECT has_table('authz', 'provider_credential_checks', 'provider_credential_checks table exists');
SELECT has_table('authz', 'symptom_routing_protocols', 'symptom_routing_protocols table exists');
SELECT has_table('authz', 'telehealth_session_attestations', 'telehealth_session_attestations table exists');
SELECT has_column('public', 'patient_relationships', 'adolescent_confidentiality_lock', 'adolescent_confidentiality_lock column exists');
SELECT has_column('public', 'patient_relationships', 'confidential_categories', 'confidential_categories column exists');
SELECT has_column('public', 'consents', 'revoked_at', 'consents.revoked_at column exists');

-- ── 2. Setup Test Fixtures (as postgres before switching to authenticated) ───
INSERT INTO public.consents (id, patient_id, grantee_type, grantee_facility_id, scope, category, status)
VALUES (
  'f1000000-0000-0000-0000-000000000001',
  'e0000000-0000-0000-0000-0000000000d1',
  'facility',
  '00000000-0000-0000-0000-0000000000c1',
  'category',
  'labs',
  'active'
) ON CONFLICT (id) DO NOTHING;

INSERT INTO authz.campaign_deep_links (id, token_hash, target_env, facility_id, campaign_code, expires_at)
VALUES
  ('f2000000-0000-0000-0000-000000000001', 'valid_campaign_hash_0123456789abcdef', 'production', '00000000-0000-0000-0000-0000000000c1', 'LAHORE-OPD-2026', clock_timestamp() + interval '1 day'),
  ('f2000000-0000-0000-0000-000000000002', 'expired_campaign_hash_0123456789abcd', 'production', '00000000-0000-0000-0000-0000000000c1', 'EXPIRED-2025', clock_timestamp() - interval '1 hour')
ON CONFLICT (id) DO NOTHING;

-- ── 3. Unauthenticated Fail-Closed Checks ────────────────────────────────────
SET LOCAL ROLE anon;
SELECT throws_ok(
  $$SELECT public.api_revoke_consent_atomic('f1000000-0000-0000-0000-000000000001', 'no longer needed', 'a1000000-0000-0000-0000-000000000001')$$,
  '42501', NULL, 'anon cannot revoke consent'
);
SELECT throws_ok(
  $$SELECT public.api_evaluate_symptom_routing('00000000-0000-0000-0000-0000000000c1', 'respiratory', '{}'::text[])$$,
  '42501', NULL, 'anon cannot evaluate symptom routing'
);
SELECT throws_ok(
  $$SELECT public.api_get_facility_experience_summary('00000000-0000-0000-0000-0000000000c1')$$,
  '42501', NULL, 'anon cannot read facility experience summary'
);
RESET ROLE;

-- ── 4. Race-Safe Consent Revocation & Prior-Report Fence (SH04, EX02) ────────
SELECT is(authz.consent_is_fenced('f1000000-0000-0000-0000-000000000001'), false, 'Active consent is not fenced before revocation');

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_revoke_consent_atomic('f1000000-0000-0000-0000-000000000001', 'unauthorized attempt', 'a1000000-0000-0000-0000-000000000002')$$,
  'P0001', 'not_authorized', 'Non-owner doctor cannot revoke patient consent'
);

RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'patient@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT set_config('wumi.rev', public.api_revoke_consent_atomic(
  'f1000000-0000-0000-0000-000000000001',
  'Patient withdrew sharing',
  'a1000000-0000-0000-0000-000000000003'
)::text, true);
SELECT is(current_setting('wumi.rev')::jsonb->>'status', 'revoked', 'Atomic revoke transitions consent to revoked');
SELECT is(current_setting('wumi.rev')::jsonb->>'fenced', 'true', 'Atomic revoke creates revocation fence');
SELECT is(
  public.api_revoke_consent_atomic('f1000000-0000-0000-0000-000000000001', 'Patient withdrew sharing', 'a1000000-0000-0000-0000-000000000003')->>'idempotent',
  'true', 'Repeated atomic revoke with same request_id is idempotent'
);
RESET ROLE;
SELECT is(authz.consent_is_fenced('f1000000-0000-0000-0000-000000000001'), true, 'Revoked consent immediately blocks concurrent read via fence');

-- ── 5. Adolescent Confidentiality & Proxy Transitions (SH03) ─────────────────
INSERT INTO public.patient_relationships (id, patient_id, proxy_user_id, relationship, status, can_manage_consents, adolescent_confidentiality_lock, confidential_categories)
VALUES (
  'f3000000-0000-0000-0000-000000000001',
  'e0000000-0000-0000-0000-0000000000d1',
  (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'),
  'guardian',
  'active',
  true,
  true,
  ARRAY['mental_health', 'reproductive_health']
) ON CONFLICT DO NOTHING;

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);

SELECT is(authz.proxy_allows_category('e0000000-0000-0000-0000-0000000000d1', 'mental_health'), false, 'Adolescent confidentiality lock blocks locked category for proxy');
SELECT is(authz.proxy_allows_category('e0000000-0000-0000-0000-0000000000d1', 'labs'), true, 'Unlocked category remains accessible to active proxy');
SELECT is(authz.proxy_allows_category('e0000000-0000-0000-0000-0000000000d1', NULL), false, 'NULL category fails closed under adolescent confidentiality lock');

-- ── 6. Campaign Deep Links & Account Recovery (SH01, SH02) ───────────────────
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'patient@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_redeem_campaign_deep_link('expired_campaign_hash_0123456789abcd')$$,
  'P0001', 'campaign_token_expired', 'Expired campaign deep link token is rejected'
);
SELECT is(
  public.api_redeem_campaign_deep_link('valid_campaign_hash_0123456789abcdef')->>'campaign_code',
  'LAHORE-OPD-2026', 'Valid campaign deep link redeems once'
);
SELECT throws_ok(
  $$SELECT public.api_redeem_campaign_deep_link('valid_campaign_hash_0123456789abcdef')$$,
  'P0001', 'campaign_token_replayed', 'Replayed campaign deep link token is rejected'
);
SELECT throws_ok(
  $$SELECT public.api_redeem_campaign_deep_link('nonexistent_campaign_hash_0123456789')$$,
  'P0001', 'invalid_campaign_token', 'Unknown campaign deep link token is rejected'
);

SELECT is(
  public.api_submit_account_recovery('phone', 'sha256_recovery_evidence_hash_0001', true, 'a2000000-0000-0000-0000-000000000001')->>'status',
  'admin_review', 'Ambiguous CNIC/phone recovery routes to admin_review'
);
SELECT is(
  public.api_submit_account_recovery('email', 'sha256_recovery_evidence_hash_0002', false, 'a2000000-0000-0000-0000-000000000002')->>'status',
  'pending', 'Unambiguous recovery enters pending verification'
);

-- ── 7. Patient Feedback & Small-Cohort Suppression (< 5) (SH10) ──────────────
SELECT is(
  public.api_submit_patient_feedback('00000000-0000-0000-0000-0000000000c1', 5, 'Helpful clinic nurse and quick check-in', true, 'ur', 'a3000000-0000-0000-0000-000000000001')->>'assisted_support',
  'true', 'Patient can submit encrypted feedback with assisted support flag'
);
SELECT throws_ok(
  $$SELECT public.api_submit_patient_feedback('00000000-0000-0000-0000-0000000000c1', 6, 'Out of range rating', false, 'en', 'a3000000-0000-0000-0000-000000000002')$$,
  'P0001', 'invalid_argument', 'Out-of-range rating is rejected'
);

RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT set_config('wumi.fb_small', public.api_get_facility_experience_summary('00000000-0000-0000-0000-0000000000c1')::text, true);
SELECT is(current_setting('wumi.fb_small')::jsonb->>'cohort_suppressed', 'true', 'Experience summary suppresses cohort < 5');
SELECT is(current_setting('wumi.fb_small')::jsonb->>'total_responses', NULL, 'Total responses is null when cohort < 5');
SELECT is(current_setting('wumi.fb_small')::jsonb->>'average_rating', NULL, 'Average rating is null when cohort < 5');

-- FB-D57 (migration 345): the cohort counts people, not entries. Four more entries from the SAME patient
-- (5 entries, 1 person) stay suppressed; entries from four more patients (5 people) reveal the summary.
RESET ROLE;
INSERT INTO authz.patient_feedback_entries (facility_id, patient_id, rating, assisted_support, feedback_cipher, request_id)
SELECT '00000000-0000-0000-0000-0000000000c1', 'e0000000-0000-0000-0000-0000000000d1', 5, false, '\x01'::bytea, gen_random_uuid()
FROM generate_series(1, 4);
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;
SELECT is(public.api_get_facility_experience_summary('00000000-0000-0000-0000-0000000000c1')->>'cohort_suppressed', 'true',
  'Five entries from one patient stay suppressed (cohort counts people)');
RESET ROLE;
INSERT INTO public.patients (id, app_id, given_name, family_name)
SELECT ('e0000000-0000-0000-0000-0000000000e' || g)::uuid, authz.issue_app_id(), 'Cohort', 'Member ' || g FROM generate_series(1, 4) g;
DELETE FROM authz.patient_feedback_entries
 WHERE facility_id = '00000000-0000-0000-0000-0000000000c1' AND patient_id = 'e0000000-0000-0000-0000-0000000000d1'
   AND feedback_cipher = '\x01'::bytea;
INSERT INTO authz.patient_feedback_entries (facility_id, patient_id, rating, assisted_support, feedback_cipher, request_id)
SELECT '00000000-0000-0000-0000-0000000000c1', ('e0000000-0000-0000-0000-0000000000e' || g)::uuid, 5, false, '\x01'::bytea, gen_random_uuid()
FROM generate_series(1, 4) g;

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT set_config('wumi.fb_ok', public.api_get_facility_experience_summary('00000000-0000-0000-0000-0000000000c1')::text, true);
SELECT is(current_setting('wumi.fb_ok')::jsonb->>'cohort_suppressed', 'false', 'Experience summary reveals cohort >= 5');
SELECT is(current_setting('wumi.fb_ok')::jsonb->>'total_responses', '5', 'Total responses is 5 when cohort >= 5');

-- ── 8. Fail-Closed Symptom Navigation & Telehealth (SH06, CL01, CL11, A02) ───
SELECT set_config('wumi.sym_unapproved', public.api_evaluate_symptom_routing('00000000-0000-0000-0000-0000000000c1', 'cardiology', ARRAY['chest_pain'])::text, true);
SELECT is(current_setting('wumi.sym_unapproved')::jsonb->>'status', 'protocol_not_approved', 'Unapproved symptom routing fails closed');
SELECT is(current_setting('wumi.sym_unapproved')::jsonb->>'staffed_route_available', 'false', 'Staffed route is false when unapproved');
SELECT is(current_setting('wumi.sym_unapproved')::jsonb->>'red_flag_detected', 'true', 'Emergency red flags are still surfaced when protocol unapproved');
SELECT ok(char_length(current_setting('wumi.sym_unapproved')::jsonb->>'emergency_instructions') > 20, 'Emergency instructions always present');

-- Approve protocol & add verified on-duty credentialed provider
RESET ROLE;
INSERT INTO authz.provider_credential_checks (facility_id, user_id, license_number, issuing_authority, expires_at, on_duty, verified_by, verified_at)
VALUES (
  '00000000-0000-0000-0000-0000000000c1',
  (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'),
  'PMDC-99881-P', 'PMDC', CURRENT_DATE + 180, true,
  (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'), clock_timestamp()
) ON CONFLICT DO NOTHING;

INSERT INTO authz.symptom_routing_protocols (facility_id, jurisdiction_code, protocol_version, routing_rules, emergency_red_flags, approved_by, approved_at, active)
VALUES (
  '00000000-0000-0000-0000-0000000000c1', 'PK', 'v1.0',
  '{"cardiology":"cardiology","general":"primary_care"}'::jsonb,
  '["chest_pain","severe_dyspnea"]'::jsonb,
  (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'), clock_timestamp(), true
);

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'patient@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT set_config('wumi.sym_ok', public.api_evaluate_symptom_routing('00000000-0000-0000-0000-0000000000c1', 'cardiology', '{}'::text[])::text, true);
SELECT is(current_setting('wumi.sym_ok')::jsonb->>'status', 'routed', 'Approved protocol with on-duty coverage routes safely');
SELECT is(current_setting('wumi.sym_ok')::jsonb->>'recommended_specialty', 'cardiology', 'Approved protocol returns mapped specialty');

-- Telehealth session attestation (CL11)
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_attest_telehealth_session('ec000000-0000-0000-0000-0000000000f6', 'PK-LHR', false, true, 'connected')$$,
  'P0001', 'invalid_argument', 'Telehealth attestation rejects missing consent'
);
SELECT throws_ok(
  $$SELECT public.api_attest_telehealth_session('ec000000-0000-0000-0000-0000000000f6', 'PK-LHR', true, false, 'connected')$$,
  'P0001', 'invalid_argument', 'Telehealth attestation rejects missing exam limitation disclosure'
);
SELECT is(
  public.api_attest_telehealth_session('ec000000-0000-0000-0000-0000000000f6', 'PK-LHR', true, true, 'dropped_fallback_phone')->>'connection_state',
  'dropped_fallback_phone', 'Telehealth attestation records connection recovery state'
);

SELECT * FROM finish();
ROLLBACK;
