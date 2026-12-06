BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(28);

-- ── 1. Table, Columns, Index & Seed Baseline ─────────────────────────────────
SELECT has_table('authz', 'clinical_vocabulary_entries', 'clinical_vocabulary_entries table exists');
SELECT has_column('authz', 'clinical_vocabulary_entries', 'specialty', 'specialty column exists');
SELECT has_column('authz', 'clinical_vocabulary_entries', 'field_key', 'field_key column exists');
SELECT has_column('authz', 'clinical_vocabulary_entries', 'vocabulary_version', 'vocabulary_version column exists');
SELECT has_column('authz', 'clinical_vocabulary_entries', 'approved_by', 'approved_by column exists');
SELECT has_column('authz', 'clinical_vocabulary_entries', 'active', 'active column exists');

SELECT ok(
  (SELECT count(*) FROM authz.clinical_vocabulary_entries WHERE facility_id IS NULL AND active = true) >= 40,
  'Curated global baseline pack seeds at least 40 active phrases'
);
SELECT ok(
  (SELECT count(DISTINCT specialty) FROM authz.clinical_vocabulary_entries WHERE facility_id IS NULL) = 5,
  'All 5 specialties are seeded in global baseline'
);
SELECT ok(
  (SELECT count(DISTINCT field_key) FROM authz.clinical_vocabulary_entries WHERE facility_id IS NULL) = 5,
  'All 5 clinical field keys are seeded in global baseline'
);

-- ── 2. Governance Constraint Checks ──────────────────────────────────────────
SELECT throws_ok(
  $$INSERT INTO authz.clinical_vocabulary_entries (facility_id, specialty, field_key, phrase, active)
    VALUES ('00000000-0000-0000-0000-0000000000c1', 'general_practice', 'advice', 'Unapproved override', true)$$,
  '23514', NULL, 'Facility override cannot be active without approved_by and approved_at'
);
SELECT throws_ok(
  $$INSERT INTO authz.clinical_vocabulary_entries (facility_id, specialty, field_key, phrase, active)
    VALUES (NULL, 'invalid_specialty', 'advice', 'Bad specialty', true)$$,
  '23514', NULL, 'Invalid specialty is rejected by CHECK constraint'
);
SELECT throws_ok(
  $$INSERT INTO authz.clinical_vocabulary_entries (facility_id, specialty, field_key, phrase, active)
    VALUES (NULL, 'dental', 'invalidField', 'Bad field key', true)$$,
  '23514', NULL, 'Invalid field_key is rejected by CHECK constraint'
);

-- Insert approved facility override and inactive facility override
INSERT INTO authz.clinical_vocabulary_entries (
  facility_id, specialty, field_key, phrase, code_system, code_value, vocabulary_version, approved_by, approved_at, active
) VALUES
  (
    '00000000-0000-0000-0000-0000000000c1', 'general_practice', 'chiefComplaint',
    'Fever protocol — Lahore clinic dengue pathway', 'WUMI-FAC', 'LHR-01', '2026.12',
    (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'), clock_timestamp(), true
  ),
  (
    '00000000-0000-0000-0000-0000000000c1', 'general_practice', 'chiefComplaint',
    'Fever inactive draft phrase', 'WUMI-FAC', 'LHR-02', '2026.12',
    NULL, NULL, false
  );

-- ── 3. Unauthenticated Fail-Closed Checks ────────────────────────────────────
SET LOCAL ROLE anon;
SELECT throws_ok(
  $$SELECT public.api_search_clinical_vocabulary(NULL, 'general_practice', 'chiefComplaint', 'fev')$$,
  'P0001', 'not_authorized', 'anon cannot search clinical vocabulary'
);
RESET ROLE;

-- ── 4. Authenticated Clinician Search & Safety Rules ─────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT is(
  jsonb_array_length(public.api_search_clinical_vocabulary(NULL, 'general_practice', 'chiefComplaint', 'f')->'items'),
  0, 'Single-character prefix returns 0 suggestions (safety rule >= 2 chars)'
);
SELECT is(
  jsonb_array_length(public.api_search_clinical_vocabulary(NULL, 'general_practice', 'chiefComplaint', '   ')->'items'),
  0, 'Blank prefix returns 0 suggestions'
);
SELECT throws_ok(
  $$SELECT public.api_search_clinical_vocabulary(NULL, 'bad_spec', 'chiefComplaint', 'fev')$$,
  'P0001', 'invalid_argument', 'Invalid specialty throws invalid_argument'
);
SELECT throws_ok(
  $$SELECT public.api_search_clinical_vocabulary(NULL, 'general_practice', 'badField', 'fev')$$,
  'P0001', 'invalid_argument', 'Invalid field_key throws invalid_argument'
);
SELECT throws_ok(
  $$SELECT public.api_search_clinical_vocabulary('ffffffff-ffff-ffff-ffff-ffffffffffff', 'general_practice', 'chiefComplaint', 'fev')$$,
  'P0001', 'not_authorized', 'Unauthorized facility_id fails closed with not_authorized'
);

SELECT set_config('wumi.gp_fev', public.api_search_clinical_vocabulary('00000000-0000-0000-0000-0000000000c1', 'general_practice', 'chiefComplaint', 'fev')::text, true);
SELECT is(current_setting('wumi.gp_fev')::jsonb->>'ok', 'true', 'Valid search returns ok=true');
SELECT ok(jsonb_array_length(current_setting('wumi.gp_fev')::jsonb->'items') >= 2, 'GP fever search returns multiple matches');
SELECT is(
  current_setting('wumi.gp_fev')::jsonb->'items'->0->>'facility_override',
  'true', 'Facility-approved prefix match ranks ahead of global baseline'
);
SELECT is(
  current_setting('wumi.gp_fev')::jsonb->'items'->0->>'phrase',
  'Fever protocol — Lahore clinic dengue pathway',
  'Exact approved facility override phrase returned first'
);
SELECT ok(
  NOT (current_setting('wumi.gp_fev') LIKE '%Fever inactive draft phrase%'),
  'Inactive facility draft phrases are never returned'
);

SELECT ok(
  jsonb_array_length(public.api_search_clinical_vocabulary(NULL, 'pediatrics', 'advice', 'ORS')->'items') >= 1,
  'Pediatrics ORS advice phrase matches case-insensitively'
);
SELECT ok(
  jsonb_array_length(public.api_search_clinical_vocabulary(NULL, 'dental', 'returnPrecautions', 'bleeding')->'items') >= 1,
  'Dental post-extraction bleeding return precautions match'
);
SELECT ok(
  jsonb_array_length(public.api_search_clinical_vocabulary(NULL, 'obgyn', 'returnPrecautions', 'fetal')->'items') >= 1,
  'OB/GYN reduced fetal movement return precautions match'
);
SELECT ok(
  jsonb_array_length(public.api_search_clinical_vocabulary(NULL, 'internal_medicine', 'followUp', 'creatinine')->'items') >= 1,
  'Internal medicine renal follow-up phrase matches'
);
SELECT ok(
  jsonb_array_length(public.api_search_clinical_vocabulary(NULL, 'general_practice', 'chiefComplaint', 'fe')->'items') <= 12,
  'Results are capped at max 12 matches'
);

SELECT * FROM finish();
ROLLBACK;
