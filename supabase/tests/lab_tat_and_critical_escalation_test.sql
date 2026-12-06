-- 20261201000211_lab_tat_and_critical_escalation.sql pgTAP test suite:
-- api_set_lab_safety_policy, trg_observations_flag_critical auto-flagging HH,
-- api_list_critical_results (clinical vs lab projection), api_acknowledge_critical_result
-- (min length + idempotency), and api_get_lab_tat_report (metrics + no patient PII).

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(20);

-- Fixtures (prefix 93...)
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000', '93000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'lt_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '93000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'lt_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '93000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'lt_labtech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '93000000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'lt_pat@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('93000000-0000-0000-0000-0000000000f1', 'Lab TAT Ordering Clinic', 'clinic'),
  ('93000000-0000-0000-0000-0000000000f2', 'Lab TAT Diagnostic Lab',  'lab');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('93000000-0000-0000-0000-000000000001', '93000000-0000-0000-0000-0000000000f1', 'clinic_admin'),
  ('93000000-0000-0000-0000-000000000002', '93000000-0000-0000-0000-0000000000f1', 'doctor'),
  ('93000000-0000-0000-0000-000000000003', '93000000-0000-0000-0000-0000000000f2', 'lab_technician');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('93000000-0000-0000-0000-0000000000b1', '93000000-0000-0000-0000-000000000004', authz.issue_app_id(), 'SecretName', 'CriticalPat', 'female', '1984-06-12');

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('93000000-0000-0000-0000-0000000000e1', '93000000-0000-0000-0000-0000000000b1', '93000000-0000-0000-0000-0000000000f1',
   'in-progress', 'AMB', now() - interval '2 hours', '93000000-0000-0000-0000-000000000002');

-- (1) Doctor without staff.manage cannot update lab safety policy
SELECT set_config('request.jwt.claims', '{"sub":"93000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_set_lab_safety_policy('93000000-0000-0000-0000-0000000000f1', 20)$$,
  'P0001', 'not_authorized',
  '(1) doctor without staff.manage cannot call api_set_lab_safety_policy'
);

-- (2) Clinic admin configures custom policy; out-of-range fails with invalid_policy
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"93000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_set_lab_safety_policy('93000000-0000-0000-0000-0000000000f1', 2)$$,
  'P0001', 'invalid_policy',
  '(2) critical_ack_minutes < 5 raises invalid_policy'
);

SELECT ok(
  (
    WITH r AS (
      SELECT public.api_set_lab_safety_policy(
        '93000000-0000-0000-0000-0000000000f1',
        p_critical_ack_minutes := 20,
        p_tat_target_stat_minutes := 45
      ) AS j
    )
    SELECT (j ->> 'critical_ack_minutes')::int = 20
       AND (j ->> 'tat_target_stat_minutes')::int = 45
    FROM r
  ),
  '(3) clinic_admin configures lab_safety_policies cleanly'
);

-- Create STAT lab order (breached: ordered 90m ago, released 15m ago -> TAT 75m > 45m target)
-- and insert HH Potassium observation -> trg_observations_flag_critical auto-flags alert!
RESET ROLE;
INSERT INTO public.service_requests (
  id, patient_id, organization_id, encounter_id, status, intent,
  code_system, code_code, code_display, priority, fulfillment_actor,
  authored_on, accepted_by, accepted_by_org, accepted_at
) VALUES (
  '93000000-0000-0000-0000-000000000501',
  '93000000-0000-0000-0000-0000000000b1',
  '93000000-0000-0000-0000-0000000000f1',
  '93000000-0000-0000-0000-0000000000e1',
  'completed', 'order',
  'http://loinc.org', '24323-8', 'Comprehensive metabolic 2000 panel - Serum or Plasma',
  'stat', 'lab',
  now() - interval '90 minutes',
  '93000000-0000-0000-0000-000000000003', '93000000-0000-0000-0000-0000000000f2',
  now() - interval '80 minutes'
);

INSERT INTO public.diagnostic_reports (
  id, patient_id, organization_id, service_request_id, status,
  code_system, code_code, code_display,
  collected_at, effective_time, issued_at
) VALUES (
  '93000000-0000-0000-0000-000000000601',
  '93000000-0000-0000-0000-0000000000b1',
  '93000000-0000-0000-0000-0000000000f2',
  '93000000-0000-0000-0000-000000000501',
  'final',
  'http://loinc.org', '24323-8', 'Comprehensive metabolic 2000 panel - Serum or Plasma',
  now() - interval '60 minutes', now() - interval '20 minutes', now() - interval '15 minutes'
);

-- Draft HH observation must NOT raise an alert yet
INSERT INTO public.observations (
  id, patient_id, organization_id, service_request_id, diagnostic_report_id,
  status, code_system, code_code, code_display,
  value_type, value_quantity, value_unit,
  reference_range_low, reference_range_high, reference_range_unit,
  interpretation, interpretation_overridden
) VALUES (
  '93000000-0000-0000-0000-000000000701',
  '93000000-0000-0000-0000-0000000000b1',
  '93000000-0000-0000-0000-0000000000f2',
  '93000000-0000-0000-0000-000000000501',
  '93000000-0000-0000-0000-000000000601',
  'preliminary', 'http://loinc.org', '2823-3', 'Potassium [Moles/volume] in Serum or Plasma',
  'quantity', 6.5, 'mmol/L', 3.5, 5.1, 'mmol/L',
  'HH', false
);

-- (4) Preliminary observation does NOT trigger a critical alert
SELECT is(
  (SELECT count(*)::int FROM public.lab_critical_alerts WHERE diagnostic_report_id = '93000000-0000-0000-0000-000000000601'),
  0,
  '(4) preliminary HH observation does not raise a lab_critical_alerts row'
);

-- Finalize the observation -> trigger raises open alert
UPDATE public.observations SET status = 'final' WHERE id = '93000000-0000-0000-0000-000000000701';

-- (5) Trigger auto-flagged an open alert owned by the ordering clinic
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.lab_critical_alerts a
    WHERE a.diagnostic_report_id = '93000000-0000-0000-0000-000000000601'
      AND a.organization_id = '93000000-0000-0000-0000-0000000000f1'
      AND a.lab_organization_id = '93000000-0000-0000-0000-0000000000f2'
      AND a.status = 'open'
      AND a.critical_count = 1
  ),
  '(5) finalizing HH observation auto-creates an open lab_critical_alerts row for the ordering clinic'
);

SELECT set_config('test.alert_id',
  (SELECT id::text FROM public.lab_critical_alerts WHERE diagnostic_report_id = '93000000-0000-0000-0000-000000000601' LIMIT 1),
  true);

-- (6) Lab technician sees the alert via lab_organization_id, WITHOUT clinical critical_values or patient_name
SELECT set_config('request.jwt.claims', '{"sub":"93000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT ok(
  (
    WITH r AS (
      SELECT public.api_list_critical_results('93000000-0000-0000-0000-0000000000f2', 'pending', 50) AS j
    )
    SELECT (j ->> 'count')::int = 1
       AND (j -> 'items' -> 0 -> 'patient_name') = 'null'::jsonb
       AND (j -> 'items' -> 0 -> 'critical_values') = 'null'::jsonb
    FROM r
  ),
  '(6) lab technician lists alert for its lab without receiving clinical patient_name or critical_values'
);

-- (7) Lab technician cannot acknowledge a clinical alert
SELECT throws_ok(
  $$SELECT public.api_acknowledge_critical_result(current_setting('test.alert_id')::uuid, '93000000-0000-0000-0000-0000000000f1', 'Called patient and started emergency potassium lowering protocol.')$$,
  'P0001', 'not_authorized',
  '(7) lab technician cannot acknowledge critical alert'
);

-- Switch to ordering clinic doctor
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"93000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

-- (8) Ordering clinic doctor sees patient_name AND critical_values
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_list_critical_results('93000000-0000-0000-0000-0000000000f1', 'pending', 50) AS j
    )
    SELECT (j ->> 'count')::int = 1
       AND (j -> 'items' -> 0 ->> 'patient_name') = 'SecretName CriticalPat'
       AND jsonb_array_length(j -> 'items' -> 0 -> 'critical_values') = 1
       AND (j -> 'items' -> 0 -> 'critical_values' -> 0 ->> 'interpretation') = 'HH'
    FROM r
  ),
  '(8) ordering clinic doctor sees patient_name and critical_values in api_list_critical_results'
);

SELECT throws_ok(
  $$SELECT public.api_record_critical_result_follow_up(
    '93000000-0000-0000-0000-0000000000f1', current_setting('test.alert_id')::uuid, NULL, 'Attempt before acknowledgement')$$,
  'P0001', 'critical_follow_up_changed', 'follow-up requires an acknowledged alert and matching receipt time'
);

-- (9) Short action_taken (< 10 chars) refused
SELECT throws_ok(
  $$SELECT public.api_acknowledge_critical_result(current_setting('test.alert_id')::uuid, '93000000-0000-0000-0000-0000000000f1', 'noted')$$,
  'P0001', 'action_required',
  '(9) acknowledgment action shorter than 10 chars raises action_required'
);

-- (10) Valid acknowledgment closes the alert
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_acknowledge_critical_result(
        current_setting('test.alert_id')::uuid,
        '93000000-0000-0000-0000-0000000000f1',
        'Contacted patient immediately; referred to ER for IV calcium gluconate and ECG.'
      ) AS j
    )
    SELECT (j ->> 'acknowledged')::boolean = true
       AND (j ->> 'already_acknowledged')::boolean = false
       AND (j ->> 'within_window')::boolean = true
    FROM r
  ),
  '(10) valid api_acknowledge_critical_result marks alert acknowledged'
);

-- (11) Second acknowledgment is idempotent (already_acknowledged = true)
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_acknowledge_critical_result(
        current_setting('test.alert_id')::uuid,
        '93000000-0000-0000-0000-0000000000f1',
        'Duplicate tap should not fail or overwrite'
      ) AS j
    )
    SELECT (j ->> 'acknowledged')::boolean = true
       AND (j ->> 'already_acknowledged')::boolean = true
    FROM r
  ),
  '(11) duplicate api_acknowledge_critical_result returns already_acknowledged=true idempotently'
);

SELECT set_config('test.acked_at',
  public.api_list_critical_follow_up_queue('93000000-0000-0000-0000-0000000000f1') #>> '{items,0,acknowledged_at}', true);
SELECT is(
  public.api_list_critical_follow_up_queue('93000000-0000-0000-0000-0000000000f1') #>> '{items,0,follow_up_recorded_at}',
  NULL::text, 'acknowledgement does not record clinical follow-up'
);
SELECT is(public.api_record_critical_result_follow_up(
  '93000000-0000-0000-0000-0000000000f1', current_setting('test.alert_id')::uuid, current_setting('test.acked_at')::timestamptz,
  'Reviewed synthetic result and confirmed handover to the receiving team.') ->> 'recorded', 'true', 'ordering clinician records the action');
SELECT is(public.api_record_critical_result_follow_up(
  '93000000-0000-0000-0000-0000000000f1', current_setting('test.alert_id')::uuid, current_setting('test.acked_at')::timestamptz,
  'Duplicate must never replace the signed-off action.') ->> 'already_recorded', 'true', 'replayed follow-up is idempotent');
SELECT is(
  public.api_list_critical_follow_up_queue('93000000-0000-0000-0000-0000000000f1') #>> '{items,0,follow_up_action}',
  'Reviewed synthetic result and confirmed handover to the receiving team.', 'ordering clinician reads the original action'
);
SELECT set_config('request.jwt.claims', '{"sub":"93000000-0000-0000-0000-000000000003","role":"authenticated"}', true);
SELECT is(
  public.api_list_critical_follow_up_queue('93000000-0000-0000-0000-0000000000f2') #>> '{items,0,follow_up_action}',
  NULL::text, 'laboratory sees follow-up state without the clinical action text'
);
SELECT set_config('request.jwt.claims', '{"sub":"93000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- (12) TAT report computes accurate metrics (1 stat order, 75m TAT > 45m target -> breached) and contains ZERO patient PII
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_get_lab_tat_report('93000000-0000-0000-0000-0000000000f1', 14) AS j
    )
    SELECT (j -> 'summary' ->> 'orders')::int = 1
       AND (j -> 'summary' ->> 'released')::int = 1
       AND (j -> 'summary' ->> 'breached')::int = 1
       AND (j -> 'critical' ->> 'flagged')::int = 1
       AND (j -> 'critical' ->> 'acknowledged')::int = 1
       AND position('SecretName' IN j::text) = 0
       AND position('CriticalPat' IN j::text) = 0
    FROM r
  ),
  '(12) api_get_lab_tat_report computes TAT/breach/critical metrics with zero patient PII'
);

-- (13) Patient cannot call api_get_lab_tat_report
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"93000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_get_lab_tat_report('93000000-0000-0000-0000-0000000000f1', 14)$$,
  'P0001', 'not_authorized',
  '(13) patient cannot call api_get_lab_tat_report'
);

-- (14) Cron job wumi-critical-result-escalation is scheduled
RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'wumi-critical-result-escalation'),
  '(14) pg_cron job wumi-critical-result-escalation is registered'
);

SELECT * FROM finish();
ROLLBACK;
