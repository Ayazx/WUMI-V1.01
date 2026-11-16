-- P-05 / G-12 — api_get_outbox_status() is a per-caller read, not a tenant-wide queue dump.
--
-- The dangerous version of this RPC returns every row in outbox_entries. On a shared
-- desk that would print other patients' queued operations; with a payload column it
-- would print their identifiers too. These assertions pin both boundaries: the row
-- set (own rows only, and only while a current membership exists) and the column set
-- (no payload, no idempotency-to-payload mapping).
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(9);

-- ── Setup: two users, two facilities, one lapsed membership ───────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','aa000000-0000-0000-0000-000000000001','authenticated','authenticated','outbox_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','aa000000-0000-0000-0000-000000000002','authenticated','authenticated','outbox_b@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('ab000000-0000-0000-0000-000000000001','Outbox scoping — Clinic One','clinic'),
  ('ab000000-0000-0000-0000-000000000002','Outbox scoping — Clinic Two','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role, valid_from, valid_until) VALUES
  ('aa000000-0000-0000-0000-000000000001','ab000000-0000-0000-0000-000000000001','clinic_admin', now() - interval '1 day', NULL),
  -- A used to work at Clinic Two; the membership has lapsed. Its queue row must not surface.
  ('aa000000-0000-0000-0000-000000000001','ab000000-0000-0000-0000-000000000002','clinic_admin', now() - interval '10 day', now() - interval '1 day'),
  ('aa000000-0000-0000-0000-000000000002','ab000000-0000-0000-0000-000000000002','clinic_admin', now() - interval '1 day', NULL);

INSERT INTO public.outbox_entries (idempotency_key, operation, payload, status, user_id, organization_id) VALUES
  ('ak-a1','api_save_patient_identity','{"p_patient_id":"x"}','pending', 'aa000000-0000-0000-0000-000000000001','ab000000-0000-0000-0000-000000000001'),
  ('ak-a2','api_grant_consent','{"p_patient_id":"y"}','failed',  'aa000000-0000-0000-0000-000000000001',NULL),
  ('ak-a3','api_revoke_consent','{"p_consent_id":"z"}','pending','aa000000-0000-0000-0000-000000000001','ab000000-0000-0000-0000-000000000002'),
  ('ak-b1','api_save_patient_identity','{"p_patient_id":"secret"}','pending','aa000000-0000-0000-0000-000000000002','ab000000-0000-0000-0000-000000000002');

SELECT ok(
  (SELECT count(*) = 4 FROM public.outbox_entries),
  '(1) SETUP: four queue rows exist, two per user');

-- ── As user A ──────────────────────────────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','aa000000-0000-0000-0000-000000000001')::text, true);
SET LOCAL ROLE authenticated;

SELECT is(
  (SELECT count(*)::bigint FROM public.api_get_outbox_status()),
  2::bigint,
  '(2) ALLOW: a caller sees exactly their two rows (one at their facility, one facility-less)');

SELECT is(
  (SELECT count(*)::bigint FROM public.api_get_outbox_status() WHERE idempotency_key = 'ak-a1'),
  1::bigint,
  '(3) the row stamped with the caller''s CURRENT facility is visible');

SELECT is(
  (SELECT count(*)::bigint FROM public.api_get_outbox_status() WHERE idempotency_key = 'ak-a2'),
  1::bigint,
  '(4) a facility-less row owned by the caller is visible');

SELECT is(
  (SELECT count(*)::bigint FROM public.api_get_outbox_status() WHERE idempotency_key = 'ak-a3'),
  0::bigint,
  '(5) DENY: the same caller''s row at a facility where their membership has lapsed is hidden');

SELECT is(
  (SELECT count(*)::bigint FROM public.api_get_outbox_status() WHERE idempotency_key = 'ak-b1'),
  0::bigint,
  '(6) DENY: another user''s row is never returned, even at a shared facility');

SELECT ok(
  (SELECT NOT (to_jsonb(s) ? 'payload') FROM public.api_get_outbox_status() s LIMIT 1),
  '(7) the RPC shape carries no payload — a queued identifier cannot leak through the desk view');

SELECT ok(
  (SELECT bool_and(s.user_id = 'aa000000-0000-0000-0000-000000000001'::uuid)
     FROM public.api_get_outbox_status() s),
  '(8) every returned row is stamped with the caller''s own id');

-- ── Unauthenticated: refuse, do not return an empty set that looks like "no work" ─────────────────
SELECT set_config('request.jwt.claims', '{}', true);
SELECT throws_ok(
  $$SELECT * FROM public.api_get_outbox_status()$$,
  'P0001', 'not_authenticated',
  '(9) DENY: an unauthenticated caller is refused, not silently shown an empty queue');

SELECT * FROM finish();
ROLLBACK;
