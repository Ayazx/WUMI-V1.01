-- ════════════════════════════════════════════════════════════════════════════
-- Phase-5 Labs Vertical — PUBLISH REPORT gate (LAB-04/AUTH-07, D5-20/34/35) · GREENED 05-08.
-- Flipped from the Wave-0 skip stub (Plan 05-01) now that public.publish_report (…0085) exists.
--
-- publish_report is the highest-stakes cross-actor write in the labs vertical, so EVERY ALLOW is
-- paired with the DENY/bypass it must refuse (DF-49 "test the BYPASS, not the mechanism" —
-- the incident log 2026-07-06). This file OWNS re-auth + authority + the publish gate + the status
-- flips + idempotency; the fan-out COUNT matrix is owned by notifications_test.sql.
--
--   • C10 / AUTH-07 (server re-auth) — publish REQUIRES + SERVER-verifies a recent-reauth proof
--       (p_stepup_password bcrypt-vs auth.users). An ABSENT proof AND a WRONG proof each →
--       reauth_required, BEFORE any write (the DF-49 "server always verifies" step-up …0056/…0065).
--   • AUTHORITY (D5-34) — a lab that does NOT hold the order (not a member of accepted_by_org) →
--       not_authorized, even with its OWN valid re-auth proof (isolates authority from re-auth).
--   • C8 publish gate — a report with 0 typed-value observations AND 0 status='current' attachments
--       → empty_report; a blank auto-seeded observation and a soft-removed ('entered-in-error')
--       attachment BOTH fail to satisfy it; a values-only report AND a file-only report each publish.
--   • STATUS FLIPS — on publish the DiagnosticReport→final(+issued_at), its observations→final, and
--       the ServiceRequest→completed; the report auto-links to the order's part_of encounter (D5-19).
--   • C9 idempotency — a SECOND publish on an already-final report RETURNS {published:false,
--       reason:'already_final'} (RETURN, never RAISE) and does NOT re-fan-out (notification count flat).
--
-- Fixed-UUID cohort (result_entry_test shape + step-up passwords + attachments):
--   5a…01 Lab A tech @ Lab A (5f…01), pw 'CorrectHorse9!' — HOLDS o1/o2/o3 (the publishing actor)
--   5a…02 Lab B tech @ Lab B (5f…02), pw 'LabBSecret9!'   — does NOT hold o1 (authority DENY, own pw)
--   5d…01 ordering DOCTOR @ clinic (5f…09) — recorded_by on the encounter (fan-out provider)
--   5b…01 patient (user 5c…01) · o1 values-only · o2 file-only · o3 empty/soft-removed.
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(33);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures. A bare auth.users insert fires the signup trigger → an ACTIVE user_coarse_roles row.
-- The two lab techs carry a bcrypt encrypted_password (GoTrue shape) so the C10 step-up can verify.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-000000000000','5a000000-0000-0000-0000-000000000001','authenticated','authenticated','pub_labA_tech@test.wumi',
     extensions.crypt('CorrectHorse9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','5a000000-0000-0000-0000-000000000002','authenticated','authenticated','pub_labB_tech@test.wumi',
     extensions.crypt('LabBSecret9!',  extensions.gen_salt('bf')));
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','5d000000-0000-0000-0000-000000000001','authenticated','authenticated','pub_ordering_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','5c000000-0000-0000-0000-000000000001','authenticated','authenticated','pub_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('5f000000-0000-0000-0000-000000000001','Publish Test — Lab A','lab'),
  ('5f000000-0000-0000-0000-000000000002','Publish Test — Lab B','lab'),
  ('5f000000-0000-0000-0000-000000000009','Publish Test — Ordering Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001','lab_technician'),
  ('5a000000-0000-0000-0000-000000000002','5f000000-0000-0000-0000-000000000002','lab_technician'),
  ('5d000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('5b000000-0000-0000-0000-000000000001','5c000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Publish', 'Patient', 'female', '1990-09-09');

-- The ordering provider's encounter (recorded_by resolves the fan-out provider).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('5e000000-0000-0000-0000-000000000001','5b000000-0000-0000-0000-000000000001',
        '5f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),
        '5d000000-0000-0000-0000-000000000001');

-- Three orders, ALL accepted by Lab A (fulfillment_actor='lab'), linked to the ordering encounter.
INSERT INTO public.service_requests
  (id, patient_id, organization_id, encounter_id, status, intent, code_system, code_code, code_display,
   reason_narrative_cipher, fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('55000000-0000-0000-0000-0000000000a1','5b000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','5e000000-0000-0000-0000-000000000001','active','order',
   'http://loinc.org','24323-8','Comprehensive metabolic 2000 panel',
   authz.encrypt_phi('Metabolic workup'),'lab','global','5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001', now() - interval '2 hours'),
  ('55000000-0000-0000-0000-0000000000a2','5b000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','5e000000-0000-0000-0000-000000000001','active','order',
   'http://loinc.org','24331-1','Lipid 1996 panel - Serum or Plasma',
   authz.encrypt_phi('Lipid panel'),'lab','global','5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001', now() - interval '2 hours'),
  ('55000000-0000-0000-0000-0000000000a3','5b000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000009','5e000000-0000-0000-0000-000000000001','active','order',
   'http://loinc.org','58410-2','CBC panel - Blood by Automated count',
   authz.encrypt_phi('CBC'),'lab','global','5a000000-0000-0000-0000-000000000001','5f000000-0000-0000-0000-000000000001', now() - interval '2 hours');
-- FB-D27 (migration 329): a lab report is released only after the lab accessioned a specimen for its order.
INSERT INTO authz.lab_specimens (facility_id, service_request_id, accession_barcode, specimen_type, collected_at, accessioned_by, request_id, request_digest)
SELECT sr.accepted_by_org, sr.id, 'FX-' || right(sr.id::text, 6), 'serum', now(), sr.accepted_by, gen_random_uuid(), 'fixture'
  FROM public.service_requests sr WHERE sr.id::text LIKE '55000000-%' AND sr.fulfillment_actor = 'lab';

-- As Lab A: open the draft report for o1 and enter ONE real numeric result (glucose 88, in-range → N).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.r1',
  public.api_get_or_create_lab_diagnostic_report('55000000-0000-0000-0000-0000000000a1', NULL, NULL, NULL)::text, true);
SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000a1', current_setting('wumi.r1')::uuid,
  'http://loinc.org','1558-6','Glucose','quantity', 88, NULL, NULL, NULL, NULL, NULL, NULL,
  'mg/dL', 70, 99, 'mg/dL', false, NULL, NULL);
-- Draft report r3 for o3 (kept empty for the C8 gate tests).
SELECT set_config('wumi.r3',
  public.api_get_or_create_lab_diagnostic_report('55000000-0000-0000-0000-0000000000a3', NULL, NULL, NULL)::text, true);
RESET ROLE;

-- 1. PRE — r1 is a draft ('registered'), not yet final.
SELECT is(
  (SELECT status FROM public.diagnostic_reports WHERE id = current_setting('wumi.r1')::uuid),
  'registered',
  '(1) PRE: the lab draft report starts in status ''registered'' (not final)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) C10 / AUTH-07 — publish requires a SERVER-verified recent re-auth proof (BEFORE any write).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 2. DENY — an ABSENT proof (empty string) → reauth_required (nothing written).
SELECT throws_ok(
  $$SELECT public.publish_report('$$ || current_setting('wumi.r1') || $$', '')$$,
  'P0001', 'reauth_required',
  '(2) C10 DENY: publish with an ABSENT step-up proof → reauth_required (server always verifies)');

-- 3. DENY — a WRONG proof → reauth_required (the DF-49 bypass: a stale/idle session cannot post a result).
SELECT throws_ok(
  $$SELECT public.publish_report('$$ || current_setting('wumi.r1') || $$', 'not-my-password')$$,
  'P0001', 'reauth_required',
  '(3) C10 DENY: publish with a WRONG step-up proof → reauth_required (AUTH-07 earned server-side)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) AUTHORITY (D5-34) — a lab that does NOT hold the order cannot publish, even with a VALID own proof.
-- ══════════════════════════════════════════════════════════════════════════════
-- 4. DENY — Lab B (own correct password → re-auth PASSES) does not hold o1 → not_authorized.
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  $$SELECT public.publish_report('$$ || current_setting('wumi.r1') || $$', 'LabBSecret9!')$$,
  'P0001', 'not_authorized',
  '(4) AUTHORITY DENY: a lab NOT holding the order is refused even with its OWN valid re-auth (D5-34)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) C8 publish gate — blank observations and soft-removed attachments do NOT satisfy it.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 5. DENY — r3 has 0 observations AND 0 attachments → empty_report.
SELECT throws_ok(
  $$SELECT public.publish_report('$$ || current_setting('wumi.r3') || $$', 'CorrectHorse9!')$$,
  'P0001', 'empty_report',
  '(5) C8 DENY: a report with 0 typed-value obs + 0 current attachments → empty_report (D5-20)');

RESET ROLE;
-- Add a BLANK observation (value_type set, no value) to r3 — must NOT satisfy the gate.
INSERT INTO public.observations (patient_id, diagnostic_report_id, status, code_system, code_code, code_display, value_type, value_quantity)
VALUES ('5b000000-0000-0000-0000-000000000001', current_setting('wumi.r3')::uuid, 'preliminary',
        'http://loinc.org','1558-6','Glucose','quantity', NULL);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
-- 6. DENY — a BLANK auto-seeded observation (value_quantity NULL) does not count → still empty_report.
SELECT throws_ok(
  $$SELECT public.publish_report('$$ || current_setting('wumi.r3') || $$', 'CorrectHorse9!')$$,
  'P0001', 'empty_report',
  '(6) C8 DENY: a report whose only observation is BLANK (no typed value) still → empty_report');

RESET ROLE;
-- Add a SOFT-REMOVED attachment (status='entered-in-error') to r3 — must NOT satisfy the gate.
INSERT INTO public.attachments (patient_id, diagnostic_report_id, storage_path, status)
VALUES ('5b000000-0000-0000-0000-000000000001', current_setting('wumi.r3')::uuid,
        '5b000000-0000-0000-0000-000000000001/'||current_setting('wumi.r3')||'/removed.pdf', 'entered-in-error');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
-- 7. DENY — a soft-removed-only attachment (status<>'current') does not count → still empty_report.
SELECT throws_ok(
  $$SELECT public.publish_report('$$ || current_setting('wumi.r3') || $$', 'CorrectHorse9!')$$,
  'P0001', 'empty_report',
  '(7) C8 DENY: a report whose only attachment is soft-removed (entered-in-error) still → empty_report');

-- ══════════════════════════════════════════════════════════════════════════════
-- (e) ALLOW (values-only) + status flips + D5-19 episode auto-link.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('wumi.pub1',
  public.publish_report(current_setting('wumi.r1')::uuid, 'CorrectHorse9!')::text, true);
RESET ROLE;

-- 8. ALLOW — a held order + a valid proof + a real value publishes.
SELECT is(
  (current_setting('wumi.pub1')::jsonb ->> 'published'),
  'true',
  '(8) ALLOW: a values-only report published by the holding lab with a valid re-auth → published:true');

-- 9. the DiagnosticReport is final with issued_at set.
SELECT ok(
  (SELECT status = 'final' AND issued_at IS NOT NULL
     FROM public.diagnostic_reports WHERE id = current_setting('wumi.r1')::uuid),
  '(9) the DiagnosticReport flips to final with issued_at set');

-- 10. the ServiceRequest is completed.
SELECT is(
  (SELECT status FROM public.service_requests WHERE id = '55000000-0000-0000-0000-0000000000a1'),
  'completed',
  '(10) the ServiceRequest flips to completed');

-- 11. the report's observation is final.
SELECT is(
  (SELECT status FROM public.observations
     WHERE diagnostic_report_id = current_setting('wumi.r1')::uuid AND code_code = '1558-6' LIMIT 1),
  'final',
  '(11) the report''s observations flip to final');

-- 12. D5-19 — the published report auto-links to the order's part_of encounter (the ordering visit).
SELECT is(
  (SELECT fhir_extensions ->> 'part_of_encounter_id'
     FROM public.diagnostic_reports WHERE id = current_setting('wumi.r1')::uuid),
  '5e000000-0000-0000-0000-000000000001',
  '(12) D5-19: the published report auto-links to the order''s part_of encounter/episode');

-- ══════════════════════════════════════════════════════════════════════════════
-- (f) ALLOW (file-only) — a report with ONLY a status='current' attachment publishes (D5-20).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.r2',
  public.api_get_or_create_lab_diagnostic_report('55000000-0000-0000-0000-0000000000a2', NULL, NULL, NULL)::text, true);
RESET ROLE;
-- A current attachment (no observations) on r2.
INSERT INTO public.attachments (patient_id, diagnostic_report_id, storage_path, status)
VALUES ('5b000000-0000-0000-0000-000000000001', current_setting('wumi.r2')::uuid,
        '5b000000-0000-0000-0000-000000000001/'||current_setting('wumi.r2')||'/report.pdf', 'current');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.pub2',
  public.publish_report(current_setting('wumi.r2')::uuid, 'CorrectHorse9!')::text, true);
RESET ROLE;

-- 13. ALLOW — a file-only report publishes (the current attachment satisfies the gate) → final.
SELECT ok(
  (current_setting('wumi.pub2')::jsonb ->> 'published') = 'true'
  AND (SELECT status = 'final' FROM public.diagnostic_reports WHERE id = current_setting('wumi.r2')::uuid),
  '(13) ALLOW: a file-only report (one current attachment, no observations) publishes → final (D5-20)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (g) C9 idempotency — a second publish RETURNS already_final and does NOT re-fan-out.
-- ══════════════════════════════════════════════════════════════════════════════
-- Capture the patient's notification count BEFORE the second publish (as superuser — recipient RLS).
SELECT set_config('wumi.nbefore',
  (SELECT count(*)::text FROM public.notifications WHERE recipient_uid = '5c000000-0000-0000-0000-000000000001'), true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.pub1b',
  public.publish_report(current_setting('wumi.r1')::uuid, 'CorrectHorse9!')::text, true);
RESET ROLE;

-- 14. IDEMPOTENT — a second publish on the already-final report RETURNS {published:false, already_final}.
SELECT ok(
  (current_setting('wumi.pub1b')::jsonb ->> 'published') = 'false'
  AND (current_setting('wumi.pub1b')::jsonb ->> 'reason') = 'already_final',
  '(14) C9 idempotent: a second publish on an already-final report RETURNS published:false / already_final (never RAISE)');

-- 15. NO re-fan-out — the patient's notification count is unchanged by the idempotent second publish.
SELECT is(
  (SELECT count(*)::int FROM public.notifications WHERE recipient_uid = '5c000000-0000-0000-0000-000000000001'),
  current_setting('wumi.nbefore')::int,
  '(15) C9 idempotent: the second publish did NOT re-fan-out (patient notification count unchanged)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (h) G-25 — the release left a Provenance row naming the technician, and the idempotent second
--     publish did not add a second one. Read as superuser: provenance SELECT is patient-self only.
-- ══════════════════════════════════════════════════════════════════════════════
-- 16. Exactly one RELEASE row for r1, attributed to the lab tech who signed it.
SELECT is(
  (SELECT count(*)::int FROM public.provenance
    WHERE target_table = 'diagnostic_reports'
      AND target_row_id = current_setting('wumi.r1')::uuid
      AND activity = 'RELEASE'
      AND agent_user_id = '5a000000-0000-0000-0000-000000000001'),
  1,
  '(16) G-25: releasing a report writes ONE Provenance row, naming the technician who released it');

-- 17. …and the idempotent second publish added none.
SELECT is(
  (SELECT count(*)::int FROM public.provenance
    WHERE target_table = 'diagnostic_reports'
      AND target_row_id = current_setting('wumi.r1')::uuid),
  1,
  '(17) G-25: the already-final second publish added no second Provenance row');


-- Shared catalog and report-content regression checks.
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.panel_components
   WHERE panel_system = 'http://loinc.org' AND panel_code = '58410-2'
     AND required_for_structured_release),
  8, 'Automated CBC requires the eight core LOINC measurements'
);
SELECT is(
  (SELECT count(*)::int FROM public.panel_components
   WHERE panel_system = 'http://loinc.org' AND panel_code = '57021-8'
     AND required_for_structured_release),
  10, 'Differential CBC requires the core measurements and two required differential values'
);
SELECT is(
  (SELECT count(*)::int FROM public.panel_components
   WHERE panel_system = 'http://loinc.org'
     AND (panel_code, component_code, default_unit) IN (
       ('4548-4','4548-4','%'), ('718-7','718-7','g/dL'), ('3016-3','3016-3','mIU/L')
     )),
  3, 'HbA1c, standalone hemoglobin and TSH have distinct one-analyte entries'
);
SELECT is(
  (SELECT count(*)::int FROM public.panel_components
   WHERE panel_code IN ('58410-2','57021-8') AND component_code = '21000-5'),
  0, 'The new CBC mappings do not introduce the deprecated RDW-SD code'
);

-- Add both a valid result and an ancillary attachment to the formerly empty CBC.
-- The attachment must not bypass CBC completeness for a structured draft.
INSERT INTO public.attachments (patient_id, diagnostic_report_id, storage_path, status, title, mime)
VALUES ('5b000000-0000-0000-0000-000000000001', current_setting('wumi.r3')::uuid,
        '5b000000-0000-0000-0000-000000000001/'||current_setting('wumi.r3')||'/ancillary.pdf',
        'current', 'Ancillary report', 'application/pdf');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000a3', current_setting('wumi.r3')::uuid,
  'http://loinc.org', '6690-2', 'Leukocytes',
  p_value_quantity => 7.1, p_unit => '10*3/uL');
SELECT throws_ok(
  format('SELECT public.publish_report(%L, %L)', current_setting('wumi.r3'), 'CorrectHorse9!'),
  'P0001', 'incomplete_lab_panel',
  'A mixed CBC report with missing measurements cannot be released'
);

SELECT public.api_upsert_result_observation(
  '55000000-0000-0000-0000-0000000000a3', current_setting('wumi.r3')::uuid,
  component_system, component_code, component_code,
  p_value_quantity => CASE component_code
    WHEN '789-8' THEN 4.4 WHEN '718-7' THEN 13 WHEN '4544-3' THEN 39
    WHEN '787-2' THEN 89 WHEN '785-6' THEN 29 WHEN '786-4' THEN 33 ELSE 250
  END,
  p_unit => default_unit
)
FROM public.panel_components
WHERE panel_system = 'http://loinc.org' AND panel_code = '58410-2'
  AND required_for_structured_release AND component_code <> '6690-2';

SELECT is(
  (public.publish_report(current_setting('wumi.r3')::uuid, 'CorrectHorse9!')->>'published')::boolean,
  true, 'A complete structured CBC with valid units can be released'
);
SELECT throws_ok(
  format(
    'SELECT public.api_upsert_result_observation(%L, %L, %L, %L, p_value_quantity => 8.4, p_unit => %L)',
    '55000000-0000-0000-0000-0000000000a3', current_setting('wumi.r3'),
    'http://loinc.org', '6690-2', '10*3/uL'
  ),
  'P0001', 'report_changed', 'The draft RPC cannot overwrite a released observation'
);
SELECT throws_ok(
  format(
    'SELECT public.api_upsert_result_observation(%L, %L, %L, %L, p_value_quantity => 12.4, p_unit => %L)',
    '55000000-0000-0000-0000-0000000000a3', current_setting('wumi.r3'),
    'http://loinc.org', '788-0', '%'
  ),
  'P0001', 'report_changed', 'The draft RPC cannot append to a released report'
);
SELECT is(
  jsonb_array_length(public.api_get_lab_report_content(current_setting('wumi.r3')::uuid)->'observations'),
  8, 'The authorized report view contains the released measurements'
);
SELECT is(
  jsonb_array_length(public.api_get_lab_report_content(current_setting('wumi.r3')::uuid)->'attachments'),
  1, 'The projection excludes withdrawn files'
);
SELECT ok(
  NOT ((public.api_get_lab_report_content(current_setting('wumi.r3')::uuid)->'attachments'->0) ? 'storage_path'),
  'The attachment list contains no private storage paths'
);

RESET ROLE;
-- Legacy reports may contain only a conclusion. Use the already published
-- attachment-only fixture as a representative release with no structured data.
UPDATE public.diagnostic_reports
SET conclusion_cipher = authz.encrypt_phi('Verified narrative conclusion')
WHERE id = current_setting('wumi.r2')::uuid;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT is(
  public.api_get_lab_report_content(current_setting('wumi.r2')::uuid)->>'conclusion',
  'Verified narrative conclusion', 'A current laboratory conclusion survives encrypted storage and projection'
);
SELECT set_config('request.jwt.claims',
  '{"sub":"5a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SELECT throws_ok(
  format('SELECT public.api_get_lab_report_content(%L)', current_setting('wumi.r3')),
  'P0001', 'not_authorized', 'Another laboratory cannot read the report payload'
);
RESET ROLE;
SELECT ok(
  EXISTS (SELECT 1 FROM authz.audit_log
          WHERE row_pk = current_setting('wumi.r3')::uuid
            AND table_name = 'diagnostic_reports'
            AND action = 'READ'
            AND new_data->>'op' = 'lab_report_content'),
  'Viewing the lab report payload writes an audit event'
);

SELECT ok(
  NOT has_function_privilege('authenticated',
       'authz.api_upsert_lab_result_unlocked_00237(uuid,uuid,text,text,text,text,numeric,text,boolean,integer,text,text,text,text,numeric,numeric,text,boolean,text,text)',
       'EXECUTE'),
  'Authenticated callers cannot bypass the locking draft wrapper'
);
SELECT ok(
  NOT has_function_privilege('anon',
       'authz.api_upsert_lab_result_unlocked_00237(uuid,uuid,text,text,text,text,numeric,text,boolean,integer,text,text,text,text,numeric,numeric,text,boolean,text,text)',
       'EXECUTE'),
  'Anonymous callers cannot execute the private draft writer'
);

SELECT * FROM finish();

ROLLBACK;
