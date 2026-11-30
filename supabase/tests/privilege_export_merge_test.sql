-- BATCH-02 pgTAP tests: BUG-05 (G-41/G-52), BUG-09 (export), BUG-12 (entered-in-error/provisional), BUG-24 (ADR-0012).
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(14);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','b2000000-0000-0000-0000-000000000001','authenticated','authenticated','b2_super@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','b2000000-0000-0000-0000-000000000002','authenticated','authenticated','b2_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','b2000000-0000-0000-0000-000000000003','authenticated','authenticated','b2_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','b2000000-0000-0000-0000-000000000004','authenticated','authenticated','b2_pat@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('b2f00000-0000-0000-0000-000000000001','B2 Clinic','clinic'),
  ('b2f00000-0000-0000-0000-000000000002','B2 Other','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('b2000000-0000-0000-0000-000000000001', NULL, 'super_admin'),
  ('b2000000-0000-0000-0000-000000000002', 'b2f00000-0000-0000-0000-000000000001', 'clinic_admin'),
  ('b2000000-0000-0000-0000-000000000003', 'b2f00000-0000-0000-0000-000000000001', 'doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date, managing_organization) VALUES
  ('b2100000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000004', authz.issue_app_id(), 'B2', 'Survivor', 'female', '1990-01-01', 'b2f00000-0000-0000-0000-000000000001'),
  ('b2100000-0000-0000-0000-000000000002', NULL, authz.issue_app_id(), 'B2', 'Merged', 'female', '1990-01-01', 'b2f00000-0000-0000-0000-000000000001');

UPDATE public.patients
   SET merged_into = 'b2100000-0000-0000-0000-000000000001',
       merged_at = now(),
       merged_by = 'b2000000-0000-0000-0000-000000000002'
 WHERE id = 'b2100000-0000-0000-0000-000000000002';

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('b2e00000-0000-0000-0000-000000000001','b2100000-0000-0000-0000-000000000001','b2f00000-0000-0000-0000-000000000001','in-progress','AMB',now(),'b2000000-0000-0000-0000-000000000003');

INSERT INTO public.observations (id, patient_id, organization_id, encounter_id, status, code_system, code_code, code_display, value_type, value_quantity, value_unit) VALUES
  ('b2300000-0000-0000-0000-000000000001','b2100000-0000-0000-0000-000000000001','b2f00000-0000-0000-0000-000000000001','b2e00000-0000-0000-0000-000000000001','preliminary','http://loinc.org','2951-2','Sodium','quantity',140,'mmol/L'),
  ('b2300000-0000-0000-0000-000000000002','b2100000-0000-0000-0000-000000000001','b2f00000-0000-0000-0000-000000000001','b2e00000-0000-0000-0000-000000000001','entered-in-error','http://loinc.org','2823-3','Potassium','quantity',4.1,'mmol/L'),
  ('b2300000-0000-0000-0000-000000000003','b2100000-0000-0000-0000-000000000001','b2f00000-0000-0000-0000-000000000002',NULL,'final','http://loinc.org','1742-6','ALT','quantity',25,'U/L'),
  ('b2300000-0000-0000-0000-000000000004','b2100000-0000-0000-0000-000000000001','b2f00000-0000-0000-0000-000000000001','b2e00000-0000-0000-0000-000000000001','preliminary','http://loinc.org','718-7','Hemoglobin','quantity',13.5,'g/dL');

INSERT INTO public.vault_items (patient_id, resource_type, resource_id) VALUES
  ('b2100000-0000-0000-0000-000000000001','observation','b2300000-0000-0000-0000-000000000001');

-- ── BUG-05: G-41 & G-52 ──────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal1"}', true);
SELECT throws_ok(
  $$SELECT public.api_set_facility_freeze('b2f00000-0000-0000-0000-000000000001', true, 'No break-glass')$$,
  'P0001', 'not_authorized',
  '(1) BUG-05: super_admin without break-glass grant is refused on tenant permission'
);
SELECT throws_ok(
  $$SELECT public.api_grant_super_admin_access('b2f00000-0000-0000-0000-000000000001','Incident review','INC-41',60)$$,
  'P0001', 'mfa_required',
  '(2) BUG-05: break-glass grant requires aal2'
);

SELECT set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
SELECT lives_ok(
  $$SELECT public.api_grant_super_admin_access('b2f00000-0000-0000-0000-000000000001','Incident review','INC-41',60)$$,
  '(3) BUG-05: break-glass grant succeeds with aal2'
);
SELECT is(
  public.api_set_facility_freeze('b2f00000-0000-0000-0000-000000000001', true, 'Emergency freeze') ->> 'frozen',
  'true',
  '(4) BUG-05: super_admin with break-glass can freeze facility'
);

SELECT set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_set_facility_freeze('b2f00000-0000-0000-0000-000000000001', false, 'Clinic unfreeze')$$,
  'P0001', 'not_authorized',
  '(5) BUG-05 G-52: clinic_admin cannot lift a super_admin-initiated freeze'
);

-- ── BUG-09 & BUG-12: export filtering + entered-in-error/provisional ─────────
SELECT set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT is(
  jsonb_array_length(public.api_export_patient_record('b2100000-0000-0000-0000-000000000001') -> 'observations'),
  1,
  '(6) BUG-09: vaulted, entered-in-error, and cross-facility Private observations are excluded from export (only non-vaulted active-facility obs remains)'
);

SELECT is(
  (SELECT count(*)::int
     FROM jsonb_array_elements(public.api_get_clinician_summary('b2100000-0000-0000-0000-000000000001') -> 'summary' -> 'recent_results') r
    WHERE r ->> 'status' = 'entered-in-error'),
  0,
  '(7) BUG-12: entered-in-error observations excluded from clinician summary'
);
SELECT is(
  (SELECT (r ->> 'is_provisional')::boolean
     FROM jsonb_array_elements(public.api_get_clinician_summary('b2100000-0000-0000-0000-000000000001') -> 'summary' -> 'recent_results') r
    WHERE r ->> 'id' = 'b2300000-0000-0000-0000-000000000004'),
  true,
  '(8) BUG-12: preliminary observation flagged is_provisional = true'
);

SELECT set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT is(
  (SELECT count(*)::int
     FROM jsonb_array_elements(public.api_get_my_timeline()) t
    WHERE t ->> 'status' = 'entered-in-error'),
  0,
  '(9) BUG-12: entered-in-error observations excluded from patient timeline'
);

-- ── BUG-24: merged-patient write triggers & DB-11 on merge RPCs ──────────────
RESET ROLE;
SELECT throws_ok(
  $$INSERT INTO public.observations (patient_id, organization_id, status, code_system, code_code, value_type, value_quantity)
    VALUES ('b2100000-0000-0000-0000-000000000002','b2f00000-0000-0000-0000-000000000002','final','http://loinc.org','2951-2','quantity',140)$$,
  'P0001', 'patient_merged',
  '(10) BUG-24: insert into observations for merged patient raises patient_merged'
);
SELECT throws_ok(
  $$INSERT INTO public.diagnostic_reports (patient_id, organization_id, status)
    VALUES ('b2100000-0000-0000-0000-000000000002','b2f00000-0000-0000-0000-000000000002','final')$$,
  'P0001', 'patient_merged',
  '(11) BUG-24: insert into diagnostic_reports for merged patient raises patient_merged'
);
SELECT throws_ok(
  $$INSERT INTO public.service_requests (patient_id, organization_id, status, intent, code_system, code_code)
    VALUES ('b2100000-0000-0000-0000-000000000002','b2f00000-0000-0000-0000-000000000002','active','order','http://loinc.org','2951-2')$$,
  'P0001', 'patient_merged',
  '(12) BUG-24: insert into service_requests for merged patient raises patient_merged'
);
SELECT throws_ok(
  $$INSERT INTO public.medication_requests (patient_id, organization_id, status, intent, medication_code_system, medication_code_code)
    VALUES ('b2100000-0000-0000-0000-000000000002','b2f00000-0000-0000-0000-000000000002','active','order','http://www.nlm.nih.gov/research/umls/rxnorm','197361')$$,
  'P0001', 'patient_merged',
  '(13) BUG-24: insert into medication_requests for merged patient raises patient_merged'
);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"b2000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.api_merge_patient('99999999-9999-9999-9999-999999999991','99999999-9999-9999-9999-999999999992','test')$$,
  'P0001', 'not_authorized',
  '(14) BUG-24: api_merge_patient with unknown UUIDs raises not_authorized (DB-11)'
);

RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
