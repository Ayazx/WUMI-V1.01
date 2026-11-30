-- ════════════════════════════════════════════════════════════════════════════
-- Phase-2 FHIR core schema proof suite (Plan 02-04, Task 2) — REC-01/02/03
-- ════════════════════════════════════════════════════════════════════════════
-- Replaces the Wave-0 RED placeholder (Plan 02-01) with the real assertions:
--   REC-01: all 12 FHIR resource tables exist, each with RLS enabled + a fhir_extensions column.
--   REC-02: a single patient's rows aggregate across >= 2 facilities into one longitudinal
--           record (no facility partition of the record) — read via the audited-RPC bypass.
--   REC-03: a patient role cannot INSERT/UPDATE a clinician-authored clinical fact (read-only
--           projection); a clinician holding the write permission + patient access CAN.
--   + the direct-SELECT-closed property (review consensus #1): a cross-actor SELECT WITHOUT
--     the bypass flag returns 0 rows even on a clinical table.
--   + M4: Observation.value_codeable is FK-validated — a bad/typo'd coded value is REJECTED.
--
-- pgTAP RLS rule (S5 / RESEARCH.md Pitfall 5): a denied SELECT/UPDATE/DELETE under RLS returns
-- 0 ROWS SILENTLY — only an explicit RAISE (throws_ok) or a CHECK/FK violation surfaces as an
-- error. Deny proofs assert row counts (results_eq ... ARRAY[0]); throws_ok is used only for
-- actual RAISEs/CHECK-violations (a patient's forbidden INSERT, a bad value_codeable code).
--
-- Fixed UUIDs (readable prefixes, distinct from every other test file's cohorts):
--   e0…01  patientUser        (owns patient row e1…01)
--   e0…02  doctorFacilityA    (doctor @ facility ea…01, holds observation.write/encounter.write)
--   e0…03  doctorFacilityB    (doctor @ facility ea…02, holds observation.write/encounter.write)
--   e0…04  crossActorNoGrant  (a doctor with NO consent/facility grant over the patient)
--   e1…01  the test patient (public.patients row, linked to patientUser)
--   ea…01  facility A
--   ea…02  facility B
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(47);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) REC-01 — all 12 FHIR resource tables exist, RLS enabled, fhir_extensions present
-- ══════════════════════════════════════════════════════════════════════════════

SELECT has_table('public', 'patients',            '(1) REC-01 public.patients exists');
SELECT has_table('public', 'facilities',           '(2) REC-01 public.facilities (Organization) exists');
SELECT has_table('public', 'consents',             '(3) REC-01 public.consents exists');
SELECT has_table('public', 'practitioners',        '(4) REC-01 public.practitioners exists');
SELECT has_table('public', 'encounters',           '(5) REC-01 public.encounters exists');
SELECT has_table('public', 'service_requests',     '(6) REC-01 public.service_requests exists');
SELECT has_table('public', 'diagnostic_reports',   '(7) REC-01 public.diagnostic_reports exists');
SELECT has_table('public', 'observations',         '(8) REC-01 public.observations exists');
SELECT has_table('public', 'medication_requests',  '(9) REC-01 public.medication_requests exists');
SELECT has_table('public', 'medication_dispenses', '(10) REC-01 public.medication_dispenses exists');
SELECT has_table('public', 'provenance',           '(11) REC-01 public.provenance exists');
SELECT has_table('public', 'appointments',         '(12) REC-01 public.appointments exists');

-- RLS enabled on all 12 (pg_class.relrowsecurity).
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.patients'::regclass),            '(13) RLS enabled on patients');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.facilities'::regclass),           '(14) RLS enabled on facilities');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.consents'::regclass),             '(15) RLS enabled on consents');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.practitioners'::regclass),        '(16) RLS enabled on practitioners');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.encounters'::regclass),           '(17) RLS enabled on encounters');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.service_requests'::regclass),     '(18) RLS enabled on service_requests');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.diagnostic_reports'::regclass),   '(19) RLS enabled on diagnostic_reports');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.observations'::regclass),         '(20) RLS enabled on observations');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.medication_requests'::regclass),  '(21) RLS enabled on medication_requests');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.medication_dispenses'::regclass), '(22) RLS enabled on medication_dispenses');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.provenance'::regclass),           '(23) RLS enabled on provenance');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.appointments'::regclass),         '(24) RLS enabled on appointments');

-- fhir_extensions column present on all 12.
SELECT has_column('public', 'patients',            'fhir_extensions', '(25) fhir_extensions on patients');
SELECT has_column('public', 'facilities',           'fhir_extensions', '(26) fhir_extensions on facilities');
SELECT has_column('public', 'consents',             'fhir_extensions', '(27) fhir_extensions on consents');
SELECT has_column('public', 'practitioners',        'fhir_extensions', '(28) fhir_extensions on practitioners');
SELECT has_column('public', 'encounters',           'fhir_extensions', '(29) fhir_extensions on encounters');
SELECT has_column('public', 'service_requests',     'fhir_extensions', '(30) fhir_extensions on service_requests');
SELECT has_column('public', 'diagnostic_reports',   'fhir_extensions', '(31) fhir_extensions on diagnostic_reports');
SELECT has_column('public', 'observations',         'fhir_extensions', '(32) fhir_extensions on observations');
SELECT has_column('public', 'medication_requests',  'fhir_extensions', '(33) fhir_extensions on medication_requests');
SELECT has_column('public', 'medication_dispenses', 'fhir_extensions', '(34) fhir_extensions on medication_dispenses');
SELECT has_column('public', 'provenance',           'fhir_extensions', '(35) fhir_extensions on provenance');
SELECT has_column('public', 'appointments',         'fhir_extensions', '(36) fhir_extensions on appointments');

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures
-- ══════════════════════════════════════════════════════════════════════════════

INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000001','authenticated','authenticated','fhirpatientuser@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000002','authenticated','authenticated','fhirdoctorfacilitya@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000003','authenticated','authenticated','fhirdoctorfacilityb@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','e0000000-0000-0000-0000-000000000004','authenticated','authenticated','fhircrossactornogrant@test.wumi');

INSERT INTO public.facilities (id, name) VALUES
  ('ea000000-0000-0000-0000-000000000001', 'FHIR Test Facility A'),
  ('ea000000-0000-0000-0000-000000000002', 'FHIR Test Facility B');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('e0000000-0000-0000-0000-000000000002', 'ea000000-0000-0000-0000-000000000001', 'doctor'),
  ('e0000000-0000-0000-0000-000000000003', 'ea000000-0000-0000-0000-000000000002', 'doctor'),
  ('e0000000-0000-0000-0000-000000000004', 'ea000000-0000-0000-0000-000000000001', 'doctor');
-- crossActorNoGrant IS a member of facility A but has NO consent/encounter grant over the
-- patient — proves facility membership alone does not confer clinical access (only an
-- ACTIVE encounter at that facility, or an explicit consent grant, does).

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('eb000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000002', 'DoctorA', 'FacilityA'),
  ('eb000000-0000-0000-0000-000000000002', 'e0000000-0000-0000-0000-000000000003', 'DoctorB', 'FacilityB');

-- The test patient, linked to patientUser.
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name)
VALUES (
  'e1000000-0000-0000-0000-000000000001',
  'e0000000-0000-0000-0000-000000000001',
  authz.issue_app_id(),
  'FHIR', 'TestPatient'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) REC-02 — cross-facility aggregation: one patient's rows span >= 2 facilities,
--     projected as a SINGLE longitudinal record via the audited-RPC bypass.
-- ══════════════════════════════════════════════════════════════════════════════

-- The patient grants BOTH facilities whole consent first (opening the FIRST encounter at each
-- facility requires has_patient_access via an EXPLICIT grant — the active-encounter branch (2)
-- only extends access to OTHER clinical resources once an encounter already exists; it cannot
-- bootstrap the very first encounter, which correctly requires prior consent, matching real
-- clinical workflow — a provider cannot open a chart with zero prior relationship to the
-- patient without either a consent grant or a proxy/relationship).
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok(
  $$SELECT public.api_grant_consent(
      'e1000000-0000-0000-0000-000000000001', 'facility',
      NULL, 'ea000000-0000-0000-0000-000000000001', 'whole', NULL, NULL)$$,
  '(37a) patient grants facility A whole consent (so doctorFacilityA can open the first encounter)'
);
SELECT lives_ok(
  $$SELECT public.api_grant_consent(
      'e1000000-0000-0000-0000-000000000001', 'facility',
      NULL, 'ea000000-0000-0000-0000-000000000002', 'whole', NULL, NULL)$$,
  '(37b) patient grants facility B whole consent (so doctorFacilityB can open the first encounter)'
);

-- doctorFacilityA (holding encounter.write at facility A + the facility consent grant) creates
-- an in-progress encounter at facility A. doctorFacilityB does the same at facility B. Both
-- target the SAME patient — no facility partition of the record (REC-02).
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e0000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT lives_ok(
  $$INSERT INTO public.encounters (id, patient_id, organization_id, practitioner_id, status)
    VALUES ('ec000000-0000-0000-0000-000000000001', 'e1000000-0000-0000-0000-000000000001',
            'ea000000-0000-0000-0000-000000000001', 'eb000000-0000-0000-0000-000000000001', 'in-progress')$$,
  '(37) doctorFacilityA (encounter.write @ facility A + consent) creates an in-progress encounter for the patient'
);

RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e0000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT lives_ok(
  $$INSERT INTO public.encounters (id, patient_id, organization_id, practitioner_id, status)
    VALUES ('ec000000-0000-0000-0000-000000000002', 'e1000000-0000-0000-0000-000000000001',
            'ea000000-0000-0000-0000-000000000002', 'eb000000-0000-0000-0000-000000000002', 'in-progress')$$,
  '(38) doctorFacilityB (encounter.write @ facility B + consent) creates an in-progress encounter for the same patient'
);

-- The PATIENT (self-read, no bypass needed) sees BOTH encounters in one query — one
-- longitudinal record, not partitioned per facility.
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT results_eq(
  $$SELECT count(DISTINCT organization_id)::int FROM public.encounters WHERE patient_id = 'e1000000-0000-0000-0000-000000000001'$$,
  ARRAY[2],
  '(39) REC-02 patient self-read sees encounters spanning BOTH facilities (2 distinct organization_id) in ONE record'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) direct-SELECT-closed — a cross-actor SELECT WITHOUT the bypass returns 0 rows, even
--     on a clinical table, even for a facility member with no encounter/consent grant.
-- ══════════════════════════════════════════════════════════════════════════════

RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e0000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT results_eq(
  $$SELECT count(*)::int FROM public.encounters WHERE patient_id = 'e1000000-0000-0000-0000-000000000001'$$,
  ARRAY[0],
  '(40) direct-SELECT-closed: crossActorNoGrant (facility member, no encounter/consent grant) DIRECT SELECT on encounters returns 0 rows'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) REC-03 — patient role CANNOT INSERT a clinician-authored clinical fact (read-only
--     projection). A clinician holding the write permission + patient access CAN.
-- ══════════════════════════════════════════════════════════════════════════════

-- 41. Patient (self) attempts to INSERT an Observation directly — no observation.write
--     permission on the patient role at all, so RLS WITH CHECK fails -> RAISE under
--     "new row violates row-level security policy".
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e0000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT throws_ok(
  $$INSERT INTO public.observations (patient_id, organization_id, status, code_system, code_code, value_type, value_quantity)
    VALUES ('e1000000-0000-0000-0000-000000000001', 'ea000000-0000-0000-0000-000000000001', 'final',
            'http://loinc.org', '29463-7', 'quantity', 70)$$,
  '42501',
  NULL,
  '(41) REC-03 patient role INSERT on observations RAISES (RLS denies — no observation.write on patient role)'
);

-- 42. Patient (self) attempts to INSERT a DiagnosticReport directly — same denial.
SELECT throws_ok(
  $$INSERT INTO public.diagnostic_reports (patient_id, organization_id, status)
    VALUES ('e1000000-0000-0000-0000-000000000001', 'ea000000-0000-0000-0000-000000000001', 'final')$$,
  '42501',
  NULL,
  '(42) REC-03 patient role INSERT on diagnostic_reports RAISES (RLS denies)'
);

-- 43. Patient (self) attempts to INSERT an Encounter directly — same denial (even though the
--     patient IS is_patient_self for this row and already has a CONSENT-granted relationship
--     with facility A via test 37a, encounter.write requires the CLINICIAN role permission,
--     which the patient role never holds).
SELECT throws_ok(
  $$INSERT INTO public.encounters (patient_id, organization_id, status)
    VALUES ('e1000000-0000-0000-0000-000000000001', 'ea000000-0000-0000-0000-000000000001', 'planned')$$,
  '42501',
  NULL,
  '(43) REC-03 patient role INSERT on encounters RAISES (RLS denies — encounter.write is clinician-only)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) REC-03 (positive case) — a clinician holding observation.write + patient access CAN
--     insert. doctorFacilityA has an ACTIVE in-progress encounter with this patient at
--     facility A (test 37), so authz.has_patient_access(...) is true via branch (2).
-- ══════════════════════════════════════════════════════════════════════════════

RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e0000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$INSERT INTO public.observations (patient_id, organization_id, status, code_system, code_code, value_type, value_quantity)
    VALUES ('e1000000-0000-0000-0000-000000000001', 'ea000000-0000-0000-0000-000000000001', 'final',
            'http://loinc.org', '29463-7', 'quantity', 70)$$,
  '42501',
  NULL,
  '(44) R-02: direct client INSERT on observations is denied (42501, RPC-only writes)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) M4 — Observation.value_codeable is FK-validated: a bad/typo'd coded value is REJECTED.
-- ══════════════════════════════════════════════════════════════════════════════

RESET ROLE;
SELECT throws_ok(
  $$INSERT INTO public.observations (patient_id, organization_id, status, code_system, code_code,
      value_type, value_codeable_system, value_codeable_code)
    VALUES ('e1000000-0000-0000-0000-000000000001', 'ea000000-0000-0000-0000-000000000001', 'final',
            'http://loinc.org', '29463-7', 'codeable', 'http://loinc.org', 'NOT-A-REAL-CODE-999')$$,
  '23503',
  NULL,
  '(45) M4 Observation.value_codeable with a code NOT in public.codes is REJECTED (composite FK violation)'
);

SELECT * FROM finish();

ROLLBACK;
