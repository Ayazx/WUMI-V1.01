-- BATCH-01 Security Gates & Hardening pgTAP tests (BUG-02, BUG-03, BUG-04, BUG-07, BUG-08).
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(20);

-- Fixtures: two facilities, two doctors, one patient, one observation, one outbox entry.
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ba000000-0000-0000-0000-000000000001','authenticated','authenticated','sg_doc_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ba000000-0000-0000-0000-000000000002','authenticated','authenticated','sg_doc_b@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ba000000-0000-0000-0000-000000000003','authenticated','authenticated','sg_admin_a@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('bf000000-0000-0000-0000-000000000001','SG Clinic A','clinic'),
  ('bf000000-0000-0000-0000-000000000002','SG Clinic B','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ba000000-0000-0000-0000-000000000001','bf000000-0000-0000-0000-000000000001','doctor'),
  ('ba000000-0000-0000-0000-000000000002','bf000000-0000-0000-0000-000000000002','doctor'),
  ('ba000000-0000-0000-0000-000000000003','bf000000-0000-0000-0000-000000000001','clinic_admin');

INSERT INTO public.patients (id, app_id, given_name, family_name, gender, birth_date, managing_organization) VALUES
  ('b1000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'SG', 'Patient', 'female', '1990-01-01', 'bf000000-0000-0000-0000-000000000001');

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('be000000-0000-0000-0000-000000000001','b1000000-0000-0000-0000-000000000001','bf000000-0000-0000-0000-000000000001','in-progress','AMB',now(),'ba000000-0000-0000-0000-000000000001');

INSERT INTO public.observations (id, patient_id, organization_id, encounter_id, status, code_system, code_code, value_type, value_quantity, value_unit) VALUES
  ('b3000000-0000-0000-0000-000000000001','b1000000-0000-0000-0000-000000000001','bf000000-0000-0000-0000-000000000001','be000000-0000-0000-0000-000000000001','final','http://loinc.org','2951-2','quantity',140,'mmol/L');

-- ── BUG-02: PUBLIC/anon EXECUTE revoked ──────────────────────────────────────
SELECT ok(
  NOT has_function_privilege('anon', 'public.api_create_invoice(uuid,uuid,uuid,uuid)', 'EXECUTE')
  AND NOT has_function_privilege('public', 'public.api_create_invoice(uuid,uuid,uuid,uuid)', 'EXECUTE'),
  '(1) BUG-02: api_create_invoice has no PUBLIC/anon EXECUTE'
);
SELECT ok(
  NOT has_function_privilege('anon', 'public.api_get_rails_ledger(uuid,integer)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.api_list_patient_encounters(uuid)', 'EXECUTE'),
  '(2) BUG-02: api_get_rails_ledger and api_list_patient_encounters have no anon EXECUTE'
);
SELECT ok(
  NOT has_function_privilege('authenticated', 'authz.accrue_rail_fee(uuid)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'authz.accrue_rail_fee(uuid)', 'EXECUTE'),
  '(3) BUG-02: internal authz.accrue_rail_fee is revoked from anon and authenticated'
);

-- ── BUG-03: DB-11 authority-check-FIRST (no *_not_found oracle) ──────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"ba000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_record_payment('99999999-9999-9999-9999-999999999999', 10, 'cash')$$,
  'P0001', 'not_authorized',
  '(4) BUG-03: api_record_payment with unknown UUID raises not_authorized'
);
SELECT throws_ok(
  $$SELECT public.api_get_invoice('99999999-9999-9999-9999-999999999999')$$,
  'P0001', 'not_authorized',
  '(5) BUG-03: api_get_invoice with unknown UUID raises not_authorized'
);
SELECT throws_ok(
  $$SELECT public.api_void_invoice('99999999-9999-9999-9999-999999999999', 'test')$$,
  'P0001', 'not_authorized',
  '(6) BUG-03: api_void_invoice with unknown UUID raises not_authorized'
);
SELECT throws_ok(
  $$SELECT public.api_get_encounter_visit('99999999-9999-9999-9999-999999999999')$$,
  'P0001', 'not_authorized',
  '(7) BUG-03: api_get_encounter_visit with unknown UUID raises not_authorized'
);
SELECT throws_ok(
  $$SELECT public.api_add_encounter_addendum('99999999-9999-9999-9999-999999999999', 'note')$$,
  'P0001', 'not_authorized',
  '(8) BUG-03: api_add_encounter_addendum with unknown UUID raises not_authorized'
);
SELECT throws_ok(
  $$SELECT public.api_change_membership_role('99999999-9999-9999-9999-999999999999', 'nurse')$$,
  'P0001', 'not_authorized',
  '(9) BUG-03: api_change_membership_role with unknown UUID raises not_authorized'
);
SELECT throws_ok(
  $$SELECT public.api_end_membership('99999999-9999-9999-9999-999999999999')$$,
  'P0001', 'not_authorized',
  '(10) BUG-03: api_end_membership with unknown UUID raises not_authorized'
);
SELECT throws_ok(
  $$SELECT public.api_list_unmapped_units()$$,
  'P0001', 'not_authorized',
  '(11) BUG-03: non-terminology-reviewer cannot call api_list_unmapped_units'
);

-- ── BUG-04: Cross-user outbox isolation & search_path ────────────────────────
SELECT set_config('request.jwt.claims', '{"sub":"ba000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  (public.api_replay_outbox_write('sg-outbox-key-1', 'save_encounter', '{}'::jsonb, 0, 'bf000000-0000-0000-0000-000000000001') ->> 'status') = 'accepted',
  '(12) BUG-04: User A creates outbox entry'
);
SELECT set_config('request.jwt.claims', '{"sub":"ba000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_replay_outbox_write('sg-outbox-key-1', 'save_encounter', '{}'::jsonb, 0, 'bf000000-0000-0000-0000-000000000002')$$,
  'P0001', 'not_authorized',
  '(13) BUG-04: User B replaying User A idempotency_key raises not_authorized'
);

RESET ROLE;
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p
     WHERE p.oid = 'authz.assert_outbox_base_version(bigint,bigint)'::regprocedure
       AND ('search_path=' = ANY(p.proconfig) OR 'search_path=""' = ANY(p.proconfig))
  ),
  '(14) BUG-04: assert_outbox_base_version has SET search_path = '''''
);

-- ── BUG-07: rate_limit_coverage_gate passes ──────────────────────────────────
SELECT lives_ok(
  $$SELECT authz.rate_limit_coverage_gate()$$,
  '(15) BUG-07: rate_limit_coverage_gate() passes with zero unwired read/export gaps'
);

-- ── BUG-08: observations DELETE denied, legal_holds & api_retract_observation ─
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"ba000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$DELETE FROM public.observations WHERE id = 'b3000000-0000-0000-0000-000000000001'$$,
  '42501', NULL,
  '(16) BUG-08: direct DELETE on observations fails with 42501'
);

SELECT set_config('request.jwt.claims', '{"sub":"ba000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT set_config('wumi.hold',
  public.api_place_legal_hold('b1000000-0000-0000-0000-000000000001', 'Litigation hold test', 'bf000000-0000-0000-0000-000000000001')::text,
  true);

SELECT set_config('request.jwt.claims', '{"sub":"ba000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_retract_observation('b3000000-0000-0000-0000-000000000001', 'typo')$$,
  'P0001', 'legal_hold_active',
  '(17) BUG-08: api_retract_observation is blocked when legal_hold is active'
);

SELECT set_config('request.jwt.claims', '{"sub":"ba000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT ok(
  (public.api_release_legal_hold((current_setting('wumi.hold')::jsonb ->> 'hold_id')::uuid, 'Resolved matter') ->> 'released')::boolean = true,
  '(18) BUG-08: api_release_legal_hold releases the hold'
);

SELECT set_config('request.jwt.claims', '{"sub":"ba000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(
  public.api_retract_observation('b3000000-0000-0000-0000-000000000001', 'Entered on wrong patient') ->> 'status',
  'entered-in-error',
  '(19) BUG-08: api_retract_observation marks observation entered-in-error after hold release'
);

RESET ROLE;
SELECT is(
  (SELECT count(*)::int
     FROM information_schema.role_table_grants
    WHERE grantee IN ('anon', 'authenticated')
      AND table_schema = 'public'
      AND table_name IN ('facility_memberships','invoices','invoice_lines','payments','service_catalog','rails_entries','rail_rates','observations','diagnostic_reports','ai_prompt_definitions','ai_prompt_versions','ai_executions')
      AND privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE')),
  0,
  '(20) BUG-08: zero INSERT/UPDATE/DELETE/TRUNCATE grants to anon/authenticated on money, clinical, membership, and AI tables'
);

SELECT * FROM finish();
ROLLBACK;
