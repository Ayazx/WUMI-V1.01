-- P-01 / G-43 — the record leaves as one file, through the same door as the chart, and every export is
-- recorded as a disclosure.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(8);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','da000000-0000-0000-0000-000000000001','authenticated','authenticated','ex_doctor@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','da000000-0000-0000-0000-000000000002','authenticated','authenticated','ex_outsider@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('db000000-0000-0000-0000-000000000001','Export Test — Clinic','clinic'),
  ('db000000-0000-0000-0000-000000000002','Export Test — Elsewhere','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('da000000-0000-0000-0000-000000000001','db000000-0000-0000-0000-000000000001','doctor'),
  ('da000000-0000-0000-0000-000000000002','db000000-0000-0000-0000-000000000002','doctor');

INSERT INTO public.patients (id, app_id, card_token, given_name, family_name, gender, birth_date, managing_organization)
VALUES
  ('dc000000-0000-0000-0000-000000000001','EXP-PATIENT','tok-exp-1','Nadia','Hussain','female','1992-06-11','db000000-0000-0000-0000-000000000001'),
  -- A duplicate that was merged into the record above: its visit must still be in the exported file.
  ('dc000000-0000-0000-0000-000000000002','EXP-DUPLICATE','tok-exp-2','Nadia','Hussain','female','1992-06-11','db000000-0000-0000-0000-000000000001'),
  -- Somebody the outsider has never treated.
  ('dc000000-0000-0000-0000-000000000003','EXP-OTHER','tok-exp-3','Imran','Sheikh','male','1979-02-02','db000000-0000-0000-0000-000000000002');

-- An open visit is the treatment relationship that makes the record readable at all.
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES
  ('dd000000-0000-0000-0000-000000000001','dc000000-0000-0000-0000-000000000001',
   'db000000-0000-0000-0000-000000000001','in-progress','AMB', now() - interval '1 hour',
   'da000000-0000-0000-0000-000000000001'),
  -- The merged-away duplicate's finished visit.
  ('dd000000-0000-0000-0000-000000000002','dc000000-0000-0000-0000-000000000002',
   'db000000-0000-0000-0000-000000000001','finished','AMB', now() - interval '90 days',
   'da000000-0000-0000-0000-000000000001');

UPDATE public.patients
   SET merged_into = 'dc000000-0000-0000-0000-000000000001', merged_at = now(),
       merged_by = 'da000000-0000-0000-0000-000000000001', merge_reason = 'same person, name misspelt'
 WHERE id = 'dc000000-0000-0000-0000-000000000002';

INSERT INTO public.observations (patient_id, organization_id, encounter_id, status, code_system, code_code, code_display, value_type, value_quantity, value_unit, effective_time)
VALUES ('dc000000-0000-0000-0000-000000000001','db000000-0000-0000-0000-000000000001',
        'dd000000-0000-0000-0000-000000000001','final','http://loinc.org','8480-6','Systolic blood pressure',
        'quantity', 128, 'mm[Hg]', now() - interval '55 minutes');

-- ── (1)-(4) The allow, and what the bundle contains ───────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000001')::text, true);

SELECT is(
  public.api_export_patient_record('dc000000-0000-0000-0000-000000000001') ->> 'format',
  'wumi.patient-record/1',
  '(1) ALLOW: the treating clinician exports the record, and the bundle names its format');

SELECT is(
  jsonb_array_length(public.api_export_patient_record('dc000000-0000-0000-0000-000000000001')
                     -> 'observations'),
  1,
  '(2) the observations are in the file');

SELECT ok(
  (public.api_export_patient_record('dc000000-0000-0000-0000-000000000001') ->> 'encounters')
    ::jsonb @> jsonb_build_array(jsonb_build_object('id', 'dd000000-0000-0000-0000-000000000002')),
  '(3) a merged-away duplicate''s visit is in the survivor''s export — the file is whole');

SELECT ok(
  public.api_export_patient_record('dc000000-0000-0000-0000-000000000001')::text not like '%_cipher%',
  '(4) no ciphertext column reaches the file — the recipient gets the note, not the cipher');

-- ── (5)-(6) The refusals ──────────────────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000002')::text, true);

SELECT throws_ok(
  $$SELECT public.api_export_patient_record('dc000000-0000-0000-0000-000000000001')$$,
  'P0001', 'not_authorized',
  '(5) DENY: a clinician at another facility with no treatment relationship cannot export');

SELECT throws_ok(
  $$SELECT public.api_export_patient_record('dc000000-0000-0000-0000-000000000003')$$,
  'P0001', 'not_authorized',
  '(6) DENY: no treatment relationship, no export — the same gate as the chart');

-- ── (7)-(8) A download is a disclosure ───────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub','da000000-0000-0000-0000-000000000001')::text, true);
SELECT public.api_export_patient_record('dc000000-0000-0000-0000-000000000001');

SELECT ok(
  (SELECT count(*) >= 1 FROM authz.audit_log
    WHERE table_name = 'patient_record_export' AND action = 'EXPORT'
      AND row_pk = 'dc000000-0000-0000-0000-000000000001'),
  '(7) the export is written to the audit log with the patient it disclosed');

SELECT is(
  (SELECT new_data ->> 'format' FROM authz.audit_log
    WHERE table_name = 'patient_record_export'
      AND row_pk = 'dc000000-0000-0000-0000-000000000001'
    ORDER BY id DESC LIMIT 1),
  'wumi.patient-record/1',
  '(8) the audit row records which format left, not just that something did');

SELECT * FROM finish();
ROLLBACK;
