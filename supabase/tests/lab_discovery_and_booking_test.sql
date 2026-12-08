-- Wave 13 · Track 6 — lab discovery and patient lab booking (…0266). Synthetic fixtures only.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(62);

-- ── Fixtures ─────────────────────────────────────────────────────────────────────────────
-- a1 lab tech (L1), a2 lab admin (L1), a3 second L1 director (policy approver), b9 lab admin (L2),
-- d1 doctor (clinic), c1 patient, c2 proxy of c1, c3 unrelated patient.
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','c2660000-0000-0000-0000-0000000000a1','authenticated','authenticated','t6-tech@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c2660000-0000-0000-0000-0000000000a2','authenticated','authenticated','t6-admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c2660000-0000-0000-0000-0000000000a3','authenticated','authenticated','t6-director@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c2660000-0000-0000-0000-0000000000b9','authenticated','authenticated','t6-other-lab@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c2660000-0000-0000-0000-0000000000d1','authenticated','authenticated','t6-doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c2660000-0000-0000-0000-0000000000c1','authenticated','authenticated','t6-pat@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c2660000-0000-0000-0000-0000000000c2','authenticated','authenticated','t6-proxy@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','c2660000-0000-0000-0000-0000000000c3','authenticated','authenticated','t6-stranger@test.wumi');
UPDATE authz.user_coarse_roles SET status = 'active' WHERE user_id::text LIKE 'c2660000-%';

INSERT INTO public.organizations (id, name, legal_registration_no, city, verification_status, verified_at) VALUES
  ('c2660000-0000-0000-0000-0000000000e1', 'Synthetic Verified Lab Group', 'SYN-T6-001', 'Lahore', 'verified', '2026-12-01'),
  ('c2660000-0000-0000-0000-0000000000e2', 'Synthetic Pending Lab Group', 'SYN-T6-002', 'Lahore', 'pending', NULL);
INSERT INTO public.facilities (id, name, type, organization_id, address) VALUES
  ('c2660000-0000-0000-0000-0000000000f1', 'Synthetic ordering clinic', 'clinic', NULL, NULL),
  ('c2660000-0000-0000-0000-0000000000f2', 'Synthetic Verified Lab', 'lab', 'c2660000-0000-0000-0000-0000000000e1',
     '{"area":"Gulberg","city":"Lahore","province":"Punjab"}'),
  ('c2660000-0000-0000-0000-0000000000f3', 'Synthetic Pending Lab', 'lab', 'c2660000-0000-0000-0000-0000000000e2',
     '{"area":"Model Town","city":"Lahore"}');
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('c2660000-0000-0000-0000-0000000000a1', 'c2660000-0000-0000-0000-0000000000f2', 'lab_technician'),
  ('c2660000-0000-0000-0000-0000000000a2', 'c2660000-0000-0000-0000-0000000000f2', 'lab_admin'),
  ('c2660000-0000-0000-0000-0000000000a3', 'c2660000-0000-0000-0000-0000000000f2', 'lab_admin'),
  ('c2660000-0000-0000-0000-0000000000b9', 'c2660000-0000-0000-0000-0000000000f3', 'lab_admin'),
  ('c2660000-0000-0000-0000-0000000000d1', 'c2660000-0000-0000-0000-0000000000f1', 'doctor');
INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('c2660000-0000-0000-0000-0000000000d2', 'c2660000-0000-0000-0000-0000000000d1', 'Synthetic', 'Doctor');
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('c2660000-0000-0000-0000-0000000000b1', 'c2660000-0000-0000-0000-0000000000c1', authz.issue_app_id(), 'Synthetic', 'Lab Patient', 'female', '1980-03-03'),
  ('c2660000-0000-0000-0000-0000000000b3', 'c2660000-0000-0000-0000-0000000000c3', authz.issue_app_id(), 'Synthetic', 'Stranger', 'male', '1975-01-01');
INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status) VALUES
  ('c2660000-0000-0000-0000-0000000000b1', 'c2660000-0000-0000-0000-0000000000c2', 'child', 'active');
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('c2660000-0000-0000-0000-0000000000e9', 'c2660000-0000-0000-0000-0000000000b1', 'c2660000-0000-0000-0000-0000000000f1',
   'in-progress', 'AMB', now(), 'c2660000-0000-0000-0000-0000000000d1');
-- Two doctor orders for glucose (global scope, nobody has taken them yet).
INSERT INTO public.service_requests (id, patient_id, organization_id, encounter_id, requester_id, status, intent,
  code_system, code_code, code_display, priority, fulfillment_actor) VALUES
  ('c2660000-0000-0000-0000-000000000501','c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f1',
   'c2660000-0000-0000-0000-0000000000e9','c2660000-0000-0000-0000-0000000000d2','active','order','http://loinc.org','2345-7',
   'Glucose [Mass/volume] in Serum or Plasma','routine','lab'),
  ('c2660000-0000-0000-0000-000000000502','c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f1',
   'c2660000-0000-0000-0000-0000000000e9','c2660000-0000-0000-0000-0000000000d2','active','order','http://loinc.org','2345-7',
   'Glucose [Mass/volume] in Serum or Plasma','routine','lab');
-- Approved analyzer policies at L1 for glucose and cholesterol (proposer a2, approver a3); none for creatinine.
-- The pending lab L3 also has one, so only its organization status keeps it out of the directory.
INSERT INTO authz.lab_analyzer_policies (id, facility_id, loinc_code, analyzer_name, method_name, specimen_type, unit, age_group,
  sex_scope, ref_low, ref_high, critical_low, critical_high, proposed_by, approved_by, approved_at, effective_from, request_id, request_digest) VALUES
  ('c2660000-0000-0000-0000-000000000801','c2660000-0000-0000-0000-0000000000f2','2345-7','Synthetic analyzer','Synthetic method','Serum','mg/dL','all','all',
   70,99,40,400,'c2660000-0000-0000-0000-0000000000a2','c2660000-0000-0000-0000-0000000000a3',now(),now() - interval '1 day',
   'c2660000-0000-0000-0000-000000000901','synthetic'),
  ('c2660000-0000-0000-0000-000000000802','c2660000-0000-0000-0000-0000000000f2','2093-3','Synthetic analyzer','Synthetic method','Serum','mg/dL','all','all',
   100,200,NULL,NULL,'c2660000-0000-0000-0000-0000000000a2','c2660000-0000-0000-0000-0000000000a3',now(),now() - interval '1 day',
   'c2660000-0000-0000-0000-000000000902','synthetic'),
  ('c2660000-0000-0000-0000-000000000803','c2660000-0000-0000-0000-0000000000f3','2345-7','Synthetic analyzer','Synthetic method','Serum','mg/dL','all','all',
   70,99,NULL,NULL,'c2660000-0000-0000-0000-0000000000b9','c2660000-0000-0000-0000-0000000000a3',now(),now() - interval '1 day',
   'c2660000-0000-0000-0000-000000000903','synthetic');
-- The pending lab publishes too (fixture written directly), to prove the organization gate.
INSERT INTO public.lab_test_offerings (facility_id, loinc_code, patient_name, specimen, publish_status, published_at) VALUES
  ('c2660000-0000-0000-0000-0000000000f3', '2345-7', 'Blood sugar', 'Serum', 'published', now());

-- ── (a) Structure and privileges ─────────────────────────────────────────────────────────
SELECT is((SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE n.nspname = 'public' AND c.relname IN ('lab_test_offerings','lab_home_collection_areas','lab_bookings')
             AND c.relrowsecurity AND c.relforcerowsecurity), 3, '(1) all three tables have RLS enabled and forced');
SELECT ok(NOT has_table_privilege('authenticated', 'public.lab_bookings', 'SELECT')
          AND NOT has_table_privilege('anon', 'public.lab_test_offerings', 'SELECT'), '(2) clients cannot read the tables directly');
SELECT is((SELECT count(*)::int FROM pg_trigger t JOIN pg_proc p ON p.oid = t.tgfoid
           WHERE p.proname = 'audit_row' AND t.tgrelid IN ('public.lab_test_offerings'::regclass,
             'public.lab_home_collection_areas'::regclass, 'public.lab_bookings'::regclass)), 3, '(3) every table carries the audit trigger');
SELECT ok(NOT has_function_privilege('anon', 'public.api_book_lab_visit(uuid,uuid,uuid[],uuid,text,timestamptz,jsonb,uuid)', 'EXECUTE')
          AND has_function_privilege('anon', 'public.api_public_search_labs(text,text,boolean,text,text,integer,text)', 'EXECUTE')
          AND has_function_privilege('anon', 'public.api_public_get_lab(text,text)', 'EXECUTE'),
  '(4) anon may search and read listings, never book');
SELECT is((SELECT string_agg(key || '=' || enabled, ',' ORDER BY key) FROM authz.feature_flags
           WHERE key IN ('lab_self_order','lab_patient_booking')), 'lab_patient_booking=false,lab_self_order=false',
  '(5) both T6 flags are seeded off');
SELECT lives_ok($$SELECT authz.rate_limit_coverage_gate()$$, '(6) every new read RPC is rate limited (G-18 gate)');

-- ── (b) Lab admin publishes the menu ─────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_upsert_lab_offering('c2660000-0000-0000-0000-0000000000f2',
    '{"loinc_code":"2160-0","name":"Kidney function (creatinine)","specimen":"Serum","publish_status":"published"}', 0,
    'c2660000-0000-0000-0000-000000001001')$$,
  'P0001', 'no_approved_analyzer_policy', '(7) a test without an approved analyzer policy cannot be published');
SELECT is(public.api_upsert_lab_offering('c2660000-0000-0000-0000-0000000000f2',
    '{"loinc_code":"2160-0","name":"Kidney function (creatinine)","specimen":"Serum"}', 0,
    'c2660000-0000-0000-0000-000000001002') ->> 'publish_status', 'draft', '(8) it can still be kept as a draft');
SELECT set_config('t.glu', public.api_upsert_lab_offering('c2660000-0000-0000-0000-0000000000f2',
    '{"loinc_code":"2345-7","name":"Blood sugar (glucose)","specimen":"Serum","preparation":"Do not eat for 8 to 10 hours before the test.","turnaround_hours":6,"price_minor":45000,"home_collection_available":true,"requires_order":"always","publish_status":"published"}',
    0, 'c2660000-0000-0000-0000-000000001003') ->> 'offering_id', true);
SELECT is(public.api_upsert_lab_offering('c2660000-0000-0000-0000-0000000000f2',
    '{"loinc_code":"2345-7","name":"Blood sugar (glucose)","specimen":"Serum","preparation":"Do not eat for 8 to 10 hours before the test.","turnaround_hours":6,"price_minor":45000,"home_collection_available":true,"requires_order":"always","publish_status":"published"}',
    0, 'c2660000-0000-0000-0000-000000001003') ->> 'offering_id', current_setting('t.glu'), '(9) a retried publish replays');
SELECT throws_ok(format($$SELECT public.api_upsert_lab_offering('c2660000-0000-0000-0000-0000000000f2',
    '{"offering_id":"%s","name":"Glucose","specimen":"Serum","publish_status":"published"}', 7,
    'c2660000-0000-0000-0000-000000001004')$$, current_setting('t.glu')),
  'P0001', 'version_conflict', '(10) a stale edit is refused');
SELECT throws_ok($$SELECT public.api_upsert_lab_offering('c2660000-0000-0000-0000-0000000000f2',
    '{"loinc_code":"2093-3","name":"Cholesterol","specimen":"Serum","requires_order":"always","self_order_enabled":true}', 0,
    'c2660000-0000-0000-0000-000000001005')$$,
  'P0001', 'invalid_offering_field', '(11) self-ordering cannot be enabled on a test that needs an order');
SELECT throws_ok($$SELECT public.api_upsert_lab_offering('c2660000-0000-0000-0000-0000000000f2',
    '{"loinc_code":"99999-9","name":"Invented test","specimen":"Serum"}', 0, 'c2660000-0000-0000-0000-000000001006')$$,
  'P0001', 'invalid_offering_field', '(12) an invented test code is refused (H-4)');
SELECT set_config('t.chol', public.api_upsert_lab_offering('c2660000-0000-0000-0000-0000000000f2',
    '{"loinc_code":"2093-3","name":"Cholesterol","specimen":"Serum","price_minor":60000,"requires_order":"never","self_order_enabled":true,"publish_status":"published"}',
    0, 'c2660000-0000-0000-0000-000000001007') ->> 'offering_id', true);
SELECT is(public.api_set_lab_home_collection_areas('c2660000-0000-0000-0000-0000000000f2',
    '[{"city":"Lahore","areas":["Gulberg","Johar Town"],"fee_minor":30000,"hours":"Mon to Sat, 7 am to 1 pm"}]',
    'c2660000-0000-0000-0000-000000001008') ->> 'count', '1', '(13) home collection areas are saved');

SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_upsert_lab_offering('c2660000-0000-0000-0000-0000000000f2',
    '{"loinc_code":"1558-6","name":"Fasting sugar","specimen":"Serum"}', 0, 'c2660000-0000-0000-0000-000000001009')$$,
  'P0001', 'not_authorized', '(14) a technician cannot change the menu');
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_lab_get_menu('c2660000-0000-0000-0000-0000000000f2')$$,
  'P0001', 'not_authorized', '(15) another lab cannot read this lab''s menu desk');

-- ── (c) Public directory ─────────────────────────────────────────────────────────────────
RESET ROLE;
SELECT set_config('request.jwt.claims', '', true);
SET LOCAL ROLE anon;
SELECT is(public.api_public_search_labs(p_client_key => 'synthetic-ip-1') -> 'directory_open', 'false'::jsonb,
  '(16) signed-out search shows nothing while the public directory is off');
RESET ROLE;
INSERT INTO authz.feature_flags (key, enabled, description) VALUES ('public_directory', true, 'Synthetic test toggle')
ON CONFLICT (key) DO UPDATE SET enabled = true;
SELECT set_config('t.slug', authz.lab_public_slug('Synthetic Verified Lab', 'c2660000-0000-0000-0000-0000000000f2'), true);
SELECT set_config('t.slug_pending', authz.lab_public_slug('Synthetic Pending Lab', 'c2660000-0000-0000-0000-0000000000f3'), true);
SET LOCAL ROLE anon;
SELECT is(jsonb_array_length(public.api_public_search_labs(p_client_key => 'synthetic-ip-1') -> 'items'), 1,
  '(17) only the lab of a verified organization is listed');
SELECT is(public.api_public_search_labs(p_client_key => 'synthetic-ip-1') #>> '{items,0,tests_matched}', '2',
  '(18) only published offerings with an approved policy count (the draft does not)');
SELECT is((SELECT string_agg(k, ',' ORDER BY k) FROM jsonb_object_keys(
            public.api_public_search_labs(p_client_key => 'synthetic-ip-1') -> 'items' -> 0) k),
  'area,city,home_collection,name,slug,tests_matched,verification', '(19) a search card carries only the allow-listed keys');
SELECT is(jsonb_array_length(public.api_public_search_labs(p_query => 'sugar', p_client_key => 'synthetic-ip-1') -> 'items'), 1,
  '(20) search by plain test name finds the lab');
SELECT is(jsonb_array_length(public.api_public_search_labs(p_city => 'Karachi', p_client_key => 'synthetic-ip-1') -> 'items'), 0,
  '(21) a city the lab does not serve returns nothing');
SELECT is(jsonb_array_length(public.api_public_get_lab(current_setting('t.slug'), 'synthetic-ip-1') -> 'offerings'), 2,
  '(22) the lab profile shows exactly the published offerings');
SELECT is(public.api_public_get_lab(current_setting('t.slug'), 'synthetic-ip-1') #>> '{home_collection_areas,0,fee_minor}', '30000',
  '(23) home collection areas and fee are public');
SELECT throws_ok(format($$SELECT public.api_public_get_lab(%L, 'synthetic-ip-1')$$, current_setting('t.slug_pending')),
  'P0001', 'listing_not_found', '(24) an unverified lab has no public page');
SELECT throws_ok($$SELECT public.api_public_search_labs(p_test_code => 'abc', p_client_key => 'synthetic-ip-1')$$,
  'P0001', 'invalid_argument', '(25) a malformed test code is refused');
-- A retired analyzer policy removes the offering from the public page at once.
RESET ROLE;
UPDATE authz.lab_analyzer_policies SET retired_at = now(), retired_by = 'c2660000-0000-0000-0000-0000000000a3'
WHERE id = 'c2660000-0000-0000-0000-000000000802';
SET LOCAL ROLE anon;
SELECT is(jsonb_array_length(public.api_public_get_lab(current_setting('t.slug'), 'synthetic-ip-1') -> 'offerings'), 1,
  '(26) retiring the analyzer policy unlists that test');
RESET ROLE;
INSERT INTO authz.lab_analyzer_policies (facility_id, loinc_code, analyzer_name, method_name, specimen_type, unit, age_group,
  sex_scope, ref_low, ref_high, proposed_by, approved_by, approved_at, effective_from, request_id, request_digest) VALUES
  ('c2660000-0000-0000-0000-0000000000f2','2093-3','Synthetic analyzer','Synthetic method v2','Serum','mg/dL','all','all',100,200,
   'c2660000-0000-0000-0000-0000000000a2','c2660000-0000-0000-0000-0000000000a3',now(),now() - interval '1 minute',
   'c2660000-0000-0000-0000-000000000904','synthetic');
-- A suspended organization disappears immediately (H-7).
UPDATE public.organizations SET verification_status = 'suspended' WHERE id = 'c2660000-0000-0000-0000-0000000000e1';
SET LOCAL ROLE anon;
SELECT is(jsonb_array_length(public.api_public_search_labs(p_client_key => 'synthetic-ip-1') -> 'items'), 0,
  '(27) suspending the lab''s organization removes the listing');
RESET ROLE;
UPDATE public.organizations SET verification_status = 'verified' WHERE id = 'c2660000-0000-0000-0000-0000000000e1';

-- ── (d) Patient: pending orders and booking ──────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
SELECT is(jsonb_array_length(public.api_list_my_pending_lab_orders() -> 'items'), 2, '(28) the patient sees both open doctor orders');
SELECT is(public.api_list_my_pending_lab_orders() #>> '{items,0,ordered_by}', 'Synthetic Doctor', '(29) each order names the ordering doctor');
SELECT throws_ok($$SELECT public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    NULL,'c2660000-0000-0000-0000-000000000501','walk_in',now() + interval '1 day',NULL,'c2660000-0000-0000-0000-000000002001')$$,
  'P0001', 'feature_disabled', '(30) booking stays closed while lab_patient_booking is off');
RESET ROLE;
UPDATE authz.feature_flags SET enabled = true WHERE key = 'lab_patient_booking';
SET LOCAL ROLE authenticated;
SELECT throws_ok(format($$SELECT public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    ARRAY[%L]::uuid[],NULL,'walk_in',now() + interval '1 day',NULL,'c2660000-0000-0000-0000-000000002002')$$, current_setting('t.glu')),
  'P0001', 'order_required', '(31) a test that always needs an order cannot be booked without one');
SELECT throws_ok(format($$SELECT public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    ARRAY[%L]::uuid[],NULL,'walk_in',now() + interval '1 day',NULL,'c2660000-0000-0000-0000-000000002003')$$, current_setting('t.chol')),
  'P0001', 'self_order_disabled', '(32) self-ordering stays off while the global switch is off');
SELECT throws_ok($$SELECT public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    NULL,'c2660000-0000-0000-0000-000000000501','home_collection',now() + interval '1 day',NULL,'c2660000-0000-0000-0000-000000002004')$$,
  'P0001', 'address_required', '(33) home collection needs an address');
SELECT throws_ok($$SELECT public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    NULL,'c2660000-0000-0000-0000-000000000501','home_collection',now() + interval '1 day',
    '{"line1":"House 1, Street 2","area":"Clifton","city":"Karachi","contact_phone":"03000000000"}','c2660000-0000-0000-0000-000000002005')$$,
  'P0001', 'home_collection_unavailable', '(34) an area the lab does not serve is refused');
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000c3","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    NULL,'c2660000-0000-0000-0000-000000000501','walk_in',now() + interval '1 day',NULL,'c2660000-0000-0000-0000-000000002006')$$,
  'P0001', 'not_authorized', '(35) nobody can book for a patient who is not theirs');
SELECT throws_ok($$SELECT public.api_list_my_pending_lab_orders('c2660000-0000-0000-0000-0000000000b1')$$,
  'P0001', 'not_authorized', '(36) nor read their orders');
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000c2","role":"authenticated"}', true);
SELECT set_config('t.bk1', public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    NULL,'c2660000-0000-0000-0000-000000000501','home_collection',now() + interval '1 day',
    '{"line1":"House 1, Street 2","area":"Gulberg","city":"Lahore","contact_phone":"03000000000"}',
    'c2660000-0000-0000-0000-000000002007') ->> 'booking_id', true);
SELECT ok(current_setting('t.bk1') <> '', '(37) an authorised proxy books home collection from the doctor''s order');
SELECT is(public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    NULL,'c2660000-0000-0000-0000-000000000501','home_collection',now() + interval '1 day',
    '{"line1":"House 1, Street 2","area":"Gulberg","city":"Lahore","contact_phone":"03000000000"}',
    'c2660000-0000-0000-0000-000000002007') ->> 'booking_id', current_setting('t.bk1'), '(38) a retried booking replays');
SELECT throws_ok($$SELECT public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    NULL,'c2660000-0000-0000-0000-000000000501','walk_in',now() + interval '2 day',NULL,'c2660000-0000-0000-0000-000000002008')$$,
  'P0001', 'order_already_booked', '(39) one order cannot be booked twice');
RESET ROLE;
SELECT ok((SELECT position('Street' IN encode(address_cipher, 'escape')) = 0 FROM public.lab_bookings WHERE id = current_setting('t.bk1')::uuid),
  '(40) the home address is stored encrypted');

-- ── (e) Lab staff: list, confirm, accession hand-off ─────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_lab_list_bookings('c2660000-0000-0000-0000-0000000000f2')$$,
  'P0001', 'not_authorized', '(41) another lab cannot see this lab''s bookings or addresses');
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT is(public.api_lab_list_bookings('c2660000-0000-0000-0000-0000000000f2') #>> '{items,0,address,line1}', 'House 1, Street 2',
  '(42) the booked lab sees the collection address');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM authz.audit_log WHERE table_name = 'lab_bookings' AND action = 'READ'
                  AND row_pk = current_setting('t.bk1')::uuid), '(43) reading the address is audited');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format($$SELECT public.api_lab_start_accession_from_booking(%L, 'c2660000-0000-0000-0000-000000003001')$$, current_setting('t.bk1')),
  'P0001', 'booking_not_confirmed', '(44) accession waits for the lab to confirm');
SELECT throws_ok(format($$SELECT public.api_lab_confirm_booking(%L, 'approve', NULL, 'c2660000-0000-0000-0000-000000003002')$$, current_setting('t.bk1')),
  'P0001', 'invalid_decision', '(45) an unknown decision is refused');
SELECT is(public.api_lab_confirm_booking(current_setting('t.bk1')::uuid, 'confirm', NULL, 'c2660000-0000-0000-0000-000000003003') ->> 'status',
  'confirmed', '(46) the lab confirms the booking');
RESET ROLE;
SELECT is((SELECT accepted_by_org FROM public.service_requests WHERE id = 'c2660000-0000-0000-0000-000000000501'),
  'c2660000-0000-0000-0000-0000000000f2'::uuid, '(47) confirming takes the doctor''s order into this lab''s queue');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format($$SELECT public.api_lab_confirm_booking(%L, 'confirm', NULL, 'c2660000-0000-0000-0000-000000003004')$$, current_setting('t.bk1')),
  'P0001', 'booking_not_pending', '(48) a booking is confirmed only once');
SELECT set_config('t.spec', public.api_lab_start_accession_from_booking(current_setting('t.bk1')::uuid,
  'c2660000-0000-0000-0000-000000003005') #>> '{specimen_ids,0}', true);
SELECT is(public.api_lab_start_accession_from_booking(current_setting('t.bk1')::uuid, 'c2660000-0000-0000-0000-000000003005') #>> '{specimen_ids,0}',
  current_setting('t.spec'), '(49) retrying the hand-off returns the same specimen');
SELECT throws_ok(format($$SELECT public.api_lab_start_accession_from_booking(%L, 'c2660000-0000-0000-0000-000000003006')$$, current_setting('t.bk1')),
  'P0001', 'already_accessioned', '(50) a second hand-off is refused');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM authz.lab_specimens WHERE service_request_id = 'c2660000-0000-0000-0000-000000000501'), 1,
  '(51) exactly one specimen exists for the order (no double entry)');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
SELECT is(jsonb_array_length(public.api_list_my_pending_lab_orders() -> 'items'), 1, '(52) the collected order leaves the patient''s pending list');
SELECT throws_ok(format($$SELECT public.api_cancel_lab_booking(%L, 'no_longer_needed', 'c2660000-0000-0000-0000-000000004001')$$, current_setting('t.bk1')),
  'P0001', 'booking_not_cancellable', '(53) a collected booking cannot be cancelled');

-- Cancelling a confirmed booking gives the doctor's order back to the pool.
SELECT set_config('t.bk2', public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    NULL,'c2660000-0000-0000-0000-000000000502','walk_in',now() + interval '1 day',NULL,'c2660000-0000-0000-0000-000000004002') ->> 'booking_id', true);
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT public.api_lab_confirm_booking(current_setting('t.bk2')::uuid, 'confirm', NULL, 'c2660000-0000-0000-0000-000000004003');
SELECT throws_ok(format($$SELECT public.api_lab_confirm_booking(%L, 'no_show', NULL, 'c2660000-0000-0000-0000-000000004009')$$, current_setting('t.bk2')),
  'P0001', 'booking_not_due', '(54a) a visit cannot be marked missed before its time (Matrix D98)');
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
SELECT is(public.api_cancel_lab_booking(current_setting('t.bk2')::uuid, 'cannot_attend', 'c2660000-0000-0000-0000-000000004004') ->> 'status',
  'cancelled', '(54) the patient cancels a confirmed booking');
RESET ROLE;
SELECT ok((SELECT accepted_by_org IS NULL FROM public.service_requests WHERE id = 'c2660000-0000-0000-0000-000000000502'),
  '(55) the order is released so another lab can take it');

-- ── (f) Self-ordered test and the critical-result path ───────────────────────────────────
UPDATE authz.feature_flags SET enabled = true WHERE key = 'lab_self_order';
SET LOCAL ROLE authenticated;
SELECT set_config('t.bk3', public.api_book_lab_visit('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
    ARRAY[current_setting('t.chol')]::uuid[],NULL,'walk_in',now() + interval '1 day',NULL,'c2660000-0000-0000-0000-000000005001') ->> 'booking_id', true);
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT is(public.api_lab_confirm_booking(current_setting('t.bk3')::uuid, 'confirm', NULL, 'c2660000-0000-0000-0000-000000005002') ->> 'status',
  'confirmed', '(56) with both switches on, a self-ordered test is booked and confirmed');
RESET ROLE;
SELECT set_config('t.sr3', (SELECT offerings #>> '{0,service_request_id}' FROM public.lab_bookings WHERE id = current_setting('t.bk3')::uuid), true);
SELECT ok((SELECT fulfillment_actor = 'lab' AND accepted_by_org = 'c2660000-0000-0000-0000-0000000000f2'
              AND fhir_extensions ->> 'wumi_origin' = 'patient_self_order' AND requester_id IS NULL
           FROM public.service_requests WHERE id = current_setting('t.sr3')::uuid),
  '(57) confirming creates an order held by the lab and marked self-ordered');
INSERT INTO public.diagnostic_reports (id, patient_id, organization_id, service_request_id, status, code_system, code_code, code_display, issued_at)
VALUES ('c2660000-0000-0000-0000-000000000601','c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',
        current_setting('t.sr3')::uuid,'final','http://loinc.org','2093-3','Cholesterol [Mass/volume] in Serum or Plasma',now());
INSERT INTO public.observations (patient_id, organization_id, service_request_id, diagnostic_report_id, status, code_system,
  code_code, code_display, value_type, value_quantity, value_unit, interpretation)
VALUES ('c2660000-0000-0000-0000-0000000000b1','c2660000-0000-0000-0000-0000000000f2',current_setting('t.sr3')::uuid,
        'c2660000-0000-0000-0000-000000000601','final','http://loinc.org','2093-3','Cholesterol [Mass/volume] in Serum or Plasma',
        'quantity',900,'mg/dL','HH');
SELECT ok(EXISTS (SELECT 1 FROM public.lab_critical_alerts WHERE service_request_id = current_setting('t.sr3')::uuid
                  AND organization_id = 'c2660000-0000-0000-0000-0000000000f2' AND status = 'open'),
  '(58) a critical value on a self-ordered test still raises the alert at the lab for escalation');
SELECT ok(EXISTS (SELECT 1 FROM public.notifications WHERE recipient_uid = 'c2660000-0000-0000-0000-0000000000c1'
                  AND kind = 'lab_result_needs_care'), '(59) and the patient is told to seek care');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2660000-0000-0000-0000-0000000000c1","role":"authenticated"}', true);
SELECT is((SELECT (i ->> 'needs_prompt_care')::boolean FROM jsonb_array_elements(public.api_list_my_lab_bookings() -> 'items') i
           WHERE i ->> 'booking_id' = current_setting('t.bk3')), true, '(60) the booking shows the seek-care notice');
SELECT is((SELECT i #>> '{tests,0,result,status}' FROM jsonb_array_elements(public.api_list_my_lab_bookings() -> 'items') i
           WHERE i ->> 'booking_id' = current_setting('t.bk3')), 'final', '(61) the released result is visible on the patient''s booking');

SELECT * FROM finish();
ROLLBACK;
