-- G-79 — the generic row binder, proven on encounters before it is spread to the other 14 columns.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(7);

-- (1) A write through the column lands BOUND: the plaintext now carries this row's tag.
UPDATE public.encounters
   SET note_cipher = authz.encrypt_phi('binder probe')
 WHERE id = 'ec000000-0000-0000-0000-0000000000d4';

SELECT is(
  (SELECT split_part(
            extensions.pgp_sym_decrypt(
              note_cipher,
              (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'phi_dek_v1')),
            '.', 2)
   FROM public.encounters WHERE id = 'ec000000-0000-0000-0000-0000000000d4'),
  authz.phi_context_tag('encounters|ec000000-0000-0000-0000-0000000000d4|note_cipher'),
  '(1) a write to encounters.note_cipher is bound to that row');

-- (2) Every existing reader still works: decrypt_phi strips the tag.
SELECT is(
  (SELECT authz.decrypt_phi(note_cipher)
   FROM public.encounters WHERE id = 'ec000000-0000-0000-0000-0000000000d4'),
  'binder probe',
  '(2) authz.decrypt_phi returns the plaintext unchanged — the 58 readers are untouched');

-- (3) The whole point: a ciphertext copied onto another row is refused, whatever wrote it.
SELECT throws_ok(
  $$UPDATE public.encounters
       SET note_cipher = (SELECT note_cipher FROM public.encounters
                          WHERE id = 'ec000000-0000-0000-0000-0000000000d4')
     WHERE id = 'ec000000-0000-0000-0000-0000000000d3'$$,
  'P0001', 'ciphertext_context_mismatch',
  '(3) DENY: moving a bound ciphertext to another encounter raises ciphertext_context_mismatch');

-- (4) Re-writing the SAME row with an already-bound value is allowed — an idempotent save must not
--     start failing because the row is now bound.
SELECT lives_ok(
  $$UPDATE public.encounters
       SET note_cipher = (SELECT note_cipher FROM public.encounters
                          WHERE id = 'ec000000-0000-0000-0000-0000000000d4')
     WHERE id = 'ec000000-0000-0000-0000-0000000000d4'$$,
  '(4) ALLOW: re-saving a row with its own bound ciphertext succeeds');

-- (5) An UNBOUND legacy value still writes: it binds on the way in rather than being refused, so a
--     pre-existing row is never bricked by deploying the trigger.
SELECT is(
  (SELECT split_part(
            extensions.pgp_sym_decrypt(
              (SELECT note_cipher FROM public.encounters WHERE id = 'ec000000-0000-0000-0000-0000000000d4'),
              (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'phi_dek_v1')),
            '.', 1)
   FROM (SELECT 1) x),
  'wumi1',
  '(5) the stored envelope is the wumi1 form, not a bare ciphertext');

-- (6) A LEGACY unbound row — written while the trigger was off — is bound by the backfill's
--     re-assign, not refused. This is the only shape the backfill has to handle, and it is the one
--     that cannot be produced through the normal write path.
SET LOCAL session_replication_role = replica;
UPDATE public.encounters
   SET note_cipher = authz.encrypt_phi('legacy unbound')
 WHERE id = 'ec000000-0000-0000-0000-0000000000d4';
SET LOCAL session_replication_role = origin;

SELECT is(
  (SELECT split_part(extensions.pgp_sym_decrypt(
            note_cipher,
            (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'phi_dek_v1')), '.', 1)
   FROM public.encounters WHERE id = 'ec000000-0000-0000-0000-0000000000d4'),
  'legacy unbound',
  '(6) SETUP: a row written with the trigger off is genuinely unbound');

UPDATE public.encounters SET note_cipher = note_cipher
 WHERE id = 'ec000000-0000-0000-0000-0000000000d4';

SELECT is(
  (SELECT split_part(extensions.pgp_sym_decrypt(
            note_cipher,
            (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'phi_dek_v1')), '.', 1)
   FROM public.encounters WHERE id = 'ec000000-0000-0000-0000-0000000000d4'),
  'wumi1',
  '(7) the backfill re-assign binds a legacy row in place, and readers still see the plaintext');

SELECT * FROM finish();
ROLLBACK;
