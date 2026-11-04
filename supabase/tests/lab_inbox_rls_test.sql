-- ════════════════════════════════════════════════════════════════════════════
-- Phase-5 Labs Vertical — LAB INBOX RLS gate (LAB-02, D5-01/02/05) · GREENED 05-02.
-- The lab-scoped SELECT policy on public.service_requests IS the realtime boundary
-- (postgres_changes honors the table SELECT policy per-subscriber), so this file
-- proves that boundary directly: the ALLOW *and* every DENY/bypass (DF-49 "test the
-- BYPASS, not the mechanism" — the incident log 2026-07-06). Flipped from the Plan-05-01
-- skip stub to real assertions by Plan 05-02 (migrations …0075/…0076).
--
-- Matrix (asserted below as RLS SELECT counts under a role/JWT switch):
--   ALLOW  — a lab CAN select a GLOBAL unclaimed lab order, an order TARGETED at its
--            own facility, and an order its own org ACCEPTED (In-progress lane).
--   DENY   — a lab CANNOT select an order targeted only at ANOTHER lab (the bypass),
--            a patient-fulfillable order (D5-05), or an order accepted by another lab.
--   SELF   — a patient still sees only their OWN orders; a lab spans patients (the
--            inbox is cross-patient by design) but is name-free pre-claim (D5-31).
--   RPC    — api_create_service_request stamps visibility_scope='global' (0 targets)
--            by default and inserts exactly 1 'lab' target for a 'named' order;
--            api_get_lab_inbox projects App-ID/test/priority/time only (no name).
--
-- Analog: report_access_test.sql (RLS SELECT boundary + role/JWT switch L139-159) +
-- migration …0031 SELECT policy + the …0076 authz.lab_sees_service_request helper.
-- Fixed-UUID cohort (self-contained → cloud-portable via `supabase test db --linked`):
--   1a…01 Lab A technician @ lab 1f…01     1a…02 Lab B technician @ lab 1f…02
--   1d…01 ordering DOCTOR @ clinic 1f…09   1c…01 the patient's account (owns 1b…01)
--   1b…01 patient (claimed)                1b…02 a SECOND patient (isolation deny)
--   1e…01 in-progress encounter (create-RPC fixture)
--   Orders 10…01 global · 10…02 targeted→A · 10…03 targeted→B · 10…04 patient-fulfillable
--          · 10…05 accepted-by-B · 10…06 global for the 2nd patient
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(26);

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) Contract shape — the boundary predicate + realtime enablement + the minimal read.
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. authz.lab_sees_service_request exists (the whole realtime boundary predicate).
SELECT has_function(
  'authz', 'lab_sees_service_request', ARRAY['uuid','text','uuid','text','text'],
  '(1) authz.lab_sees_service_request(uuid,text,uuid,text,text) exists — the lab-scoped boundary helper');

-- 2. It is SECURITY DEFINER (reads facility_memberships/targets past RLS as the owner).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'lab_sees_service_request'
     AND pronamespace = 'authz'::regnamespace),
  true,
  '(2) authz.lab_sees_service_request is SECURITY DEFINER');

-- 3. It is LANGUAGE plpgsql, NOT sql — a sql DEFINER in RLS is inlined → recursion (T-05-05).
SELECT is(
  (SELECT l.lanname FROM pg_proc p JOIN pg_language l ON l.oid = p.prolang
     WHERE p.proname = 'lab_sees_service_request' AND p.pronamespace = 'authz'::regnamespace),
  'plpgsql',
  '(3) authz.lab_sees_service_request is plpgsql (never sql — avoids the DEFINER-inline RLS recursion)');

-- 4. service_requests IS a member of the supabase_realtime publication (the realtime boundary is live).
SELECT is(
  (SELECT count(*)::int FROM pg_publication_tables
     WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'service_requests'),
  1,
  '(4) service_requests is in the supabase_realtime publication (postgres_changes can deliver, RLS-gated)');

-- 5. public.service_request_targets exists (the order→lab visibility map).
SELECT has_table(
  'public', 'service_request_targets',
  '(5) public.service_request_targets exists (order→lab visibility map)');

-- 6. api_get_lab_inbox(int,int) exists and is SECURITY DEFINER (the reconcile-list read).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_get_lab_inbox'
     AND pronamespace = 'public'::regnamespace),
  true,
  '(6) public.api_get_lab_inbox(int,int) exists and is SECURITY DEFINER');

-- 7. api_get_lab_inbox projects MINIMAL fields — its body carries NO patient-name column, NO decrypt.
SELECT ok(
  pg_get_functiondef('public.api_get_lab_inbox(int,int)'::regprocedure) NOT ILIKE '%given_name%'
  AND pg_get_functiondef('public.api_get_lab_inbox(int,int)'::regprocedure) NOT ILIKE '%family_name%'
  AND pg_get_functiondef('public.api_get_lab_inbox(int,int)'::regprocedure) NOT ILIKE '%decrypt%',
  '(7) api_get_lab_inbox body has NO name column and NO decrypt — App-ID/test/priority/time only (D5-31)');

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained). A bare auth.users insert fires the signup trigger →
-- an ACTIVE user_coarse_roles row, so is_active() is true for every fixture user.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','1a000000-0000-0000-0000-000000000001','authenticated','authenticated','labA_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','1a000000-0000-0000-0000-000000000002','authenticated','authenticated','labB_tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','1d000000-0000-0000-0000-000000000001','authenticated','authenticated','ordering_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','1c000000-0000-0000-0000-000000000001','authenticated','authenticated','labinbox_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('1f000000-0000-0000-0000-000000000001','Lab Inbox Test — Lab A','lab'),
  ('1f000000-0000-0000-0000-000000000002','Lab Inbox Test — Lab B','lab'),
  ('1f000000-0000-0000-0000-000000000009','Lab Inbox Test — Ordering Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('1a000000-0000-0000-0000-000000000001','1f000000-0000-0000-0000-000000000001','lab_technician'),
  ('1a000000-0000-0000-0000-000000000002','1f000000-0000-0000-0000-000000000002','lab_technician'),
  ('1d000000-0000-0000-0000-000000000001','1f000000-0000-0000-0000-000000000009','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('1b000000-0000-0000-0000-000000000001','1c000000-0000-0000-0000-000000000001', authz.issue_app_id(), 'Lab', 'Patient', 'female', '1991-04-05'),
  ('1b000000-0000-0000-0000-000000000002', NULL,                                   authz.issue_app_id(), 'Other', 'Patient', 'male',   '1988-09-10');

-- In-progress encounter at the ordering clinic (the create-RPC treatment-grant fixture).
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('1e000000-0000-0000-0000-000000000001','1b000000-0000-0000-0000-000000000001',
        '1f000000-0000-0000-0000-000000000009','in-progress','AMB', now(),
        '1d000000-0000-0000-0000-000000000001');

-- Orders (inserted as superuser → RLS-bypassed). visibility_scope/accepted_by* set explicitly.
INSERT INTO public.service_requests
  (id, patient_id, organization_id, status, intent, code_display,
   fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  -- 10…01 GLOBAL unclaimed lab order (both labs see it).
  ('10000000-0000-0000-0000-000000000001','1b000000-0000-0000-0000-000000000001','1f000000-0000-0000-0000-000000000009','active','order','CBC panel',
   'lab','global', NULL, NULL, now() - interval '5 hours'),
  -- 10…02 NAMED → Lab A only.
  ('10000000-0000-0000-0000-000000000002','1b000000-0000-0000-0000-000000000001','1f000000-0000-0000-0000-000000000009','active','order','CMP panel',
   'lab','named', NULL, NULL, now() - interval '4 hours'),
  -- 10…03 NAMED → Lab B only.
  ('10000000-0000-0000-0000-000000000003','1b000000-0000-0000-0000-000000000001','1f000000-0000-0000-0000-000000000009','active','order','Lipid panel',
   'lab','named', NULL, NULL, now() - interval '3 hours'),
  -- 10…04 PATIENT-fulfillable (D5-05 — no lab ever sees it).
  ('10000000-0000-0000-0000-000000000004','1b000000-0000-0000-0000-000000000001','1f000000-0000-0000-0000-000000000009','active','order','Patient upload request',
   'patient','global', NULL, NULL, now() - interval '2 hours'),
  -- 10…05 ACCEPTED by Lab B (its In-progress lane; hidden from Lab A).
  ('10000000-0000-0000-0000-000000000005','1b000000-0000-0000-0000-000000000001','1f000000-0000-0000-0000-000000000009','active','order','TSH',
   'lab','global','1a000000-0000-0000-0000-000000000002','1f000000-0000-0000-0000-000000000002', now() - interval '1 hour'),
  -- 10…06 GLOBAL order for a DIFFERENT patient (patient-isolation deny; lab cross-patient allow).
  ('10000000-0000-0000-0000-000000000006','1b000000-0000-0000-0000-000000000002','1f000000-0000-0000-0000-000000000009','active','order','HbA1c',
   'lab','global', NULL, NULL, now() - interval '30 minutes');

-- 10…07 a COMPLETED order accepted by Lab A (I-1: RLS keeps it visible to the accepting lab for the
--        realtime completion push, but the inbox LIST must EXCLUDE it — status not in active/on-hold).
INSERT INTO public.service_requests
  (id, patient_id, organization_id, status, intent, code_display,
   fulfillment_actor, visibility_scope, accepted_by, accepted_by_org, authored_on)
VALUES
  ('10000000-0000-0000-0000-000000000007','1b000000-0000-0000-0000-000000000001','1f000000-0000-0000-0000-000000000009','completed','order','Completed CBC',
   'lab','global','1a000000-0000-0000-0000-000000000001','1f000000-0000-0000-0000-000000000001', now() - interval '10 hours');

-- Visibility targets for the two named orders.
INSERT INTO public.service_request_targets (service_request_id, target_type, target_id) VALUES
  ('10000000-0000-0000-0000-000000000002','lab','1f000000-0000-0000-0000-000000000001'),  -- 10…02 → Lab A
  ('10000000-0000-0000-0000-000000000003','lab','1f000000-0000-0000-0000-000000000002');  -- 10…03 → Lab B

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) The ALLOW + DENY matrix under the real RLS SELECT policy (the realtime boundary).
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;

-- ── As Lab A (1a…01) ──────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"1a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 8. ALLOW — a global unclaimed lab order is visible.
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000001'),
  1, '(8) ALLOW: Lab A sees the GLOBAL unclaimed lab order');

-- 9. ALLOW — an order targeted at Lab A is visible.
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000002'),
  1, '(9) ALLOW: Lab A sees the order TARGETED at its own facility');

-- 10. DENY (the bypass) — an order targeted only at Lab B is NOT visible to Lab A.
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000003'),
  0, '(10) DENY: Lab A does NOT see an order targeted only at ANOTHER lab (DF-49 bypass)');

-- 11. DENY — a patient-fulfillable order NEVER appears to a lab (D5-05).
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000004'),
  0, '(11) DENY: a patient-fulfillable order (fulfillment_actor=patient) is never visible to a lab (D5-05)');

-- 12. DENY — an order accepted by Lab B is NOT visible to Lab A.
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000005'),
  0, '(12) DENY: Lab A does NOT see an order ACCEPTED by another lab');

-- 13. ALLOW — a lab spans patients: Lab A sees the 2nd patient''s global lab order (the inbox is
--     cross-patient by design, name-free pre-claim).
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000006'),
  1, '(13) ALLOW: a lab is cross-patient — Lab A sees another patient''s GLOBAL lab order');

-- ── As Lab B (1a…02) ──────────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"1a000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 14. ALLOW — Lab B sees the global order.
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000001'),
  1, '(14) ALLOW: Lab B sees the GLOBAL unclaimed lab order');

-- 15. ALLOW — Lab B sees its OWN accepted order (In-progress lane, branch a).
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000005'),
  1, '(15) ALLOW: Lab B sees the order IT accepted (its In-progress lane)');

-- 16. DENY — Lab B does NOT see an order targeted only at Lab A.
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000002'),
  0, '(16) DENY: Lab B does NOT see an order targeted only at Lab A (DF-49 bypass, both directions)');

-- ── As the patient (1c…01) ────────────────────────────────────────────────────
SELECT set_config('request.jwt.claims',
  '{"sub":"1c000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 17. ALLOW — the patient still sees their OWN order (self branch preserved).
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000004'),
  1, '(17) SELF: the patient still sees their OWN (patient-fulfillable) order');

-- 18. DENY — the patient does NOT see ANOTHER patient''s order (no cross-patient leak).
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000006'),
  0, '(18) DENY: the patient does NOT see another patient''s order (self isolation preserved)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) The create-RPC visibility params (as the ordering DOCTOR) + the minimal inbox read.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"1d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- Default (no visibility args) → a global order.
SELECT set_config('wumi.ord_g',
  public.api_create_service_request(
    '1e000000-0000-0000-0000-000000000001', NULL, NULL, 'Default-scope order', 'routine', NULL, 'lab', NULL)::text, true);

-- Named + a single lab facility → 1 target row.
SELECT set_config('wumi.ord_n',
  public.api_create_service_request(
    '1e000000-0000-0000-0000-000000000001', NULL, NULL, 'Named-scope order', 'routine', NULL, 'lab', NULL,
    'named', ARRAY['1f000000-0000-0000-0000-000000000001'::uuid])::text, true);

RESET ROLE;

-- 19. The default-scope order is stamped visibility_scope='global' with 0 target rows.
SELECT ok(
  (SELECT visibility_scope FROM public.service_requests WHERE id = current_setting('wumi.ord_g')::uuid) = 'global'
  AND (SELECT count(*) FROM public.service_request_targets
         WHERE service_request_id = current_setting('wumi.ord_g')::uuid) = 0,
  '(19) api_create_service_request with no visibility args → visibility_scope=global, 0 targets (existing callers unaffected)');

-- 20. The named-scope order is stamped 'named' with EXACTLY 1 'lab' target row.
SELECT ok(
  (SELECT visibility_scope FROM public.service_requests WHERE id = current_setting('wumi.ord_n')::uuid) = 'named'
  AND (SELECT count(*) FROM public.service_request_targets
         WHERE service_request_id = current_setting('wumi.ord_n')::uuid AND target_type = 'lab') = 1,
  '(20) api_create_service_request(named, [labA]) → visibility_scope=named + exactly 1 lab target row');

-- 21. api_get_lab_inbox as Lab A returns >=1 row, each carrying patient_app_id and NO name key (D5-31).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"1a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  (SELECT count(*) FROM jsonb_array_elements(public.api_get_lab_inbox(50, 0)) AS e) >= 1
  AND EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_lab_inbox(50, 0)) AS e WHERE e ? 'patient_app_id')
  AND NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_lab_inbox(50, 0)) AS e
    WHERE e ? 'name' OR e ? 'given_name' OR e ? 'family_name' OR e ? 'patient_name'),
  '(21) api_get_lab_inbox returns >=1 row for a lab, each with patient_app_id and NO name key (D5-31 minimal ref)');

-- ══════════════════════════════════════════════════════════════════════════════
-- (d) W-2 — a non-global order with ZERO valid lab targets is REJECTED (no undeliverable orphan order).
--     As the ordering doctor (still authenticated). throws_ok savepoint-rolls back each failed insert.
-- ══════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"1d000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 22. a NAMED order with NULL targets throws no_valid_targets (was: silently inserted a 0-target order
--     that appears in NO inbox and is never claimable — the provider thinks it dispatched).
SELECT throws_ok(
  $$SELECT public.api_create_service_request(
      '1e000000-0000-0000-0000-000000000001', NULL, NULL, 'Named no-target order', 'routine', NULL, 'lab', NULL, 'named', NULL)$$,
  'P0001', 'no_valid_targets',
  '(22) W-2: a named order with NULL targets throws no_valid_targets (no undeliverable orphan order)');

-- 23. a TARGETED order whose only facility is a NON-LAB (the clinic 1f…09) is filtered to 0 → rejected.
SELECT throws_ok(
  format($$SELECT public.api_create_service_request(
      '1e000000-0000-0000-0000-000000000001', NULL, NULL, 'Targeted bad-facility order', 'routine', NULL, 'lab', NULL, 'targeted', ARRAY[%L::uuid])$$,
      '1f000000-0000-0000-0000-000000000009'),
  'P0001', 'no_valid_targets',
  '(23) W-2: a targeted order whose only facility is a non-lab (clinic) filters to 0 targets → no_valid_targets');

RESET ROLE;

-- 24. the rejected named order left NO orphan service_requests row (the RAISE rolled the insert back).
SELECT is(
  (SELECT count(*)::int FROM public.service_requests WHERE code_display = 'Named no-target order'),
  0,
  '(24) W-2: the rejected named order rolled back — no orphan undeliverable order row persists');

-- 25 (I-1). the COMPLETED accepted order stays RLS-visible to the accepting lab (realtime completion push)
--     but is EXCLUDED from api_get_lab_inbox's LIST (bounded to status IN active/on-hold — no lingering).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"1a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  (SELECT count(*)::int FROM public.service_requests WHERE id = '10000000-0000-0000-0000-000000000007') = 1
  AND NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_lab_inbox(50, 0)) AS e
    WHERE e->>'id' = '10000000-0000-0000-0000-000000000007'),
  '(25) I-1: a completed accepted order stays RLS-visible but is EXCLUDED from api_get_lab_inbox''s list (status filter)');
RESET ROLE;

-- 26 (I-20). WRAPPER EXCLUSION — api_get_lab_inbox's WHERE must NOT DIVERGE from the RLS SELECT
--     predicate: as Lab A, its inbox EXCLUDES a Lab-B-only-targeted order (10…03) AND a
--     patient-fulfillable order (10…04). Tests 8-18/21 prove the RLS boundary + that Lab A sees SOME
--     rows, but only assert the wrapper's OWN exclusion for the terminal/completed case (25); a
--     wrapper-only leak — its WHERE widening past the RLS predicate (dropping the target/visibility or
--     the fulfillment_actor='lab' filter) — would surface these two and stay GREEN without this.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"1a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(public.api_get_lab_inbox(50, 0)) AS e
    WHERE e->>'id' IN ('10000000-0000-0000-0000-000000000003',   -- targeted only at Lab B
                       '10000000-0000-0000-0000-000000000004')),  -- patient-fulfillable (D5-05)
  '(26) I-20: Lab A''s api_get_lab_inbox EXCLUDES a Lab-B-targeted order + a patient-fulfillable order (the wrapper matches the RLS boundary)');
RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
