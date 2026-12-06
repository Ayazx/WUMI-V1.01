-- 20261206000259 autonomous automation workers suite (A04, A09, A11, A12, A14, A18).
-- Every person, facility, patient, laboratory and value below is SYNTHETIC test data.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(62);

-- ── Fixtures ────────────────────────────────────────────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','c2590000-0000-0000-0000-0000000000a1','authenticated','authenticated','aw259-admin@example.invalid'),
  ('00000000-0000-0000-0000-000000000000','c2590000-0000-0000-0000-0000000000a2','authenticated','authenticated','aw259-hadmin@example.invalid'),
  ('00000000-0000-0000-0000-000000000000','c2590000-0000-0000-0000-0000000000d1','authenticated','authenticated','aw259-doc@example.invalid'),
  ('00000000-0000-0000-0000-000000000000','c2590000-0000-0000-0000-0000000000b1','authenticated','authenticated','aw259-nurse@example.invalid'),
  ('00000000-0000-0000-0000-000000000000','c2590000-0000-0000-0000-0000000000a9','authenticated','authenticated','aw259-other@example.invalid'),
  ('00000000-0000-0000-0000-000000000000','c2590000-0000-0000-0000-0000000000c1','authenticated','authenticated','aw259-pat@example.invalid');
UPDATE authz.user_coarse_roles SET status = 'active' WHERE user_id::text LIKE 'c2590000-%';

INSERT INTO public.facilities (id, name, type, timezone) VALUES
  ('c2590000-0000-0000-0000-0000000000f1', 'Synthetic automation clinic 259', 'clinic', 'Asia/Karachi'),
  ('c2590000-0000-0000-0000-0000000000f2', 'Synthetic other clinic 259', 'clinic', 'Asia/Karachi');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('c2590000-0000-0000-0000-0000000000a1', 'c2590000-0000-0000-0000-0000000000f1', 'clinic_admin'),
  ('c2590000-0000-0000-0000-0000000000a2', 'c2590000-0000-0000-0000-0000000000f1', 'hospital_admin'),
  ('c2590000-0000-0000-0000-0000000000d1', 'c2590000-0000-0000-0000-0000000000f1', 'doctor'),
  ('c2590000-0000-0000-0000-0000000000b1', 'c2590000-0000-0000-0000-0000000000f1', 'nurse'),
  ('c2590000-0000-0000-0000-0000000000a9', 'c2590000-0000-0000-0000-0000000000f2', 'clinic_admin');
INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('c2590000-0000-0000-0000-0000000000e0', 'c2590000-0000-0000-0000-0000000000d1', 'Synthetic', 'Dentist');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('c2590000-0000-0000-0000-0000000000e9', 'c2590000-0000-0000-0000-0000000000c1', authz.issue_app_id(),
   'Synthetic', 'Automation Patient', 'other', '1990-04-01');

-- A09: one breached alert, one inside its window, one breached at another facility.
INSERT INTO public.diagnostic_reports (id, patient_id, status, organization_id) VALUES
  ('c2590000-0000-0000-0000-000000000d01', 'c2590000-0000-0000-0000-0000000000e9', 'final', 'c2590000-0000-0000-0000-0000000000f1'),
  ('c2590000-0000-0000-0000-000000000d02', 'c2590000-0000-0000-0000-0000000000e9', 'final', 'c2590000-0000-0000-0000-0000000000f1'),
  ('c2590000-0000-0000-0000-000000000d03', 'c2590000-0000-0000-0000-0000000000e9', 'final', 'c2590000-0000-0000-0000-0000000000f2');
INSERT INTO public.lab_critical_alerts (id, diagnostic_report_id, patient_id, organization_id, flagged_at, ack_due_at, next_escalation_at) VALUES
  ('c2590000-0000-0000-0000-000000000a01', 'c2590000-0000-0000-0000-000000000d01', 'c2590000-0000-0000-0000-0000000000e9',
   'c2590000-0000-0000-0000-0000000000f1', now() - interval '2 hours', now() - interval '90 minutes', now() - interval '90 minutes'),
  ('c2590000-0000-0000-0000-000000000a02', 'c2590000-0000-0000-0000-000000000d02', 'c2590000-0000-0000-0000-0000000000e9',
   'c2590000-0000-0000-0000-0000000000f1', now() - interval '5 minutes', now() + interval '25 minutes', now() + interval '25 minutes'),
  ('c2590000-0000-0000-0000-000000000a03', 'c2590000-0000-0000-0000-000000000d03', 'c2590000-0000-0000-0000-0000000000e9',
   'c2590000-0000-0000-0000-0000000000f2', now() - interval '2 hours', now() - interval '90 minutes', now() - interval '90 minutes');

-- A04: an overdue recall, a recall not yet due, and a lab case due within 24 hours.
INSERT INTO public.service_catalog (id, organization_id, code, display, category, unit_price) VALUES
  ('c2590000-0000-0000-0000-000000000501', 'c2590000-0000-0000-0000-0000000000f1', 'SYN259-FILL', 'Synthetic filling', 'procedure', 1000);
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, period_end, recorded_by) VALUES
  ('c2590000-0000-0000-0000-000000000e01', 'c2590000-0000-0000-0000-0000000000e9', 'c2590000-0000-0000-0000-0000000000f1',
   'finished', 'AMB', now() - interval '20 days', now() - interval '20 days', 'c2590000-0000-0000-0000-0000000000d1');
INSERT INTO public.dental_stages (id, organization_id, patient_id, encounter_id, service_id, service_label, tooth, surface,
                                  price, currency, request_id, created_by, recall_due, recall_owner_id) VALUES
  ('c2590000-0000-0000-0000-000000000601', 'c2590000-0000-0000-0000-0000000000f1', 'c2590000-0000-0000-0000-0000000000e9',
   'c2590000-0000-0000-0000-000000000e01', 'c2590000-0000-0000-0000-000000000501', 'Synthetic filling', '16', 'occlusal',
   1000, 'PKR', gen_random_uuid(), 'c2590000-0000-0000-0000-0000000000d1',
   (now() AT TIME ZONE 'Asia/Karachi')::date - 10, 'c2590000-0000-0000-0000-0000000000d1'),
  ('c2590000-0000-0000-0000-000000000602', 'c2590000-0000-0000-0000-0000000000f1', 'c2590000-0000-0000-0000-0000000000e9',
   'c2590000-0000-0000-0000-000000000e01', 'c2590000-0000-0000-0000-000000000501', 'Synthetic filling', '17', 'occlusal',
   1000, 'PKR', gen_random_uuid(), 'c2590000-0000-0000-0000-0000000000d1',
   (now() AT TIME ZONE 'Asia/Karachi')::date + 10, 'c2590000-0000-0000-0000-0000000000d1');
INSERT INTO public.dental_resources (id, organization_id, kind, label) VALUES
  ('c2590000-0000-0000-0000-000000000701', 'c2590000-0000-0000-0000-0000000000f1', 'chair', 'Synthetic chair'),
  ('c2590000-0000-0000-0000-000000000702', 'c2590000-0000-0000-0000-0000000000f1', 'assistant', 'Synthetic assistant');
INSERT INTO public.appointments (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone) VALUES
  ('c2590000-0000-0000-0000-000000000703', 'c2590000-0000-0000-0000-0000000000e9', 'c2590000-0000-0000-0000-0000000000f1',
   'c2590000-0000-0000-0000-0000000000e0', 'fulfilled',
   timestamp '2026-01-05 10:00' AT TIME ZONE 'Asia/Karachi', timestamp '2026-01-05 10:30' AT TIME ZONE 'Asia/Karachi', 'Asia/Karachi');
INSERT INTO public.dental_reservations (id, organization_id, practitioner_id, chair_id, assistant_id, occupied, chair_occupied, active) VALUES
  ('c2590000-0000-0000-0000-000000000703', 'c2590000-0000-0000-0000-0000000000f1', 'c2590000-0000-0000-0000-0000000000e0',
   'c2590000-0000-0000-0000-000000000701', 'c2590000-0000-0000-0000-000000000702',
   tstzrange(timestamp '2026-01-05 10:00' AT TIME ZONE 'Asia/Karachi', timestamp '2026-01-05 10:30' AT TIME ZONE 'Asia/Karachi'),
   tstzrange(timestamp '2026-01-05 10:00' AT TIME ZONE 'Asia/Karachi', timestamp '2026-01-05 10:30' AT TIME ZONE 'Asia/Karachi'),
   true);
INSERT INTO public.dental_lab_cases (id, organization_id, appointment_id, laboratory, reference, status, due_at, original_due_at, request_id, owner_id) VALUES
  ('c2590000-0000-0000-0000-000000000801', 'c2590000-0000-0000-0000-0000000000f1', 'c2590000-0000-0000-0000-000000000703',
   'Synthetic dental lab', 'SYN259-CASE', 'dispatched', now() + interval '6 hours', now() + interval '6 hours',
   gen_random_uuid(), 'c2590000-0000-0000-0000-0000000000d1');

-- A11: one handoff unaddressed for 30 hours, one only 1 hour old.
INSERT INTO authz.comms_handoff_queue (id, facility_id, channel, reason_code, caller_ref_hash, created_at) VALUES
  ('c2590000-0000-0000-0000-000000000901', 'c2590000-0000-0000-0000-0000000000f1', 'whatsapp', 'missed_call',
   'synthetic-hash-259-a', now() - interval '30 hours'),
  ('c2590000-0000-0000-0000-000000000902', 'c2590000-0000-0000-0000-0000000000f1', 'voice', 'missed_call',
   'synthetic-hash-259-b', now() - interval '1 hour');

-- A12/A14: signed consultations with a valid, a missing and an impossible followUpDate.
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, period_end, recorded_by) VALUES
  ('c2590000-0000-0000-0000-000000000e11', 'c2590000-0000-0000-0000-0000000000e9', 'c2590000-0000-0000-0000-0000000000f1',
   'finished', 'AMB', now() - interval '2 hours', now() - interval '1 hour', 'c2590000-0000-0000-0000-0000000000d1'),
  ('c2590000-0000-0000-0000-000000000e12', 'c2590000-0000-0000-0000-0000000000e9', 'c2590000-0000-0000-0000-0000000000f1',
   'finished', 'AMB', now() - interval '2 hours', now() - interval '1 hour', 'c2590000-0000-0000-0000-0000000000d1'),
  ('c2590000-0000-0000-0000-000000000e13', 'c2590000-0000-0000-0000-0000000000e9', 'c2590000-0000-0000-0000-0000000000f1',
   'finished', 'AMB', now() - interval '2 hours', now() - interval '1 hour', 'c2590000-0000-0000-0000-0000000000d1');
INSERT INTO authz.consultation_documents (encounter_id, document_cipher, recorded_by)
SELECT v.enc, authz.encrypt_phi_bound(jsonb_build_object('version', 1, 'template', 'chronic-followup', 'fields', v.fields)::text,
         'consultation|' || v.enc::text || '|c2590000-0000-0000-0000-0000000000e9'),
       'c2590000-0000-0000-0000-0000000000d1'
FROM (VALUES
  ('c2590000-0000-0000-0000-000000000e11'::uuid, jsonb_build_array(
     jsonb_build_object('key', 'followUp', 'label', 'Follow-up action and reason', 'value', 'Synthetic review'),
     jsonb_build_object('key', 'followUpOwner', 'label', 'Follow-up owner', 'value', 'Synthetic owner'),
     jsonb_build_object('key', 'followUpDate', 'label', 'Follow-up due date',
                        'value', to_char((now() AT TIME ZONE 'Asia/Karachi')::date + 5, 'YYYY-MM-DD')))),
  ('c2590000-0000-0000-0000-000000000e12'::uuid, jsonb_build_array(
     jsonb_build_object('key', 'advice', 'label', 'Advice', 'value', 'Synthetic advice'))),
  ('c2590000-0000-0000-0000-000000000e13'::uuid, jsonb_build_array(
     jsonb_build_object('key', 'followUpDate', 'label', 'Follow-up due date', 'value', '2026-02-30')))
) AS v(enc, fields);

-- A18: a lapsed override, a stale active hold, and a facility unfrozen two hours ago.
INSERT INTO public.medication_requests (id, patient_id, organization_id, status, intent) VALUES
  ('c2590000-0000-0000-0000-000000000b01', 'c2590000-0000-0000-0000-0000000000e9', 'c2590000-0000-0000-0000-0000000000f1', 'active', 'order'),
  ('c2590000-0000-0000-0000-000000000b02', 'c2590000-0000-0000-0000-0000000000e9', 'c2590000-0000-0000-0000-0000000000f1', 'active', 'order');
INSERT INTO public.medication_safety_holds (id, medication_request_id, patient_id, organization_id, status, findings, result_digest,
  placed_by, placed_at, override_coded_reason, override_reason_cipher, overridden_by, overridden_at, override_expires_at) VALUES
  ('c2590000-0000-0000-0000-000000000c01', 'c2590000-0000-0000-0000-000000000b01', 'c2590000-0000-0000-0000-0000000000e9',
   'c2590000-0000-0000-0000-0000000000f1', 'overridden', '[]', 'synthetic-digest-1', 'c2590000-0000-0000-0000-0000000000d1',
   now() - interval '3 hours', 'prescriber_confirmed', authz.encrypt_phi('Synthetic reason'), 'c2590000-0000-0000-0000-0000000000d1',
   now() - interval '2 hours', now() - interval '105 minutes');
INSERT INTO public.medication_safety_holds (id, medication_request_id, patient_id, organization_id, status, findings, result_digest,
  placed_by, placed_at) VALUES
  ('c2590000-0000-0000-0000-000000000c02', 'c2590000-0000-0000-0000-000000000b02', 'c2590000-0000-0000-0000-0000000000e9',
   'c2590000-0000-0000-0000-0000000000f1', 'active', '[]', 'synthetic-digest-2', 'c2590000-0000-0000-0000-0000000000d1',
   now() - interval '2 days');
INSERT INTO public.facility_freezes (id, organization_id, frozen, reason, frozen_by, frozen_at, unfrozen_at, unfrozen_by) VALUES
  ('c2590000-0000-0000-0000-000000000f01', 'c2590000-0000-0000-0000-0000000000f1', false, 'Synthetic incident drill',
   'c2590000-0000-0000-0000-0000000000a1', now() - interval '5 hours', now() - interval '2 hours', 'c2590000-0000-0000-0000-0000000000a2');

-- ── 1. Shape and privileges ──────────────────────────────────────────────────────
SELECT has_table('authz', 'automation_worker_runs', 'automation_worker_runs exists');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'authz.automation_worker_runs'::regclass),
          'automation_worker_runs has RLS enabled');
SELECT ok(NOT has_table_privilege('authenticated', 'authz.automation_worker_runs', 'SELECT,INSERT,UPDATE,DELETE'),
          'authenticated has no direct access to the run ledger');
SELECT has_function('authz', 'sweep_critical_lab_sla_escalations', ARRAY['uuid', 'boolean'], 'A09 sweeper exists');
SELECT has_function('authz', 'sweep_overdue_dental_recalls_and_handoffs', ARRAY['uuid', 'boolean'], 'A04/A11 sweeper exists');
SELECT has_function('authz', 'sweep_signed_consultation_followups', ARRAY['uuid', 'boolean'], 'A12/A14 sweeper exists');
SELECT has_function('authz', 'sweep_downtime_and_stale_holds', ARRAY['uuid', 'boolean'], 'A18 sweeper exists');
SELECT ok(NOT has_function_privilege('authenticated', 'authz.sweep_critical_lab_sla_escalations(uuid, boolean)', 'EXECUTE'),
          'sweepers are not callable by clients directly');
SELECT ok(NOT has_function_privilege('anon', 'public.api_run_facility_automation_sweep(uuid, text, boolean)', 'EXECUTE'),
          'anon cannot call the sweep RPC');
SELECT ok((SELECT prosrc LIKE '%pg_try_advisory_xact_lock%' FROM pg_proc WHERE oid = 'authz.automation_gate(text, uuid)'::regprocedure),
          'every sweep is gated by pg_try_advisory_xact_lock');
SELECT ok(EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'wumi-automation-sweep'), 'hourly autonomous sweep is scheduled');
SELECT is((SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname IN ('authz', 'public') AND p.proname IN (
             'sweep_critical_lab_sla_escalations', 'sweep_overdue_dental_recalls_and_handoffs',
             'sweep_signed_consultation_followups', 'sweep_downtime_and_stale_holds',
             'api_run_facility_automation_sweep', 'api_list_automation_worker_runs')
             AND p.prosecdef AND p.proconfig @> ARRAY['search_path=""']),
          6, 'sweepers and RPCs are SECURITY DEFINER with an empty search_path');

-- ── 2. Non-admin callers are rejected ───────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{}', true);
SELECT throws_ok($$SELECT public.api_run_facility_automation_sweep('c2590000-0000-0000-0000-0000000000f1', 'all', true)$$,
  'P0001', 'not_authorized', 'unauthenticated sweep fails closed');
SELECT set_config('request.jwt.claims', '{"sub":"c2590000-0000-0000-0000-0000000000b1","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_run_facility_automation_sweep('c2590000-0000-0000-0000-0000000000f1', 'all', true)$$,
  'P0001', 'not_authorized', 'nurse cannot run a sweep');
SELECT throws_ok($$SELECT public.api_list_automation_worker_runs('c2590000-0000-0000-0000-0000000000f1')$$,
  'P0001', 'not_authorized', 'nurse cannot read the run history');
SELECT set_config('request.jwt.claims', '{"sub":"c2590000-0000-0000-0000-0000000000d1","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_run_facility_automation_sweep('c2590000-0000-0000-0000-0000000000f1', 'all', false)$$,
  'P0001', 'not_authorized', 'doctor cannot run a sweep');
SELECT set_config('request.jwt.claims', '{"sub":"c2590000-0000-0000-0000-0000000000a9","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_run_facility_automation_sweep('c2590000-0000-0000-0000-0000000000f1', 'all', true)$$,
  'P0001', 'not_authorized', 'an admin of another facility cannot sweep this one');
SELECT set_config('request.jwt.claims', '{"sub":"c2590000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_run_facility_automation_sweep('c2590000-0000-0000-0000-0000000000f1', 'everything', true)$$,
  'P0001', 'invalid_argument', 'unknown job is refused');
SELECT throws_ok($$SELECT public.api_run_facility_automation_sweep(NULL, 'all', true)$$,
  'P0001', 'not_authorized', 'a person cannot sweep every facility at once');

-- ── 3. Dry run: counts what it would do, writes nothing but its ledger rows ─────
CREATE TEMP TABLE r259 (n text PRIMARY KEY, body jsonb NOT NULL) ON COMMIT DROP;
GRANT ALL ON r259 TO authenticated;
INSERT INTO r259 VALUES ('dry', public.api_run_facility_automation_sweep('c2590000-0000-0000-0000-0000000000f1', 'all', true));
CREATE TEMP VIEW runs259 AS
  SELECT r.n, x.value AS run FROM r259 r, jsonb_array_elements(r.body -> 'runs') AS x(value);
GRANT SELECT ON runs259 TO authenticated;

SELECT is((SELECT count(*)::int FROM runs259 WHERE n = 'dry' AND run ->> 'status' = 'succeeded'), 4,
  'dry run: all four jobs succeed');
SELECT is((SELECT (run ->> 'items_acted')::int FROM runs259 WHERE n = 'dry' AND run ->> 'job' = 'critical_lab_sla'), 1,
  'dry run: exactly one SLA-breached critical alert would escalate');
SELECT is((SELECT (run ->> 'items_acted')::int FROM runs259 WHERE n = 'dry' AND run ->> 'job' = 'dental_recalls_and_handoffs'), 3,
  'dry run: overdue recall, at-risk lab case and stale handoff would get tasks');
SELECT is((SELECT (run ->> 'items_acted')::int FROM runs259 WHERE n = 'dry' AND run ->> 'job' = 'consultation_followups'), 1,
  'dry run: one signed consultation would get a follow-up task');
SELECT is((SELECT (run ->> 'items_acted')::int FROM runs259 WHERE n = 'dry' AND run ->> 'job' = 'downtime_and_stale_holds'), 3,
  'dry run: two holds and one downtime reconcile would get tasks');
RESET ROLE;
SELECT is((SELECT status || ':' || escalation_level FROM public.lab_critical_alerts WHERE id = 'c2590000-0000-0000-0000-000000000a01'),
  'open:0', 'dry run: the breached alert is untouched');
SELECT is((SELECT count(*)::int FROM authz.operational_follow_up_tasks WHERE facility_id = 'c2590000-0000-0000-0000-0000000000f1'), 0,
  'dry run: zero follow-up tasks written');
SELECT is((SELECT count(*)::int FROM public.notifications WHERE resource_id = 'c2590000-0000-0000-0000-000000000d01'), 0,
  'dry run: zero notifications written');
SELECT is((SELECT count(*)::int FROM authz.audit_log WHERE new_data ->> 'op' = 'automation_sla_escalation'), 0,
  'dry run: zero escalation audit entries written');
SELECT is((SELECT count(*)::int FROM authz.automation_worker_runs
           WHERE facility_id = 'c2590000-0000-0000-0000-0000000000f1' AND dry_run AND trigger_source = 'manual'
             AND triggered_by = 'c2590000-0000-0000-0000-0000000000a1'), 4,
  'dry run: four immutable ledger rows attributed to the admin');

-- ── 4. Real run ─────────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2590000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
INSERT INTO r259 VALUES ('real', public.api_run_facility_automation_sweep('c2590000-0000-0000-0000-0000000000f1', 'all', false));
SELECT is((SELECT count(*)::int FROM runs259 WHERE n = 'real' AND run ->> 'status' = 'succeeded'), 4,
  'real run: all four jobs succeed');
SELECT is((SELECT sum((run ->> 'items_acted')::int)::int FROM runs259 WHERE n = 'real'), 8,
  'real run: acted on exactly what the dry run predicted');
RESET ROLE;
SELECT is((SELECT status || ':' || escalation_level FROM public.lab_critical_alerts WHERE id = 'c2590000-0000-0000-0000-000000000a01'),
  'escalated:1', 'real run: SLA-breached critical alert moved open -> escalated');
SELECT ok((SELECT next_escalation_at > now() FROM public.lab_critical_alerts WHERE id = 'c2590000-0000-0000-0000-000000000a01'),
  'real run: the next escalation is scheduled per facility policy');
SELECT is((SELECT status FROM public.lab_critical_alerts WHERE id = 'c2590000-0000-0000-0000-000000000a02'), 'open',
  'real run: alert inside its SLA window stays open');
SELECT is((SELECT status FROM public.lab_critical_alerts WHERE id = 'c2590000-0000-0000-0000-000000000a03'), 'open',
  'real run: another facility''s alert is untouched');
SELECT is((SELECT count(*)::int FROM public.notifications WHERE resource_id = 'c2590000-0000-0000-0000-000000000d01'
             AND kind = 'result_critical_escalation' AND recipient_uid = 'c2590000-0000-0000-0000-0000000000d1'), 1,
  'real run: the facility doctor is notified once');
SELECT is((SELECT count(*)::int FROM authz.audit_log WHERE row_pk = 'c2590000-0000-0000-0000-000000000a01'
             AND new_data ->> 'op' = 'automation_sla_escalation' AND new_data ->> 'contract' = 'A09'), 1,
  'real run: escalation audit entry written');
SELECT is((SELECT assigned_to FROM authz.operational_follow_up_tasks
           WHERE source_type = 'dental_recall' AND source_id = 'c2590000-0000-0000-0000-000000000601'),
  'c2590000-0000-0000-0000-0000000000d1'::uuid, 'A04: overdue recall task goes to the recall owner');
SELECT is((SELECT count(*)::int FROM authz.operational_follow_up_tasks
           WHERE source_type = 'dental_recall' AND source_id = 'c2590000-0000-0000-0000-000000000602'), 0,
  'A04: a recall not yet due gets no task');
SELECT is((SELECT count(*)::int FROM authz.operational_follow_up_tasks
           WHERE source_type = 'lab_followup' AND source_id = 'c2590000-0000-0000-0000-000000000801'), 1,
  'A04: at-risk dental lab case gets a task');
SELECT is((SELECT array_agg(source_id ORDER BY source_id) FROM authz.operational_follow_up_tasks WHERE source_type = 'comms_handoff'),
  ARRAY['c2590000-0000-0000-0000-000000000901'::uuid], 'A11: only the handoff unaddressed for >24h gets a task');
SELECT is((SELECT assigned_to::text || '|' || (due_at = (((now() AT TIME ZONE 'Asia/Karachi')::date + 6)::timestamp AT TIME ZONE 'Asia/Karachi'))::text
           FROM authz.operational_follow_up_tasks
           WHERE source_type = 'consultation_note' AND source_id = 'c2590000-0000-0000-0000-000000000e11'),
  'c2590000-0000-0000-0000-0000000000d1|true', 'A12/A14: signed follow-up task owned by the signer, due end of the followUpDate');
SELECT is((SELECT count(*)::int FROM authz.operational_follow_up_tasks
           WHERE source_type = 'consultation_note' AND source_id IN ('c2590000-0000-0000-0000-000000000e12', 'c2590000-0000-0000-0000-000000000e13')), 0,
  'A12/A14: no task without a valid followUpDate');
SELECT is((SELECT count(*)::int FROM authz.operational_follow_up_tasks WHERE source_type = 'pharmacy_hold'), 2,
  'A18: lapsed override and stale hold each get a task');
SELECT is((SELECT assigned_to FROM authz.operational_follow_up_tasks WHERE source_type = 'downtime_reconcile'),
  'c2590000-0000-0000-0000-0000000000a2'::uuid, 'A18: downtime reconcile task goes to whoever lifted the freeze');
SELECT is((SELECT count(*)::int FROM authz.operational_follow_up_tasks
           WHERE facility_id = 'c2590000-0000-0000-0000-0000000000f1' AND created_by IS NULL AND status = 'open'), 7,
  'real run: seven open worker tasks, none attributed to a person');

-- ── 5. Strict idempotency ───────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2590000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
INSERT INTO r259 VALUES ('again', public.api_run_facility_automation_sweep('c2590000-0000-0000-0000-0000000000f1', 'all', false));
SELECT set_config('request.jwt.claims', '{"role":"service_role"}', true);
INSERT INTO r259 VALUES ('scheduler', public.api_run_facility_automation_sweep('c2590000-0000-0000-0000-0000000000f1', 'all', false));
RESET ROLE;
SELECT set_config('request.jwt.claims', '', true);
-- Another facility is frozen mid-incident before the cron tick fires.
INSERT INTO public.facility_freezes (organization_id, frozen, reason, frozen_by) VALUES
  ('c2590000-0000-0000-0000-0000000000f2', true, 'Synthetic incident 259', 'c2590000-0000-0000-0000-0000000000a9');
SELECT ok(public.automation_sweep_tick() >= 8, 'pg_cron tick sweeps every active facility');

SELECT is((SELECT sum((run ->> 'items_acted')::int)::int FROM runs259 WHERE n IN ('again', 'scheduler')), 0,
  'repeat runs by another admin and the scheduler act on nothing');
SELECT is((SELECT count(*)::int FROM authz.operational_follow_up_tasks WHERE facility_id = 'c2590000-0000-0000-0000-0000000000f1'), 7,
  'repeat runs create zero duplicate tasks');
SELECT is((SELECT count(*)::int FROM authz.operational_follow_up_tasks WHERE facility_id = 'c2590000-0000-0000-0000-0000000000f1'),
          (SELECT count(DISTINCT request_id)::int FROM authz.operational_follow_up_tasks WHERE facility_id = 'c2590000-0000-0000-0000-0000000000f1'),
  'every worker task has a distinct deterministic request_id');
SELECT is((SELECT status || ':' || escalation_level FROM public.lab_critical_alerts WHERE id = 'c2590000-0000-0000-0000-000000000a01'),
  'escalated:1', 'repeat runs never double-escalate');
SELECT is((SELECT count(*)::int FROM public.notifications WHERE resource_id = 'c2590000-0000-0000-0000-000000000d01'), 1,
  'repeat runs never re-notify');
SELECT is((SELECT array_agg(DISTINCT trigger_source ORDER BY trigger_source) FROM authz.automation_worker_runs
           WHERE facility_id = 'c2590000-0000-0000-0000-0000000000f1'),
  ARRAY['cron', 'manual', 'scheduler'], 'ledger records cron, scheduler and manual triggers');

-- ── 6. Ledger immutability, frozen facility, failure path ───────────────────────
SELECT throws_ok($$UPDATE authz.automation_worker_runs SET items_acted = 99$$, 'P0001', 'automation_run_immutable',
  'run ledger rows cannot be updated');
SELECT throws_ok($$DELETE FROM authz.automation_worker_runs$$, 'P0001', 'automation_run_immutable',
  'run ledger rows cannot be deleted');

UPDATE public.lab_critical_alerts SET ack_due_at = now() - interval '1 hour'
 WHERE id = 'c2590000-0000-0000-0000-000000000a02';
SELECT is(authz.sweep_critical_lab_sla_escalations('c2590000-0000-0000-0000-0000000000f2', false) ->> 'status', 'skipped_frozen',
  'a frozen facility is skipped');
SELECT is((SELECT status FROM public.lab_critical_alerts WHERE id = 'c2590000-0000-0000-0000-000000000a03'), 'open',
  'nothing is escalated at a frozen facility, by cron or by hand');

-- A document whose cipher cannot be decrypted makes the consultation job fail cleanly.
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, period_end, recorded_by) VALUES
  ('c2590000-0000-0000-0000-000000000e14', 'c2590000-0000-0000-0000-0000000000e9', 'c2590000-0000-0000-0000-0000000000f1',
   'finished', 'AMB', now(), clock_timestamp(), 'c2590000-0000-0000-0000-0000000000d1');
INSERT INTO authz.consultation_documents (encounter_id, document_cipher, recorded_by) VALUES
  ('c2590000-0000-0000-0000-000000000e14', '\x00'::bytea, 'c2590000-0000-0000-0000-0000000000d1');
INSERT INTO r259 VALUES ('fail', jsonb_build_object('runs', jsonb_build_array(
  authz.sweep_signed_consultation_followups('c2590000-0000-0000-0000-0000000000f1', false),
  authz.sweep_critical_lab_sla_escalations('c2590000-0000-0000-0000-0000000000f1', false))));
SELECT ok((SELECT run ->> 'status' = 'failed' AND run ->> 'items_acted' = '0' AND run ->> 'error_code' ~ '^[a-z0-9_]+$'
           FROM runs259 WHERE n = 'fail' AND run ->> 'job' = 'consultation_followups'),
  'a failing job records status failed with a PHI-free error code and no actions');
SELECT is((SELECT run ->> 'status' || ':' || (run ->> 'items_acted') FROM runs259 WHERE n = 'fail' AND run ->> 'job' = 'critical_lab_sla'),
  'succeeded:1', 'one job failing does not block another: the newly breached alert escalates');

-- ── 7. Monitor read model ───────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2590000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
INSERT INTO r259 VALUES ('list', public.api_list_automation_worker_runs('c2590000-0000-0000-0000-0000000000f1'));
SELECT is((SELECT jsonb_array_length(body -> 'jobs') FROM r259 WHERE n = 'list'), 4, 'history lists health for all four jobs');
SELECT is((SELECT j ->> 'last_status' FROM r259, jsonb_array_elements(body -> 'jobs') j
           WHERE n = 'list' AND j ->> 'job' = 'consultation_followups'), 'failed',
  'job health reflects the latest failed run');
SELECT ok((SELECT NOT (body::text ~* 'Automation Patient|Synthetic owner|Synthetic review|synthetic-hash')
           FROM r259 WHERE n = 'list'),
  'run history carries no patient or message content');

SELECT * FROM finish();
ROLLBACK;
