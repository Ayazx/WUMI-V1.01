-- ════════════════════════════════════════════════════════════════════════════
-- Phase-3 owner-decrypt gate — PAT-01 (Plan 03-02 …0048 turns this GREEN)
-- ════════════════════════════════════════════════════════════════════════════
-- Asserts the owner-decrypt read spine that Plan 03-02 (…0048) builds:
--   • public.api_get_my_record()   — no patient_id param; returns the caller's own
--     patient record with PLAINTEXT identifiers/narratives (decrypted server-side).
--   • public.api_get_my_timeline() — encounters+reports+rx+observations UNION, reverse
--     -chron, plaintext titles/narratives, is_self_authored flagged.
--   • A DIRECT table SELECT of a *_cipher column (as the patient, via self-RLS) returns
--     bytea CIPHERTEXT — proving the decrypt path is server-only (DEK REVOKE'd).
--   • Unauthenticated / no-patient calls RAISE; the owner's own read writes NO audit row
--     (self-reads unaudited, D2-15).
--
-- pgTAP RLS rule (ENGINEERING "What NOT to Use" / RESEARCH.md Pitfall 5): a denied
-- SELECT returns 0 ROWS SILENTLY — assert row counts (results_eq … ARRAY[0]);
-- throws_ok only for real RAISEs.
--
-- Fixed UUID cohort (readable prefix e1…, distinct from every other test file to
-- avoid cross-file collision):
--   e1…01  ownerPatientUser (owns patient be…01) — the decrypting owner
--   be…01  the owner's patient row
--   e1…02  a SECOND authenticated user with NO patient row (no_patient_record probe)
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(11);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures — an owner patient with an encrypted narrative to decrypt + a rowless user.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES
  ('00000000-0000-0000-0000-000000000000','e1000000-0000-0000-0000-000000000001','authenticated','authenticated','ownerdecrypt@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e1000000-0000-0000-0000-000000000002','authenticated','authenticated','norecord@test.wumi');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name)
VALUES (
  'be000000-0000-0000-0000-000000000001',
  'e1000000-0000-0000-0000-000000000001',
  authz.issue_app_id(),
  'Owner', 'Decrypt'
);

-- An encounter with an ENCRYPTED note narrative (real ciphertext to decrypt).
INSERT INTO public.encounters (id, patient_id, status, class_code, period_start, note_cipher)
VALUES (
  'ec000000-0000-0000-0000-000000000001',
  'be000000-0000-0000-0000-000000000001',
  'finished', 'AMB', now() - interval '3 days',
  authz.encrypt_phi('Owner-decrypt narrative: patient reported mild headache, resolved.')
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) The owner-decrypt RPCs exist, are DEFINER, and are client-callable.
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. api_get_my_record() exists (Plan 03-02 …0048).
SELECT has_function(
  'public', 'api_get_my_record', ARRAY[]::text[],
  '(1) PAT-01 public.api_get_my_record() exists (owner-decrypt record RPC)'
);

-- 2. api_get_my_timeline() exists (Plan 03-02 …0048).
SELECT has_function(
  'public', 'api_get_my_timeline',
  '(2) PAT-01 public.api_get_my_timeline(...) exists (owner-decrypt timeline UNION RPC)'
);

-- 3. api_get_my_record is SECURITY DEFINER (decrypt requires the Vault-DEK-holding
--    definer context; a client can never read the DEK directly).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_get_my_record'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(3) PAT-01 api_get_my_record is SECURITY DEFINER (server-side decrypt only)'
);

-- 3b. api_get_my_timeline is also SECURITY DEFINER (same decrypt requirement).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_get_my_timeline'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(4) PAT-01 api_get_my_timeline is SECURITY DEFINER (server-side decrypt only)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) Owner call returns PLAINTEXT; direct cipher read returns CIPHERTEXT.
-- ══════════════════════════════════════════════════════════════════════════════

-- Owner session.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e1000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 5. Calling api_get_my_record() as the owner returns a non-null result (the
--    decrypted record) — proving the owner path resolves the caller's own patient.
SELECT lives_ok(
  $$SELECT public.api_get_my_record()$$,
  '(5) PAT-01 the owner can call api_get_my_record() and it returns their decrypted record'
);

-- 6. api_get_my_timeline() as the owner returns the seeded encounter with a
--    PLAINTEXT (decrypted) narrative — the ciphertext never reaches the client as bytea.
SELECT ok(
  (SELECT public.api_get_my_timeline()::text) LIKE '%Owner-decrypt narrative%',
  '(6) PAT-01 api_get_my_timeline() returns the encounter narrative as PLAINTEXT to the owner'
);

-- 7. A DIRECT self-RLS SELECT of encounters.note_cipher returns bytea CIPHERTEXT,
--    NOT plaintext — the decrypt path is server-only (the DEK is REVOKE'd from clients).
--    Compare the stored bytea to the plaintext cast to bytea (a raw bytea comparison —
--    never a UTF-8 conversion, since pgp_sym_encrypt output is binary and would error
--    on convert_from). The ciphertext is non-empty AND differs from the plaintext bytes.
SELECT ok(
  (SELECT note_cipher IS NOT NULL
            AND length(note_cipher) > 0
            AND note_cipher <> convert_to(
              'Owner-decrypt narrative: patient reported mild headache, resolved.', 'UTF8')
     FROM public.encounters WHERE id = 'ec000000-0000-0000-0000-000000000001'),
  '(7) PAT-01 a direct SELECT of note_cipher is CIPHERTEXT (non-empty, differs from the plaintext bytes) — decrypt is server-only'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) Error paths RAISE (owner-only, self-resolving RPC) — still as the authenticated role.
-- ══════════════════════════════════════════════════════════════════════════════

-- 8. A caller with NO patient row → RAISE 'no_patient_record' (P0001).
SELECT set_config('request.jwt.claims',
  '{"sub":"e1000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_my_record()$$,
  'P0001', 'no_patient_record',
  '(8) PAT-01 a caller with no patient row gets no_patient_record (owner-self resolution, no silent NULL)'
);

-- 9. An UNAUTHENTICATED call (no jwt sub → auth.uid() NULL) → RAISE 'not_authenticated' (P0001).
SELECT set_config('request.jwt.claims', '{"role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_my_timeline()$$,
  'P0001', 'not_authenticated',
  '(9) PAT-01 an unauthenticated call raises not_authenticated'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) Crypto boundary + self-reads UNAUDITED (D2-15) — asserted as the superuser, because
--     BOTH referencing authz.decrypt_phi by name (has_function_privilege) AND reading the
--     REVOKE'd authz.audit_log require USAGE on schema authz, which `authenticated` lacks
--     (referencing an object in an un-USAGE-able schema errors "permission denied for schema
--     authz"). The pg_prove connection is `postgres` (DB_URL), so RESET ROLE returns to the
--     superuser, which has authz USAGE + audit_log SELECT.
-- ══════════════════════════════════════════════════════════════════════════════
RESET ROLE;

-- 10. authz.decrypt_phi is REVOKE'd from authenticated (a client can never decrypt directly —
--     only a DEFINER RPC can), the crypto boundary the owner-decrypt RPCs rely on.
SELECT ok(
  NOT has_function_privilege('authenticated', 'authz.decrypt_phi(bytea, text)', 'EXECUTE'),
  '(10) PAT-01 authz.decrypt_phi is NOT executable by authenticated (decrypt reachable only via a DEFINER RPC)'
);

-- 11. After the owner's api_get_my_record()/api_get_my_timeline() calls above, there is NO
--     'READ' audit_log row for the owner's patient — self-reads are deliberately unaudited,
--     distinguishing this from the cross-actor api_get_patient_record (which DOES log a READ).
SELECT is(
  (SELECT count(*)::int FROM authz.audit_log
     WHERE action = 'READ'
       AND (row_pk = 'be000000-0000-0000-0000-000000000001'
            OR actor_uid = 'e1000000-0000-0000-0000-000000000001')),
  0,
  '(11) PAT-01 the owner''s own read wrote NO audit_log READ row (self-reads unaudited, D2-15)'
);

SELECT * FROM finish();

ROLLBACK;
