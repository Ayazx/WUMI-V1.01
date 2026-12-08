-- 20261201000214_longitudinal_timeline.sql pgTAP test suite:
-- api_get_patient_longitudinal_timeline & get_patient_longitudinal_timeline wrapper:
-- 0-leak on missing/unauthorized patient, category-scoped consent isolation,
-- break-glass widening, record_shares hidden item exclusion, vault locking/unlocking
-- for patient self, chronological ordering + critical lab flags + safety hold +
-- consent events, AUDIT-02 single READ row, and rate-limit coverage gate.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(17);

-- Fixtures (prefix 96...)
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000', '96000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'ltl_pat@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '96000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'ltl_doc_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '96000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'ltl_doc_b@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '96000000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'ltl_doc_c@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('96000000-0000-0000-0000-0000000000f1', 'Timeline Clinic A', 'clinic'),
  ('96000000-0000-0000-0000-0000000000f2', 'Timeline Clinic B', 'clinic'),
  ('96000000-0000-0000-0000-0000000000f3', 'Timeline Lab',      'lab'),
  ('96000000-0000-0000-0000-0000000000f4', 'Timeline Pharmacy', 'pharmacy');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('96000000-0000-0000-0000-000000000002', '96000000-0000-0000-0000-0000000000f1', 'doctor'),
  ('96000000-0000-0000-0000-000000000003', '96000000-0000-0000-0000-0000000000f2', 'doctor'),
  ('96000000-0000-0000-0000-000000000004', '96000000-0000-0000-0000-0000000000f2', 'doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date, record_sharing_posture) VALUES
  ('96000000-0000-0000-0000-0000000000b1', '96000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Timeline', 'Patient', 'female', '1988-08-08', 'private');

-- Clinical events across distinct timestamps for chronological ordering:
-- T-5d: Encounter at Clinic A (finished) — will be hidden from providers via record_shares AND vaulted
-- T-4d: Encounter at Clinic A (finished) — visible
-- T-3d: Vital (Systolic BP)
-- T-2d: Lab order + Lab result with HH critical Potassium (trigger creates lab_critical_alerts)
-- T-1d: Prescription + Dispense
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, period_end, diagnosis_display, recorded_by) VALUES
  ('96000000-0000-0000-0000-000000000101', '96000000-0000-0000-0000-0000000000b1', '96000000-0000-0000-0000-0000000000f1',
   'finished', 'AMB', now() - interval '5 days', now() - interval '5 days' + interval '30 minutes', 'Sensitive Visit Diagnosis', '96000000-0000-0000-0000-000000000002'),
  ('96000000-0000-0000-0000-000000000102', '96000000-0000-0000-0000-0000000000b1', '96000000-0000-0000-0000-0000000000f1',
   'finished', 'AMB', now() - interval '4 days', now() - interval '4 days' + interval '30 minutes', 'Routine Follow-up', '96000000-0000-0000-0000-000000000002');

-- Mark encounter 101 as hidden from providers via record_shares AND placed in patient vault
INSERT INTO public.record_shares (patient_id, resource_type, resource_id, share_state) VALUES
  ('96000000-0000-0000-0000-0000000000b1', 'encounter', '96000000-0000-0000-0000-000000000101', 'hidden');

INSERT INTO public.vault_items (patient_id, resource_type, resource_id) VALUES
  ('96000000-0000-0000-0000-0000000000b1', 'encounter', '96000000-0000-0000-0000-000000000101');

-- Vital at T-3d
INSERT INTO public.observations (id, patient_id, organization_id, encounter_id, status, code_system, code_code, code_display, value_type, value_quantity, value_unit, effective_time) VALUES
  ('96000000-0000-0000-0000-000000000201', '96000000-0000-0000-0000-0000000000b1', '96000000-0000-0000-0000-0000000000f1',
   '96000000-0000-0000-0000-000000000102', 'final', 'http://loinc.org', '8480-6', 'Systolic blood pressure', 'quantity', 128, 'mmHg', now() - interval '3 days');

-- Lab order + critical lab result at T-2d
INSERT INTO public.service_requests (id, patient_id, organization_id, encounter_id, status, intent, code_system, code_code, code_display, priority, fulfillment_actor, authored_on) VALUES
  ('96000000-0000-0000-0000-000000000301', '96000000-0000-0000-0000-0000000000b1', '96000000-0000-0000-0000-0000000000f1',
   '96000000-0000-0000-0000-000000000102', 'completed', 'order', 'http://loinc.org', '24323-8', 'Comprehensive metabolic 2000 panel - Serum or Plasma', 'stat', 'lab', now() - interval '2 days' - interval '2 hours');

INSERT INTO public.diagnostic_reports (id, patient_id, organization_id, service_request_id, status, code_system, code_code, code_display, effective_time, issued_at) VALUES
  ('96000000-0000-0000-0000-000000000401', '96000000-0000-0000-0000-0000000000b1', '96000000-0000-0000-0000-0000000000f3',
   '96000000-0000-0000-0000-000000000301', 'final', 'http://loinc.org', '24323-8', 'Comprehensive metabolic 2000 panel - Serum or Plasma', now() - interval '2 days', now() - interval '2 days');

INSERT INTO public.observations (
  id, patient_id, organization_id, service_request_id, diagnostic_report_id, status,
  code_system, code_code, code_display, value_type, value_quantity, value_unit,
  reference_range_low, reference_range_high, reference_range_unit, interpretation, interpretation_overridden, effective_time
) VALUES (
  '96000000-0000-0000-0000-000000000202', '96000000-0000-0000-0000-0000000000b1', '96000000-0000-0000-0000-0000000000f3',
  '96000000-0000-0000-0000-000000000301', '96000000-0000-0000-0000-000000000401', 'final',
  'http://loinc.org', '2823-3', 'Potassium [Moles/volume] in Serum or Plasma', 'quantity', 6.3, 'mmol/L',
  3.5, 5.1, 'mmol/L', 'HH', false, now() - interval '2 days'
);

-- Prescription + Dispense at T-1d
INSERT INTO public.medication_requests (id, patient_id, organization_id, encounter_id, status, intent, medication_code_system, medication_code_code, medication_code_display, authored_on) VALUES
  ('96000000-0000-0000-0000-000000000501', '96000000-0000-0000-0000-0000000000b1', '96000000-0000-0000-0000-0000000000f1',
   '96000000-0000-0000-0000-000000000102', 'completed', 'order', 'urn:wumi:formulary', 'METF-500', 'Metformin 500mg tablet', now() - interval '1 day' - interval '1 hour');

INSERT INTO public.medication_dispenses (id, patient_id, organization_id, medication_request_id, status, quantity_value, quantity_unit, handed_over_at, dispensed_code_system, dispensed_code_code, dispensed_code_display, fill_number) VALUES
  ('96000000-0000-0000-0000-000000000601', '96000000-0000-0000-0000-0000000000b1', '96000000-0000-0000-0000-0000000000f4',
   '96000000-0000-0000-0000-000000000501', 'completed', 30, 'tablet', now() - interval '1 day', 'urn:wumi:formulary', 'METF-500', 'Metformin 500mg tablet', 1);

-- (1) anon cannot execute either function
SET LOCAL ROLE anon;
SELECT ok(
  NOT has_function_privilege('anon', 'public.api_get_patient_longitudinal_timeline(uuid,uuid,text[],integer,integer)', 'EXECUTE')
  AND NOT has_function_privilege('anon', 'public.get_patient_longitudinal_timeline(uuid)', 'EXECUTE'),
  '(1) anon has no EXECUTE privilege on longitudinal timeline RPCs'
);

-- (2)-(3) Unauthenticated / unauthorized / missing patient -> 0-leak not_authorized
RESET ROLE;
SELECT set_config('request.jwt.claims', '{}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1')$$,
  'P0001', 'not_authenticated',
  '(2) unauthenticated caller raises not_authenticated'
);

RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"96000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1')$$,
  'P0001', 'not_authorized',
  '(3) unauthorized doctor raises not_authorized'
);

SELECT throws_ok(
  $$SELECT public.api_get_patient_longitudinal_timeline('99999999-9999-9999-9999-999999999999')$$,
  'P0001', 'not_authorized',
  '(4) missing patient UUID raises identical not_authorized (0-leak)'
);

-- (5) Category-scoped consent isolation: grant ONLY 'labs' read_only consent to Doctor B
RESET ROLE;
INSERT INTO public.consents (id, patient_id, grantee_type, grantee_user_id, scope, category, status, granted_by, purpose, access_level, created_at) VALUES
  ('96000000-0000-0000-0000-000000000701', '96000000-0000-0000-0000-0000000000b1', 'provider', '96000000-0000-0000-0000-000000000003',
   'category', 'labs', 'active', '96000000-0000-0000-0000-000000000001', 'records.share', 'read_only', now() - interval '6 hours');

SELECT set_config('request.jwt.claims', '{"sub":"96000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT ok(
  (
    WITH res AS (
      SELECT public.api_get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1') AS j
    )
    SELECT (j ->> 'total')::int = 2
       AND (j -> 'access' ->> 'consent_labs')::boolean = true
       AND (j -> 'access' ->> 'consent_encounters')::boolean = false
       AND (j -> 'access' ->> 'consent_prescriptions')::boolean = false
       AND NOT EXISTS (
         SELECT 1 FROM jsonb_array_elements(j -> 'events') ev
         WHERE ev ->> 'category' <> 'labs'
       )
    FROM res
  ),
  '(5) labs-only category consent returns ONLY lab_order and lab_result events (zero cross-category bleed)'
);

-- (6) Lab result includes critical flag and critical_alert metadata
SELECT ok(
  (
    WITH res AS (
      SELECT public.api_get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1', NULL, ARRAY['lab_result']) AS j
    )
    SELECT (j ->> 'total')::int = 1
       AND (j -> 'events' -> 0 -> 'details' ->> 'has_critical')::boolean = true
       AND (j -> 'events' -> 0 -> 'details' -> 'critical_alert' ->> 'status') = 'open'
    FROM res
  ),
  '(6) lab_result event surfaces has_critical=true and live lab_critical_alerts state'
);

-- (7) AUDIT-02: cross-actor read wrote ONE READ row per call on ('patients', v_root) and reset bypass_audit_lock
RESET ROLE;
SELECT ok(
  (SELECT count(*)::int FROM authz.audit_log al
   WHERE al.actor_uid = '96000000-0000-0000-0000-000000000003'
     AND al.table_name = 'patients'
     AND al.row_pk = '96000000-0000-0000-0000-0000000000b1'
     AND al.action = 'READ'
     AND al.new_data ->> 'op' = 'patient_longitudinal_timeline') = 2
  AND COALESCE(current_setting('wumi.bypass_audit_lock', true), 'false') = 'false',
  '(7) AUDIT-02: exactly one READ audit row per cross-actor call and bypass_audit_lock reset to false'
);

-- (8)-(9) Break-glass widens Doctor C to all categories EXCEPT record_shares hidden encounter 101
SELECT set_config('request.jwt.claims', '{"sub":"96000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

RESET ROLE;
SELECT set_config('test.emergency_password', gen_random_uuid()::text, true);
UPDATE auth.users SET encrypted_password = extensions.crypt(current_setting('test.emergency_password'), extensions.gen_salt('bf'))
 WHERE id = '96000000-0000-0000-0000-000000000004';
SET LOCAL ROLE authenticated;
SELECT ok(
  public.api_break_glass_access(
    '96000000-0000-0000-0000-0000000000b1',
    'Emergency department presentation requiring full longitudinal chart review',
    'emergency_treatment',
    '96000000-0000-0000-0000-0000000000f2', current_setting('test.emergency_password')
  ) IS NOT NULL,
  '(8) Doctor C invokes break-glass access'
);

SELECT ok(
  (
    WITH res AS (
      SELECT public.get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1') AS j
    )
    SELECT (j -> 'access' ->> 'break_glass')::boolean = true
       -- Sees routine encounter 102, vital, lab_order, lab_result, prescription, dispense, consent, break_glass (8 events)
       AND (j ->> 'total')::int = 8
       -- Hidden encounter 101 MUST NOT appear!
       AND NOT EXISTS (
         SELECT 1 FROM jsonb_array_elements(j -> 'events') ev
         WHERE ev ->> 'id' = '96000000-0000-0000-0000-000000000101'
       )
       AND position('Sensitive Visit Diagnosis' IN j::text) = 0
    FROM res
  ),
  '(9) break-glass widens get_patient_longitudinal_timeline across all categories while still excluding record_shares hidden item'
);

-- (10) Chronological ordering check: events strictly ordered by occurred_at DESC
SELECT ok(
  (
    WITH res AS (
      SELECT public.get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1') AS j
    ),
    evs AS (
      SELECT ord, (ev ->> 'occurred_at')::timestamptz AS ts
      FROM res, jsonb_array_elements(j -> 'events') WITH ORDINALITY AS t(ev, ord)
    )
    SELECT NOT EXISTS (
      SELECT 1 FROM evs a JOIN evs b ON b.ord = a.ord + 1
      WHERE a.ts < b.ts
    )
  ),
  '(10) events are strictly ordered chronologically (occurred_at DESC)'
);

-- (11) Pagination & limit clamping check
SELECT ok(
  (
    WITH res AS (
      SELECT public.api_get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1', NULL, NULL, 2, 1) AS j
    )
    SELECT (j ->> 'total')::int = 8
       AND (j ->> 'limit')::int = 2
       AND (j ->> 'offset')::int = 1
       AND jsonb_array_length(j -> 'events') = 2
    FROM res
  ),
  '(11) pagination returns exact total with sliced page of 2 events at offset 1'
);

-- (12) Consent events include both consents and break_glass_grants metadata
SELECT ok(
  (
    WITH res AS (
      SELECT public.api_get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1', NULL, ARRAY['consent']) AS j
    )
    SELECT (j ->> 'total')::int = 2
       AND EXISTS (SELECT 1 FROM jsonb_array_elements(j -> 'events') ev WHERE ev -> 'details' ->> 'kind' = 'consent' AND ev -> 'details' ->> 'access_level' = 'read_only')
       AND EXISTS (SELECT 1 FROM jsonb_array_elements(j -> 'events') ev WHERE ev -> 'details' ->> 'kind' = 'break_glass' AND ev -> 'details' ->> 'reason_code' = 'emergency_treatment')
    FROM res
  ),
  '(12) consent category includes both consent and break_glass events with access_level and reason_code'
);

-- (13) Patient self sees vaulted encounter 101 MASKED when vault is locked
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"96000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT ok(
  (
    WITH res AS (
      SELECT public.get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1') AS j
    )
    SELECT (j -> 'access' ->> 'is_self')::boolean = true
       AND (j -> 'access' ->> 'vault_unlocked')::boolean = false
       AND (j ->> 'total')::int = 9
       AND EXISTS (
         SELECT 1 FROM jsonb_array_elements(j -> 'events') ev
         WHERE ev ->> 'id' = '96000000-0000-0000-0000-000000000101'
           AND (ev ->> 'is_vaulted')::boolean = true
           AND (ev ->> 'title') = 'Protected record'
       )
       AND position('Sensitive Visit Diagnosis' IN j::text) = 0
    FROM res
  ),
  '(13) patient self sees vaulted encounter masked as Protected record while vault is locked'
);

-- (14) Once vault is unlocked (live vault_grant), patient self sees full unmasked encounter 101
RESET ROLE;
INSERT INTO public.vault_grants (patient_id, expires_at) VALUES
  ('96000000-0000-0000-0000-0000000000b1', now() + interval '10 minutes');

SELECT set_config('request.jwt.claims', '{"sub":"96000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT ok(
  (
    WITH res AS (
      SELECT public.get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1') AS j
    )
    SELECT (j -> 'access' ->> 'vault_unlocked')::boolean = true
       AND EXISTS (
         SELECT 1 FROM jsonb_array_elements(j -> 'events') ev
         WHERE ev ->> 'id' = '96000000-0000-0000-0000-000000000101'
           AND (ev ->> 'is_vaulted')::boolean = false
           AND (ev ->> 'title') = 'Sensitive Visit Diagnosis'
       )
    FROM res
  ),
  '(14) unlocking patient vault reveals unmasked title for vaulted encounter'
);

-- (15) Patient self-read did NOT write a cross-actor READ audit row
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM authz.audit_log al
   WHERE al.actor_uid = '96000000-0000-0000-0000-000000000001'
     AND al.table_name = 'patients'
     AND al.action = 'READ'
     AND al.new_data ->> 'op' = 'patient_longitudinal_timeline'),
  0,
  '(15) patient self-reads do not emit cross-actor READ audit rows'
);

-- (16) Rate-limit coverage gate passes with 0214 installed
SELECT lives_ok(
  $$SELECT authz.rate_limit_coverage_gate()$$,
  '(16) authz.rate_limit_coverage_gate() passes'
);

-- (17) D135: a revoked grant reads "Consent revoked" and names the clinician it was granted to.
RESET ROLE;
UPDATE public.consents SET status = 'revoked', revoked_at = now()
 WHERE id = '96000000-0000-0000-0000-000000000701';
INSERT INTO public.profiles (id, display_name) VALUES ('96000000-0000-0000-0000-000000000003', 'Dr. Timeline B')
  ON CONFLICT (id) DO UPDATE SET display_name = excluded.display_name;
SELECT set_config('request.jwt.claims', '{"sub":"96000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  EXISTS (
    SELECT 1 FROM jsonb_array_elements(
      public.api_get_patient_longitudinal_timeline('96000000-0000-0000-0000-0000000000b1', NULL, ARRAY['consent']) -> 'events') ev
     WHERE ev ->> 'id' = '96000000-0000-0000-0000-000000000701'
       AND ev ->> 'title' = 'Consent revoked'
       AND ev ->> 'facility_name' = 'Dr. Timeline B'),
  '(17) D135: revoked grant is titled Consent revoked and carries the clinician name'
);

SELECT * FROM finish();
ROLLBACK;
