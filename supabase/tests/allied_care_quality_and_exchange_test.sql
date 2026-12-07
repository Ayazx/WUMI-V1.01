BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(41);

-- ── 1. Schema & Table Presence ───────────────────────────────────────────────
SELECT has_table('authz', 'rehab_discipline_templates', 'rehab_discipline_templates table exists');
SELECT has_table('authz', 'rehab_visit_entitlements', 'rehab_visit_entitlements table exists');
SELECT has_table('authz', 'quality_measure_definitions', 'quality_measure_definitions table exists');
SELECT has_table('authz', 'quality_measure_observations', 'quality_measure_observations table exists');
SELECT has_table('authz', 'quality_incidents', 'quality_incidents table exists');
SELECT has_table('authz', 'external_exchange_profiles', 'external_exchange_profiles table exists');
SELECT has_table('authz', 'public_health_disclosures', 'public_health_disclosures table exists');
SELECT has_table('authz', 'research_data_requests', 'research_data_requests table exists');

-- ── 2. Unauthenticated Fail-Closed Checks ────────────────────────────────────
SET LOCAL ROLE anon;
SELECT throws_ok(
  $$SELECT public.api_consume_rehab_entitlement('00000000-0000-0000-0000-0000000000c1', 'e1000000-0000-0000-0000-000000000001')$$,
  '42501', NULL, 'anon cannot consume rehab entitlement'
);
SELECT throws_ok(
  $$SELECT public.api_get_facility_quality_dashboard('00000000-0000-0000-0000-0000000000c1')$$,
  '42501', NULL, 'anon cannot read quality dashboard'
);
SELECT throws_ok(
  $$SELECT public.api_evaluate_governed_disclosure('00000000-0000-0000-0000-0000000000c1', 'research', 'e2000000-0000-0000-0000-000000000001')$$,
  '42501', NULL, 'anon cannot evaluate governed disclosure'
);
RESET ROLE;

-- ── 3. Setup Fixtures ────────────────────────────────────────────────────────
INSERT INTO authz.user_permission_overrides (user_id, facility_id, permission, effect)
VALUES (
  (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'),
  '00000000-0000-0000-0000-0000000000c1',
  'rehabilitation.plan.write',
  'grant'
) ON CONFLICT DO NOTHING;

INSERT INTO authz.rehab_discipline_templates (facility_id, discipline, instrument_code, required_credential, interpreter_supported, approved_by, approved_at, active)
VALUES (
  '00000000-0000-0000-0000-0000000000c1', 'physiotherapy', 'ODI', 'Licensed Physiotherapist', true,
  (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'), clock_timestamp(), true
) ON CONFLICT DO NOTHING;

INSERT INTO authz.rehab_visit_entitlements (id, facility_id, patient_id, authorized_sessions, used_sessions, valid_until, payer_ref)
VALUES
  ('e1000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'e0000000-0000-0000-0000-0000000000d1', 1, 0, CURRENT_DATE + 30, 'PAYER-ACTIVE-1'),
  ('e1000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-0000000000c1', 'e0000000-0000-0000-0000-0000000000d1', 5, 0, CURRENT_DATE - 1, 'PAYER-EXPIRED-1')
ON CONFLICT (id) DO NOTHING;

-- ── 4. Allied Care Templates & Entitlements (AH01, AH05) ─────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT is(
  jsonb_array_length(public.api_get_rehab_governance_context('00000000-0000-0000-0000-0000000000c1', 'e0000000-0000-0000-0000-0000000000d1')->'templates'),
  1, 'Approved active rehab template is returned'
);
SELECT is(
  public.api_consume_rehab_entitlement('00000000-0000-0000-0000-0000000000c1', 'e1000000-0000-0000-0000-000000000001')->>'remaining_sessions',
  '0', 'Consuming 1-session entitlement leaves 0 remaining'
);
SELECT throws_ok(
  $$SELECT public.api_consume_rehab_entitlement('00000000-0000-0000-0000-0000000000c1', 'e1000000-0000-0000-0000-000000000001')$$,
  'P0001', 'rehab_entitlement_exhausted', 'Exhausted rehab entitlement blocks over-entitlement billing'
);
SELECT throws_ok(
  $$SELECT public.api_consume_rehab_entitlement('00000000-0000-0000-0000-0000000000c1', 'e1000000-0000-0000-0000-000000000002')$$,
  'P0001', 'rehab_entitlement_expired', 'Expired rehab entitlement is rejected'
);

RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'patient@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_consume_rehab_entitlement('00000000-0000-0000-0000-0000000000c1', 'e1000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized', 'Patient cannot consume staff rehab entitlement'
);
SELECT throws_ok(
  $$SELECT public.api_get_rehab_governance_context('00000000-0000-0000-0000-0000000000c1', NULL)$$,
  'P0001', 'not_authorized', 'Patient cannot read facility rehab governance context'
);

-- ── 5. Rehab Plateau & Return Referral (AH04, A12) ───────────────────────────
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT set_config('wumi.renc', public.api_save_encounter(
  'e0000000-0000-0000-0000-0000000000d1',
  '00000000-0000-0000-0000-0000000000c1',
  'AMB', 'Rehab intake', 'Initial PT evaluation', NULL, NULL
)::text, true);

SELECT set_config('wumi.rplan', (public.api_create_rehabilitation_plan(
  '00000000-0000-0000-0000-0000000000c1',
  current_setting('wumi.renc')::uuid,
  'b1000000-0000-0000-0000-000000000001',
  'Lumbar Mobility Plan',
  'ODI 44% at intake',
  'ODI score',
  '<= 20%',
  'Perform daily gentle lumbar flexion stretches for 15 minutes.',
  CURRENT_DATE + 14
)->>'plan_id'), true);

SELECT set_config('wumi.plateau', public.api_record_rehab_plateau_and_return_referral(
  '00000000-0000-0000-0000-0000000000c1',
  current_setting('wumi.renc')::uuid,
  current_setting('wumi.rplan')::uuid,
  'plateau',
  'No further ODI improvement over 4 consecutive sessions',
  'orthopedics',
  'Patient plateaued on conservative PT; needs orthopedic reassessment.',
  'b2000000-0000-0000-0000-000000000001'
)::text, true);

SELECT is(current_setting('wumi.plateau')::jsonb->>'event_kind', 'plateau', 'Plateau event recorded in rehabilitation journal');
SELECT ok((current_setting('wumi.plateau')::jsonb->>'referral_id')::uuid IS NOT NULL, 'Linked return clinical_referrals row created');

RESET ROLE;
SELECT is(
  (SELECT status FROM public.clinical_referrals WHERE id = (current_setting('wumi.plateau')::jsonb->>'referral_id')::uuid),
  'pending', 'Return referral starts in pending status'
);

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  format($$SELECT public.api_record_rehab_plateau_and_return_referral('00000000-0000-0000-0000-0000000000c1',%L,%L,'invalid','note','ortho','Reason over ten chars','b2000000-0000-0000-0000-000000000002')$$, current_setting('wumi.renc'), current_setting('wumi.rplan')),
  'P0001', 'invalid_argument', 'Invalid plateau event kind is rejected'
);
SELECT throws_ok(
  format($$SELECT public.api_record_rehab_plateau_and_return_referral('00000000-0000-0000-0000-0000000000c1',%L,%L,'plateau','note','ortho','short','b2000000-0000-0000-0000-000000000003')$$, current_setting('wumi.renc'), current_setting('wumi.rplan')),
  'P0001', 'invalid_argument', 'Too-short return referral reason is rejected'
);

-- ── 6. Private Quality Measures & Incident Follow-Through (OP05, A15, ST12) ──
RESET ROLE;
INSERT INTO authz.quality_measure_definitions (id, facility_id, measure_code, title, numerator_definition, denominator_definition, approved_by, approved_at, active)
VALUES (
  'e3000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-0000000000c1',
  'CRITICAL-ACK-15M',
  'Critical Lab Acknowledged Within 15 Minutes',
  'Critical results acknowledged <= 15 minutes',
  'All released critical laboratory results in period',
  (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'),
  clock_timestamp(),
  true
) ON CONFLICT (id) DO NOTHING;

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_record_quality_observation('00000000-0000-0000-0000-0000000000c1', 'e3000000-0000-0000-0000-000000000001', 2, 3, clock_timestamp() - interval '1 day', clock_timestamp() + interval '1 day')$$,
  'P0001', 'invalid_clock_or_measure', 'Future period_end clock is rejected'
);
SELECT throws_ok(
  $$SELECT public.api_record_quality_observation('00000000-0000-0000-0000-0000000000c1', 'e3000000-0000-0000-0000-000000000001', 5, 3, clock_timestamp() - interval '2 days', clock_timestamp() - interval '1 day')$$,
  'P0001', 'invalid_clock_or_measure', 'Numerator > denominator is rejected'
);
SELECT is(
  public.api_record_quality_observation('00000000-0000-0000-0000-0000000000c1', 'e3000000-0000-0000-0000-000000000001', 3, 4, clock_timestamp() - interval '2 days', clock_timestamp() - interval '1 day')->>'cohort_suppressed',
  'true', 'Small cohort (< 5) observation is flagged suppressed'
);

SELECT set_config('wumi.q_small', public.api_get_facility_quality_dashboard('00000000-0000-0000-0000-0000000000c1')::text, true);
SELECT is(current_setting('wumi.q_small')::jsonb->'measures'->0->>'cohort_suppressed', 'true', 'Quality dashboard suppresses cohort < 5');
SELECT is(current_setting('wumi.q_small')::jsonb->'measures'->0->>'rate_percent', NULL, 'Rate percent is null when cohort < 5');
SELECT is(current_setting('wumi.q_small')::jsonb->'measures'->0->>'numerator_count', NULL, 'Numerator count is null when cohort < 5');

SELECT is(
  public.api_record_quality_observation('00000000-0000-0000-0000-0000000000c1', 'e3000000-0000-0000-0000-000000000001', 8, 10, clock_timestamp() - interval '12 hours', clock_timestamp() - interval '1 minute')->>'cohort_suppressed',
  'false', 'Cohort >= 5 observation is not suppressed'
);
SELECT set_config('wumi.q_ok', public.api_get_facility_quality_dashboard('00000000-0000-0000-0000-0000000000c1')::text, true);
SELECT is(current_setting('wumi.q_ok')::jsonb->'measures'->0->>'rate_percent', '80.0', 'Quality dashboard computes rate when cohort >= 5');

SELECT is(
  public.api_upsert_quality_incident('00000000-0000-0000-0000-0000000000c1', 'Specimen label mismatch', 'high', 'Manual transcription on reception desk', clock_timestamp() - interval '2 hours', 'open', 'b3000000-0000-0000-0000-000000000001')->>'status',
  'open', 'Quality incident created in open status'
);
SELECT is(
  public.api_upsert_quality_incident('00000000-0000-0000-0000-0000000000c1', 'Specimen label mismatch', 'high', 'Barcode scanner calibrated', clock_timestamp() - interval '2 hours', 'closed', 'b3000000-0000-0000-0000-000000000001')->>'status',
  'closed', 'Quality incident transitions to closed'
);

-- ── 7. Governed External Exchange Contracts (EX01, EX03, EX04, ST13) ──────────
RESET ROLE;
INSERT INTO authz.public_health_disclosures (id, facility_id, disclosure_basis, case_definition, recipient_authority, status, created_by)
VALUES (
  'e4000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-0000000000c1',
  'Notifiable disease statute', 'Confirmed dengue NS1+', 'Punjab Health Dept', 'pending_approval',
  (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev')
) ON CONFLICT (id) DO NOTHING;

INSERT INTO authz.research_data_requests (id, facility_id, purpose_limitation, requester_org, reidentification_review_status, created_by)
VALUES (
  'e5000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-0000000000c1',
  'Aggregate glycemic control retrospective audit', 'Aga Khan Research Unit', 'pending',
  (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev')
) ON CONFLICT (id) DO NOTHING;

SELECT throws_ok(
  $$INSERT INTO authz.external_exchange_profiles (facility_id, partner_name, profile_url, jurisdiction_code, release_version, active)
    VALUES ('00000000-0000-0000-0000-0000000000c1', 'Partner Lab', 'https://fhir.example.pk/r4', 'PK', '4.0.1', true)$$,
  '23514', NULL, 'Unverified external exchange profile cannot be marked active'
);

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT is(
  public.api_evaluate_governed_disclosure('00000000-0000-0000-0000-0000000000c1', 'public_health', 'e4000000-0000-0000-0000-000000000001')->>'authorized',
  'false', 'Unapproved public-health disclosure fails closed'
);
SELECT is(
  public.api_evaluate_governed_disclosure('00000000-0000-0000-0000-0000000000c1', 'public_health', 'e4000000-0000-0000-0000-000000000001')->>'rows_released',
  '0', 'Unapproved public-health disclosure releases 0 rows'
);
SELECT is(
  public.api_evaluate_governed_disclosure('00000000-0000-0000-0000-0000000000c1', 'research', 'e5000000-0000-0000-0000-000000000001')->>'authorized',
  'false', 'Unapproved research data request fails closed'
);
SELECT is(
  public.api_evaluate_governed_disclosure('00000000-0000-0000-0000-0000000000c1', 'research', 'e5000000-0000-0000-0000-000000000001')->>'reason',
  'reidentification_signoff_required', 'Research request requires reidentification signoff'
);
SELECT throws_ok(
  $$SELECT public.api_evaluate_governed_disclosure('00000000-0000-0000-0000-0000000000c1', 'unknown', 'e5000000-0000-0000-0000-000000000001')$$,
  'P0001', 'invalid_argument', 'Unknown disclosure kind is rejected'
);

-- Approve both and verify authorization succeeds
RESET ROLE;
UPDATE authz.public_health_disclosures
SET status = 'approved',
    recipient_verified_by = (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'),
    recipient_verified_at = clock_timestamp()
WHERE id = 'e4000000-0000-0000-0000-000000000001';

UPDATE authz.research_data_requests
SET reidentification_review_status = 'approved',
    reviewed_by = (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'),
    reviewed_at = clock_timestamp()
WHERE id = 'e5000000-0000-0000-0000-000000000001';

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT is(
  public.api_evaluate_governed_disclosure('00000000-0000-0000-0000-0000000000c1', 'public_health', 'e4000000-0000-0000-0000-000000000001')->>'authorized',
  'true', 'Approved and verified public-health disclosure is authorized'
);
SELECT is(
  public.api_evaluate_governed_disclosure('00000000-0000-0000-0000-0000000000c1', 'research', 'e5000000-0000-0000-0000-000000000001')->>'authorized',
  'true', 'Approved research request with reidentification signoff is authorized'
);

-- Also verify 42nd assertion: approved active exchange profile inserts cleanly
RESET ROLE;
SELECT lives_ok(
  $$INSERT INTO authz.external_exchange_profiles (facility_id, partner_name, profile_url, jurisdiction_code, release_version, verified_by, verified_at, active)
    VALUES ('00000000-0000-0000-0000-0000000000c1', 'Verified Lab Partner', 'https://fhir.example.pk/r4', 'PK', '4.0.1',
      (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'), clock_timestamp(), true)$$,
  'Verified external exchange profile can be activated'
);

SELECT * FROM finish();
ROLLBACK;
