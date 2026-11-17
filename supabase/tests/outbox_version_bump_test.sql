-- P-05 / G-27 (blocker A) — every eligible outbox target RPC changes the patient version token.
--
-- authz.outbox_current_version() derives the conflict token from patients.updated_at
-- for ALL eligible ops. Before migration 186, the four consent/fact RPCs did not
-- touch that column, so two devices editing consents or facts offline saw the same
-- token and the database guard had nothing to compare. Each assertion below resets
-- the row to a known past instant, calls ONE eligible RPC as the owning patient,
-- and asserts that the token read back is different.
--
-- now() is transaction-start time, so a real second write in this same transaction
-- would carry the same timestamp. Resetting to a past instant before each call is
-- what makes the change observable; it does not alter the production rule.

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(12);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','bd000000-0000-0000-0000-000000000001','authenticated','authenticated','outbox_version_bump@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('be000000-0000-0000-0000-000000000001','Version-bump Clinic','clinic');

INSERT INTO public.patients (id, app_id, given_name, family_name, user_id)
VALUES ('bf000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Token', 'Owner',
        'bd000000-0000-0000-0000-000000000001');

-- Test-local only (rolled back): the token helper is an authz.* function.
GRANT USAGE ON SCHEMA authz TO authenticated;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"bd000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT ok(
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001')) IS NOT NULL,
  '(1) SETUP: the patient row yields a real microsecond token');

-- ── api_grant_consent ──────────────────────────────────────────────────────────────────────
RESET ROLE;
UPDATE public.patients SET updated_at = '2000-01-01 00:00:00+00'
 WHERE id = 'bf000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT set_config('wumi.before',
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001'))::text, true);
SELECT lives_ok(
  $$SELECT set_config('wumi.consent_id', public.api_grant_consent(
      'bf000000-0000-0000-0000-000000000001','facility',NULL,
      'be000000-0000-0000-0000-000000000001')::text, true)$$,
  '(2) api_grant_consent succeeds for the owning patient');
SELECT set_config('wumi.after',
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001'))::text, true);
SELECT ok(current_setting('wumi.after')::bigint <> current_setting('wumi.before')::bigint,
  '(3) api_grant_consent changes the conflict token');

-- ── api_revoke_consent ─────────────────────────────────────────────────────────────────────
RESET ROLE;
UPDATE public.patients SET updated_at = '2000-01-01 00:00:00+00'
 WHERE id = 'bf000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT set_config('wumi.before',
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001'))::text, true);
SELECT lives_ok(
  $$SELECT public.api_revoke_consent(current_setting('wumi.consent_id')::uuid)$$,
  '(4) api_revoke_consent succeeds for the owning patient');
SELECT set_config('wumi.after',
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001'))::text, true);
SELECT ok(current_setting('wumi.after')::bigint <> current_setting('wumi.before')::bigint,
  '(5) api_revoke_consent changes the conflict token');

-- ── api_add_my_asserted_fact ───────────────────────────────────────────────────────────────
RESET ROLE;
UPDATE public.patients SET updated_at = '2000-01-01 00:00:00+00'
 WHERE id = 'bf000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT set_config('wumi.before',
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001'))::text, true);
SELECT lives_ok(
  $$SELECT set_config('wumi.fact_id', public.api_add_my_asserted_fact(
      'allergy', NULL, NULL, NULL, NULL, 'Version bump probe')::text, true)$$,
  '(6) api_add_my_asserted_fact succeeds for the owning patient');
SELECT set_config('wumi.after',
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001'))::text, true);
SELECT ok(current_setting('wumi.after')::bigint <> current_setting('wumi.before')::bigint,
  '(7) api_add_my_asserted_fact changes the conflict token');

-- ── api_update_my_asserted_fact ────────────────────────────────────────────────────────────
RESET ROLE;
UPDATE public.patients SET updated_at = '2000-01-01 00:00:00+00'
 WHERE id = 'bf000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT set_config('wumi.before',
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001'))::text, true);
SELECT lives_ok(
  $$SELECT public.api_update_my_asserted_fact(
      'allergy', current_setting('wumi.fact_id')::uuid, 'inactive', 'Version bump updated')$$,
  '(8) api_update_my_asserted_fact succeeds for the owning patient');
SELECT set_config('wumi.after',
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001'))::text, true);
SELECT ok(current_setting('wumi.after')::bigint <> current_setting('wumi.before')::bigint,
  '(9) api_update_my_asserted_fact changes the conflict token');

-- ── api_delete_my_asserted_fact ────────────────────────────────────────────────────────────
RESET ROLE;
UPDATE public.patients SET updated_at = '2000-01-01 00:00:00+00'
 WHERE id = 'bf000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;
SELECT set_config('wumi.before',
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001'))::text, true);
SELECT lives_ok(
  $$SELECT public.api_delete_my_asserted_fact(
      'allergy', current_setting('wumi.fact_id')::uuid)$$,
  '(10) api_delete_my_asserted_fact succeeds for the owning patient');
SELECT set_config('wumi.after',
  authz.outbox_current_version(
    jsonb_build_object('p_patient_id', 'bf000000-0000-0000-0000-000000000001'))::text, true);
SELECT ok(current_setting('wumi.after')::bigint <> current_setting('wumi.before')::bigint,
  '(11) api_delete_my_asserted_fact changes the conflict token');

-- Security review: …0187 replaced a wrapped function; the per-operation rate limit must survive.
SELECT ok(
  (SELECT p.prosrc LIKE '%staff_state_change%'
     FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.oid::regprocedure::text LIKE 'api_revoke_consent(uuid%'),
  '(12) api_revoke_consent keeps its staff_state_change budget after the version bump');

SELECT * FROM finish();
ROLLBACK;
