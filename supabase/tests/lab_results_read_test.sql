-- ════════════════════════════════════════════════════════════════════════════
-- Phase-5 Labs Vertical — api_get_lab_results (the "My results" tab read, LAB-03,
-- D5-27) · migration …0088. Proves the my-work boundary by INVOKING the public
-- wrapper (the incident log 2026-07-12 — every public api_* wrapper needs a test that
-- CALLS it, not just its callee) across the full matrix:
--   ALLOW  — a lab sees every diagnostic_report whose order it HOLDS
--            (service_requests.accepted_by_org ∈ its lab memberships), across statuses.
--   FILTER — p_status_filter='draft' narrows to registered/partial; 'final' to final/….
--   SEARCH — p_search matches the test display.
--   DENY   — a lab NEVER sees another lab's report (the BYPASS, DF-49); App-ID only,
--            NO patient name (D5-31); a non-lab caller → not_a_lab_member.
--
-- Analog: lab_inbox_rls_test.sql (fixture cohort + role/JWT switch + invoke-the-wrapper
-- test 21) + report_access_test.sql (owner/non-owner DENY). Fixed-UUID, self-contained
-- (cloud-portable via `supabase test db --linked`). Transaction-wrapped (BEGIN/ROLLBACK).
--   2a…01 Lab A tech @ lab 2f…01      2a…02 Lab B tech @ lab 2f…02
--   2c…01 patient account (non-lab)   2b…01 the patient (app_id)
--   Orders 20…01 (A, CBC) · 20…03 (A, Lipid) · 20…02 (B, Thyroid) — all accepted.
--   Reports 2e…01 (A, registered=Draft) · 2e…03 (A, final) · 2e…02 (B, final).
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(12);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) Contract shape.
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. api_get_lab_results(text,text,int,int) exists.
SELECT has_function(
  'public', 'api_get_lab_results', ARRAY['text','text','int','int'],
  '(1) public.api_get_lab_results(text,text,int,int) exists');

-- 2. It is SECURITY DEFINER (reads diagnostic_reports/service_requests past RLS as the owner).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_get_lab_results'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(2) api_get_lab_results is SECURITY DEFINER');

-- 3. Its body carries NO patient-name column and NO decrypt — App-ID only (D5-31, no audited-read bracket).
SELECT ok(
  pg_get_functiondef('public.api_get_lab_results(text,text,int,int)'::regprocedure) NOT ILIKE '%given_name%'
  AND pg_get_functiondef('public.api_get_lab_results(text,text,int,int)'::regprocedure) NOT ILIKE '%family_name%'
  AND pg_get_functiondef('public.api_get_lab_results(text,text,int,int)'::regprocedure) NOT ILIKE '%decrypt%',
  '(3) api_get_lab_results body has NO name column and NO decrypt — App-ID/status/test/date only (D5-31)');

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained). A bare auth.users insert fires the signup trigger →
-- an ACTIVE user_coarse_roles row, so is_active() is true for every fixture user.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','2a000000-0000-0000-0000-000000000001','authenticated','authenticated','labA_results@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','2a000000-0000-0000-0000-000000000002','authenticated','authenticated','labB_results@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','2c000000-0000-0000-0000-000000000001','authenticated','authenticated','results_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('2f000000-0000-0000-0000-000000000001','Results Test — Lab A','lab'),
  ('2f000000-0000-0000-0000-000000000002','Results Test — Lab B','lab'),
  ('2f000000-0000-0000-0000-000000000009','Results Test — Ordering Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('2a000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000001','lab_technician'),
  ('2a000000-0000-0000-0000-000000000002','2f000000-0000-0000-0000-000000000002','lab_technician');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('2b000000-0000-0000-0000-000000000001','2c000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Results', 'Patient', 'female', '1990-02-02');

-- Accepted lab orders (superuser insert → RLS-bypassed). accepted_by_org is the my-work boundary.
INSERT INTO public.service_requests
  (id, patient_id, organization_id, status, intent, code_display,
   fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('20000000-0000-0000-0000-000000000001','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000009','active','order','Complete Blood Count',
   'lab','global','2a000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000001', now() - interval '3 hours'),
  ('20000000-0000-0000-0000-000000000003','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000009','active','order','Lipid Panel',
   'lab','global','2a000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000001', now() - interval '2 hours'),
  ('20000000-0000-0000-0000-000000000002','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000009','active','order','Thyroid Panel',
   'lab','global','2a000000-0000-0000-0000-000000000002','2f000000-0000-0000-0000-000000000002', now() - interval '1 hour');

-- Reports: one draft (registered) + one final for Lab A; one final for Lab B.
INSERT INTO public.diagnostic_reports
  (id, patient_id, organization_id, service_request_id, status, issued_at, updated_at) VALUES
  ('2e000000-0000-0000-0000-000000000001','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','registered', NULL,                       now() - interval '3 hours'),
  ('2e000000-0000-0000-0000-000000000003','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000003','final',      now() - interval '90 minutes', now() - interval '90 minutes'),
  ('2e000000-0000-0000-0000-000000000002','2b000000-0000-0000-0000-000000000001','2f000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002','final',      now() - interval '45 minutes', now() - interval '45 minutes');

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) The ALLOW + FILTER + SEARCH + DENY matrix — INVOKING the public wrapper.
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;

-- ── As Lab A (2a…01) ────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"2a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 4. ALLOW — Lab A sees BOTH its reports (draft + final), no more.
SELECT is(
  jsonb_array_length(public.api_get_lab_results(NULL, NULL, 50, 0)),
  2, '(4) ALLOW: Lab A sees exactly its 2 held reports (draft + final)');

-- 5. Each row carries patient_app_id and NO name key (D5-31 minimal).
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(public.api_get_lab_results(NULL,NULL,50,0)) e WHERE e ? 'patient_app_id')
  AND NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_lab_results(NULL,NULL,50,0)) e
    WHERE e ? 'name' OR e ? 'given_name' OR e ? 'family_name' OR e ? 'patient_name'),
  '(5) each Results row has patient_app_id and NO name key (D5-31)');

-- 6. FILTER — 'draft' narrows to the single registered report.
SELECT is(
  jsonb_array_length(public.api_get_lab_results('draft', NULL, 50, 0)),
  1, '(6) FILTER: status=draft narrows to the 1 registered (draft) report');

-- 7. FILTER — 'final' narrows to the single final report.
SELECT is(
  jsonb_array_length(public.api_get_lab_results('final', NULL, 50, 0)),
  1, '(7) FILTER: status=final narrows to the 1 final report');

-- 8. DENY (the BYPASS) — Lab A's result set NEVER contains Lab B's report (DF-49).
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(public.api_get_lab_results(NULL,NULL,50,0)) e
     WHERE e->>'id' = '2e000000-0000-0000-0000-000000000002'),
  0, '(8) DENY: Lab A does NOT see Lab B''s report (accepted_by_org bypass, DF-49)');

-- 9. SEARCH — a term matching only the CBC test returns just that report.
SELECT is(
  jsonb_array_length(public.api_get_lab_results(NULL, 'Blood', 50, 0)),
  1, '(9) SEARCH: p_search=Blood matches only the Complete Blood Count report');

-- ── As Lab B (2a…02) ────────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"2a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 10. ALLOW — Lab B sees ONLY its own report.
SELECT is(
  jsonb_array_length(public.api_get_lab_results(NULL, NULL, 50, 0)),
  1, '(10) ALLOW: Lab B sees exactly its 1 held report');

-- 11. DENY (both directions) — Lab B's set NEVER contains a Lab-A report.
SELECT is(
  (SELECT count(*)::int FROM jsonb_array_elements(public.api_get_lab_results(NULL,NULL,50,0)) e
     WHERE e->>'id' IN ('2e000000-0000-0000-0000-000000000001','2e000000-0000-0000-0000-000000000003')),
  0, '(11) DENY: Lab B does NOT see either of Lab A''s reports (bypass, both directions)');

-- ── As the patient (2c…01 — a non-lab, active user) ──────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"2c000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 12. DENY — a non-lab caller is rejected with not_a_lab_member.
SELECT throws_ok(
  $$ SELECT public.api_get_lab_results(NULL::text, NULL::text, 50, 0) $$,
  'P0001', 'not_a_lab_member',
  '(12) DENY: a non-lab caller → not_a_lab_member');

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
