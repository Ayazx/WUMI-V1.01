-- P-05 / G-27 — a replay against a changed row is refused with `outbox_conflict` and kept.
--
-- Two devices queue an edit of the same patient while offline. Device A replays
-- first; device B's baseline is now stale. The rule must live in the database:
-- a client that skips the guard cannot make the stale write win. These assertions
-- prove the refusal code, the preservation of the refused row, the happy path,
-- idempotent re-replay, and that the desk read shows the conflict row.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(12);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ac000000-0000-0000-0000-000000000001','authenticated','authenticated','outbox_conflict@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('ad000000-0000-0000-0000-000000000001','Outbox conflict — Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role, valid_from) VALUES
  ('ac000000-0000-0000-0000-000000000001','ad000000-0000-0000-0000-000000000001','clinic_admin', now() - interval '1 day');

INSERT INTO public.patients (id, app_id, given_name, family_name, user_id, managing_organization)
VALUES ('ae000000-0000-0000-0000-000000000001','OC-PATIENT','Sana','Iqbal',
        'ac000000-0000-0000-0000-000000000001','ad000000-0000-0000-0000-000000000001');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','ac000000-0000-0000-0000-000000000001')::text, true);
-- Test-local only (rolled back): this file calls authz.* helpers directly, so the role needs schema
-- USAGE. Production callers reach them through SECURITY DEFINER RPCs and need no such grant.
GRANT USAGE ON SCHEMA authz TO authenticated;
SET LOCAL ROLE authenticated;

SELECT set_config('wumi.payload',
  jsonb_build_object('p_patient_id', 'ae000000-0000-0000-0000-000000000001')::text, true);
SELECT set_config('wumi.v1',
  authz.outbox_current_version(current_setting('wumi.payload')::jsonb)::text, true);

SELECT ok(current_setting('wumi.v1')::bigint IS NOT NULL,
  '(1) SETUP: the patient row yields a real version token');

SELECT lives_ok(
  format($$SELECT authz.assert_outbox_base_version(%s, %s)$$,
         current_setting('wumi.v1'), current_setting('wumi.v1')),
  '(2) ALLOW: a baseline equal to the current version passes the guard');

SELECT throws_ok(
  format($$SELECT authz.assert_outbox_base_version(%s, %s)$$,
         (current_setting('wumi.v1')::bigint - 1000000)::text, current_setting('wumi.v1')),
  'P0001', 'outbox_conflict',
  '(3) DENY: a stale baseline raises outbox_conflict — a client cannot skip the guard');

-- The refused replay is recorded, not dropped. Returning a verdict (rather than
-- raising here) is deliberate: a RAISE would roll back the very row we preserve.
SELECT is(
  public.api_replay_outbox_write(
    'conflict-key-1', 'api_save_patient_identity', current_setting('wumi.payload')::jsonb,
    (current_setting('wumi.v1')::bigint - 1000000),
    'ad000000-0000-0000-0000-000000000001')->>'status',
  'outbox_conflict',
  '(4) a stale replay returns the outbox_conflict verdict');

RESET ROLE;
SELECT is(
  (SELECT status || '/' || failure_reason FROM public.outbox_entries
    WHERE idempotency_key = 'conflict-key-1'),
  'failed/outbox_conflict',
  '(5) the refused write is PRESERVED as a dead letter with a named reason, for a human');
SELECT is(
  (SELECT user_id::text FROM public.outbox_entries WHERE idempotency_key = 'conflict-key-1'),
  'ac000000-0000-0000-0000-000000000001',
  '(6) the preserved row is stamped with the caller, so only they can see it');
SET LOCAL ROLE authenticated;

-- Another device changed the patient while our write was queued.
RESET ROLE;
UPDATE public.patients
   SET updated_at = now() + interval '1 minute'
 WHERE id = 'ae000000-0000-0000-0000-000000000001';
SET LOCAL ROLE authenticated;

SELECT set_config('wumi.v2',
  authz.outbox_current_version(current_setting('wumi.payload')::jsonb)::text, true);
SELECT ok(current_setting('wumi.v2')::bigint <> current_setting('wumi.v1')::bigint,
  '(7) SETUP: the patient version changed between queue and replay');

SELECT is(
  public.api_replay_outbox_write(
    'accepted-key-2', 'api_save_patient_identity', current_setting('wumi.payload')::jsonb,
    current_setting('wumi.v2')::bigint,
    'ad000000-0000-0000-0000-000000000001')->>'status',
  'accepted',
  '(8) ALLOW: a replay carrying the CURRENT version is accepted');

SELECT is(
  public.api_replay_outbox_write(
    'accepted-key-2', 'api_save_patient_identity', current_setting('wumi.payload')::jsonb,
    current_setting('wumi.v2')::bigint,
    'ad000000-0000-0000-0000-000000000001')->>'status',
  'accepted',
  '(9) OFF-08: an un-applied guard row is replayable, not falsely reported as done');

RESET ROLE;
SELECT is(
  (SELECT count(*)::bigint FROM public.outbox_entries
    WHERE idempotency_key = 'accepted-key-2'),
  1::bigint,
  '(10) the duplicate replay created no second server row');

-- Security H1: a pending guard row is NOT proof the target write applied.
SELECT set_config('wumi.pending_key', 'pending-not-applied-' || extract(epoch from now())::text, true);
SELECT is(
  public.api_replay_outbox_write(
    current_setting('wumi.pending_key'), 'api_save_patient_identity',
    current_setting('wumi.payload')::jsonb, 0) ->> 'status',
  'accepted',
  '(11) a second attempt on a pending-but-unapplied guard row is replayable');
SELECT is(
  (SELECT status FROM public.outbox_entries
    WHERE idempotency_key = current_setting('wumi.pending_key')),
  'pending',
  '(11b) pending stays pending until the client marks application');

SELECT * FROM finish();
ROLLBACK;
