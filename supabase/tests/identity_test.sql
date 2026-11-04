-- ════════════════════════════════════════════════════════════════════════════
-- Phase-2 patient identity proof suite (Plan 02-02, Tasks 1-2)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves AUTH-05 (CNIC raw-13, unique-when-present, encrypted at rest, multi-identifier
-- coexistence), AUTH-06 (App ID check digit + uniqueness, card_token rotation), and the
-- consensus #3 / Review H1 claim-safe-signup invariant (a patient/active signup creates
-- ZERO public.patients rows) at the DATABASE level. Fully authored here — replaces the
-- Wave-0 RED placeholder (Plan 02-01, which only asserted table existence).
-- Run: `supabase test db`.
--
-- pgTAP RLS rule (S5 / ENGINEERING.md "What NOT to Use" / RESEARCH.md Pitfall 5):
--   A denied SELECT/UPDATE/DELETE under RLS returns 0 ROWS SILENTLY — only an explicit RAISE
--   (throws_ok) or a base-table REVOKE (also throws_ok, distinct SQLSTATE) surfaces as an
--   error. Deny proofs below assert row counts; throws_ok is used only for actual RAISEs/
--   REVOKEs (the partial-unique violation, the base-grant denial).
--
-- Crypto-helper calls (authz.encrypt_phi / authz.cnic_blind_index) run under the migration
-- owner (superuser) context, mirroring audit_test.sql — `authenticated` has no USAGE on the
-- `authz` schema at all, so these are called the same way the Plan-05/09 SECURITY DEFINER
-- RPCs will call them internally, never directly by a client.
--
-- All seeding + assertions run inside the BEGIN/ROLLBACK below — no data persists.
-- No founder credentials required — local Docker stack only.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(15);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) Table existence (promoted from the Wave-0 RED placeholder to real GREEN guards)
-- ══════════════════════════════════════════════════════════════════════════════

SELECT has_table('public', 'patients', '(1) public.patients exists');
SELECT has_table('public', 'patient_identifiers', '(2) public.patient_identifiers exists');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) AUTH-05 — CNIC blind-index partial-unique + multi-identifier coexistence
-- ══════════════════════════════════════════════════════════════════════════════

-- Two patients, fixed UUIDs (readable p… prefix).
INSERT INTO public.patients (id, app_id) VALUES
  ('11111111-1111-1111-1111-111111111111', authz.issue_app_id()),
  ('22222222-2222-2222-2222-222222222222', authz.issue_app_id());

-- 3. A CNIC identifier insert on patient 1 succeeds.
INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
VALUES (
  '11111111-1111-1111-1111-111111111111', 'cnic', 'urn:pk:nadra:cnic',
  authz.encrypt_phi('1234512345671'), authz.cnic_blind_index('1234512345671')
);
SELECT results_eq(
  $$SELECT count(*)::int FROM public.patient_identifiers
      WHERE patient_id = '11111111-1111-1111-1111-111111111111' AND type = 'cnic'$$,
  ARRAY[1],
  '(3) AUTH-05 a CNIC identifier insert on patient 1 succeeds'
);

-- 4. A SECOND CNIC identifier on a DIFFERENT patient with the SAME raw value (same blind
--    index) RAISES on the partial-unique index — D2-02's "CNIC unique across the system".
SELECT throws_ok(
  $$INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
      VALUES ('22222222-2222-2222-2222-222222222222', 'cnic', 'urn:pk:nadra:cnic',
              authz.encrypt_phi('1234512345671'), authz.cnic_blind_index('1234512345671'))$$,
  '23505',
  NULL,
  '(4) AUTH-05 a second CNIC identifier with the same blind index on a different patient RAISES unique_violation (23505)'
);

-- 5. A passport identifier with the SAME raw value as patient 1's future passport, on patient
--    2, does NOT collide (the partial index is scoped to type='cnic' only — B-Form/Passport
--    values never populate value_bidx and so never compete for the CNIC uniqueness slot).
INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
VALUES ('11111111-1111-1111-1111-111111111111', 'passport', 'urn:pk:passport', authz.encrypt_phi('AB1234567'), NULL);
INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
VALUES ('22222222-2222-2222-2222-222222222222', 'passport', 'urn:pk:passport', authz.encrypt_phi('AB1234567'), NULL);
SELECT results_eq(
  $$SELECT count(*)::int FROM public.patient_identifiers WHERE type = 'passport'$$,
  ARRAY[2],
  '(5) AUTH-05 two passport identifiers sharing a value on DIFFERENT patients do NOT collide (CNIC-only partial index)'
);

-- 6. Patient 1 now holds BOTH a CNIC and a passport identifier at once (H5 — FHIR
--    Patient.identifier is an array; the child-table model supports multi-identifier holds).
SELECT results_eq(
  $$SELECT count(*)::int FROM public.patient_identifiers
      WHERE patient_id = '11111111-1111-1111-1111-111111111111'$$,
  ARRAY[2],
  '(6) AUTH-05 patient 1 holds BOTH a CNIC and a passport identifier at once (multi-identifier coexistence)'
);

-- 7. CNIC round-trip: the stored ciphertext decrypts back to the raw-13 value, and the
--    ciphertext bytes are not the plaintext bytes (real encryption occurred).
SELECT ok(
  (SELECT authz.decrypt_phi(value_cipher) FROM public.patient_identifiers
     WHERE patient_id = '11111111-1111-1111-1111-111111111111' AND type = 'cnic') = '1234512345671'
  AND (SELECT value_cipher FROM public.patient_identifiers
         WHERE patient_id = '11111111-1111-1111-1111-111111111111' AND type = 'cnic') <> '1234512345671'::bytea,
  '(7) AUTH-05 CNIC decrypt_phi(value_cipher) round-trips to the raw-13 value; stored ciphertext differs from plaintext'
);

-- 8. UNIQUE(patient_id, type): a patient cannot hold TWO CNIC rows (even with different raw
--    values / blind indexes) — at most one identifier of each type per patient.
SELECT throws_ok(
  $$INSERT INTO public.patient_identifiers (patient_id, type, system, value_cipher, value_bidx)
      VALUES ('11111111-1111-1111-1111-111111111111', 'cnic', 'urn:pk:nadra:cnic',
              authz.encrypt_phi('9999912345671'), authz.cnic_blind_index('9999912345671'))$$,
  '23505',
  NULL,
  '(8) AUTH-05 a patient cannot hold a SECOND cnic-type row (UNIQUE(patient_id, type))'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) AUTH-06 — App ID check-digit / uniqueness + card_token rotation
-- ══════════════════════════════════════════════════════════════════════════════

-- 9. authz.issue_app_id() returns a WMH--prefixed value.
SELECT matches(
  authz.issue_app_id(),
  '^WMH-[0-9A-HJKMNP-TV-Z]{7}[0-9A-HJKMNP-TV-Z*~$=U]$',
  '(9) AUTH-06 authz.issue_app_id() returns a WMH--prefixed Crockford-alphabet value with a check symbol'
);

-- 10. Two successive calls return DISTINCT values (collision-checked generation).
SELECT isnt(
  authz.issue_app_id(),
  authz.issue_app_id(),
  '(10) AUTH-06 two successive authz.issue_app_id() calls return distinct values'
);

-- 11. app_id is UNIQUE at the table level — a duplicate app_id insert RAISES.
SELECT throws_ok(
  $$INSERT INTO public.patients (id, app_id)
      VALUES ('33333333-3333-3333-3333-333333333333',
              (SELECT app_id FROM public.patients WHERE id = '11111111-1111-1111-1111-111111111111'))$$,
  '23505',
  NULL,
  '(11) AUTH-06 a duplicate app_id insert RAISES unique_violation (23505)'
);

-- 12. card_token is unique + non-null by default (auto-generated on insert).
SELECT ok(
  (SELECT card_token FROM public.patients WHERE id = '11111111-1111-1111-1111-111111111111') IS NOT NULL,
  '(12) AUTH-06 card_token is auto-populated (non-null) on patient insert'
);

-- 13. card_token ROTATION: an UPDATE to a fresh random value succeeds and differs from the
--     original (the opaque QR-health-card token can be regenerated independently of app_id).
DO $$
DECLARE
  v_old_token text;
  v_new_token text;
BEGIN
  SELECT card_token INTO v_old_token FROM public.patients WHERE id = '11111111-1111-1111-1111-111111111111';
  UPDATE public.patients
    SET card_token = encode(extensions.gen_random_bytes(24), 'base64')
    WHERE id = '11111111-1111-1111-1111-111111111111';
  SELECT card_token INTO v_new_token FROM public.patients WHERE id = '11111111-1111-1111-1111-111111111111';
  IF v_old_token = v_new_token THEN
    RAISE EXCEPTION 'card_token rotation produced an identical value';
  END IF;
END;
$$;
SELECT pass('(13) AUTH-06 card_token rotation (UPDATE to a fresh random value) yields a new, distinct opaque value');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) Claim-safe signup invariant (consensus #3 / Review H1) — signup creates ZERO
--     public.patients rows; the row appears only via Save-Identity / claim (Plans 05/09)
-- ══════════════════════════════════════════════════════════════════════════════

-- 14. A fresh patient/active signup (no registration_code, no requested_role) fires
--     authz.on_signup() (AFTER INSERT on auth.users) and creates the expected
--     authz.user_coarse_roles + public.profiles rows, but ZERO public.patients rows.
-- NOTE: uses the 'f0…' UUID prefix — 'd0…' is the seed.sql dev-backdoor cohort and 'e0…' is
-- used by registration_redesign_test.sql; 'f0…' is unused by any seed/other test file.
INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES (
  '00000000-0000-0000-0000-000000000000',
  'f0000000-0000-0000-0000-000000000001',
  'authenticated', 'authenticated', 'freshpatient@test.wumi'
);

SELECT results_eq(
  $$SELECT status FROM authz.user_coarse_roles WHERE user_id = 'f0000000-0000-0000-0000-000000000001'$$,
  ARRAY['active'],
  '(14) claim-safe-signup: a no-code signup still writes authz.user_coarse_roles (status=active, patient path unaffected)'
);

-- 15. THE deadlock-fix invariant: zero patients rows exist for this fresh signup's user_id —
--     the row is deferred to Save-Identity (Plan 05) or a claim link (Plan 09), never created
--     by the trigger. This is the assertion that would have FAILED under the pre-fix design
--     (a signup-time INSERT INTO public.patients keyed on user_id).
SELECT results_eq(
  $$SELECT count(*)::int FROM public.patients WHERE user_id = 'f0000000-0000-0000-0000-000000000001'$$,
  ARRAY[0],
  '(15) claim-safe-signup DEADLOCK FIX: a patient/active signup creates ZERO public.patients rows (row deferred to Save-Identity/claim)'
);

SELECT * FROM finish();

ROLLBACK;
