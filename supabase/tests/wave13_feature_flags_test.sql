-- 20261207000267 wave-13 T8: feature-flag operator RPCs (WP-3) and the coarse-role sync on
-- api_change_membership_role (WP-2). Every person, facility and flag below is SYNTHETIC.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(34);

-- ── Fixtures ────────────────────────────────────────────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','c2670000-0000-0000-0000-0000000000a1','authenticated','authenticated','ff267-sa@example.invalid'),
  ('00000000-0000-0000-0000-000000000000','c2670000-0000-0000-0000-0000000000a2','authenticated','authenticated','ff267-fsa@example.invalid'),
  ('00000000-0000-0000-0000-000000000000','c2670000-0000-0000-0000-0000000000c1','authenticated','authenticated','ff267-admin@example.invalid'),
  ('00000000-0000-0000-0000-000000000000','c2670000-0000-0000-0000-0000000000d1','authenticated','authenticated','ff267-nurse@example.invalid'),
  ('00000000-0000-0000-0000-000000000000','c2670000-0000-0000-0000-0000000000d2','authenticated','authenticated','ff267-mixed@example.invalid');
UPDATE authz.user_coarse_roles SET status = 'active' WHERE user_id::text LIKE 'c2670000-%';
UPDATE authz.user_coarse_roles SET role = 'nurse' WHERE user_id IN
  ('c2670000-0000-0000-0000-0000000000d1', 'c2670000-0000-0000-0000-0000000000d2');

INSERT INTO public.organizations (id, name, legal_registration_no, country_code, verification_status) VALUES
  ('c2670000-0000-0000-0000-00000000000a', 'Synthetic Group 267', 'synthetic-267', 'PK', 'verified');
INSERT INTO public.facilities (id, name, type, organization_id) VALUES
  ('c2670000-0000-0000-0000-0000000000f1', 'Synthetic clinic 267', 'clinic', 'c2670000-0000-0000-0000-00000000000a'),
  ('c2670000-0000-0000-0000-0000000000f2', 'Synthetic second clinic 267', 'clinic', 'c2670000-0000-0000-0000-00000000000a');
INSERT INTO public.facility_memberships (id, user_id, facility_id, role) VALUES
  ('c2670000-0000-0000-0000-0000000000e1', 'c2670000-0000-0000-0000-0000000000a1', NULL, 'super_admin'),
  ('c2670000-0000-0000-0000-0000000000e2', 'c2670000-0000-0000-0000-0000000000a2', 'c2670000-0000-0000-0000-0000000000f1', 'super_admin'),
  ('c2670000-0000-0000-0000-0000000000e3', 'c2670000-0000-0000-0000-0000000000c1', 'c2670000-0000-0000-0000-0000000000f1', 'clinic_admin'),
  ('c2670000-0000-0000-0000-0000000000e4', 'c2670000-0000-0000-0000-0000000000d1', 'c2670000-0000-0000-0000-0000000000f1', 'nurse'),
  ('c2670000-0000-0000-0000-0000000000e5', 'c2670000-0000-0000-0000-0000000000d2', 'c2670000-0000-0000-0000-0000000000f1', 'nurse'),
  ('c2670000-0000-0000-0000-0000000000e6', 'c2670000-0000-0000-0000-0000000000d2', 'c2670000-0000-0000-0000-0000000000f2', 'nurse');

-- Flags are seeded by the owning tracks' migrations; this suite seeds its own synthetic key.
INSERT INTO authz.feature_flags (key, description) VALUES ('synthetic_flag_267', 'Synthetic flag for the T8 suite')
  ON CONFLICT (key) DO NOTHING;

-- ── 1-6: client boundaries ──────────────────────────────────────────────────────────────
SELECT ok(NOT has_table_privilege('authenticated', 'authz.feature_flags', 'SELECT'), 'clients cannot read flags directly');
SELECT ok(NOT has_table_privilege('authenticated', 'authz.feature_flag_changes', 'INSERT'), 'clients cannot write the change ledger');
SELECT ok(NOT has_function_privilege('anon', 'public.api_list_feature_flags()', 'EXECUTE'), 'anonymous callers cannot list flags');
SELECT ok(NOT has_function_privilege('anon', 'public.api_set_feature_flag(text,boolean,text,uuid)', 'EXECUTE'), 'anonymous callers cannot set flags');
SELECT ok((SELECT relforcerowsecurity FROM pg_class WHERE oid = 'authz.feature_flag_changes'::regclass), 'the change ledger forces RLS');
SELECT ok(EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'feature_flag_changes_audit'), 'the change ledger is audited');

-- ── 7-12: who may operate ───────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2670000-0000-0000-0000-0000000000c1","role":"authenticated","aal":"aal2"}', true);
SELECT throws_ok($$SELECT public.api_list_feature_flags()$$, 'P0001', 'not_authorized', 'a clinic admin cannot list flags');
SELECT throws_ok($$SELECT public.api_set_feature_flag('synthetic_flag_267', true, 'turning on for a pilot', gen_random_uuid())$$,
  'P0001', 'not_authorized', 'a clinic admin cannot set a flag');
SELECT set_config('request.jwt.claims', '{"sub":"c2670000-0000-0000-0000-0000000000a2","role":"authenticated","aal":"aal2"}', true);
SELECT throws_ok($$SELECT public.api_list_feature_flags()$$, 'P0001', 'not_authorized', 'a facility-scoped super admin is not a platform operator');
SELECT set_config('request.jwt.claims', '{"sub":"c2670000-0000-0000-0000-0000000000a1","role":"authenticated","aal":"aal1"}', true);
SELECT throws_ok($$SELECT public.api_list_feature_flags()$$, 'P0001', 'aal2_required', 'a platform super admin at aal1 cannot list');
SELECT throws_ok($$SELECT public.api_set_feature_flag('synthetic_flag_267', true, 'turning on for a pilot', gen_random_uuid())$$,
  'P0001', 'aal2_required', 'a platform super admin at aal1 cannot set');
SELECT set_config('request.jwt.claims', '{"sub":"c2670000-0000-0000-0000-0000000000a1","role":"authenticated","aal":"aal2"}', true);
SELECT ok(public.api_list_feature_flags() -> 'items' @> '[{"key":"synthetic_flag_267","enabled":false}]', 'the operator lists every flag with its state');

-- ── 13-18: refusals ─────────────────────────────────────────────────────────────────────
SELECT throws_ok($$SELECT public.api_set_feature_flag('synthetic_flag_267', true, NULL, gen_random_uuid())$$,
  'P0001', 'reason_required', 'a missing reason is refused');
SELECT throws_ok($$SELECT public.api_set_feature_flag('synthetic_flag_267', true, '   ok ', gen_random_uuid())$$,
  'P0001', 'reason_required', 'a reason under 5 characters is refused');
SELECT throws_ok($$SELECT public.api_set_feature_flag('no_such_flag_267', true, 'turning on for a pilot', gen_random_uuid())$$,
  'P0001', 'unknown_flag', 'an unknown key is refused');
RESET ROLE;
SELECT ok(NOT EXISTS (SELECT 1 FROM authz.feature_flags WHERE key = 'no_such_flag_267'), 'an unknown key is never created');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_set_feature_flag('synthetic_flag_267', true, 'turning on for a pilot', NULL)$$,
  'P0001', 'invalid_argument', 'a missing request id is refused');
SELECT throws_ok($$SELECT public.api_set_feature_flag('synthetic_flag_267', NULL, 'turning on for a pilot', gen_random_uuid())$$,
  'P0001', 'invalid_argument', 'a missing state is refused');

-- ── 19-25: a change, its audit trail, idempotency ───────────────────────────────────────
SELECT is(public.api_set_feature_flag('synthetic_flag_267', true, 'Pilot clinic go-live approved', 'c2670000-0000-0000-0000-00000000aaa1'),
  '{"key":"synthetic_flag_267","enabled":true}'::jsonb, 'the operator turns the flag on');
RESET ROLE;
SELECT ok(authz.feature_enabled('synthetic_flag_267'), 'authz.feature_enabled reflects the change');
SELECT is((SELECT updated_by FROM authz.feature_flags WHERE key = 'synthetic_flag_267'),
  'c2670000-0000-0000-0000-0000000000a1'::uuid, 'the flag records who changed it');
SELECT ok(EXISTS (SELECT 1 FROM authz.audit_log WHERE table_name = 'feature_flag_changes' AND action = 'INSERT'
  AND actor_uid = 'c2670000-0000-0000-0000-0000000000a1' AND new_data ->> 'reason' = 'Pilot clinic go-live approved'),
  'the audit log holds the change with its reason');
SET LOCAL ROLE authenticated;
SELECT is(public.api_set_feature_flag('synthetic_flag_267', true, 'Pilot clinic go-live approved', 'c2670000-0000-0000-0000-00000000aaa1'),
  '{"key":"synthetic_flag_267","enabled":true}'::jsonb, 'a replayed request returns the first result');
SELECT throws_ok($$SELECT public.api_set_feature_flag('synthetic_flag_267', false, 'Pilot clinic go-live approved', 'c2670000-0000-0000-0000-00000000aaa1')$$,
  'P0001', 'idempotency_conflict', 'a request id reused for a different change is refused');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM authz.feature_flag_changes WHERE flag_key = 'synthetic_flag_267'), 1, 'the replay wrote nothing');
SELECT throws_ok($$DELETE FROM authz.feature_flag_changes WHERE flag_key = 'synthetic_flag_267'$$,
  'P0001', 'append_only', 'the change ledger cannot be rewritten');

-- ── 27-31: WP-2 coarse role follows a single-role membership change ─────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2670000-0000-0000-0000-0000000000c1","role":"authenticated","aal":"aal2"}', true);
SELECT is(public.api_change_membership_role('c2670000-0000-0000-0000-0000000000e4', 'doctor') ->> 'role', 'doctor',
  'a clinic admin changes a nurse to doctor');
SELECT lives_ok($$SELECT public.api_change_membership_role('c2670000-0000-0000-0000-0000000000e5', 'doctor')$$,
  'a clinic admin changes a two-facility nurse to doctor at one facility');
RESET ROLE;
SELECT is((SELECT role FROM authz.user_coarse_roles WHERE user_id = 'c2670000-0000-0000-0000-0000000000d1'), 'doctor',
  'a single-membership person''s coarse role follows');
SELECT is((SELECT role FROM authz.user_coarse_roles WHERE user_id = 'c2670000-0000-0000-0000-0000000000d2'), 'nurse',
  'a person still nursing at another facility keeps the coarse role');
SELECT ok((SELECT perm_version > 1 FROM authz.user_coarse_roles WHERE user_id = 'c2670000-0000-0000-0000-0000000000d2'),
  'perm_version moves either way');

-- ── 32-34: the offboarding order the staff page uses (revoke sessions, then end) ────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2670000-0000-0000-0000-0000000000c1","role":"authenticated","aal":"aal2"}', true);
SELECT lives_ok($$SELECT public.api_revoke_user_sessions('c2670000-0000-0000-0000-0000000000d1')$$,
  'a clinic admin revokes a current staff member''s sessions');
SELECT lives_ok($$SELECT public.api_end_membership('c2670000-0000-0000-0000-0000000000e4')$$,
  'then ends their membership');
SELECT throws_ok($$SELECT public.api_revoke_user_sessions('c2670000-0000-0000-0000-0000000000d1')$$,
  'P0001', 'not_authorized', 'after the end, revoke is refused, which is why the page revokes first');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
