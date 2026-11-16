-- ════════════════════════════════════════════════════════════════════════════════════════════════════
-- P-12 / G-48 — archive tier. The claim under test: an old encounter moves out of the active table
-- into an audited, tenant-scoped archive, restores intact, and NO row is destroyed on either path.
-- Ages are fixtures only (an old encounter is 3 years old, a recent one is now). No retention period
-- is asserted — the configured 2 years is a judgement and the test says so.
-- ════════════════════════════════════════════════════════════════════════════════════════════════════

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(22);

-- ── shape + the invariants the gate cares about ──────────────────────────────────────────────────
SELECT has_table('public', 'encounters_archive',
  '(1) the archive tier is a real table');

SELECT ok(EXISTS (
  SELECT 1 FROM pg_trigger trg
  JOIN pg_proc pr ON trg.tgfoid = pr.oid
  JOIN pg_namespace pn ON pr.pronamespace = pn.oid
  WHERE trg.tgrelid = 'public.encounters_archive'::regclass
    AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal
), '(2) the archive table carries authz.audit_row() — it passes the catalog audit gate');

SELECT is(
  (SELECT count(*)::int FROM pg_trigger
    WHERE tgrelid = 'public.encounters_archive'::regclass
      AND tgname LIKE 'trg\_encounters\_archive\_bind\_%' AND NOT tgisinternal),
  3, '(3) all three PHI columns carry over their row-cipher binding (note, reason, assessment)');

SELECT ok(
  (SELECT is_legal_retention_period = false
      AND note LIKE '%G-42%'
      AND age_threshold = interval '2 years'
     FROM authz.archive_settings LIMIT 1),
  '(4) the age threshold is configured, flagged NOT a legal retention period, and points at G-42');

-- ── fixtures: two tenants, two patients, one old + one recent encounter at org A, one old at B ────
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','b1000000-0000-0000-0000-000000000001','authenticated','authenticated','arch_doc_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','b1000000-0000-0000-0000-000000000002','authenticated','authenticated','arch_doc_b@test.wumi');
INSERT INTO public.facilities (id, name, type) VALUES
  ('b2000000-0000-0000-0000-000000000001','Archive A','clinic'),
  ('b2000000-0000-0000-0000-000000000002','Archive B','clinic');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('b1000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001','doctor'),
  ('b1000000-0000-0000-0000-000000000002','b2000000-0000-0000-0000-000000000002','doctor');
INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization) VALUES
  ('b3000000-0000-0000-0000-000000000001','AR-1','tok-ar1','Asha','Khan','female','1990-01-01','b2000000-0000-0000-0000-000000000001'),
  ('b3000000-0000-0000-0000-000000000002','AR-2','tok-ar2','Bilal','Khan','male','1991-01-01','b2000000-0000-0000-0000-000000000002');

-- Bound ciphertexts written the way the app writes them (correct per-row context tag).
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, period_end, note_cipher) VALUES
  ('b4000000-0000-0000-0000-000000000001','b3000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001',
   'finished','AMB', now()-interval '3 years', now()-interval '3 years',
   authz.encrypt_phi_bound('cold note','encounters|b4000000-0000-0000-0000-000000000001|note_cipher')),
  ('b4000000-0000-0000-0000-000000000002','b3000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001',
   'in-progress','AMB', now(), null, null),
  ('b4000000-0000-0000-0000-000000000004','b3000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001',
   'finished','AMB', now()-interval '3 years', now()-interval '3 years', null),
  ('b4000000-0000-0000-0000-000000000003','b3000000-0000-0000-0000-000000000002','b2000000-0000-0000-0000-000000000002',
   'finished','AMB', now()-interval '3 years', now()-interval '3 years', null);

-- The org-B archived row is fixture setup (the helper is authz-internal, no client permission involved).
SELECT authz.move_encounter_to_archive('b4000000-0000-0000-0000-000000000003', null, 'fixture');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','b1000000-0000-0000-0000-000000000001')::text, true);

SELECT set_config('wumi.total_before',
  ((SELECT count(*) FROM public.encounters) + (SELECT count(*) FROM public.encounters_archive))::text, true);

-- ── the move ──────────────────────────────────────────────────────────────────────────────────────
SELECT ok(
  public.api_archive_encounter('b2000000-0000-0000-0000-000000000001',
                               'b4000000-0000-0000-0000-000000000001'),
  '(5) a clinician at org A can archive their own old encounter');

SELECT is(
  (SELECT count(*)::int FROM public.encounters WHERE id = 'b4000000-0000-0000-0000-000000000001'),
  0, '(6) the archived encounter is GONE from the active table');

SELECT is(
  (SELECT count(*)::int FROM public.encounters_archive WHERE id = 'b4000000-0000-0000-0000-000000000001'),
  1, '(7) the same encounter IS in the archive');

SELECT ok(
  (SELECT count(*) FROM public.encounters) + (SELECT count(*) FROM public.encounters_archive)
    = current_setting('wumi.total_before')::bigint,
  '(8) NO row was deleted — active + archive count is conserved');

SELECT is(
  authz.decrypt_phi((SELECT note_cipher FROM public.encounters_archive
                      WHERE id = 'b4000000-0000-0000-0000-000000000001')),
  'cold note', '(9) the PHI payload survives the move with its row binding intact');

SELECT ok(EXISTS (
  SELECT 1 FROM public.api_list_archived_encounters('b2000000-0000-0000-0000-000000000001')
  WHERE id = 'b4000000-0000-0000-0000-000000000001'
), '(10) the list RPC shows the archived encounter to its own tenant');

-- ── cross-tenant refusal, both at the RPC and at RLS ──────────────────────────────────────────────
SELECT throws_ok(
  $$SELECT * FROM public.api_list_archived_encounters('b2000000-0000-0000-0000-000000000002')$$,
  'P0001', 'not_authorized',
  '(11) DENY: a doctor at org A cannot list org B''s archive');

SET LOCAL ROLE authenticated;
SELECT is(
  (SELECT count(*)::int FROM public.encounters_archive
    WHERE id = 'b4000000-0000-0000-0000-000000000003'),
  0, '(12) DENY at RLS: a raw select by a tenant A user cannot see tenant B''s archived row');
SELECT is(
  (SELECT count(*)::int FROM public.encounters_archive
    WHERE id = 'b4000000-0000-0000-0000-000000000001'),
  1, '(13) ALLOW at RLS: the same user CAN see their own tenant''s archived row');
RESET ROLE;

-- ── the move is audited ───────────────────────────────────────────────────────────────────────────
SELECT ok(
  (SELECT count(*) FROM authz.audit_log
    WHERE row_pk = 'b4000000-0000-0000-0000-000000000001'
      AND table_name = 'encounters' AND action = 'DELETE') = 1
  AND
  (SELECT count(*) FROM authz.audit_log
    WHERE row_pk = 'b4000000-0000-0000-0000-000000000001'
      AND table_name = 'encounters_archive' AND action = 'INSERT') = 1,
  '(14) the move writes an audit DELETE on encounters and an audit INSERT on the archive');

-- ── restore ───────────────────────────────────────────────────────────────────────────────────────
SELECT ok(
  public.api_restore_encounter('b2000000-0000-0000-0000-000000000001',
                               'b4000000-0000-0000-0000-000000000001'),
  '(15) the same clinician can restore it');

SELECT is(
  (SELECT count(*)::int FROM public.encounters WHERE id = 'b4000000-0000-0000-0000-000000000001'),
  1, '(16) restore returns the encounter to the active table');

SELECT is(
  authz.decrypt_phi((SELECT note_cipher FROM public.encounters
                      WHERE id = 'b4000000-0000-0000-0000-000000000001')),
  'cold note', '(17) the restored encounter is intact — same plaintext after the round trip');

SELECT is(
  (SELECT count(*)::int FROM public.encounters_archive WHERE id = 'b4000000-0000-0000-0000-000000000001'),
  0, '(18) restore leaves no duplicate behind in the archive');

SELECT ok(
  (SELECT count(*) FROM authz.audit_log
    WHERE row_pk = 'b4000000-0000-0000-0000-000000000001'
      AND table_name = 'encounters' AND action = 'INSERT') >= 1
  AND
  (SELECT count(*) FROM authz.audit_log
    WHERE row_pk = 'b4000000-0000-0000-0000-000000000001'
      AND table_name = 'encounters_archive' AND action = 'DELETE') = 1,
  '(19) the restore writes an audit INSERT on encounters and an audit DELETE on the archive');

-- ── the lossless guard (negative case for the catalog-derived dependency loop) ────────────────────
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_system, code_code)
VALUES
  ('b5000000-0000-0000-0000-000000000001','b3000000-0000-0000-0000-000000000001',
   'b2000000-0000-0000-0000-000000000001','b4000000-0000-0000-0000-000000000002',
   'active','order','http://loinc.org','58410-2');

SELECT throws_ok(
  $$SELECT public.api_archive_encounter('b2000000-0000-0000-0000-000000000001',
                                        'b4000000-0000-0000-0000-000000000002')$$,
  'P0001', 'encounter_has_dependents',
  '(20) DENY: an encounter with a child order is refused, not cascade-deleted');

-- ── the configured-age sweep: dry run changes nothing, real run moves without deleting ───────────
SELECT ok(
  (public.archive_old_encounters(null, true, 100) ->> 'moved')::int = 0
  AND (public.archive_old_encounters(null, true, 100) ->> 'eligible')::int >= 1
  AND (SELECT (SELECT count(*) FROM public.encounters) + (SELECT count(*) FROM public.encounters_archive))
      = current_setting('wumi.total_before')::bigint,
  '(21) dry run reports candidates, moves nothing, and leaves every count unchanged');

-- The sweep is VOLATILE. Evaluating it inside a boolean expression alongside count subqueries lets
-- the planner evaluate the subqueries first, so the archive check saw the pre-move state. Store the
-- verdict, then assert — the order is now explicit.
SELECT set_config('wumi.sweep22', public.archive_old_encounters(null, false, 100)::text, true);
SELECT ok(
  (current_setting('wumi.sweep22')::jsonb ->> 'moved')::int >= 1
  AND (SELECT count(*) FROM public.encounters_archive
        WHERE id = 'b4000000-0000-0000-0000-000000000004') = 1
  AND (SELECT (SELECT count(*) FROM public.encounters) + (SELECT count(*) FROM public.encounters_archive))
      = current_setting('wumi.total_before')::bigint,
  '(22) the age sweep moves a cold encounter with no deletion (counts conserved)');

SELECT * FROM finish();
ROLLBACK;
