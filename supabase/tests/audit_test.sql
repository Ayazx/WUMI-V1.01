-- ════════════════════════════════════════════════════════════════════════════
-- Phase-2 audit + encryption proof suite (Plan 02-01, Task 3)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves AUDIT-01 (write trigger), AUDIT-03 (immutability incl. TRUNCATE + the
-- app-role REVOKE boundary), and AUDIT-04 (encryption round-trip) at the DATABASE
-- level. Fully authored here (this plan's own deliverables — not a placeholder).
-- Run: `supabase test db`.
--
-- pgTAP RLS rule (S5 / ENGINEERING.md "What NOT to Use" / RESEARCH.md Pattern 10):
--   A denied SELECT/UPDATE/DELETE under RLS returns 0 ROWS SILENTLY — only an
--   explicit RAISE (throws_ok) surfaces as an error. A REVOKE'd base-table grant is
--   different: Postgres raises `permission denied for table ...` directly, which
--   throws_ok also catches (SQLSTATE 42501). Both immutability mechanisms — the
--   BEFORE trigger RAISE (P0001) and the base REVOKE (42501) — are asserted below,
--   each with throws_ok on its own distinct SQLSTATE.
--
-- Crypto assertions run under RESET ROLE (S5 note, mirrors auth_rls_test.sql tests
-- 3/4/11/16/17): the `authenticated` role deliberately lacks USAGE on the
-- locked-down `authz` schema, so authz.encrypt_phi/decrypt_phi cannot be (and are
-- not) called as `authenticated` directly — this mirrors how they actually run in
-- production, wrapped inside a SECURITY DEFINER public.api_* function.
--
-- All seeding + assertions run inside the BEGIN/ROLLBACK below — no data persists.
-- No founder credentials required — local Docker stack only.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(13);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixture: a throwaway table in `public` with authz.audit_row() attached, so we can
-- prove the AFTER-trigger write path without depending on any Plan-02-0X PHI table
-- (those don't exist yet — this plan is the foundation slice).
-- ══════════════════════════════════════════════════════════════════════════════

CREATE TABLE public._audit_fixture (
  id    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  label text NOT NULL
);

CREATE TRIGGER _audit_fixture_audit
  AFTER INSERT OR UPDATE OR DELETE ON public._audit_fixture
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) AUDIT-01 — the AFTER trigger writes old→new rows for INSERT/UPDATE/DELETE
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. INSERT produces exactly one audit_log row with action='INSERT', old_data NULL,
--    new_data populated with the inserted row.
INSERT INTO public._audit_fixture (id, label)
VALUES ('a0000000-0000-0000-0000-00000000000f', 'v1');

SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = '_audit_fixture' AND row_pk = 'a0000000-0000-0000-0000-00000000000f'
        AND action = 'INSERT'$$,
  ARRAY[1],
  '(1) AUDIT-01 INSERT on the fixture table produces exactly one audit_log row (action=INSERT)'
);

SELECT is(
  (SELECT old_data FROM authz.audit_log
     WHERE table_name = '_audit_fixture' AND row_pk = 'a0000000-0000-0000-0000-00000000000f'
       AND action = 'INSERT'),
  NULL::jsonb,
  '(2) AUDIT-01 INSERT audit row has old_data = NULL (nothing existed before)'
);

SELECT is(
  (SELECT new_data ->> 'label' FROM authz.audit_log
     WHERE table_name = '_audit_fixture' AND row_pk = 'a0000000-0000-0000-0000-00000000000f'
       AND action = 'INSERT'),
  'v1',
  '(3) AUDIT-01 INSERT audit row new_data captures the inserted label (v1)'
);

-- 2. UPDATE produces a SECOND audit_log row with action='UPDATE', old_data=v1, new_data=v2.
UPDATE public._audit_fixture SET label = 'v2'
  WHERE id = 'a0000000-0000-0000-0000-00000000000f';

SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = '_audit_fixture' AND row_pk = 'a0000000-0000-0000-0000-00000000000f'
        AND action = 'UPDATE'$$,
  ARRAY[1],
  '(4) AUDIT-01 UPDATE on the fixture table produces exactly one audit_log row (action=UPDATE)'
);

SELECT is(
  (SELECT old_data ->> 'label' FROM authz.audit_log
     WHERE table_name = '_audit_fixture' AND row_pk = 'a0000000-0000-0000-0000-00000000000f'
       AND action = 'UPDATE'),
  'v1',
  '(5) AUDIT-01 UPDATE audit row old_data captures the pre-update label (v1)'
);

SELECT is(
  (SELECT new_data ->> 'label' FROM authz.audit_log
     WHERE table_name = '_audit_fixture' AND row_pk = 'a0000000-0000-0000-0000-00000000000f'
       AND action = 'UPDATE'),
  'v2',
  '(6) AUDIT-01 UPDATE audit row new_data captures the post-update label (v2)'
);

-- 3. DELETE produces a THIRD audit_log row with action='DELETE', old_data=v2, new_data=NULL.
DELETE FROM public._audit_fixture WHERE id = 'a0000000-0000-0000-0000-00000000000f';

SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = '_audit_fixture' AND row_pk = 'a0000000-0000-0000-0000-00000000000f'
        AND action = 'DELETE'$$,
  ARRAY[1],
  '(7) AUDIT-01 DELETE on the fixture table produces exactly one audit_log row (action=DELETE)'
);

SELECT is(
  (SELECT new_data FROM authz.audit_log
     WHERE table_name = '_audit_fixture' AND row_pk = 'a0000000-0000-0000-0000-00000000000f'
       AND action = 'DELETE'),
  NULL::jsonb,
  '(8) AUDIT-01 DELETE audit row has new_data = NULL (nothing exists after)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) AUDIT-03 — audit_log is append-only: UPDATE, DELETE, and TRUNCATE all RAISE
-- ══════════════════════════════════════════════════════════════════════════════

-- 9. Any UPDATE on an existing audit_log row raises P0001 (audit_log_no_mutate).
SELECT throws_ok(
  $$UPDATE authz.audit_log SET action = 'READ' WHERE table_name = '_audit_fixture'$$,
  'P0001',
  'audit_log is append-only',
  '(9) AUDIT-03 UPDATE on authz.audit_log raises P0001 (audit_log_no_mutate trigger)'
);

-- 10. Any DELETE on an existing audit_log row raises P0001 (same trigger, DELETE branch).
SELECT throws_ok(
  $$DELETE FROM authz.audit_log WHERE table_name = '_audit_fixture'$$,
  'P0001',
  'audit_log is append-only',
  '(10) AUDIT-03 DELETE on authz.audit_log raises P0001 (audit_log_no_mutate trigger)'
);

-- 11. TRUNCATE raises P0001 too (audit_log_no_truncate — the statement-level trigger that
--     closes the "row-level trigger doesn't fire on TRUNCATE" gap).
SELECT throws_ok(
  $$TRUNCATE authz.audit_log$$,
  'P0001',
  'audit_log is append-only',
  '(11) AUDIT-03 TRUNCATE on authz.audit_log raises P0001 (audit_log_no_truncate statement trigger)'
);

-- 12. A direct DELETE attempt AS `authenticated` is denied by the app-role boundary — the
--     `authenticated` role has no USAGE on the `authz` schema at all (matching the
--     locked-down-schema convention proven by auth_rls_test.sql test 14), so it is denied
--     before even reaching the table-level REVOKE (belt-and-suspenders: even if a future
--     migration granted schema USAGE, `REVOKE ALL ON authz.audit_log FROM anon,
--     authenticated` still blocks the DELETE). SQLSTATE 42501 (permission denied),
--     a DIFFERENT mechanism from the trigger's P0001 above — asserted as its own case.
SELECT throws_ok(
  $$
    SET LOCAL ROLE authenticated;
    DELETE FROM authz.audit_log WHERE table_name = '_audit_fixture';
  $$,
  '42501',
  'permission denied for schema authz',
  '(12) AUDIT-03 authenticated role direct DELETE on authz.audit_log denied (42501, app-role boundary — no schema USAGE)'
);
RESET ROLE;

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) AUDIT-04 — encryption round-trip: authz.decrypt_phi(authz.encrypt_phi(x)) = x,
--     and the stored ciphertext bytes are NOT the plaintext bytes
-- ══════════════════════════════════════════════════════════════════════════════

-- 13. Round-trip holds AND the cipher bytea is not merely the plaintext re-encoded (proves
--     real encryption occurred, not a no-op passthrough).
SELECT ok(
  authz.decrypt_phi(authz.encrypt_phi('1234512345671')) = '1234512345671'
    AND authz.encrypt_phi('1234512345671') <> '1234512345671'::bytea,
  '(13) AUDIT-04 decrypt_phi(encrypt_phi(cnic)) round-trips to the original plaintext, and the stored cipher bytea differs from the plaintext bytes'
);

SELECT * FROM finish();

ROLLBACK;
