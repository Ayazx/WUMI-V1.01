-- G-65 — two clinicians saving one encounter: the second must be refused, not silently applied.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(4);

SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

-- A draft encounter to fight over.
SELECT set_config('wumi.enc',
  public.api_save_encounter('e0000000-0000-0000-0000-0000000000d1',
    '00000000-0000-0000-0000-0000000000c1', 'AMB',
    'Cough', 'First note', NULL, NULL)::text, true);

-- (1) The version a reader would have seen. Read as the migration role: RLS hides encounters from a
--     clinician at the table level, which is exactly why the list RPC carries the version (…0144).
RESET ROLE;
SELECT set_config('wumi.v1',
  (SELECT updated_at::text FROM public.encounters WHERE id = current_setting('wumi.enc')::uuid), true);
SET LOCAL ROLE authenticated;
SELECT ok(current_setting('wumi.v1') IS NOT NULL, '(1) SETUP: the draft carries a version');

-- (2) Clinician A saves with the version they read — allowed.
SELECT lives_ok(
  format($$SELECT public.api_save_encounter('e0000000-0000-0000-0000-0000000000d1',
             '00000000-0000-0000-0000-0000000000c1', 'AMB',
             'Cough', 'A wrote this', NULL, %L, NULL, NULL, %L)$$,
         current_setting('wumi.enc'), current_setting('wumi.v1')),
  '(2) ALLOW: a save carrying the version it read goes through');

-- (3) Clinician B holds a version that is not the current one — refused, so A's note survives.
--     The stale token is explicit because `now()` is fixed for the whole transaction: two saves in
--     ONE transaction share an updated_at, which is why a real conflict is only ever between
--     transactions — and that is how two people use it.
SELECT throws_ok(
  format($$SELECT public.api_save_encounter('e0000000-0000-0000-0000-0000000000d1',
             '00000000-0000-0000-0000-0000000000c1', 'AMB',
             'Cough', 'B wrote this', NULL, %L, NULL, NULL, %L)$$,
         current_setting('wumi.enc'),
         (current_setting('wumi.v1')::timestamptz - interval '1 second')::text),
  'P0001', 'encounter_conflict',
  '(3) DENY: a save against a stale version raises encounter_conflict');

-- (4) And the losing write left no trace: A's note is what the record holds.
RESET ROLE;
SELECT is(
  (SELECT authz.decrypt_phi(note_cipher) FROM public.encounters
    WHERE id = current_setting('wumi.enc')::uuid),
  'A wrote this',
  '(4) the refused save did not overwrite the note that won');

SELECT * FROM finish();
ROLLBACK;
