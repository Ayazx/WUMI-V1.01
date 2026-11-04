-- ════════════════════════════════════════════════════════════════════════════
-- Grantee-directory search proof suite (Plan 02-10, Task 1 — SC3 gap closure)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves api_search_consent_grantees (migration …0045) is enumeration-resistant at the
-- DATABASE level: staff-only results, minimal 4-key projection (no email key), min-query-length,
-- exact-only email matching, inactive-facility + pending-staff exclusion, wildcard escaping, and
-- the 120-call rolling-hour rate limit. Run: `supabase test db`.
--
-- Hermeticity note: the plan sketch names the SEEDED `doctor@wumihealth.dev` for the exact-email
-- case, but seed.sql runs only on a local `db reset` — this suite (like every other test file)
-- creates its OWN fixtures inside BEGIN…ROLLBACK so it also passes on a migrations-only shadow
-- DB. The exact-email contract is proven against the fixture doctor's registered email; the
-- property (exact registered email → exactly that clinician) is identical.
--
-- pgTAP RLS rule (ENGINEERING.md "What NOT to Use"): denied SELECTs return 0 rows silently — deny
-- proofs assert row counts / EXISTS; throws_ok is used only for actual RAISEs.
--
-- JWT context per test user (mirrors consent_rls_test.sql):
--   SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims', '{"sub":"<uuid>"}', true);
--
-- Fixed UUIDs (f1…/fa… — distinct from a0/b0 (auth_rls), 11/22/f0 (identity), c0/10/d0 (consent),
-- e0/ea/eb (fhir_schema) and the d0… seed cohort, to avoid any cross-file collision):
--   f1…01  gsCaller        (patient-role caller — the searching patient)
--   f1…02  gsDoctor        (doctor, active   — 'Dr Zephyrine Khan', gs.doctor@test.wumi)
--   f1…03  gsNurse         (nurse,  active→pending in-transaction — 'Zephyrine Nurse Rahim')
--   f1…04  gsImpostor      (PATIENT whose display_name matches the query — must NEVER appear)
--   f1…05  gsAdmin         (clinic_admin — must NEVER appear; clinical-staff-only directory)
--   fa…01  Zephyr Family Clinic      (active facility, type 'clinic')
--   fa…02  Zephyr Vanishing Hospital (flipped to status='inactive' in-transaction)
-- 'Zephyr'/'Zephyrine' are fixture-unique strings — no seed/migration row matches them, so
-- name-search assertions can never be polluted by seeded data.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(16);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures
-- ══════════════════════════════════════════════════════════════════════════════
-- Inserting auth.users fires authz.on_signup (migration 012): each user atomically gets a
-- user_coarse_roles row (patient/active) + a profiles row (display_name from raw_user_meta_data).
-- Roles are then REFINED below, exactly like seed.sql does for the dev backdoor accounts.

INSERT INTO auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
VALUES
  ('00000000-0000-0000-0000-000000000000','f1000000-0000-0000-0000-000000000001','authenticated','authenticated','gs.caller@test.wumi',    '{"display_name":"GS Searching Patient"}'),
  ('00000000-0000-0000-0000-000000000000','f1000000-0000-0000-0000-000000000002','authenticated','authenticated','gs.doctor@test.wumi',    '{"display_name":"Dr Zephyrine Khan"}'),
  ('00000000-0000-0000-0000-000000000000','f1000000-0000-0000-0000-000000000003','authenticated','authenticated','gs.nurse@test.wumi',     '{"display_name":"Zephyrine Nurse Rahim"}'),
  ('00000000-0000-0000-0000-000000000000','f1000000-0000-0000-0000-000000000004','authenticated','authenticated','gs.impostor@test.wumi',  '{"display_name":"Zephyrine Patient Impostor"}'),
  ('00000000-0000-0000-0000-000000000000','f1000000-0000-0000-0000-000000000005','authenticated','authenticated','gs.admin@test.wumi',     '{"display_name":"Zephyrine Clinic Admin"}');

-- Refine coarse roles (gsCaller + gsImpostor deliberately STAY patient/active).
UPDATE authz.user_coarse_roles SET role = 'doctor'       WHERE user_id = 'f1000000-0000-0000-0000-000000000002';
UPDATE authz.user_coarse_roles SET role = 'nurse'        WHERE user_id = 'f1000000-0000-0000-0000-000000000003';
UPDATE authz.user_coarse_roles SET role = 'clinic_admin' WHERE user_id = 'f1000000-0000-0000-0000-000000000005';

INSERT INTO public.facilities (id, name, type, status) VALUES
  ('fa000000-0000-0000-0000-000000000001', 'Zephyr Family Clinic',      'clinic',   'active'),
  ('fa000000-0000-0000-0000-000000000002', 'Zephyr Vanishing Hospital', 'hospital', 'active');

-- ══════════════════════════════════════════════════════════════════════════════
-- (a)+(b) Staff-only results + minimal 4-key projection — as the patient caller
-- ══════════════════════════════════════════════════════════════════════════════

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"f1000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 1. A >=3-char name query returns EXACTLY the two active clinical staff — the patient-role
--    impostor and the clinic_admin (both name-matching 'Zephyrine') never appear.
SELECT results_eq(
  $$SELECT elem->>'id'
      FROM jsonb_array_elements(public.api_search_consent_grantees('Zephyrine', 'provider')) elem
      ORDER BY 1$$,
  ARRAY['f1000000-0000-0000-0000-000000000002', 'f1000000-0000-0000-0000-000000000003'],
  '(1) T-02-60 name query returns exactly the active clinical staff (doctor + nurse), nobody else'
);

-- 2. Explicit: the patient-role account NEVER appears even though its display_name matches.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_search_consent_grantees('Zephyrine', 'provider')) elem
    WHERE elem->>'id' = 'f1000000-0000-0000-0000-000000000004'
  ),
  '(2) T-02-62 a patient-role account is never searchable, even on an exact display-name match'
);

-- 3. Admins are excluded (clinical-staff-only directory; facility grants cover org access).
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_search_consent_grantees('Zephyrine', 'provider')) elem
    WHERE elem->>'id' = 'f1000000-0000-0000-0000-000000000005'
  ),
  '(3) clinic_admin is excluded from provider results (clinical roles only)'
);

-- 4. Minimal projection: every result object has EXACTLY the four keys
--    grantee_type / id / label / sublabel (alphabetical here for the array comparison).
SELECT results_eq(
  $$SELECT DISTINCT (SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(elem) AS k)
      FROM jsonb_array_elements(public.api_search_consent_grantees('Zephyrine', 'provider')) elem$$,
  $$VALUES (ARRAY['grantee_type','id','label','sublabel'])$$,
  '(4) T-02-61 every provider result carries exactly the 4-key minimal projection'
);

-- 5. No 'email' key exists on any result object (the disclosure-control proof).
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_search_consent_grantees('Zephyrine', 'provider')) elem
    WHERE elem ? 'email'
  ),
  '(5) T-02-61 no email key appears anywhere in the projection'
);

-- 6. The sublabel is the raw role token (client localizes it) — never contact info.
SELECT results_eq(
  $$SELECT elem->>'sublabel'
      FROM jsonb_array_elements(public.api_search_consent_grantees('Zephyrine', 'provider')) elem
      WHERE elem->>'id' = 'f1000000-0000-0000-0000-000000000002'$$,
  ARRAY['doctor'],
  '(6) the doctor''s sublabel is the raw role token ''doctor'''
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) Min-query-length + wildcard escaping
-- ══════════════════════════════════════════════════════════════════════════════

-- 7. A 2-char explicit provider query raises query_too_short.
SELECT throws_ok(
  $$SELECT public.api_search_consent_grantees('Ze', 'provider')$$,
  'P0001',
  'query_too_short',
  '(7) T-02-60 a 2-char provider query raises query_too_short'
);

-- 8. LIKE wildcards are ESCAPED: '%%%' is 3 chars but matches nothing (no display_name
--    contains a literal '%') — the min-length rule cannot be bypassed by metacharacters.
SELECT results_eq(
  $$SELECT count(*)::int
      FROM jsonb_array_elements(public.api_search_consent_grantees('%%%', 'provider'))$$,
  ARRAY[0],
  '(8) T-02-60 wildcard metacharacters are escaped — ''%%%'' enumerates nothing'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) Exact-only email matching
-- ══════════════════════════════════════════════════════════════════════════════

-- 9. The doctor's exact registered email (case-insensitive) resolves exactly that doctor.
SELECT results_eq(
  $$SELECT elem->>'id'
      FROM jsonb_array_elements(public.api_search_consent_grantees('GS.Doctor@Test.Wumi', 'provider')) elem$$,
  ARRAY['f1000000-0000-0000-0000-000000000002'],
  '(9) an exact registered email (case-insensitive) resolves exactly the doctor'
);

-- 10. A PARTIAL string containing '@' with no exact match returns zero provider rows —
--     the email path is never a prefix/substring search.
SELECT results_eq(
  $$SELECT count(*)::int
      FROM jsonb_array_elements(public.api_search_consent_grantees('gs.doctor@', 'provider'))$$,
  ARRAY[0],
  '(10) T-02-62 a partial ''@'' string with no exact match returns zero provider rows'
);

-- 11. A PATIENT's exact email confirms nothing (no account-existence oracle) — the staff-role
--     join applies to the email path too.
SELECT results_eq(
  $$SELECT count(*)::int
      FROM jsonb_array_elements(public.api_search_consent_grantees('gs.impostor@test.wumi', 'provider'))$$,
  ARRAY[0],
  '(11) T-02-62 a patient''s exact email resolves nothing — the email path is staff-gated too'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) Facility browse + inactive exclusion
-- ══════════════════════════════════════════════════════════════════════════════

-- Flip the second fixture facility to inactive INSIDE this transaction.
RESET ROLE;
UPDATE public.facilities SET status = 'inactive'
WHERE id = 'fa000000-0000-0000-0000-000000000002';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"f1000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 12. An empty-query facility search (legitimate browse) returns the active fixture facility
--     and NOT the inactive one.
SELECT ok(
  EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_search_consent_grantees('', 'facility')) elem
    WHERE elem->>'id' = 'fa000000-0000-0000-0000-000000000001'
  )
  AND NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_search_consent_grantees('', 'facility')) elem
    WHERE elem->>'id' = 'fa000000-0000-0000-0000-000000000002'
  ),
  '(12) empty-query facility browse returns only ACTIVE facilities (inactive one absent)'
);

-- 13. A named facility query filters by name and still excludes the inactive facility.
SELECT results_eq(
  $$SELECT elem->>'id'
      FROM jsonb_array_elements(public.api_search_consent_grantees('Zephyr', 'facility')) elem
      ORDER BY 1$$,
  ARRAY['fa000000-0000-0000-0000-000000000001'],
  '(13) a facility name query returns the active match only — status=''inactive'' disappears'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) Pending staff exclusion
-- ══════════════════════════════════════════════════════════════════════════════

-- Flip the nurse to status='pending' INSIDE this transaction.
RESET ROLE;
UPDATE authz.user_coarse_roles SET status = 'pending'
WHERE user_id = 'f1000000-0000-0000-0000-000000000003';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"f1000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 14. The pending nurse disappears from provider results; the active doctor remains.
SELECT results_eq(
  $$SELECT elem->>'id'
      FROM jsonb_array_elements(public.api_search_consent_grantees('Zephyrine', 'provider')) elem
      ORDER BY 1$$,
  ARRAY['f1000000-0000-0000-0000-000000000002'],
  '(14) a user_coarse_roles row flipped to status=''pending'' disappears from provider results'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- Gate order extras + (g) rate limit — the rate-limit trip MUST be the LAST RPC call
-- ══════════════════════════════════════════════════════════════════════════════

-- 15. An unknown grantee type raises invalid_grantee_type.
SELECT throws_ok(
  $$SELECT public.api_search_consent_grantees('Zephyrine', 'banana')$$,
  'P0001',
  'invalid_grantee_type',
  '(15) an unknown p_grantee_type raises invalid_grantee_type'
);

-- 16. Rate limit: with the caller's counter at the 120-call cap inside a live window, the
--     next call raises rate_limited (the counter row exists from the calls above).
RESET ROLE;
UPDATE authz.grantee_search_rate_limit
SET call_count = 120, window_start = now()
WHERE user_id = 'f1000000-0000-0000-0000-000000000001';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"f1000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_search_consent_grantees('Zephyrine', 'provider')$$,
  'P0001',
  'rate_limited',
  '(16) T-02-63 the call beyond the 120/rolling-hour cap raises rate_limited'
);

SELECT * FROM finish();

ROLLBACK;
