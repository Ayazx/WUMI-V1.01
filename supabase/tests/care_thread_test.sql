-- ════════════════════════════════════════════════════════════════════════════
-- Phase-4 · CARE-THREAD / EPISODE gate (D4-35/36) — GREENED BY PLAN 11 (…0068).
-- ════════════════════════════════════════════════════════════════════════════
-- The founder expansion: opening a visit reveals its WHOLE care thread. Plan 11
-- (…0068) adds public.episode_of_care (uniform RLS+audit template), the
-- episode_of_care_id FK WIRING on encounters + medication_requests (the columns
-- were added as plain uuid in Plans 04/06), public.api_start_episode, and the
-- AUDITED cross-actor projection public.api_get_care_thread.
--
-- Invariants proven here (RESEARCH §Pattern 6):
--   • episode_of_care exists on the uniform template + carries the AFTER audit trigger.
--   • the episode_of_care_id FK is ENFORCED (a bogus episode id → 23503).
--   • api_get_care_thread returns the same-topic items ordered before↓/after↑, the
--     anchor flagged is_current; a refill links to its original (prior_prescription_id);
--     an order chains to its result (service_request_id).
--   • SCOPE-SAFE (Review MEDIUM / T-04-39): a CROSS-facility item the caller has no
--     per-row access to is DROPPED (Private facility-scoping); a VAULTED item and a
--     record_shares 'hidden' item are EXCLUDED — no cross-facility UNION leak.
--   • the cross-actor read is AUDITED (one READ row, op='care_thread').
--   • a non-treating / non-consented provider is refused not_authorized.
--
-- JWT context per test user (mirrors consent_posture_test.sql):
--   SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims', '{"sub":"<uuid>"}', true);
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(19);

-- ── (1-6) Substrate — the …0068 table / FK wiring / RPCs are in place ─────────
SELECT ok(
  to_regclass('public.episode_of_care') IS NOT NULL,
  '(1) public.episode_of_care exists (FHIR EpisodeOfCare on the uniform clinical-table template)');

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_trigger trg
    JOIN pg_proc pr ON pr.oid = trg.tgfoid
    JOIN pg_namespace pn ON pn.oid = pr.pronamespace
    WHERE trg.tgrelid = 'public.episode_of_care'::regclass
      AND pn.nspname = 'authz' AND pr.proname = 'audit_row' AND NOT trg.tgisinternal),
  '(2) episode_of_care carries the AFTER authz.audit_row() trigger (D2-18 catalog gate + T-04-40)');

SELECT ok(
  EXISTS (SELECT 1 FROM pg_constraint
          WHERE conname = 'encounters_episode_of_care_fk' AND contype = 'f'),
  '(3) encounters.episode_of_care_id FK is WIRED (the plain-uuid column from …0060 now references episode_of_care)');

SELECT ok(
  EXISTS (SELECT 1 FROM pg_constraint
          WHERE conname = 'medication_requests_episode_of_care_fk' AND contype = 'f'),
  '(4) medication_requests.episode_of_care_id FK is WIRED (the plain-uuid column from …0062 now references episode_of_care)');

SELECT has_function('public', 'api_get_care_thread',
  '(5) public.api_get_care_thread(uuid) exists (the audited cross-actor before↓/after↑ projection)');
SELECT has_function('public', 'api_start_episode',
  '(6) public.api_start_episode(uuid,text,text,text,text,uuid) exists (open/name an episode)');

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained → cloud-portable; readable 7… prefixes distinct from
-- every other cohort).
--   77…01  a treating doctor @ f7…01 (holds encounter.write; the ACTIVE facility)
--   77…03  a NON-treating doctor @ f7…02 (member, but no in-progress encounter for b7…01)
--   f7…01  the caller's ACTIVE facility · f7…02  ANOTHER (cross) facility
--   b7…01  the patient · ea7…01  the "Hypertension management" episode
--   e7…01  the ANCHOR visit (in-progress @ f7…01, in the episode — the treatment grant + current)
--   e7…02  a follow-up (finished @ f7…01, part_of the anchor)             → shows
--   e7…03  a cross-facility visit (finished @ f7…02, same episode)        → DROPPED (Private)
--   e7…04  a vaulted visit (finished @ f7…01, same episode)              → EXCLUDED
--   e7…05  a patient-HIDDEN visit (finished @ f7…01, same episode)       → EXCLUDED
--   m7…01  the ORIGINAL prescription (@ f7…01, past) · m7…02 its REFILL (in the anchor)
--   57…01  an order (@ f7…01, in the anchor) · d7…01 its RESULT (service_request_id chain)
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','77000000-0000-0000-0000-000000000001','authenticated','authenticated','thread.doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','77000000-0000-0000-0000-000000000003','authenticated','authenticated','thread.nontreat@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('f7000000-0000-0000-0000-000000000001','Thread Active Facility'),
  ('f7000000-0000-0000-0000-000000000002','Thread Other Facility');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('77000000-0000-0000-0000-000000000001','f7000000-0000-0000-0000-000000000001','doctor'),
  ('77000000-0000-0000-0000-000000000003','f7000000-0000-0000-0000-000000000002','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b7000000-0000-0000-0000-000000000001', NULL, authz.issue_app_id(),
        'Thread', 'Target', 'male', '1980-05-06');

-- The nameable topic (episode) — inserted BEFORE the encounters (FK on episode_of_care_id).
INSERT INTO public.episode_of_care (id, patient_id, organization_id, status, title, period_start)
VALUES ('ea700000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000001',
        'f7000000-0000-0000-0000-000000000001','active','Hypertension management', now() - interval '90 days');

-- The anchor (in-progress @ active facility, in the episode — the …0038 branch-2 treatment grant + current).
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, recorded_by, episode_of_care_id)
VALUES ('e7000000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000001',
        'f7000000-0000-0000-0000-000000000001','in-progress','AMB', now(),
        '77000000-0000-0000-0000-000000000001','ea700000-0000-0000-0000-000000000001');

-- A follow-up (finished @ active facility, part_of the anchor) → shows in the thread.
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, part_of_encounter_id)
VALUES ('e7000000-0000-0000-0000-000000000002','b7000000-0000-0000-0000-000000000001',
        'f7000000-0000-0000-0000-000000000001','finished','AMB', now() + interval '14 days',
        'e7000000-0000-0000-0000-000000000001');

-- Cross-facility (finished @ f7…02, SAME episode) → joins the topic via episode, but is DROPPED by the
-- Private facility-scoping (no consent / no Open) — the no-cross-facility-leak invariant.
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, episode_of_care_id)
VALUES ('e7000000-0000-0000-0000-000000000003','b7000000-0000-0000-0000-000000000001',
        'f7000000-0000-0000-0000-000000000002','finished','AMB', now() - interval '30 days',
        'ea700000-0000-0000-0000-000000000001');

-- Vaulted (finished @ active facility, SAME episode) → EXCLUDED by is_provider_hidden (is_vault_blocked).
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, episode_of_care_id)
VALUES ('e7000000-0000-0000-0000-000000000004','b7000000-0000-0000-0000-000000000001',
        'f7000000-0000-0000-0000-000000000001','finished','AMB', now() - interval '20 days',
        'ea700000-0000-0000-0000-000000000001');

-- Patient-HIDDEN (finished @ active facility, SAME episode) → EXCLUDED by is_provider_hidden (record_shares).
INSERT INTO public.encounters
  (id, patient_id, organization_id, status, class_code, period_start, episode_of_care_id)
VALUES ('e7000000-0000-0000-0000-000000000005','b7000000-0000-0000-0000-000000000001',
        'f7000000-0000-0000-0000-000000000001','finished','AMB', now() - interval '10 days',
        'ea700000-0000-0000-0000-000000000001');

-- The ORIGINAL prescription (past, @ active facility) + its REFILL in the anchor (prior_prescription_id).
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, status, intent, authored_on, medication_code_display)
VALUES ('c7100000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000001',
        'f7000000-0000-0000-0000-000000000001','completed','order', now() - interval '60 days', 'Amlodipine 5 mg');
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent, authored_on, medication_code_display,
   prior_prescription_id)
VALUES ('c7100000-0000-0000-0000-000000000002','b7000000-0000-0000-0000-000000000001',
        'f7000000-0000-0000-0000-000000000001','e7000000-0000-0000-0000-000000000001','active','order',
        now(), 'Amlodipine 5 mg', 'c7100000-0000-0000-0000-000000000001');

-- An order in the anchor + its result (order→result via service_request_id).
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_display, authored_on)
VALUES ('57000000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000001',
        'f7000000-0000-0000-0000-000000000001','e7000000-0000-0000-0000-000000000001','active','order',
        'Lipid panel', now());
INSERT INTO public.diagnostic_reports
  (id, patient_id, organization_id, service_request_id, status, code_display, issued_at)
VALUES ('d7000000-0000-0000-0000-000000000001','b7000000-0000-0000-0000-000000000001',
        'f7000000-0000-0000-0000-000000000001','57000000-0000-0000-0000-000000000001','final',
        'Lipid panel — resulted', now() + interval '2 days');

-- Vault e7…04 (no live grant → is_vault_blocked); patient-HIDE e7…05 (record_shares 'hidden').
INSERT INTO public.vault_items (patient_id, resource_type, resource_id) VALUES
  ('b7000000-0000-0000-0000-000000000001','encounter','e7000000-0000-0000-0000-000000000004')
ON CONFLICT (patient_id, resource_type, resource_id) DO NOTHING;
INSERT INTO public.record_shares (patient_id, resource_type, resource_id, share_state) VALUES
  ('b7000000-0000-0000-0000-000000000001','encounter','e7000000-0000-0000-0000-000000000005','hidden')
ON CONFLICT (patient_id, resource_type, resource_id) DO NOTHING;

-- ── (7) FK ENFORCEMENT — a bogus episode id is rejected (23503) now the FK is wired ──────────
SELECT throws_ok(
  $$UPDATE public.encounters SET episode_of_care_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
      WHERE id = 'e7000000-0000-0000-0000-000000000001'$$,
  '23503', NULL,
  '(7) the episode_of_care_id FK is ENFORCED — an invalid episode id is rejected (foreign_key_violation)');

-- ── Act as the treating doctor. Call the thread ONCE for the audit assertion, then RESET & count. ──
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"77000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- Prime one audited read.
SELECT public.api_get_care_thread('e7000000-0000-0000-0000-000000000001');

RESET ROLE;
-- (8) the cross-actor read is AUDITED — exactly one care_thread READ row from the single call above.
SELECT results_eq(
  $$SELECT count(*)::int FROM authz.audit_log
      WHERE table_name = 'patients' AND row_pk = 'b7000000-0000-0000-0000-000000000001'
        AND action = 'READ' AND new_data ->> 'op' = 'care_thread'$$,
  ARRAY[1],
  '(8) api_get_care_thread AUDITS the cross-actor read (exactly one care_thread READ row per open)');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"77000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- (9) the ANCHOR appears flagged is_current.
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')) -> 'items') x
    WHERE x ->> 'resource_id' = 'e7000000-0000-0000-0000-000000000001'
      AND (x ->> 'is_current')::boolean IS TRUE),
  '(9) the anchor visit appears in the thread flagged is_current (the highlighted current visit)');

-- (10) the REFILL appears.
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')) -> 'items') x
    WHERE x ->> 'resource_id' = 'c7100000-0000-0000-0000-000000000002'),
  '(10) the refill (authored in the anchor) appears in the thread');

-- (11) the ORIGINAL appears (refill→original via prior_prescription_id — the "before" link).
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')) -> 'items') x
    WHERE x ->> 'resource_id' = 'c7100000-0000-0000-0000-000000000001'),
  '(11) the ORIGINAL prescription appears (refill→original, prior_prescription_id — before the visit)');

-- (12) the ORDER appears.
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')) -> 'items') x
    WHERE x ->> 'resource_id' = '57000000-0000-0000-0000-000000000001'),
  '(12) the ordered test appears in the thread');

-- (13) the RESULT appears (order→result via service_request_id).
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')) -> 'items') x
    WHERE x ->> 'resource_id' = 'd7000000-0000-0000-0000-000000000001'),
  '(13) the result appears (order→result chained via diagnostic_reports.service_request_id)');

-- (14) the FOLLOW-UP appears (part_of the anchor — an "after" item).
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')) -> 'items') x
    WHERE x ->> 'resource_id' = 'e7000000-0000-0000-0000-000000000002'),
  '(14) the follow-up (part_of the anchor) appears in the thread');

-- (15) the episode header carries the named topic.
SELECT is(
  (public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')) -> 'episode' ->> 'title',
  'Hypertension management',
  '(15) the thread returns the named episode header (the "Care thread · Hypertension management" label)');

-- (16) SCOPE-SAFE: the CROSS-facility visit is DROPPED under Private (no cross-facility UNION leak).
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')) -> 'items') x
    WHERE x ->> 'resource_id' = 'e7000000-0000-0000-0000-000000000003'),
  '(16) SCOPE-SAFE: a same-episode CROSS-facility visit the caller has no access to is DROPPED (Private facility-scoping, T-04-39)');

-- (17) SCOPE-SAFE: the VAULTED visit is EXCLUDED even at the active facility.
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')) -> 'items') x
    WHERE x ->> 'resource_id' = 'e7000000-0000-0000-0000-000000000004'),
  '(17) SCOPE-SAFE: a VAULTED same-episode visit is EXCLUDED (is_provider_hidden / is_vault_blocked, D4-13)');

-- (18) SCOPE-SAFE: the patient-HIDDEN visit is EXCLUDED.
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(
    (public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')) -> 'items') x
    WHERE x ->> 'resource_id' = 'e7000000-0000-0000-0000-000000000005'),
  '(18) SCOPE-SAFE: a record_shares-HIDDEN same-episode visit is EXCLUDED (is_provider_hidden deny-wins)');

-- (19) a NON-treating / non-consented provider is refused not_authorized.
SELECT set_config('request.jwt.claims',
  '{"sub":"77000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_get_care_thread('e7000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(19) api_get_care_thread refuses a NON-treating / non-consented provider (has_patient_access gate)');

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
