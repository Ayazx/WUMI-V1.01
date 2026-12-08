-- 20261206000253 laboratory governance suite: analyzer/interval policy approval,
-- specimen accession/rejection/recollect lineage, signed corrections with critical
-- re-evaluation, legacy attestation, and duplicate-safe accession charges.
-- Every person, facility, analyzer, interval and limit below is SYNTHETIC test data,
-- chosen only to exercise the rules. None of it is clinical guidance.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(77);

-- ── Fixtures ────────────────────────────────────────────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-000000000000','c2530000-0000-0000-0000-0000000000a1','authenticated','authenticated','lab253-tech@test.wumi',
     extensions.crypt('LabTech9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','c2530000-0000-0000-0000-0000000000a2','authenticated','authenticated','lab253-director@test.wumi',
     extensions.crypt('LabDir9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','c2530000-0000-0000-0000-0000000000b9','authenticated','authenticated','lab253-other@test.wumi',
     extensions.crypt('LabOther9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','c2530000-0000-0000-0000-0000000000d1','authenticated','authenticated','lab253-doc@test.wumi', NULL),
  ('00000000-0000-0000-0000-000000000000','c2530000-0000-0000-0000-0000000000c1','authenticated','authenticated','lab253-pat@test.wumi', NULL);
UPDATE authz.user_coarse_roles SET status = 'active' WHERE user_id::text LIKE 'c2530000-%';

INSERT INTO public.facilities (id, name, type) VALUES
  ('c2530000-0000-0000-0000-0000000000f1', 'Synthetic ordering clinic', 'clinic'),
  ('c2530000-0000-0000-0000-0000000000f2', 'Synthetic performing lab', 'lab'),
  ('c2530000-0000-0000-0000-0000000000f3', 'Synthetic other lab', 'lab');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('c2530000-0000-0000-0000-0000000000a1', 'c2530000-0000-0000-0000-0000000000f2', 'lab_technician'),
  ('c2530000-0000-0000-0000-0000000000a2', 'c2530000-0000-0000-0000-0000000000f2', 'lab_admin'),
  ('c2530000-0000-0000-0000-0000000000b9', 'c2530000-0000-0000-0000-0000000000f3', 'lab_admin'),
  ('c2530000-0000-0000-0000-0000000000d1', 'c2530000-0000-0000-0000-0000000000f1', 'doctor');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('c2530000-0000-0000-0000-0000000000b1', 'c2530000-0000-0000-0000-0000000000c1', authz.issue_app_id(), 'Synthetic', 'Lab Patient', 'female', '1980-03-03');
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('c2530000-0000-0000-0000-0000000000e1', 'c2530000-0000-0000-0000-0000000000b1', 'c2530000-0000-0000-0000-0000000000f1',
   'in-progress', 'AMB', now(), 'c2530000-0000-0000-0000-0000000000d1');
INSERT INTO public.service_requests (id, patient_id, organization_id, encounter_id, status, intent, code_system, code_code,
  code_display, priority, fulfillment_actor, accepted_by, accepted_by_org, accepted_at) VALUES
  ('c2530000-0000-0000-0000-000000000501','c2530000-0000-0000-0000-0000000000b1','c2530000-0000-0000-0000-0000000000f1',
   'c2530000-0000-0000-0000-0000000000e1','active','order','http://loinc.org','2345-7','Glucose [Mass/volume] in Serum or Plasma',
   'routine','lab','c2530000-0000-0000-0000-0000000000a1','c2530000-0000-0000-0000-0000000000f2',now()),
  ('c2530000-0000-0000-0000-000000000502','c2530000-0000-0000-0000-0000000000b1','c2530000-0000-0000-0000-0000000000f1',
   'c2530000-0000-0000-0000-0000000000e1','active','order','http://loinc.org','2345-7','Glucose [Mass/volume] in Serum or Plasma',
   'routine','lab','c2530000-0000-0000-0000-0000000000a1','c2530000-0000-0000-0000-0000000000f2',now()),
  ('c2530000-0000-0000-0000-000000000503','c2530000-0000-0000-0000-0000000000b1','c2530000-0000-0000-0000-0000000000f1',
   'c2530000-0000-0000-0000-0000000000e1','active','order','http://loinc.org','2345-7','Glucose [Mass/volume] in Serum or Plasma',
   'stat','lab','c2530000-0000-0000-0000-0000000000a1','c2530000-0000-0000-0000-0000000000f2',now());
-- A released report (amendment target) and an in-progress report (billing path).
INSERT INTO public.diagnostic_reports (id, patient_id, organization_id, service_request_id, status, code_system, code_code,
  code_display, issued_at) VALUES
  ('c2530000-0000-0000-0000-000000000601','c2530000-0000-0000-0000-0000000000b1','c2530000-0000-0000-0000-0000000000f2',
   'c2530000-0000-0000-0000-000000000501','final','http://loinc.org','2345-7','Glucose [Mass/volume] in Serum or Plasma',now()),
  ('c2530000-0000-0000-0000-000000000602','c2530000-0000-0000-0000-0000000000b1','c2530000-0000-0000-0000-0000000000f2',
   'c2530000-0000-0000-0000-000000000502','preliminary','http://loinc.org','2345-7','Glucose [Mass/volume] in Serum or Plasma',NULL),
  ('c2530000-0000-0000-0000-000000000603','c2530000-0000-0000-0000-0000000000b1','c2530000-0000-0000-0000-0000000000f2',
   'c2530000-0000-0000-0000-000000000503','preliminary','http://loinc.org','2345-7','Glucose [Mass/volume] in Serum or Plasma',NULL);
INSERT INTO public.observations (id, patient_id, organization_id, service_request_id, diagnostic_report_id, status, code_system,
  code_code, code_display, value_type, value_quantity, value_unit, reference_range_low, reference_range_high, reference_range_unit,
  interpretation) VALUES
  ('c2530000-0000-0000-0000-000000000701','c2530000-0000-0000-0000-0000000000b1','c2530000-0000-0000-0000-0000000000f2',
   'c2530000-0000-0000-0000-000000000501','c2530000-0000-0000-0000-000000000601','final','http://loinc.org','2345-7',
   'Glucose [Mass/volume] in Serum or Plasma','quantity',100,'mg/dL',70,99,'mg/dL','H'),
  ('c2530000-0000-0000-0000-000000000702','c2530000-0000-0000-0000-0000000000b1','c2530000-0000-0000-0000-0000000000f2',
   'c2530000-0000-0000-0000-000000000502','c2530000-0000-0000-0000-000000000602','preliminary','http://loinc.org','2345-7',
   'Glucose [Mass/volume] in Serum or Plasma','quantity',88,'mg/dL',70,99,'mg/dL','N');

-- ── 1-3: client boundaries ──────────────────────────────────────────────────────────────
SELECT ok(NOT has_table_privilege('authenticated', 'authz.lab_analyzer_policies', 'SELECT'), 'clients cannot read policies directly');
SELECT ok(NOT has_table_privilege('authenticated', 'authz.lab_accession_charges', 'INSERT'), 'clients cannot post charges directly');
SELECT ok(NOT has_function_privilege('anon', 'public.api_amend_lab_report(uuid,uuid,text,text,jsonb,uuid,text)', 'EXECUTE'), 'anonymous callers cannot amend reports');

-- ── 4-20: analyzer and interval policy governance ──────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT is(public.api_list_lab_analyzer_policies('c2530000-0000-0000-0000-0000000000f2') ->> 'status', 'unconfigured',
  'a lab without an approved policy reports unconfigured');
SELECT throws_ok($$SELECT public.api_propose_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2','2345-7','Synthetic analyzer','Synthetic method','Serum','mg/dL','adult','all',70,99,NULL,80,400,now() - interval '1 hour','c2530000-0000-0000-0000-000000001001')$$,
  'P0001', 'invalid_policy', 'a critical limit inside the reference interval is refused');
SELECT throws_ok($$SELECT public.api_propose_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2','2345-7','Synthetic analyzer','Synthetic method','Serum','mg/dL','adult','all',99,70,NULL,NULL,NULL,now() - interval '1 hour','c2530000-0000-0000-0000-000000001002')$$,
  'P0001', 'invalid_policy', 'an inverted reference interval is refused');
SELECT throws_ok($$SELECT public.api_propose_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2','99999-9','Synthetic analyzer','Synthetic method','Serum','mg/dL','adult','all',70,99,NULL,NULL,NULL,now() - interval '1 hour','c2530000-0000-0000-0000-000000001003')$$,
  'P0001', 'unknown_analyte', 'an unknown LOINC analyte is refused');
SELECT set_config('t.p1', public.api_propose_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2','2345-7','Synthetic analyzer','Synthetic method','Serum','mg/dL','adult','all',70,99,'Synthetic decision note for test only',40,400,now() - interval '1 hour','c2530000-0000-0000-0000-000000001004') ->> 'policy_id', true);
SELECT is(public.api_propose_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2','2345-7','Synthetic analyzer','Synthetic method','Serum','mg/dL','adult','all',70,99,'Synthetic decision note for test only',40,400,now() - interval '1 hour','c2530000-0000-0000-0000-000000001004') ->> 'policy_id',
  current_setting('t.p1'), 'a retried proposal replays');
SELECT is(public.api_list_lab_analyzer_policies('c2530000-0000-0000-0000-0000000000f2') ->> 'status', 'unconfigured',
  'a proposal is not in force until approved');
SELECT throws_ok(format($$SELECT public.api_approve_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2',%L,'LabTech9!')$$, current_setting('t.p1')),
  'P0001', 'not_authorized', 'a technician cannot approve an interval policy');
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
SELECT throws_ok(format($$SELECT public.api_approve_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2',%L,'wrong')$$, current_setting('t.p1')),
  'P0001', 'reauth_required', 'approval requires a fresh step-up');
SELECT is(public.api_approve_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2',current_setting('t.p1')::uuid,'LabDir9!') ->> 'ok',
  'true', 'the laboratory director approves the proposal');
SELECT is(public.api_list_lab_analyzer_policies('c2530000-0000-0000-0000-0000000000f2') ->> 'status', 'configured',
  'an approved policy configures the lab');
SELECT set_config('t.p_self', public.api_propose_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2','2345-7','Synthetic analyzer','Synthetic method','Plasma','mg/dL','pediatric','all',60,90,NULL,NULL,NULL,now() - interval '1 hour','c2530000-0000-0000-0000-000000001005') ->> 'policy_id', true);
SELECT throws_ok(format($$SELECT public.api_approve_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2',%L,'LabDir9!')$$, current_setting('t.p_self')),
  'P0001', 'approver_must_differ', 'a director cannot approve their own proposal');
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_list_lab_analyzer_policies('c2530000-0000-0000-0000-0000000000f2')$$,
  'P0001', 'not_authorized', 'another lab cannot read this lab policy');
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000d1","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_list_lab_analyzer_policies('c2530000-0000-0000-0000-0000000000f2')$$,
  'P0001', 'not_authorized', 'an ordering clinician cannot manage lab policy');
-- A new version supersedes the old one atomically.
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT set_config('t.p2', public.api_propose_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2','2345-7','Synthetic analyzer','Synthetic method v2','Serum','mg/dL','adult','all',70,99,NULL,50,450,now() - interval '1 hour','c2530000-0000-0000-0000-000000001006') ->> 'policy_id', true);
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
SELECT is(public.api_approve_lab_analyzer_policy('c2530000-0000-0000-0000-0000000000f2',current_setting('t.p2')::uuid,'LabDir9!') ->> 'superseded_policy_id',
  current_setting('t.p1'), 'approving a new version retires the one it replaces');
-- D104 (…0301): result entry applies the approved critical limits (50–450 mg/dL), not only amendments.
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT set_config('t.o_hh', public.api_upsert_result_observation('c2530000-0000-0000-0000-000000000503','c2530000-0000-0000-0000-000000000603',
  'http://loinc.org','2345-7',NULL,'quantity',480,NULL,NULL,NULL,NULL,NULL,NULL,'mg/dL',70,99,'mg/dL')::text, true);
RESET ROLE;
SELECT is((SELECT interpretation FROM public.observations WHERE id = current_setting('t.o_hh')::uuid), 'HH',
  'a value beyond the approved critical high is flagged critical when it is entered');
SET LOCAL ROLE authenticated;
SELECT public.api_upsert_result_observation('c2530000-0000-0000-0000-000000000503','c2530000-0000-0000-0000-000000000603',
  'http://loinc.org','2345-7',NULL,'quantity',200,NULL,NULL,NULL,NULL,NULL,NULL,'mg/dL',70,99,'mg/dL');
RESET ROLE;
SELECT is((SELECT interpretation FROM public.observations WHERE id = current_setting('t.o_hh')::uuid), 'H',
  'a high value inside the critical limits stays an ordinary high');
RESET ROLE;
SELECT ok((SELECT retired_at IS NOT NULL FROM authz.lab_analyzer_policies WHERE id = current_setting('t.p1')::uuid), 'the superseded policy is retired, not deleted');
SELECT ok((SELECT ref_low = 70 AND ref_high = 99 AND critical_low = 40 AND critical_high = 400
  AND decision_limit_note = 'Synthetic decision note for test only' FROM authz.lab_analyzer_policies WHERE id = current_setting('t.p1')::uuid),
  'reference interval, decision limit and critical limits are stored as distinct facts');
SELECT throws_ok(format($$UPDATE authz.lab_analyzer_policies SET critical_low = 1 WHERE id = %L$$, current_setting('t.p2')),
  'P0001', 'lab_lineage_immutable', 'approved limits cannot be edited in place');
SELECT throws_ok(format($$DELETE FROM authz.lab_analyzer_policies WHERE id = %L$$, current_setting('t.p1')),
  'P0001', 'lab_lineage_immutable', 'policy history cannot be deleted');

-- ── 21-33: accession, rejection and recollect lineage ───────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT set_config('t.s1', public.api_accession_lab_specimen('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000501','SYN-ACC-0001','Serum',now() - interval '1 hour','c2530000-0000-0000-0000-000000002001') ->> 'specimen_id', true);
SELECT is(public.api_accession_lab_specimen('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000501','SYN-ACC-0001','Serum',now() - interval '1 hour','c2530000-0000-0000-0000-000000002001') ->> 'specimen_id',
  current_setting('t.s1'), 'a retried accession replays');
SELECT throws_ok($$SELECT public.api_accession_lab_specimen('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000502','SYN-ACC-0001','Serum',now() - interval '1 hour','c2530000-0000-0000-0000-000000002002')$$,
  'P0001', 'duplicate_accession', 'one barcode identifies one specimen per lab');
SELECT throws_ok($$SELECT public.api_accession_lab_specimen('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000501','SYN-ACC-0001','Serum',now() - interval '2 hours','c2530000-0000-0000-0000-000000002001')$$,
  'P0001', 'request_conflict', 'a reused accession request with different details is refused');
SELECT throws_ok(format($$SELECT public.api_accession_lab_specimen('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000501','SYN-ACC-0002','Serum',now(),'c2530000-0000-0000-0000-000000002003',%L)$$, current_setting('t.s1')),
  'P0001', 'recollect_lineage_invalid', 'a recollection needs a specimen marked for recollection');
SELECT throws_ok(format($$SELECT public.api_reject_lab_specimen('c2530000-0000-0000-0000-0000000000f2',%L,'other',true,'n/a')$$, current_setting('t.s1')),
  'P0001', 'invalid_argument', 'an uncoded rejection requires a documented reason');
SELECT is(public.api_reject_lab_specimen('c2530000-0000-0000-0000-0000000000f2',current_setting('t.s1')::uuid,'hemolyzed',true) ->> 'status',
  'recollect_requested', 'a rejected specimen can request recollection');
SELECT throws_ok(format($$SELECT public.api_reject_lab_specimen('c2530000-0000-0000-0000-0000000000f2',%L,'clotted',false)$$, current_setting('t.s1')),
  'P0001', 'specimen_transition_invalid', 'a closed specimen cannot be rejected again for a new reason');
SELECT set_config('t.s2', public.api_accession_lab_specimen('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000501','SYN-ACC-0002','Serum',now(),'c2530000-0000-0000-0000-000000002004',current_setting('t.s1')::uuid) ->> 'specimen_id', true);
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(public.api_list_lab_specimens('c2530000-0000-0000-0000-0000000000f2') -> 'specimens') s
  WHERE s ->> 'id' = current_setting('t.s1') AND s ->> 'replaced_by_specimen_id' = current_setting('t.s2')),
  'the recollection lineage links the replacement specimen');
SELECT throws_ok(format($$SELECT public.api_accession_lab_specimen('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000501','SYN-ACC-0003','Serum',now(),'c2530000-0000-0000-0000-000000002005',%L)$$, current_setting('t.s1')),
  'P0001', 'recollect_lineage_invalid', 'a specimen is replaced at most once');
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_accession_lab_specimen('c2530000-0000-0000-0000-0000000000f3','c2530000-0000-0000-0000-000000000501','SYN-ACC-0009','Serum',now(),'c2530000-0000-0000-0000-000000002009')$$,
  'P0001', 'not_authorized', 'a lab cannot accession an order it does not hold');
SELECT throws_ok($$SELECT public.api_list_lab_specimens('c2530000-0000-0000-0000-0000000000f2')$$,
  'P0001', 'not_authorized', 'another lab cannot read this specimen log');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM public.notifications WHERE recipient_uid = 'c2530000-0000-0000-0000-0000000000d1'
  AND kind = 'lab_recollect_requested' AND title NOT ILIKE '%glucose%'), 'the orderer is told to recollect without result content');
SELECT throws_ok(format($$UPDATE authz.lab_specimens SET accession_barcode = 'SYN-CHANGED' WHERE id = %L$$, current_setting('t.s2')),
  'P0001', 'specimen_transition_invalid', 'specimen identity cannot be rewritten');

-- ── 34-50: signed corrections with critical re-evaluation ──────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','corrected','Synthetic transcription error corrected','[{"observation_id":"c2530000-0000-0000-0000-000000000701","value_quantity":30}]','c2530000-0000-0000-0000-000000003001','LabTech9!')$$,
  'P0001', 'not_authorized', 'a technician cannot sign a correction');
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f3','c2530000-0000-0000-0000-000000000601','corrected','Synthetic transcription error corrected','[{"observation_id":"c2530000-0000-0000-0000-000000000701","value_quantity":30}]','c2530000-0000-0000-0000-000000003001','LabOther9!')$$,
  'P0001', 'not_authorized', 'another lab cannot correct this report');
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000602','corrected','Synthetic transcription error corrected','[{"observation_id":"c2530000-0000-0000-0000-000000000702","value_quantity":30}]','c2530000-0000-0000-0000-000000003002','LabDir9!')$$,
  'P0001', 'report_not_amendable', 'an unreleased report is edited, not amended');
SELECT throws_ok($$SELECT public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','final','Synthetic transcription error corrected','[{"observation_id":"c2530000-0000-0000-0000-000000000701","value_quantity":30}]','c2530000-0000-0000-0000-000000003003','LabDir9!')$$,
  'P0001', 'invalid_argument', 'only amended or corrected are amendment states');
SELECT throws_ok($$SELECT public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','corrected','Synthetic transcription error corrected','[{"observation_id":"c2530000-0000-0000-0000-000000000701","value_quantity":30}]','c2530000-0000-0000-0000-000000003004','wrong')$$,
  'P0001', 'reauth_required', 'a correction requires a fresh signature');
SELECT throws_ok($$SELECT public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','corrected','Synthetic transcription error corrected','[{"observation_id":"c2530000-0000-0000-0000-000000000701","value_quantity":100}]','c2530000-0000-0000-0000-000000003005','LabDir9!')$$,
  'P0001', 'amendment_changes_nothing', 'a correction must change a value');
SELECT throws_ok($$SELECT public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','corrected','Synthetic transcription error corrected','[{"observation_id":"c2530000-0000-0000-0000-000000000702","value_quantity":30}]','c2530000-0000-0000-0000-000000003006','LabDir9!')$$,
  'P0001', 'observation_not_amendable', 'a correction cannot reach into another report');
SELECT set_config('t.a1', public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','corrected','Synthetic transcription error corrected','[{"observation_id":"c2530000-0000-0000-0000-000000000701","value_quantity":30}]','c2530000-0000-0000-0000-000000003007','LabDir9!')::text, true);
SELECT is(current_setting('t.a1')::jsonb ->> 'critical', 'true', 'a corrected value below the approved critical limit is critical');
SELECT is(public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','corrected','Synthetic transcription error corrected','[{"observation_id":"c2530000-0000-0000-0000-000000000701","value_quantity":30}]','c2530000-0000-0000-0000-000000003007','LabDir9!') ->> 'amendment_id',
  current_setting('t.a1')::jsonb ->> 'amendment_id', 'a retried correction replays the same lineage entry');
SELECT throws_ok($$SELECT public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','corrected','Synthetic transcription error corrected','[{"observation_id":"c2530000-0000-0000-0000-000000000701","value_quantity":31}]','c2530000-0000-0000-0000-000000003007','LabDir9!')$$,
  'P0001', 'request_conflict', 'a reused correction request with a new value is refused');
RESET ROLE;
SELECT is((SELECT interpretation || '/' || status FROM public.observations WHERE id = 'c2530000-0000-0000-0000-000000000701'), 'LL/corrected',
  'the observation carries the corrected value and its re-evaluated flag');
SELECT is((SELECT status FROM public.diagnostic_reports WHERE id = 'c2530000-0000-0000-0000-000000000601'), 'corrected',
  'the report version moves to corrected');
SELECT is((SELECT count(*)::int FROM public.lab_critical_alerts WHERE diagnostic_report_id = 'c2530000-0000-0000-0000-000000000601' AND status <> 'acknowledged'), 1,
  'the correction raises a critical alert');
SELECT ok((SELECT amendment_seq = 1 AND prior_status = 'final' AND changed_observation_ids = ARRAY['c2530000-0000-0000-0000-000000000701'::uuid]
  AND critical_alert_id IS NOT NULL FROM authz.lab_report_amendments WHERE id = (current_setting('t.a1')::jsonb ->> 'amendment_id')::uuid),
  'lineage records sequence, prior version, changed results and the alert');
SELECT throws_ok($$UPDATE authz.lab_report_amendments SET new_status = 'amended'$$,
  'P0001', 'lab_lineage_immutable', 'amendment lineage cannot be rewritten');
SELECT throws_ok($$DELETE FROM authz.lab_report_amendments$$,
  'P0001', 'lab_lineage_immutable', 'amendment lineage cannot be deleted');
SELECT ok(EXISTS (SELECT 1 FROM public.notifications WHERE recipient_uid = 'c2530000-0000-0000-0000-0000000000d1'
  AND kind = 'lab_report_corrected' AND title NOT ILIKE '%30%'), 'the orderer learns a newer version exists, without content');
-- The clinician acknowledges, then a later correction crosses the upper limit: a new alert.
SELECT set_config('t.alert', (SELECT a.id::text FROM public.lab_critical_alerts a WHERE a.diagnostic_report_id = 'c2530000-0000-0000-0000-000000000601'), true);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000d1","role":"authenticated"}', true);
SELECT public.api_acknowledge_critical_result(
  current_setting('t.alert')::uuid,
  'c2530000-0000-0000-0000-0000000000f1', 'Synthetic call-back completed and plan documented');
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
SELECT is(public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','corrected','Synthetic second correction of the same value','[{"observation_id":"c2530000-0000-0000-0000-000000000701","value_quantity":500}]','c2530000-0000-0000-0000-000000003008','LabDir9!') ->> 'amendment_seq',
  '2', 'a second correction extends the version chain');
SELECT is(public.api_amend_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','amended','Synthetic third version within limits','[{"observation_id":"c2530000-0000-0000-0000-000000000701","value_quantity":90}]','c2530000-0000-0000-0000-000000003009','LabDir9!') ->> 'critical',
  'false', 'a value back inside the critical limits is not critical');
SELECT is(jsonb_array_length(public.api_list_lab_report_lineage('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601') #> '{detail,amendments}'), 3,
  'the lineage viewer shows every signed version');
SELECT is(public.api_list_lab_report_lineage('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601') #>> '{detail,amendments,0,reason}',
  'Synthetic transcription error corrected', 'the signing lab can read the decrypted reason');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.lab_critical_alerts WHERE diagnostic_report_id = 'c2530000-0000-0000-0000-000000000601'), 2,
  'a correction after acknowledgement opens a new critical alert');
SELECT is((SELECT interpretation FROM public.observations WHERE id = 'c2530000-0000-0000-0000-000000000701'), 'N',
  'the policy interval re-evaluates the flag on every version');

-- ── 51-55: legacy attestation ───────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_attest_legacy_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','Too short','c2530000-0000-0000-0000-000000004001','LabDir9!')$$,
  'P0001', 'invalid_argument', 'an attestation must state what was verified');
SELECT throws_ok($$SELECT public.api_attest_legacy_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000602','Synthetic: values verified against the originating instrument log','c2530000-0000-0000-0000-000000004002','LabDir9!')$$,
  'P0001', 'report_not_released', 'an unreleased report cannot be attested');
SELECT is(public.api_attest_legacy_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','Synthetic: values verified against the originating instrument log','c2530000-0000-0000-0000-000000004003','LabDir9!') ->> 'validation_status',
  'originating_lab_validated', 'a signed attestation marks the report validated');
SELECT throws_ok($$SELECT public.api_attest_legacy_lab_report('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000601','Synthetic: values verified against the originating instrument log','c2530000-0000-0000-0000-000000004004','LabDir9!')$$,
  'P0001', 'already_attested', 'one report has one attestation');
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(public.api_list_lab_report_lineage('c2530000-0000-0000-0000-0000000000f2') -> 'reports') r
  WHERE r ->> 'id' = 'c2530000-0000-0000-0000-000000000601' AND r ->> 'validation_status' = 'originating_lab_validated'),
  'only an explicit attestation shows the validated state');

-- ── 56-64: accession billing ────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT set_config('t.s3', public.api_accession_lab_specimen('c2530000-0000-0000-0000-0000000000f2','c2530000-0000-0000-0000-000000000502','SYN-ACC-0100','Serum',now() - interval '1 hour','c2530000-0000-0000-0000-000000002100') ->> 'specimen_id', true);
SELECT throws_ok(format($$SELECT public.api_post_lab_accession_charge('c2530000-0000-0000-0000-0000000000f2',%L,1500,'PKR','c2530000-0000-0000-0000-000000005001')$$, current_setting('t.s3')),
  'P0001', 'not_authorized', 'a technician cannot post charges');
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
SELECT throws_ok(format($$SELECT public.api_post_lab_accession_charge('c2530000-0000-0000-0000-0000000000f2',%L,1500,'PKR','c2530000-0000-0000-0000-000000005001')$$, current_setting('t.s3')),
  'P0001', 'specimen_not_billable', 'a specimen without a released result is not billable');
SELECT throws_ok(format($$SELECT public.api_post_lab_accession_charge('c2530000-0000-0000-0000-0000000000f2',%L,1500,'PKR','c2530000-0000-0000-0000-000000005002')$$, current_setting('t.s1')),
  'P0001', 'specimen_not_billable', 'a rejected specimen is never billed');
RESET ROLE;
UPDATE public.observations SET status = 'final' WHERE id = 'c2530000-0000-0000-0000-000000000702';
UPDATE public.diagnostic_reports SET status = 'final', issued_at = now() WHERE id = 'c2530000-0000-0000-0000-000000000602';
SELECT is((SELECT status FROM authz.lab_specimens WHERE id = current_setting('t.s3')::uuid), 'completed',
  'releasing the report completes its specimen');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
SELECT set_config('t.c1', public.api_post_lab_accession_charge('c2530000-0000-0000-0000-0000000000f2',current_setting('t.s3')::uuid,1500,'PKR','c2530000-0000-0000-0000-000000005003') ->> 'charge_id', true);
SELECT is(public.api_post_lab_accession_charge('c2530000-0000-0000-0000-0000000000f2',current_setting('t.s3')::uuid,1500,'PKR','c2530000-0000-0000-0000-000000005003') ->> 'charge_id',
  current_setting('t.c1'), 'a retried charge replays');
SELECT throws_ok(format($$SELECT public.api_post_lab_accession_charge('c2530000-0000-0000-0000-0000000000f2',%L,1500,'PKR','c2530000-0000-0000-0000-000000005004')$$, current_setting('t.s3')),
  'P0001', 'duplicate_accession_charge', 'the same accession cannot be billed twice');
SELECT is(public.api_change_lab_accession_charge_status('c2530000-0000-0000-0000-0000000000f2',current_setting('t.c1')::uuid,'reversed','Synthetic partner dispute upheld') ->> 'status',
  'reversed', 'a posted charge can be reversed with a reason');
SELECT throws_ok(format($$SELECT public.api_change_lab_accession_charge_status('c2530000-0000-0000-0000-0000000000f2',%L,'rejected','Synthetic second status change')$$, current_setting('t.c1')),
  'P0001', 'charge_already_closed', 'a closed charge does not change again');
SELECT is(public.api_list_lab_accession_charges('c2530000-0000-0000-0000-0000000000f2') -> 'posted_totals', '{}'::jsonb,
  'reversed charges leave the posted total');
RESET ROLE;
SELECT throws_ok(format($$UPDATE authz.lab_accession_charges SET amount = 1 WHERE id = %L$$, current_setting('t.c1')),
  'P0001', 'lab_charge_immutable', 'a charge amount cannot be rewritten');

-- D108 (…0302): readers of a corrected report see what changed; others see nothing.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
SELECT ok(jsonb_array_length(public.api_list_report_corrections(ARRAY['c2530000-0000-0000-0000-000000000601']::uuid[]) -> 'corrections') >= 1,
  'the patient sees the corrections to their own report');
SELECT ok((public.api_list_report_corrections(ARRAY['c2530000-0000-0000-0000-000000000601']::uuid[]) -> 'corrections' -> 0 -> 'changes') IS NOT NULL,
  'each correction carries the changed values');
SELECT set_config('request.jwt.claims', '{"sub":"c2530000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT is(jsonb_array_length(public.api_list_report_corrections(ARRAY['c2530000-0000-0000-0000-000000000601']::uuid[]) -> 'corrections'), 0,
  'an unrelated lab sees no corrections');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
