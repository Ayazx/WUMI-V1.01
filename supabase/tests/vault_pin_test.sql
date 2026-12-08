-- ════════════════════════════════════════════════════════════════════════════
-- Phase-3 Vault PIN gate — DF-33 (Plan 03-10 …0055 — GREEN)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves the server-side bcrypt PIN credential (…0055):
--   • public.vault_pin(user_id UNIQUE, pin_hash text, attempt_count int, locked_until ts)
--       — REVOKE'd from clients (written/read ONLY via the DEFINER RPCs, like security_events).
--   • public.api_set_vault_pin(p_pin)    → pin_hash = extensions.crypt(p_pin, gen_salt('bf')).
--   • public.api_verify_vault_pin(p_pin) → crypt-compare with a server-side attempt counter +
--       lockout (5 wrong tries → 15-min cooldown). NEVER verified client-side; NEVER plaintext.
--
-- Behavior asserted:
--   • set → the correct PIN verifies true; the hash stored is a bcrypt hash, NOT the plaintext.
--   • a wrong PIN verifies false and INCREMENTS attempt_count.
--   • after 5 wrong tries locked_until is set and further verifies are REFUSED (pin_locked) — even
--     a CORRECT PIN is refused while locked.
--   • a successful verify RESETS attempt_count to 0.
--   • a RESET (api_set_vault_pin again) makes the OLD PIN fail and the NEW PIN pass.
--   • public.vault_pin is REVOKE'd from `authenticated` (a direct SELECT raises permission denied).
--   • both RPCs are plpgsql SECURITY DEFINER.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
--
-- Fixed UUID cohort (readable prefix e7…, distinct per file):
--   e7…01  pinUser (owns patient bb…01) — sets + verifies their Vault PIN.
--   bb…01  the owner's patient row.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(28);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures — a signed-in user (a patient) who will set + verify a Vault PIN.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES
  ('00000000-0000-0000-0000-000000000000','e7000000-0000-0000-0000-000000000001','authenticated','authenticated','pinuser@test.wumi');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name)
VALUES (
  'bb000000-0000-0000-0000-000000000001',
  'e7000000-0000-0000-0000-000000000001',
  authz.issue_app_id(),
  'Pin', 'User'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) The PIN table + RPCs exist, with the right shape + security posture.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT has_table('public','vault_pin', '(1) DF-33 public.vault_pin table exists (server-side bcrypt PIN store)');
SELECT has_column('public','vault_pin','pin_hash',      '(2) DF-33 vault_pin.pin_hash column exists (bcrypt hash, never plaintext)');
SELECT has_column('public','vault_pin','attempt_count', '(3) DF-33 vault_pin.attempt_count column exists (server-side wrong-PIN counter)');
SELECT has_function('public','api_set_vault_pin',    ARRAY['text','text','text'], '(4) DF-33/DF-49 public.api_set_vault_pin(p_pin, p_current_pin, p_account_password) exists (bcrypt-hash + proof-gated store)');
SELECT has_function('public','api_verify_vault_pin', ARRAY['text'], '(5) DF-33 public.api_verify_vault_pin(text) exists (server-side crypt-compare + lockout)');

-- Both RPCs are plpgsql SECURITY DEFINER (never LANGUAGE sql — the inlining recursion trap; and
-- DEFINER is required to read/write the REVOKE'd vault_pin table).
SELECT is(
  (SELECT p.prosecdef FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
     WHERE n.nspname='public' AND p.proname='api_verify_vault_pin'),
  true, '(6) DF-33 api_verify_vault_pin is SECURITY DEFINER');
SELECT is(
  (SELECT l.lanname FROM pg_proc p JOIN pg_language l ON l.oid=p.prolang
     WHERE p.proname='api_verify_vault_pin' AND p.pronamespace='public'::regnamespace),
  'plpgsql', '(7) DF-33 api_verify_vault_pin is LANGUAGE plpgsql (never sql — no DEFINER-inlining)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) Set a PIN → the correct PIN verifies true; the wrong PIN verifies false.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT throws_ok($$SELECT public.api_set_vault_pin('111111')$$, 'P0001', 'pin_too_simple',
  '(7a) D131 a repeated-digit PIN is refused');
SELECT throws_ok($$SELECT public.api_set_vault_pin('123456')$$, 'P0001', 'pin_too_simple',
  '(7b) D131 an ascending run is refused');
SELECT throws_ok($$SELECT public.api_set_vault_pin('987654')$$, 'P0001', 'pin_too_simple',
  '(7c) D131 a descending run is refused');
SELECT lives_ok(
  $$SELECT public.api_set_vault_pin('135790')$$,
  '(8) DF-33 the user can set a Vault PIN via api_set_vault_pin');
SELECT ok(
  public.api_verify_vault_pin('135790') = true,
  '(9) DF-33 api_verify_vault_pin returns true for the CORRECT PIN (bcrypt crypt-compare)');
SELECT ok(
  public.api_verify_vault_pin('000000') = false,
  '(10) DF-33 api_verify_vault_pin returns false for a WRONG PIN');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) The stored value is a BCRYPT HASH, not the plaintext (read as the superuser — the table is
--     REVOKE'd from clients). A bcrypt hash starts with the $2 prefix and never equals the PIN.
-- ══════════════════════════════════════════════════════════════════════════════
RESET ROLE;
SELECT ok(
  (SELECT pin_hash FROM public.vault_pin WHERE user_id='e7000000-0000-0000-0000-000000000001') <> '135790'
  AND (SELECT pin_hash FROM public.vault_pin WHERE user_id='e7000000-0000-0000-0000-000000000001') LIKE '$2%',
  '(11) DF-33 the stored pin_hash is a bcrypt hash ($2…), never the plaintext PIN');

-- A wrong verify incremented attempt_count (the server-side counter is real). The correct verify at
-- (9) reset it to 0, then (10)'s wrong verify set it to 1.
SELECT is(
  (SELECT attempt_count FROM public.vault_pin WHERE user_id='e7000000-0000-0000-0000-000000000001'),
  1, '(12) DF-33 a wrong verify increments attempt_count (server-side lockout counter)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) A successful verify RESETS the counter to 0.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(public.api_verify_vault_pin('135790') = true, '(13a) a correct verify succeeds…');
RESET ROLE;
SELECT is(
  (SELECT attempt_count FROM public.vault_pin WHERE user_id='e7000000-0000-0000-0000-000000000001'),
  0, '(13) DF-33 a SUCCESSFUL verify resets attempt_count to 0');

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) Lockout: 5 consecutive wrong tries set locked_until; then EVEN THE CORRECT PIN is refused.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(public.api_verify_vault_pin('999999') = false, '(14a) wrong #1…');
SELECT ok(public.api_verify_vault_pin('999999') = false, '(14b) wrong #2…');
SELECT ok(public.api_verify_vault_pin('999999') = false, '(14c) wrong #3…');
SELECT ok(public.api_verify_vault_pin('999999') = false, '(14d) wrong #4…');
SELECT ok(public.api_verify_vault_pin('999999') = false, '(14e) wrong #5 (sets the lockout)…');

RESET ROLE;
SELECT ok(
  (SELECT locked_until IS NOT NULL AND locked_until > now()
     FROM public.vault_pin WHERE user_id='e7000000-0000-0000-0000-000000000001'),
  '(14) DF-33 after 5 consecutive wrong tries locked_until is set (a live cooldown)');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_verify_vault_pin('135790')$$,
  'P0001', 'pin_locked',
  '(15) DF-33 while locked, EVEN the correct PIN is refused (pin_locked) until the cooldown clears');

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) Reset the PIN (api_set_vault_pin again — the OTP-reset path): the old PIN fails, the new passes,
--     and the reset clears the lockout.
-- ══════════════════════════════════════════════════════════════════════════════
-- DF-49: a change/reset now requires proof — pass the current PIN ('135790', still
-- valid; the 5 wrong tries never changed the hash). This also clears the lockout.
SELECT lives_ok(
  $$SELECT public.api_set_vault_pin('246802','135790',NULL)$$,
  '(16a) the user resets their Vault PIN with the current-PIN proof (clears the lockout)…');
SELECT ok(
  public.api_verify_vault_pin('135790') = false,
  '(16) DF-33 after a reset the OLD PIN no longer verifies (the hash was replaced)');
SELECT ok(
  public.api_verify_vault_pin('246802') = true,
  '(17) DF-33 after a reset the NEW PIN verifies true');

-- ══════════════════════════════════════════════════════════════════════════════
-- (g) vault_pin is REVOKE'd from clients — a direct SELECT as `authenticated` is denied (the hash is
--     never client-readable; verification is server-side only).
-- ══════════════════════════════════════════════════════════════════════════════
SELECT throws_ok(
  $$SELECT pin_hash FROM public.vault_pin WHERE user_id='e7000000-0000-0000-0000-000000000001'$$,
  '42501',
  NULL,
  '(18) DF-33 public.vault_pin is REVOKE''d from authenticated — a direct client read is denied (server-side only)');

SELECT * FROM finish();

ROLLBACK;
