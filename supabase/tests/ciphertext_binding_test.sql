-- E-07 — ciphertext is bound to its row.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(7);

-- (1) a fresh write through the real RPC lands bound
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'patient@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;
SELECT public.api_save_patient_identity('cnic', '3520112229999', null, null, 'Dev', 'Bound', 'male', '1990-04-12');

RESET ROLE;
SELECT is(
  (SELECT (authz.phi_binding_report() ->> 'identifiers_bound')::int >= 1),
  true,
  '(1) a write through the real RPC lands bound');

SELECT is(
  (SELECT authz.decrypt_phi_bound(
      value_cipher,
      'patient_identifiers|' || patient_id::text || '|' || type || '|value_cipher') IS NOT NULL
   FROM public.patient_identifiers
   WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1' AND type = 'cnic'),
  true,
  '(2) a write through the RPC decrypts under its own context');

SELECT is(
  (SELECT authz.decrypt_phi(value_cipher) FROM public.patient_identifiers
   WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1' AND type = 'cnic'),
  '3520112229999',
  '(3) the ordinary reader sees the value, never the binding tag');

-- legacy rows are re-bound on their next write (G-79 backfill, exercised here)
UPDATE public.patient_identifiers SET value_cipher = value_cipher
WHERE patient_id = 'c9000000-0000-0000-0000-000000000001' AND type = 'cnic';

-- (4) moving patient A's ciphertext onto patient B is refused at the write boundary
SELECT throws_ok(
  $$ UPDATE public.patient_identifiers b
     SET value_cipher = a.value_cipher
     FROM public.patient_identifiers a
     WHERE a.patient_id = 'c9000000-0000-0000-0000-000000000001' AND a.type = 'cnic'
       AND b.patient_id = 'e0000000-0000-0000-0000-0000000000d1' AND b.type = 'cnic' $$,
  'P0001', 'ciphertext_context_mismatch',
  '(4) a ciphertext copied from another patient is refused');

-- (5) moving between identifier types of the same patient is refused too
SELECT throws_ok(
  $$ UPDATE public.patient_identifiers
     SET value_cipher = (SELECT value_cipher FROM public.patient_identifiers
                         WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1' AND type = 'cnic'),
         type = 'passport'
     WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1' AND type = 'cnic' $$,
  'P0001', 'ciphertext_context_mismatch',
  '(5) a ciphertext relabelled as another identifier type is refused');

-- (6) the wrong context is a security error, not a silent null
SELECT throws_ok(
  $$ SELECT authz.decrypt_phi_bound(
       (SELECT value_cipher FROM public.patient_identifiers
        WHERE patient_id = 'e0000000-0000-0000-0000-0000000000d1' AND type = 'cnic'),
       'patient_identifiers|c9000000-0000-0000-0000-000000000001|cnic|value_cipher') $$,
  'P0001', 'ciphertext_context_mismatch',
  '(6) reading under another patient''s context raises');

-- (7) untagged legacy ciphertext still reads (no false positive on old rows)
SELECT is(
  authz.decrypt_phi(authz.encrypt_phi('legacy-value')),
  'legacy-value',
  '(7) an unbound legacy value still decrypts');

SELECT * FROM finish();
ROLLBACK;
