-- ════════════════════════════════════════════════════════════════════════════
-- Phase-3 Vault boundary gate — AUTH-12 / DF-09 (Plan 03-10 …0055 — GREEN)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves the Vault server-enforcement boundary — the ONLY new deny-path in the
-- phase, appended IDENTICALLY to ALL 7 vaultable tables' SELECT policies via the
-- ONE shared authz.is_vault_blocked helper (fix-everywhere, ENGINEERING §2.8):
--   encounters, diagnostic_reports, observations, medication_requests,
--   allergy_intolerances, conditions, attachments.
--
-- Contract asserted:
--   • The Vault objects exist (vault_items, vault_grants, has_live_vault_grant,
--     is_vault_blocked, api_vault_unlock).
--   • FIX-EVERYWHERE: for EACH of the 7 tables, a vaulted row is DENIED (0 rows) to
--     the owner via a DIRECT client SELECT with NO live grant — a per-table
--     assertion so no table is missed (a partial rollout is a hole).
--   • Lifecycle (CONSENT-02 immediacy mirror): vaulted+no-grant → BLOCKED; after
--     api_vault_unlock the SAME rows are SELECTable; after the grant expires they
--     re-lock (0 rows again).
--   • Curation is step-up-gated: api_add_to_vault / api_remove_from_vault RAISE
--     vault_locked with no live grant.
--   • The timeline returns a MASKED 'Protected record' placeholder for a vaulted
--     row (never silently dropped, D3-07); trends/reports just exclude it (the RLS
--     deny above IS the exclusion).
--   • vault_grants has NO client write policy (a direct INSERT is denied).
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
--
-- Fixed UUID cohort (readable prefix e6…, distinct per file):
--   e6…01 vaultOwner (owns patient bf…01) — the owner whose rows get vaulted.
--   bf…01 the owner's patient row.
--   ef…01 vaulted encounter · df…01 vaulted diagnostic_report · 0f…01 vaulted observation
--   mf…01 vaulted medication_request · af…01 vaulted allergy · cf…01 vaulted condition
--   tf…01 vaulted attachment · (an extra NON-vaulted encounter ef…02 stays visible)
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(33);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures — an owner + one row PER vaultable table, all owned by the same patient.
-- A seeded code (urn:wumi:allergen 'dust-mite' + urn:wumi:clinical-fact 'blood-group'
-- exist after …0049/…0050) backs the allergy/condition composite FK.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES
  ('00000000-0000-0000-0000-000000000000','e6000000-0000-0000-0000-000000000001','authenticated','authenticated','vaultowner@test.wumi');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name)
VALUES (
  'bf000000-0000-0000-0000-000000000001',
  'e6000000-0000-0000-0000-000000000001',
  authz.issue_app_id(),
  'Vault', 'Owner'
);

-- One row per vaultable table (all owned by bf…01).
INSERT INTO public.encounters (id, patient_id, status, class_code, period_start)
VALUES
  ('ef000000-0000-0000-0000-000000000001','bf000000-0000-0000-0000-000000000001','finished','AMB', now() - interval '7 days'),
  ('ef000000-0000-0000-0000-000000000002','bf000000-0000-0000-0000-000000000001','finished','AMB', now() - interval '3 days'); -- NON-vaulted control

INSERT INTO public.diagnostic_reports (id, patient_id, status, code_system, code_code, code_display, issued_at)
VALUES ('df000000-0000-0000-0000-000000000001','bf000000-0000-0000-0000-000000000001','final','http://loinc.org','4548-4','HbA1c', now() - interval '6 days');

INSERT INTO public.observations (id, patient_id, status, code_system, code_code, code_display, value_type, value_quantity, value_unit, effective_time)
VALUES ('0f000000-0000-0000-0000-000000000001','bf000000-0000-0000-0000-000000000001','final','http://loinc.org','8480-6','Systolic blood pressure','quantity',128,'mmHg', now() - interval '5 days');

INSERT INTO public.medication_requests (id, patient_id, status, intent, medication_code_system, medication_code_code, medication_code_display, authored_on)
VALUES ('cf000000-0000-0000-0000-0000000000f1','bf000000-0000-0000-0000-000000000001','active','order','urn:wumi:formulary','METF-500','Metformin 500mg', now() - interval '4 days');

INSERT INTO public.allergy_intolerances (id, patient_id, code_system, code_code, code_display, clinical_status, verification_status, asserter, recorded_date)
VALUES ('af000000-0000-0000-0000-000000000001','bf000000-0000-0000-0000-000000000001','urn:wumi:allergen','dust-mite','House dust mite','active','unconfirmed','patient', now() - interval '4 days');

INSERT INTO public.conditions (id, patient_id, code_system, code_code, code_display, clinical_status, verification_status, asserter, recorded_date)
VALUES ('c0f00000-0000-0000-0000-0000000000c1','bf000000-0000-0000-0000-000000000001','urn:wumi:clinical-fact','blood-group','Blood group (ABO/Rh)','active','confirmed','patient', now() - interval '4 days');

INSERT INTO public.attachments (id, patient_id, diagnostic_report_id, storage_path, mime, title, uploaded_by)
VALUES ('7f000000-0000-0000-0000-000000000001','bf000000-0000-0000-0000-000000000001','df000000-0000-0000-0000-000000000001',
        'bf000000-0000-0000-0000-000000000001/df000000-0000-0000-0000-000000000001/report.pdf','application/pdf','Report', 'e6000000-0000-0000-0000-000000000001');

-- Vault ONE row per table (the 7-table deny cohort).
INSERT INTO public.vault_items (patient_id, resource_type, resource_id) VALUES
  ('bf000000-0000-0000-0000-000000000001','encounter',         'ef000000-0000-0000-0000-000000000001'),
  ('bf000000-0000-0000-0000-000000000001','diagnostic_report', 'df000000-0000-0000-0000-000000000001'),
  ('bf000000-0000-0000-0000-000000000001','observation',       '0f000000-0000-0000-0000-000000000001'),
  ('bf000000-0000-0000-0000-000000000001','medication_request','cf000000-0000-0000-0000-0000000000f1'),
  ('bf000000-0000-0000-0000-000000000001','allergy',           'af000000-0000-0000-0000-000000000001'),
  ('bf000000-0000-0000-0000-000000000001','condition',         'c0f00000-0000-0000-0000-0000000000c1'),
  ('bf000000-0000-0000-0000-000000000001','attachment',        '7f000000-0000-0000-0000-000000000001');

-- DF-49: the unlock now REQUIRES a server-verified PIN, so seed the owner's Vault
-- PIN ('420024') — the lifecycle unlock at (19) submits it. bcrypt, the same shape
-- api_set_vault_pin uses.
INSERT INTO public.vault_pin (user_id, pin_hash, attempt_count, locked_until)
VALUES ('e6000000-0000-0000-0000-000000000001', extensions.crypt('420024', extensions.gen_salt('bf')), 0, NULL);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) The Vault objects exist (Plan 03-10 …0055 contract).
-- ══════════════════════════════════════════════════════════════════════════════
SELECT has_table('public','vault_items',  '(1) DF-09 public.vault_items table exists (what is vaulted)');
SELECT has_table('public','vault_grants', '(2) DF-09 public.vault_grants table exists (short-lived unlock grant)');
SELECT has_function('authz','has_live_vault_grant', ARRAY['uuid'],
  '(3) DF-09 authz.has_live_vault_grant(uuid) exists (unexpired-grant resolver)');
SELECT has_function('authz','is_vault_blocked', ARRAY['text','uuid','uuid'],
  '(4) DF-09 authz.is_vault_blocked(text, uuid, uuid) exists (the shared 7-table deny helper)');
SELECT has_function('public','api_vault_unlock', ARRAY['text','text'],
  '(5) AUTH-12/DF-49 public.api_vault_unlock(p_pin, p_method) exists (PIN-verified grant + step-up event)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) FIX-EVERYWHERE — a vaulted row is DENIED (0 rows) via a DIRECT client SELECT
--     on EACH of the 7 tables, with NO live grant (as the OWNER). One assertion per
--     table so no table is missed (a partial rollout is a hole, ENGINEERING §2.8).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e6000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters WHERE id='ef000000-0000-0000-0000-000000000001'$$,
  ARRAY[0], '(6) fix-everywhere: a vaulted ENCOUNTER is denied (0 rows) with no grant');
SELECT results_eq(
  $$SELECT count(*)::int FROM public.diagnostic_reports WHERE id='df000000-0000-0000-0000-000000000001'$$,
  ARRAY[0], '(7) fix-everywhere: a vaulted DIAGNOSTIC_REPORT is denied (0 rows) with no grant');
SELECT results_eq(
  $$SELECT count(*)::int FROM public.observations WHERE id='0f000000-0000-0000-0000-000000000001'$$,
  ARRAY[0], '(8) fix-everywhere: a vaulted OBSERVATION is denied (0 rows) with no grant');
SELECT results_eq(
  $$SELECT count(*)::int FROM public.medication_requests WHERE id='cf000000-0000-0000-0000-0000000000f1'$$,
  ARRAY[0], '(9) fix-everywhere: a vaulted MEDICATION_REQUEST is denied (0 rows) with no grant');
SELECT results_eq(
  $$SELECT count(*)::int FROM public.allergy_intolerances WHERE id='af000000-0000-0000-0000-000000000001'$$,
  ARRAY[0], '(10) fix-everywhere: a vaulted ALLERGY is denied (0 rows) with no grant');
SELECT results_eq(
  $$SELECT count(*)::int FROM public.conditions WHERE id='c0f00000-0000-0000-0000-0000000000c1'$$,
  ARRAY[0], '(11) fix-everywhere: a vaulted CONDITION is denied (0 rows) with no grant');
SELECT results_eq(
  $$SELECT count(*)::int FROM public.attachments WHERE id='7f000000-0000-0000-0000-000000000001'$$,
  ARRAY[0], '(12) fix-everywhere: a vaulted ATTACHMENT is denied (0 rows) with no grant');

-- A NON-vaulted row of the same owner is STILL visible (the deny is scoped to vaulted rows only).
SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters WHERE id='ef000000-0000-0000-0000-000000000002'$$,
  ARRAY[1], '(13) a NON-vaulted encounter of the same owner stays visible (deny is vault-scoped)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) The timeline returns a MASKED placeholder for a vaulted row (D3-07) — the
--     vaulted encounter appears with title='Protected record' + is_vaulted=true,
--     never silently dropped.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT results_eq(
  $$SELECT count(*)::int FROM jsonb_array_elements(public.api_get_my_timeline()) t
      WHERE (t->>'is_vaulted')::boolean = true$$,
  ARRAY[4],
  '(14) D3-07 the timeline masks the 4 vaulted TIMELINE rows (enc+report+rx+obs) as placeholders, not dropped');
SELECT results_eq(
  $$SELECT (t->>'title') FROM jsonb_array_elements(public.api_get_my_timeline()) t
      WHERE t->>'resource_id' = 'ef000000-0000-0000-0000-000000000001'$$,
  ARRAY['Protected record'],
  '(15) D3-07 the masked vaulted encounter carries title=''Protected record'' (content stripped)');
SELECT ok(
  (SELECT (t->>'occurred_at') IS NOT NULL FROM jsonb_array_elements(public.api_get_my_timeline()) t
     WHERE t->>'resource_id' = 'ef000000-0000-0000-0000-000000000001'),
  '(16) D3-07 the masked placeholder keeps its occurred_at (so it still sorts in place)');

-- DF-64 (…0073): the timeline also projects a TRUE membership flag `is_vault_member`,
-- ORTHOGONAL to the `is_vaulted` masking flag. While LOCKED, the masked placeholder
-- for a vaulted row is a member; a non-vaulted row is not.
SELECT ok(
  (SELECT (t->>'is_vault_member')::boolean
     FROM jsonb_array_elements(public.api_get_my_timeline()) t
     WHERE t->>'resource_id' = 'ef000000-0000-0000-0000-000000000001'),
  '(16a) DF-64: while LOCKED the masked vaulted encounter is is_vault_member=true (a member, though masked)');
SELECT ok(
  (SELECT NOT (t->>'is_vault_member')::boolean
     FROM jsonb_array_elements(public.api_get_my_timeline()) t
     WHERE t->>'resource_id' = 'ef000000-0000-0000-0000-000000000002'),
  '(16b) DF-64: a NON-vaulted encounter is is_vault_member=false (offers Add, not Remove)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) Curation is step-up-gated — api_add_to_vault / api_remove_from_vault RAISE
--     vault_locked with NO live grant (D3-11 — every add/remove is step-up-gated).
-- ══════════════════════════════════════════════════════════════════════════════
SELECT throws_ok(
  $$SELECT public.api_add_to_vault('encounter','ef000000-0000-0000-0000-000000000002')$$,
  'P0001', 'vault_locked',
  '(17) D3-11 api_add_to_vault is DENIED (vault_locked) with no live grant');
SELECT throws_ok(
  $$SELECT public.api_remove_from_vault('encounter','ef000000-0000-0000-0000-000000000001')$$,
  'P0001', 'vault_locked',
  '(18) D3-11 api_remove_from_vault is DENIED (vault_locked) with no live grant');

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) Lifecycle: unlock → the vaulted rows appear; a grant is live.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT lives_ok(
  $$SELECT public.api_vault_unlock('420024','pin')$$,
  '(19) AUTH-12/DF-49 the owner can api_vault_unlock with the CORRECT pin — mints a short live grant');
-- has_live_vault_grant lives in schema authz (no USAGE for `authenticated`), so this direct-helper
-- assertion runs as the superuser (RESET ROLE); the authenticated role is re-established right after
-- for the client-observable SELECT checks (21/22). Mirrors owner_decrypt_test's authz-assertion split.
RESET ROLE;
SELECT ok(
  authz.has_live_vault_grant('bf000000-0000-0000-0000-000000000001'),
  '(20) AUTH-12 after unlock has_live_vault_grant() is true');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e6000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
-- The SAME vaulted rows are now SELECTable (proven on 2 representative tables).
SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters WHERE id='ef000000-0000-0000-0000-000000000001'$$,
  ARRAY[1], '(21) after unlock the vaulted ENCOUNTER is SELECTable (the grant lifts the deny)');
SELECT results_eq(
  $$SELECT count(*)::int FROM public.attachments WHERE id='7f000000-0000-0000-0000-000000000001'$$,
  ARRAY[1], '(22) after unlock the vaulted ATTACHMENT is SELECTable (same shared helper, all 7 tables)');

-- DF-64 (…0073) — the exact regression: after unlock the vaulted encounter resolves via
-- the NORMAL branch with is_vaulted=false (masking OFF), but it is STILL a Vault member,
-- so is_vault_member stays true → the detail sheet must offer Remove, never Add.
SELECT ok(
  (SELECT (t->>'is_vaulted')::boolean = false AND (t->>'is_vault_member')::boolean = true
     FROM jsonb_array_elements(public.api_get_my_timeline()) t
     WHERE t->>'resource_id' = 'ef000000-0000-0000-0000-000000000001'),
  '(22a) DF-64: after unlock the vaulted encounter un-masks (is_vaulted=false) but STAYS is_vault_member=true');

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) Re-lock on expiry — expire the grant (set expires_at in the past); the row
--     is denied again. And vault_grants has NO client write path.
-- ══════════════════════════════════════════════════════════════════════════════
-- Expire every grant for this patient (as the superuser — the app never UPDATEs grants).
RESET ROLE;
UPDATE public.vault_grants SET expires_at = now() - interval '1 minute'
  WHERE patient_id = 'bf000000-0000-0000-0000-000000000001';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e6000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters WHERE id='ef000000-0000-0000-0000-000000000001'$$,
  ARRAY[0], '(23) re-lock: once the grant is expired the vaulted ENCOUNTER is denied again (0 rows)');

-- vault_grants has NO client write policy → a direct INSERT is denied (RLS WITH CHECK, 0 policies).
SELECT throws_ok(
  $$INSERT INTO public.vault_grants (patient_id, expires_at)
      VALUES ('bf000000-0000-0000-0000-000000000001', now() + interval '1 hour')$$,
  '42501',
  NULL,
  '(24) tamper-proof: a client cannot INSERT a vault_grant directly (no write policy — grants only via api_vault_unlock)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (g) Re-lock ON DEMAND (…0074, founder Option 1) — the owner re-unlocks, then
--     api_vault_lock() revokes the live grant so the vaulted rows re-deny at once.
--     Role is currently `authenticated` (the owner) from the block above.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT has_function('public', 'api_vault_lock', ARRAY[]::text[],
  '(25) …0074 public.api_vault_lock() exists (explicit on-demand re-lock)');
SELECT lives_ok(
  $$SELECT public.api_vault_unlock('420024','pin')$$,
  '(26) the owner re-unlocks — mints a fresh live grant to revoke');
SELECT lives_ok(
  $$SELECT public.api_vault_lock()$$,
  '(27) the owner api_vault_locks — revokes their live grant on demand');
-- has_live_vault_grant lives in schema authz (no USAGE for authenticated) → check as superuser.
RESET ROLE;
SELECT ok(
  NOT authz.has_live_vault_grant('bf000000-0000-0000-0000-000000000001'),
  '(28) after api_vault_lock the grant is gone — has_live_vault_grant() is false');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e6000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters WHERE id='ef000000-0000-0000-0000-000000000001'$$,
  ARRAY[0], '(29) after api_vault_lock the vaulted ENCOUNTER re-denies (0 rows) — re-lock on demand');
SELECT lives_ok(
  $$SELECT public.api_vault_lock()$$,
  '(30) api_vault_lock is idempotent — a harmless no-op when nothing is live');

SELECT * FROM finish();

ROLLBACK;
