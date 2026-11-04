-- ════════════════════════════════════════════════════════════════════════════
-- Phase-3 Vault STEP-UP ENFORCEMENT gate — DF-49 (migration …0056 — the fix)
-- ════════════════════════════════════════════════════════════════════════════
-- These are the assertions that WOULD HAVE CAUGHT DF-49: the vault_boundary +
-- vault_pin suites tested the RLS deny + PIN mechanics but never asserted "a grant
-- requires a VERIFIED PIN" nor "an existing PIN cannot be overwritten without
-- proof." This file proves both, plus the server "is a PIN set?" truth.
--
-- Contract asserted (migration …0056, Option A — the server ALWAYS verifies the
-- PIN before minting the grant; biometric merely releases the stored PIN to the
-- same verify):
--   (a) the OLD unproven 1-arg public.api_vault_unlock(text) NO LONGER EXISTS, and
--       the new 2-arg public.api_vault_unlock(text, text) does.
--   (b) api_vault_unlock('<wrong>','pin') RAISEs wrong_pin AND does NOT mint a
--       grant → the vaulted row stays DENIED (count 0). ← the DF-49 exploit, closed.
--   (c) api_vault_unlock('<correct>','pin') mints a grant AND the vaulted row
--       becomes visible (count 1).
--   (d) api_set_vault_pin('<new>') with NO proof, when a PIN already exists, RAISEs
--       pin_change_requires_proof AND leaves the hash UNCHANGED (old PIN still works).
--   (e) api_set_vault_pin('<new>','<current>') succeeds (current-PIN proof).
--   (f) api_set_vault_pin('<new>', NULL, '<account_password>') succeeds (the reset
--       path — account-password proof, the api_verify_password bcrypt pattern).
--   (g) api_has_vault_pin() returns true when a PIN exists, false when it does not.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
--
-- Fixed UUID cohort (readable prefix e8…, distinct per file):
--   e8…01 stepUser (owns patient b8…01) — has a Vault PIN + one vaulted encounter.
--   e8…02 noPinUser (owns patient b8…02) — has NO Vault PIN (the has_vault_pin=false case).
--   b8…01 / b8…02 the owners' patient rows.
--   e8…f1 the vaulted encounter owned by b8…01.
-- Known credentials (dev/test only): PIN = '135790'; account password = 'CorrectHorse9!'.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(14);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures — a user WITH a PIN + a vaulted encounter, and a second user with NO PIN.
-- The account password is stored the way GoTrue stores it (bcrypt in
-- auth.users.encrypted_password) so the reset-path proof (f) can verify it.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password)
VALUES
  ('00000000-0000-0000-0000-000000000000','e8000000-0000-0000-0000-000000000001','authenticated','authenticated','stepuser@test.wumi',
     extensions.crypt('CorrectHorse9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','e8000000-0000-0000-0000-000000000002','authenticated','authenticated','nopinuser@test.wumi', NULL);

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name)
VALUES
  ('b8000000-0000-0000-0000-000000000001','e8000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Step','User'),
  ('b8000000-0000-0000-0000-000000000002','e8000000-0000-0000-0000-000000000002', authz.issue_app_id(), 'NoPin','User');

-- One encounter owned by b8…01, and vault it (the deny cohort of one).
INSERT INTO public.encounters (id, patient_id, status, class_code, period_start)
VALUES ('e8f00000-0000-0000-0000-0000000000f1','b8000000-0000-0000-0000-000000000001','finished','AMB', now() - interval '2 days');

INSERT INTO public.vault_items (patient_id, resource_type, resource_id)
VALUES ('b8000000-0000-0000-0000-000000000001','encounter','e8f00000-0000-0000-0000-0000000000f1');

-- Seed stepUser's Vault PIN = '135790' (bcrypt, the same shape api_set_vault_pin uses).
INSERT INTO public.vault_pin (user_id, pin_hash, attempt_count, locked_until)
VALUES ('e8000000-0000-0000-0000-000000000001', extensions.crypt('135790', extensions.gen_salt('bf')), 0, NULL);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) The vulnerable 1-arg api_vault_unlock is GONE; the PIN-verified 2-arg exists.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT hasnt_function('public','api_vault_unlock', ARRAY['text'],
  '(1) DF-49 the OLD unproven api_vault_unlock(text) is DROPPED (no longer callable)');
SELECT has_function('public','api_vault_unlock', ARRAY['text','text'],
  '(2) DF-49 the new PIN-verified api_vault_unlock(p_pin, p_method) exists');
SELECT has_function('public','api_has_vault_pin', ARRAY[]::text[],
  '(3) DF-49 public.api_has_vault_pin() exists (server truth for "is a PIN set?")');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) THE EXPLOIT, CLOSED — a WRONG pin RAISEs wrong_pin and mints NOTHING, so the
--     vaulted encounter stays DENIED (count 0). (This is the assertion DF-49 lacked.)
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- Baseline: with no grant the vaulted encounter is denied.
SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters WHERE id='e8f00000-0000-0000-0000-0000000000f1'$$,
  ARRAY[0], '(4) baseline: the vaulted encounter is denied (0 rows) with no grant');

SELECT throws_ok(
  $$SELECT public.api_vault_unlock('000000','pin')$$,
  'P0001', 'wrong_pin',
  '(5) DF-49 api_vault_unlock with a WRONG pin RAISEs wrong_pin (mints no grant)');

-- The deny is STILL up — the wrong-pin call did NOT lift it (the core of the fix).
SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters WHERE id='e8f00000-0000-0000-0000-0000000000f1'$$,
  ARRAY[0], '(6) DF-49 after a WRONG-pin unlock the vaulted encounter is STILL denied (0 rows) — no bypass');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) A CORRECT pin mints the grant → the SAME vaulted encounter becomes visible.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT lives_ok(
  $$SELECT public.api_vault_unlock('135790','pin')$$,
  '(7) DF-49 api_vault_unlock with the CORRECT pin mints a grant');
SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters WHERE id='e8f00000-0000-0000-0000-0000000000f1'$$,
  ARRAY[1], '(8) DF-49 after a CORRECT-pin unlock the vaulted encounter is visible (1 row) — grant lifts the deny');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) api_set_vault_pin with NO proof cannot overwrite an existing PIN.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT throws_ok(
  $$SELECT public.api_set_vault_pin('654321')$$,
  'P0001', 'pin_change_requires_proof',
  '(9) DF-49 api_set_vault_pin with NO proof RAISEs pin_change_requires_proof when a PIN exists');
-- The hash is UNCHANGED — the old PIN still verifies (read as superuser; vault_pin is REVOKE'd).
RESET ROLE;
SELECT ok(
  (SELECT pin_hash = extensions.crypt('135790', pin_hash)
     FROM public.vault_pin WHERE user_id='e8000000-0000-0000-0000-000000000001'),
  '(10) DF-49 the unproven overwrite left the hash UNCHANGED (the old PIN still matches)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) A change WITH the current-PIN proof succeeds.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_set_vault_pin('654321','135790',NULL)$$,
  '(11) DF-49 api_set_vault_pin WITH the current PIN succeeds (proven change)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) The reset path — an account-password proof succeeds (no current PIN needed).
--     (The PIN is now 654321 from (11); reset it to 112358 via the password.)
-- ══════════════════════════════════════════════════════════════════════════════
SELECT lives_ok(
  $$SELECT public.api_set_vault_pin('112358', NULL, 'CorrectHorse9!')$$,
  '(12) DF-49 api_set_vault_pin with the ACCOUNT PASSWORD succeeds (the forgot-PIN reset path)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (g) api_has_vault_pin — true for the PIN owner, false for the no-PIN user.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT ok(
  public.api_has_vault_pin() = true,
  '(13a) api_has_vault_pin() is true for a user WITH a PIN…');
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e8000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT ok(
  public.api_has_vault_pin() = false,
  '(13) DF-49 api_has_vault_pin() is false for a user with NO PIN (server truth, not a local hint)');

SELECT * FROM finish();

ROLLBACK;
