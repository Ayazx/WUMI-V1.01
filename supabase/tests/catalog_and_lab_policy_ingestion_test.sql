-- 20261206000257 verified catalog ingestion and lab policy onboarding suite.
-- Every person, facility, registration, regulator label, URL, analyzer, interval and limit
-- below is SYNTHETIC test data chosen only to exercise the rules. None of it is a real
-- DRAP/FDA registration and none of it is clinical guidance.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(57);

-- ── Fixtures ────────────────────────────────────────────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-000000000000','c2570000-0000-0000-0000-0000000000a1','authenticated','authenticated','cat257-sa@example.invalid', NULL),
  ('00000000-0000-0000-0000-000000000000','c2570000-0000-0000-0000-0000000000a2','authenticated','authenticated','cat257-fsa@example.invalid', NULL),
  ('00000000-0000-0000-0000-000000000000','c2570000-0000-0000-0000-0000000000d1','authenticated','authenticated','cat257-doc@example.invalid', NULL),
  ('00000000-0000-0000-0000-000000000000','c2570000-0000-0000-0000-0000000000c1','authenticated','authenticated','cat257-pat@example.invalid', NULL),
  ('00000000-0000-0000-0000-000000000000','c2570000-0000-0000-0000-0000000000b1','authenticated','authenticated','lab257-dir1@example.invalid',
     extensions.crypt('LabDirOne9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','c2570000-0000-0000-0000-0000000000b2','authenticated','authenticated','lab257-dir2@example.invalid',
     extensions.crypt('LabDirTwo9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','c2570000-0000-0000-0000-0000000000b3','authenticated','authenticated','lab257-tech@example.invalid', NULL),
  ('00000000-0000-0000-0000-000000000000','c2570000-0000-0000-0000-0000000000b9','authenticated','authenticated','lab257-other@example.invalid', NULL);
UPDATE authz.user_coarse_roles SET status = 'active' WHERE user_id::text LIKE 'c2570000-%';

INSERT INTO public.organizations (id, name, legal_registration_no, country_code, verification_status) VALUES
  ('c2570000-0000-0000-0000-00000000000a', 'Synthetic Catalog Group 257', 'synthetic-257', 'PK', 'verified');
INSERT INTO public.facilities (id, name, type, organization_id) VALUES
  ('c2570000-0000-0000-0000-0000000000f1', 'Synthetic clinic 257', 'clinic', 'c2570000-0000-0000-0000-00000000000a'),
  ('c2570000-0000-0000-0000-0000000000f2', 'Synthetic performing lab 257', 'lab', 'c2570000-0000-0000-0000-00000000000a'),
  ('c2570000-0000-0000-0000-0000000000f3', 'Synthetic other lab 257', 'lab', 'c2570000-0000-0000-0000-00000000000a');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('c2570000-0000-0000-0000-0000000000a1', NULL, 'super_admin'),
  ('c2570000-0000-0000-0000-0000000000a2', 'c2570000-0000-0000-0000-0000000000f1', 'super_admin'),
  ('c2570000-0000-0000-0000-0000000000d1', 'c2570000-0000-0000-0000-0000000000f1', 'doctor'),
  ('c2570000-0000-0000-0000-0000000000b1', 'c2570000-0000-0000-0000-0000000000f2', 'lab_admin'),
  ('c2570000-0000-0000-0000-0000000000b2', 'c2570000-0000-0000-0000-0000000000f2', 'lab_admin'),
  ('c2570000-0000-0000-0000-0000000000b3', 'c2570000-0000-0000-0000-0000000000f2', 'lab_technician'),
  ('c2570000-0000-0000-0000-0000000000b9', 'c2570000-0000-0000-0000-0000000000f3', 'lab_admin');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date, managing_organization, record_sharing_posture) VALUES
  ('c2570000-0000-0000-0000-0000000000e9', 'c2570000-0000-0000-0000-0000000000c1', authz.issue_app_id(), 'Synthetic', 'Catalog Patient',
   'other', '1990-04-01', 'c2570000-0000-0000-0000-0000000000f1', 'private');
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('c2570000-0000-0000-0000-0000000000e1', 'c2570000-0000-0000-0000-0000000000e9', 'c2570000-0000-0000-0000-0000000000f1',
   'in-progress', 'AMB', now(), 'c2570000-0000-0000-0000-0000000000d1');
INSERT INTO public.consents (patient_id, grantee_type, grantee_facility_id, scope, status, granted_by) VALUES
  ('c2570000-0000-0000-0000-0000000000e9', 'facility', 'c2570000-0000-0000-0000-0000000000f1', 'whole', 'active',
   'c2570000-0000-0000-0000-0000000000c1');
-- A formulary code that exists but maps to no ingredient: must never become prescribable.
INSERT INTO public.codes (system, code, display) VALUES ('urn:wumi:formulary', 'SYN257-NOINGR', 'Synthetic unmapped product');
-- Hermetic: whatever PK release this database holds is out of scope for this transaction.
UPDATE authz.medication_catalog_releases SET withdrawn_at = now() WHERE country_code = 'PK' AND withdrawn_at IS NULL;

CREATE TEMP TABLE t257 (n text PRIMARY KEY, snap jsonb NOT NULL) ON COMMIT DROP;
GRANT SELECT ON t257 TO authenticated;
INSERT INTO t257 (n, snap)
SELECT v.n, jsonb_build_object('format', 'wumi.medication_catalog_snapshot.v1', 'synthetic', true,
  'country_code', v.country, 'authority', v.authority, 'source_url', 'https://registry.example.invalid/synthetic-257',
  'source_version', v.version, 'valid_until', v.valid_until, 'products', v.products)
FROM (VALUES
  ('v1', 'PK', 'DRAP', 'SYNTHETIC-257-v1', now() + interval '30 days', jsonb_build_array(
    jsonb_build_object('registration_id', 'SYN257-IR', 'generic_name', 'Paracetamol', 'manufacturer', 'Synthetic maker',
      'strength', '500 mg', 'dosage_form', 'tablet', 'route', 'oral', 'release_characteristic', 'immediate release', 'formulary_code', 'PARA-500'),
    jsonb_build_object('registration_id', 'SYN257-ER', 'generic_name', 'Paracetamol', 'brand_name', 'Synthetic Brand ER',
      'manufacturer', 'Synthetic maker', 'strength', '500 mg', 'dosage_form', 'tablet', 'route', 'oral',
      'release_characteristic', 'extended release', 'formulary_code', 'PARA-500'),
    jsonb_build_object('registration_id', 'SYN257-MET', 'generic_name', 'Metformin', 'manufacturer', 'Synthetic maker',
      'strength', '500 mg', 'dosage_form', 'tablet', 'route', 'oral', 'formulary_code', 'METF-500'))),
  ('v1x', 'PK', 'DRAP', 'SYNTHETIC-257-never-dry-run', now() + interval '30 days', jsonb_build_array(
    jsonb_build_object('registration_id', 'SYN257-IR', 'generic_name', 'Paracetamol', 'manufacturer', 'Synthetic maker',
      'strength', '500 mg', 'dosage_form', 'tablet', 'route', 'oral', 'formulary_code', 'PARA-500'))),
  ('v2', 'PK', 'DRAP', 'SYNTHETIC-257-v2', now() + interval '60 days', jsonb_build_array(
    jsonb_build_object('registration_id', 'SYN257-V2-IR', 'generic_name', 'Paracetamol', 'manufacturer', 'Synthetic maker',
      'strength', '650 mg', 'dosage_form', 'tablet', 'route', 'oral', 'release_characteristic', 'immediate release', 'formulary_code', 'PARA-650'),
    jsonb_build_object('registration_id', 'SYN257-V2-MET', 'generic_name', 'Metformin', 'manufacturer', 'Synthetic maker',
      'strength', '500 mg', 'dosage_form', 'tablet', 'route', 'oral', 'formulary_code', 'METF-500'))),
  ('bad', 'PK', 'DRAP', 'SYNTHETIC-257-bad', now() + interval '30 days', jsonb_build_array(
    jsonb_build_object('registration_id', 'SYN257-OK', 'generic_name', 'Paracetamol', 'manufacturer', 'Synthetic maker',
      'strength', '500 mg', 'dosage_form', 'tablet', 'route', 'oral', 'formulary_code', 'PARA-500'),
    jsonb_build_object('registration_id', 'SYN257-UNMAPPED', 'generic_name', 'Synthetic', 'manufacturer', 'Synthetic maker',
      'strength', '1 mg', 'dosage_form', 'tablet', 'route', 'oral', 'formulary_code', 'NOT-A-FORMULARY-CODE'),
    jsonb_build_object('registration_id', 'SYN257-NOINGR', 'generic_name', 'Synthetic', 'manufacturer', 'Synthetic maker',
      'strength', '1 mg', 'dosage_form', 'tablet', 'route', 'oral', 'formulary_code', 'SYN257-NOINGR'),
    jsonb_build_object('registration_id', 'syn257-ok', 'generic_name', 'Paracetamol', 'manufacturer', 'Synthetic maker',
      'strength', '500 mg', 'dosage_form', 'tablet', 'route', 'oral', 'formulary_code', 'PARA-500'),
    jsonb_build_object('registration_id', 'SYN257-NOMAKER', 'generic_name', 'Paracetamol',
      'strength', '500 mg', 'dosage_form', 'tablet', 'route', 'oral', 'formulary_code', 'PARA-500'))),
  ('fda', 'PK', 'FDA', 'SYNTHETIC-257-fda', now() + interval '30 days', jsonb_build_array(
    jsonb_build_object('registration_id', 'SYN257-IR', 'generic_name', 'Paracetamol', 'manufacturer', 'Synthetic maker',
      'strength', '500 mg', 'dosage_form', 'tablet', 'route', 'oral', 'formulary_code', 'PARA-500'))),
  ('expired', 'PK', 'DRAP', 'SYNTHETIC-257-expired', now() - interval '1 day', jsonb_build_array(
    jsonb_build_object('registration_id', 'SYN257-IR', 'generic_name', 'Paracetamol', 'manufacturer', 'Synthetic maker',
      'strength', '500 mg', 'dosage_form', 'tablet', 'route', 'oral', 'formulary_code', 'PARA-500')))
) v(n, country, authority, version, valid_until, products);

-- Calls the RPC with a snapshot fixture and its digest, as whoever the session is.
CREATE FUNCTION pg_temp.pub(p_name text, p_country text, p_dry boolean) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_publish_medication_catalog_release(p_country, t.snap, encode(sha256(convert_to(t.snap::text, 'UTF8')), 'hex'), p_dry)
  FROM t257 t WHERE t.n = p_name $$;
CREATE FUNCTION pg_temp.err(p_result jsonb, p_row int, p_code text) RETURNS boolean LANGUAGE sql AS $$
  SELECT EXISTS (SELECT 1 FROM jsonb_array_elements(p_result -> 'errors') e WHERE (e ->> 'row')::int = p_row AND e ->> 'code' = p_code) $$;

-- ── 1-5: client boundaries ──────────────────────────────────────────────────────────────
SELECT ok(NOT has_table_privilege('authenticated', 'authz.medication_catalog_import_runs', 'SELECT'), 'clients cannot read import runs directly');
SELECT ok(NOT has_table_privilege('authenticated', 'authz.lab_policy_import_batches', 'INSERT'), 'clients cannot write lab import batches directly');
SELECT ok(NOT has_function_privilege('anon', 'public.api_publish_medication_catalog_release(text,jsonb,text,boolean)', 'EXECUTE'), 'anonymous callers cannot publish a catalog');
SELECT ok(NOT has_function_privilege('anon', 'public.api_bulk_upsert_lab_analyzer_policies(uuid,jsonb,uuid)', 'EXECUTE'), 'anonymous callers cannot onboard lab policies');
SELECT ok(NOT has_function_privilege('authenticated', 'authz.validate_medication_catalog_snapshot(text,jsonb)', 'EXECUTE'), 'the validator is internal only');

-- ── 6-11: fail-closed baseline and authority ────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000d1","role":"authenticated","aal":"aal2"}', true);
SELECT is(public.api_search_market_medications('c2570000-0000-0000-0000-0000000000e1', 'paracetamol') ->> 'status', 'unavailable',
  'with no installed snapshot prescribing fails closed');
SELECT throws_ok($$SELECT pg_temp.pub('v1', 'PK', true)$$, 'P0001', 'not_authorized', 'a clinician cannot dry-run a catalog');
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000a2","role":"authenticated","aal":"aal2"}', true);
SELECT throws_ok($$SELECT pg_temp.pub('v1', 'PK', true)$$, 'P0001', 'not_authorized', 'a facility-scoped super admin is not a platform operator');
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000a1","role":"authenticated","aal":"aal1"}', true);
SELECT throws_ok($$SELECT pg_temp.pub('v1', 'PK', true)$$, 'P0001', 'mfa_required', 'a platform super admin without MFA (aal1) is refused');
SELECT throws_ok($$SELECT public.api_list_medication_catalog_imports()$$, 'P0001', 'mfa_required', 'the import console needs aal2 too');
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000d1","role":"authenticated","aal":"aal2"}', true);
SELECT throws_ok($$SELECT public.api_withdraw_medication_catalog_release(gen_random_uuid(), 'Synthetic reason for the test')$$,
  'P0001', 'not_authorized', 'a clinician cannot pull the kill-switch');

-- ── 12-23: dry-run validation ───────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000a1","role":"authenticated","aal":"aal2"}', true);
SELECT set_config('t.dry', pg_temp.pub('v1', 'PK', true)::text, true);
SELECT is(current_setting('t.dry')::jsonb ->> 'ok', 'true', 'a clean snapshot passes the dry run');
SELECT is((current_setting('t.dry')::jsonb ->> 'valid_row_count')::int, 3, 'the dry run counts every valid product row');
SELECT set_config('t.bad', pg_temp.pub('bad', 'PK', true)::text, true);
SELECT ok(pg_temp.err(current_setting('t.bad')::jsonb, 2, 'unmapped_formulary_code'), 'an unmapped formulary code is reported on its row');
SELECT ok(pg_temp.err(current_setting('t.bad')::jsonb, 3, 'unresolved_ingredients'), 'a code with no normalized ingredients is reported');
SELECT ok(pg_temp.err(current_setting('t.bad')::jsonb, 4, 'duplicate_registration_id'), 'a duplicate registration id is reported');
SELECT ok(pg_temp.err(current_setting('t.bad')::jsonb, 5, 'required'), 'a row missing its manufacturer is reported');
SELECT is((current_setting('t.bad')::jsonb ->> 'error_count')::int, 4, 'only the four bad rows are flagged');
SELECT ok(pg_temp.err(pg_temp.pub('v1', 'US', true), 0, 'country_mismatch'), 'a snapshot for another country is refused');
SELECT ok(pg_temp.err(pg_temp.pub('fda', 'PK', true), 0, 'authority_mismatch'), 'a PK snapshot must come from DRAP');
SELECT ok(pg_temp.err(pg_temp.pub('expired', 'PK', true), 0, 'snapshot_expired'), 'an expired snapshot is refused');
SELECT throws_ok($$SELECT public.api_publish_medication_catalog_release('PK', '{}'::jsonb, 'not-a-digest', true)$$,
  'P0001', 'invalid_argument', 'a malformed SHA-256 digest is refused');
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000d1","role":"authenticated","aal":"aal2"}', true);
SELECT is(public.api_search_market_medications('c2570000-0000-0000-0000-0000000000e1', 'paracetamol') ->> 'status', 'unavailable',
  'a dry run installs nothing');

-- ── 24-33: publish ──────────────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000a1","role":"authenticated","aal":"aal2"}', true);
SELECT throws_ok($$SELECT pg_temp.pub('bad', 'PK', false)$$, 'P0001', 'snapshot_invalid', 'a snapshot with row errors cannot be published');
SELECT throws_ok($$SELECT pg_temp.pub('v1', 'PK', false)$$, 'P0001', 'synthetic_snapshot_refused',
  'a synthetic fixture can never become a live catalog');
SELECT set_config('wumi.catalog_fixture_mode', 'on', true);
SELECT throws_ok($$SELECT pg_temp.pub('v1x', 'PK', false)$$, 'P0001', 'dry_run_required', 'content that was never dry-run cannot be published');
SELECT set_config('t.v1', pg_temp.pub('v1', 'PK', false)::text, true);
SELECT is(current_setting('t.v1')::jsonb ->> 'replayed', 'false', 'the dry-run content publishes');
SELECT is(pg_temp.pub('v1', 'PK', false) ->> 'replayed', 'true', 'a retried publish replays without a second release');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM authz.medication_catalog_products WHERE release_id = (current_setting('t.v1')::jsonb ->> 'release_id')::uuid),
  3, 'every product row lands in the release');
SELECT is((SELECT release_characteristic FROM authz.medication_catalog_products
  WHERE release_id = (current_setting('t.v1')::jsonb ->> 'release_id')::uuid AND registration_id = 'SYN257-ER'),
  'extended release', 'an ER product keeps its release characteristic verbatim');
SELECT ok((SELECT release_characteristic IS NULL FROM authz.medication_catalog_products
  WHERE release_id = (current_setting('t.v1')::jsonb ->> 'release_id')::uuid AND registration_id = 'SYN257-MET'),
  'an absent release characteristic is never invented');
SELECT is((SELECT status FROM authz.medication_catalog_import_runs WHERE release_id = (current_setting('t.v1')::jsonb ->> 'release_id')::uuid),
  'published', 'the publish run is recorded with its release');
SELECT ok(EXISTS (SELECT 1 FROM authz.audit_log WHERE table_name = 'medication_catalog_releases'
  AND row_pk = (current_setting('t.v1')::jsonb ->> 'release_id')::uuid AND new_data ->> 'operation' = 'publish_catalog_release'),
  'publishing writes an audit entry with the digests');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000d1","role":"authenticated","aal":"aal2"}', true);
SELECT is(jsonb_array_length(public.api_search_market_medications('c2570000-0000-0000-0000-0000000000e1', 'paracetamol') -> 'products'), 2,
  'prescribers see the verified products once published');

-- ── 34-38: atomic swap ──────────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000a1","role":"authenticated","aal":"aal2"}', true);
SELECT pg_temp.pub('v2', 'PK', true);
SELECT set_config('t.v2', pg_temp.pub('v2', 'PK', false)::text, true);
SELECT is(current_setting('t.v2')::jsonb ->> 'withdrawn_prior_release_id', current_setting('t.v1')::jsonb ->> 'release_id',
  'publishing a new release withdraws the prior one for the country');
SELECT throws_ok($$SELECT pg_temp.pub('v1', 'PK', false)$$, 'P0001', 'release_version_exists', 'an old source version cannot be republished');
SELECT throws_ok($$SELECT pg_temp.pub('bad', 'PK', false)$$, 'P0001', 'snapshot_invalid', 'a bad feed after the swap is refused');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM authz.medication_catalog_releases WHERE country_code = 'PK' AND withdrawn_at IS NULL), 1,
  'exactly one live release per country, even after a refused publish');
SELECT is((SELECT id::text FROM authz.medication_catalog_releases WHERE country_code = 'PK' AND withdrawn_at IS NULL),
  current_setting('t.v2')::jsonb ->> 'release_id', 'the live release is the new one');

-- ── 39-45: withdraw kill-switch ─────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000a1","role":"authenticated","aal":"aal2"}', true);
SELECT throws_ok(format('SELECT public.api_withdraw_medication_catalog_release(%L, %L)', current_setting('t.v2')::jsonb ->> 'release_id', 'bad'),
  'P0001', 'reason_required', 'a withdrawal states its reason');
SELECT is(public.api_withdraw_medication_catalog_release((current_setting('t.v2')::jsonb ->> 'release_id')::uuid,
  'Synthetic: feed found to contain a wrong strength') ->> 'changed', 'true', 'the kill-switch withdraws the live release');
SELECT is(public.api_withdraw_medication_catalog_release((current_setting('t.v2')::jsonb ->> 'release_id')::uuid,
  'Synthetic: feed found to contain a wrong strength') ->> 'changed', 'false', 'a repeated withdrawal is harmless');
SELECT ok(jsonb_array_length(public.api_list_medication_catalog_imports() -> 'releases') >= 2, 'the operator console lists releases');
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000d1","role":"authenticated","aal":"aal2"}', true);
SELECT is(public.api_search_market_medications('c2570000-0000-0000-0000-0000000000e1', 'paracetamol') ->> 'status', 'unavailable',
  'after the kill-switch prescribing is fail-closed again, with no fallback to the older release');
RESET ROLE;
SELECT is((SELECT status FROM authz.medication_catalog_import_runs WHERE release_id = (current_setting('t.v2')::jsonb ->> 'release_id')::uuid),
  'rolled_back', 'the withdrawn release run is marked rolled back');
SELECT throws_ok($$UPDATE authz.medication_catalog_import_runs SET row_count = 0 WHERE status = 'rolled_back'$$,
  'P0001', 'catalog_import_run_immutable', 'an import run cannot be rewritten');

-- ── 46-56: lab policy bulk onboarding ───────────────────────────────────────────────────
CREATE TEMP TABLE l257 (n text PRIMARY KEY, rows jsonb NOT NULL) ON COMMIT DROP;
GRANT SELECT ON l257 TO authenticated;
INSERT INTO l257 VALUES
  ('menu', '[{"loinc_code":"2345-7","analyzer_name":"Synthetic analyzer A","method_name":"Synthetic method","specimen_type":"serum","unit":"mg/dL","age_group":"all","sex_scope":"all","ref_low":1000,"ref_high":2000,"critical_low":500,"critical_high":3000,"decision_limit_note":"SYNTHETIC test value, not clinical guidance","effective_from":"2026-01-01T00:00:00Z"},
            {"loinc_code":"718-7","analyzer_name":"Synthetic analyzer B","method_name":"Synthetic method","specimen_type":"whole blood","unit":"g/dL","age_group":"adult","sex_scope":"all","ref_low":100,"ref_high":200,"effective_from":"2026-01-01T00:00:00Z"}]'),
  ('menu_changed', '[{"loinc_code":"2345-7","analyzer_name":"Synthetic analyzer A","method_name":"Synthetic method","specimen_type":"serum","unit":"mg/dL","age_group":"all","sex_scope":"all","ref_low":1000,"ref_high":2000,"critical_low":500,"critical_high":3000,"decision_limit_note":"SYNTHETIC test value, not clinical guidance","effective_from":"2026-01-01T00:00:00Z"},
            {"loinc_code":"718-7","analyzer_name":"Synthetic analyzer B","method_name":"Synthetic method","specimen_type":"whole blood","unit":"g/dL","age_group":"adult","sex_scope":"all","ref_low":100,"ref_high":250,"effective_from":"2026-01-01T00:00:00Z"}]'),
  ('unknown', '[{"loinc_code":"0000-0","analyzer_name":"Synthetic analyzer","method_name":"Synthetic method","specimen_type":"serum","unit":"x","age_group":"all","sex_scope":"all","ref_low":1,"ref_high":2,"effective_from":"2026-01-01T00:00:00Z"}]'),
  ('inconsistent', '[{"loinc_code":"2823-3","analyzer_name":"Synthetic analyzer","method_name":"Synthetic method","specimen_type":"serum","unit":"x","age_group":"all","sex_scope":"all","ref_low":10,"ref_high":20,"critical_low":15,"effective_from":"2026-01-01T00:00:00Z"}]'),
  ('dupe', '[{"loinc_code":"2160-0","analyzer_name":"Synthetic analyzer","method_name":"Synthetic method","specimen_type":"serum","unit":"x","age_group":"all","sex_scope":"all","ref_low":1,"ref_high":2,"effective_from":"2026-01-01T00:00:00Z"},
            {"loinc_code":"2160-0","analyzer_name":"Synthetic analyzer 2","method_name":"Synthetic method","specimen_type":"Serum","unit":"x","age_group":"all","sex_scope":"all","ref_low":1,"ref_high":3,"effective_from":"2026-01-01T00:00:00Z"}]');
CREATE FUNCTION pg_temp.lab(p_name text, p_facility uuid, p_request uuid) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_bulk_upsert_lab_analyzer_policies(p_facility, l.rows, p_request) FROM l257 l WHERE l.n = p_name $$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000b3","role":"authenticated"}', true);
SELECT throws_ok($$SELECT pg_temp.lab('menu', 'c2570000-0000-0000-0000-0000000000f2', 'c2570000-0000-0000-0000-000000009001')$$,
  'P0001', 'not_authorized', 'a technician cannot onboard a policy menu');
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT throws_ok($$SELECT pg_temp.lab('menu', 'c2570000-0000-0000-0000-0000000000f2', 'c2570000-0000-0000-0000-000000009001')$$,
  'P0001', 'not_authorized', 'another lab''s director cannot onboard here');
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
SELECT set_config('t.lab1', pg_temp.lab('menu', 'c2570000-0000-0000-0000-0000000000f2', 'c2570000-0000-0000-0000-000000009001')::text, true);
SELECT is((current_setting('t.lab1')::jsonb ->> 'proposed')::int, 2, 'the director stages the whole menu in one call');
SELECT is(pg_temp.lab('menu', 'c2570000-0000-0000-0000-0000000000f2', 'c2570000-0000-0000-0000-000000009001') ->> 'batch_id',
  current_setting('t.lab1')::jsonb ->> 'batch_id', 'a retried batch replays the same result');
SELECT throws_ok($$SELECT pg_temp.lab('menu_changed', 'c2570000-0000-0000-0000-0000000000f2', 'c2570000-0000-0000-0000-000000009001')$$,
  'P0001', 'request_conflict', 'a reused request id with different rows is refused');
SELECT throws_ok($$SELECT pg_temp.lab('unknown', 'c2570000-0000-0000-0000-0000000000f2', 'c2570000-0000-0000-0000-000000009002')$$,
  'P0001', 'unknown_analyte', 'an uncoded analyte is refused');
SELECT throws_ok($$SELECT pg_temp.lab('inconsistent', 'c2570000-0000-0000-0000-0000000000f2', 'c2570000-0000-0000-0000-000000009003')$$,
  'P0001', 'invalid_policy', 'a critical limit inside the reference interval is refused');
SELECT throws_ok($$SELECT pg_temp.lab('dupe', 'c2570000-0000-0000-0000-0000000000f2', 'c2570000-0000-0000-0000-000000009004')$$,
  'P0001', 'duplicate_policy_scope', 'two rows for one scope in a batch are refused');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM authz.lab_analyzer_policies WHERE facility_id = 'c2570000-0000-0000-0000-0000000000f2'
  AND approved_at IS NULL AND retired_at IS NULL), 2, 'refused batches write nothing and staged rows await a second approver');

-- Second director approves the glucose row; re-onboarding then leaves it alone and
-- supersedes the still-pending haemoglobin proposal.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
SELECT throws_ok(format('SELECT public.api_approve_lab_analyzer_policy(%L, %L, %L)', 'c2570000-0000-0000-0000-0000000000f2',
  current_setting('t.lab1')::jsonb -> 'rows' -> 0 ->> 'policy_id', 'LabDirOne9!'),
  'P0001', 'approver_must_differ', 'the onboarding director cannot approve their own rows');
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000b2","role":"authenticated"}', true);
SELECT public.api_approve_lab_analyzer_policy('c2570000-0000-0000-0000-0000000000f2',
  (current_setting('t.lab1')::jsonb -> 'rows' -> 0 ->> 'policy_id')::uuid, 'LabDirTwo9!');
SELECT set_config('request.jwt.claims', '{"sub":"c2570000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
SELECT is(pg_temp.lab('menu_changed', 'c2570000-0000-0000-0000-0000000000f2', 'c2570000-0000-0000-0000-000000009005')
  - 'rows' - 'batch_id' - 'facility_id',
  '{"ok": true, "proposed": 1, "replayed": false, "unchanged": 1, "superseded_pending": 1, "awaiting_second_approval": 1}'::jsonb,
  'an identical approved row is unchanged and a changed row supersedes the pending proposal');

SELECT * FROM finish();
ROLLBACK;
