-- 20261206000252 pharmacy inventory, lot-tracked dispensing, substitution, recall,
-- return and shift-exception suite. Every product, lot, regulator label and person
-- below is synthetic.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(68);

-- ── Fixtures ────────────────────────────────────────────────────────────────────────────
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-000000000000','c2520000-0000-0000-0000-0000000000a1','authenticated','authenticated','ph252-a1@test.wumi',
     extensions.crypt('PharmA9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','c2520000-0000-0000-0000-0000000000a2','authenticated','authenticated','ph252-a2@test.wumi',
     extensions.crypt('PharmA9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','c2520000-0000-0000-0000-0000000000a3','authenticated','authenticated','ph252-gone@test.wumi', NULL),
  ('00000000-0000-0000-0000-000000000000','c2520000-0000-0000-0000-0000000000b9','authenticated','authenticated','ph252-b9@test.wumi',
     extensions.crypt('PharmB9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','c2520000-0000-0000-0000-0000000000d1','authenticated','authenticated','ph252-doc@test.wumi', NULL),
  ('00000000-0000-0000-0000-000000000000','c2520000-0000-0000-0000-0000000000c1','authenticated','authenticated','ph252-pat@test.wumi', NULL);
UPDATE authz.user_coarse_roles SET status = 'active' WHERE user_id::text LIKE 'c2520000-%';

INSERT INTO public.organizations (id, name, legal_registration_no, country_code, verification_status) VALUES
  ('c2520000-0000-0000-0000-00000000000a', 'Synthetic Pharmacy Group', 'synthetic-ph-252', 'PK', 'verified');
INSERT INTO public.facilities (id, name, type, organization_id) VALUES
  ('c2520000-0000-0000-0000-0000000000f1', 'Synthetic prescribing clinic', 'clinic', 'c2520000-0000-0000-0000-00000000000a'),
  ('c2520000-0000-0000-0000-0000000000f2', 'Synthetic pharmacy A', 'pharmacy', 'c2520000-0000-0000-0000-00000000000a'),
  ('c2520000-0000-0000-0000-0000000000f3', 'Synthetic pharmacy B', 'pharmacy', 'c2520000-0000-0000-0000-00000000000a');
INSERT INTO public.facility_memberships (user_id, facility_id, role, valid_from, valid_until) VALUES
  ('c2520000-0000-0000-0000-0000000000a1', 'c2520000-0000-0000-0000-0000000000f2', 'pharmacist', now() - interval '1 day', NULL),
  ('c2520000-0000-0000-0000-0000000000a2', 'c2520000-0000-0000-0000-0000000000f2', 'pharmacist', now() - interval '1 day', NULL),
  ('c2520000-0000-0000-0000-0000000000a3', 'c2520000-0000-0000-0000-0000000000f2', 'pharmacist', now() - interval '3 days', now() - interval '1 day'),
  ('c2520000-0000-0000-0000-0000000000b9', 'c2520000-0000-0000-0000-0000000000f3', 'pharmacist', now() - interval '1 day', NULL),
  ('c2520000-0000-0000-0000-0000000000d1', 'c2520000-0000-0000-0000-0000000000f1', 'doctor', now() - interval '1 day', NULL);
INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('c2520000-0000-0000-0000-0000000000b1', 'c2520000-0000-0000-0000-0000000000c1', authz.issue_app_id(), 'Synthetic', 'Stock Patient', 'female', '1985-02-02');
INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by) VALUES
  ('c2520000-0000-0000-0000-0000000000e1', 'c2520000-0000-0000-0000-0000000000b1', 'c2520000-0000-0000-0000-0000000000f1',
   'in-progress', 'AMB', now(), 'c2520000-0000-0000-0000-0000000000d1');

INSERT INTO authz.medication_catalog_releases (id, country_code, authority, source_url, source_version, verified_by, verified_at, valid_until)
VALUES ('c2520000-0000-0000-0000-0000000000e0', 'PK', 'DRAP', 'https://example.invalid/synthetic-252', 'synthetic-252',
  'c2520000-0000-0000-0000-0000000000d1', now() - interval '1 day', now() + interval '30 days');
INSERT INTO authz.medication_catalog_products
  (id, release_id, registration_id, generic_name, brand_name, manufacturer, strength, dosage_form, route, release_characteristic, formulary_code, withdrawn_at)
VALUES
  ('c2520000-0000-0000-0000-000000001001','c2520000-0000-0000-0000-0000000000e0','SYN-252-IR','Paracetamol',NULL,'Synthetic maker','500 mg','tablet','oral','immediate release','PARA-500',NULL),
  ('c2520000-0000-0000-0000-000000001002','c2520000-0000-0000-0000-0000000000e0','SYN-252-BR','Paracetamol','Synthetic Brand','Synthetic maker','500 mg','Tablet','oral',NULL,'PARA-500',NULL),
  ('c2520000-0000-0000-0000-000000001003','c2520000-0000-0000-0000-0000000000e0','SYN-252-ER','Paracetamol',NULL,'Synthetic maker','500 mg','tablet','oral','extended release','PARA-500',NULL),
  ('c2520000-0000-0000-0000-000000001004','c2520000-0000-0000-0000-0000000000e0','SYN-252-650','Paracetamol',NULL,'Synthetic maker','650 mg','tablet','oral','immediate release','PARA-650',NULL),
  ('c2520000-0000-0000-0000-000000001005','c2520000-0000-0000-0000-0000000000e0','SYN-252-MET','Metformin',NULL,'Synthetic maker','500 mg','tablet','oral','immediate release','METF-500',NULL),
  ('c2520000-0000-0000-0000-000000001006','c2520000-0000-0000-0000-0000000000e0','SYN-252-WD','Paracetamol',NULL,'Synthetic maker','500 mg','tablet','oral','immediate release','PARA-500',now());

-- Claimed prescriptions at pharmacy A. 2001/2003/2004 are exact catalog orders; 2002 is a
-- legacy generic order; 2005 belongs to a pharmacist whose shift ended; 2006 is on hold.
INSERT INTO public.medication_requests (id, patient_id, encounter_id, organization_id, status, intent,
  medication_code_system, medication_code_code, medication_code_display, dispense_quantity, dispense_unit, refills_allowed,
  accepted_by, accepted_by_org, accepted_at, updated_at)
VALUES
  ('c2520000-0000-0000-0000-000000002001','c2520000-0000-0000-0000-0000000000b1','c2520000-0000-0000-0000-0000000000e1','c2520000-0000-0000-0000-0000000000f1',
   'active','order','urn:wumi:formulary','PARA-500','Paracetamol 500 mg tablet',10,'tablet',0,
   'c2520000-0000-0000-0000-0000000000a1','c2520000-0000-0000-0000-0000000000f2',now(),now()),
  ('c2520000-0000-0000-0000-000000002002','c2520000-0000-0000-0000-0000000000b1','c2520000-0000-0000-0000-0000000000e1','c2520000-0000-0000-0000-0000000000f1',
   'active','order','urn:wumi:formulary','PARA-650','Paracetamol 650mg tablet',5,'tablet',0,
   'c2520000-0000-0000-0000-0000000000a1','c2520000-0000-0000-0000-0000000000f2',now(),now()),
  ('c2520000-0000-0000-0000-000000002003','c2520000-0000-0000-0000-0000000000b1','c2520000-0000-0000-0000-0000000000e1','c2520000-0000-0000-0000-0000000000f1',
   'active','order','urn:wumi:formulary','PARA-500','Paracetamol 500 mg tablet',4,'tablet',0,
   'c2520000-0000-0000-0000-0000000000a1','c2520000-0000-0000-0000-0000000000f2',now(),now()),
  ('c2520000-0000-0000-0000-000000002004','c2520000-0000-0000-0000-0000000000b1','c2520000-0000-0000-0000-0000000000e1','c2520000-0000-0000-0000-0000000000f1',
   'active','order','urn:wumi:formulary','PARA-500','Paracetamol 500 mg tablet',5,'tablet',0,
   'c2520000-0000-0000-0000-0000000000a1','c2520000-0000-0000-0000-0000000000f2',now(),now()),
  ('c2520000-0000-0000-0000-000000002005','c2520000-0000-0000-0000-0000000000b1','c2520000-0000-0000-0000-0000000000e1','c2520000-0000-0000-0000-0000000000f1',
   'active','order','urn:wumi:formulary','PARA-500','Paracetamol 500 mg tablet',5,'tablet',0,
   'c2520000-0000-0000-0000-0000000000a3','c2520000-0000-0000-0000-0000000000f2',now(),now()),
  ('c2520000-0000-0000-0000-000000002006','c2520000-0000-0000-0000-0000000000b1','c2520000-0000-0000-0000-0000000000e1','c2520000-0000-0000-0000-0000000000f1',
   'on-hold','order','urn:wumi:formulary','PARA-500','Paracetamol 500 mg tablet',5,'tablet',0,
   'c2520000-0000-0000-0000-0000000000a1','c2520000-0000-0000-0000-0000000000f2',now() - interval '2 days',now() - interval '2 days');
INSERT INTO authz.medication_request_catalog_selections (id, actor_uid, request_key, request_digest, encounter_id, product_snapshot)
SELECT m.id, 'c2520000-0000-0000-0000-0000000000d1', gen_random_uuid(), 'synthetic', 'c2520000-0000-0000-0000-0000000000e1',
  authz.catalog_product_snapshot(p, r)
FROM (VALUES ('c2520000-0000-0000-0000-000000002001'::uuid), ('c2520000-0000-0000-0000-000000002003'), ('c2520000-0000-0000-0000-000000002004')) m(id)
CROSS JOIN authz.medication_catalog_products p
JOIN authz.medication_catalog_releases r ON r.id = p.release_id
WHERE p.id = 'c2520000-0000-0000-0000-000000001001';

-- A lot that expired after receipt (written directly: the API refuses expired receipts).
INSERT INTO authz.pharmacy_inventory_lots (id, facility_id, catalog_product_id, formulary_code, lot_number, expiry_date,
  quantity_on_hand, unit, supplier_ref, received_by, request_id, request_digest)
VALUES ('c2520000-0000-0000-0000-000000003001','c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001001',
  'PARA-500','SYN-EXPIRED',current_date - 1,10,'tablet','synthetic supplier','c2520000-0000-0000-0000-0000000000a1',
  gen_random_uuid(),'synthetic');

-- ── 1-4: client boundaries ──────────────────────────────────────────────────────────────
SELECT ok(NOT has_table_privilege('authenticated', 'authz.pharmacy_inventory_lots', 'SELECT'), 'clients cannot read the stock ledger directly');
SELECT ok(NOT has_table_privilege('authenticated', 'authz.pharmacy_inventory_movements', 'INSERT'), 'clients cannot write movements directly');
SELECT ok(NOT has_function_privilege('anon', 'public.api_receive_pharmacy_stock(uuid,uuid,text,date,numeric,text,text,uuid)', 'EXECUTE'), 'anonymous callers cannot receive stock');
SELECT ok(has_function_privilege('authenticated', 'public.api_dispense_from_lot(uuid,uuid,uuid,numeric,text,boolean,text,uuid,text,text,text,jsonb,text,text)', 'EXECUTE'), 'signed-in staff reach the lot dispense RPC');

-- ── 5-13: verified receipt ──────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000d1","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001001','SYN-L1',current_date + 180,20,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004001')$$,
  'P0001', 'not_authorized', 'a prescriber cannot receive pharmacy stock');
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001001','SYN-L1',current_date + 180,20,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004001')$$,
  'P0001', 'not_authorized', 'another pharmacy cannot receive into this facility');
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001001','SYN-OLD',current_date,20,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004099')$$,
  'P0001', 'expired_stock', 'stock expiring today is refused at receipt');
SELECT throws_ok($$SELECT public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001006','SYN-WD',current_date + 90,20,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004098')$$,
  'P0001', 'catalog_product_unverified', 'a withdrawn product cannot be received');
SELECT is(public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001001','SYN-L1',current_date + 180,20,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004001') ->> 'replayed',
  'false', 'a verified product lot is received');
SELECT is(public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001001','SYN-L1',current_date + 180,20,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004001') ->> 'replayed',
  'true', 'a retried receipt replays without a second lot');
SELECT throws_ok($$SELECT public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001001','SYN-L1',current_date + 180,25,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004001')$$,
  'P0001', 'request_conflict', 'a reused receipt request with a changed quantity is refused');
SELECT set_config('t.l1', public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001001','SYN-L1',current_date + 180,20,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004001') ->> 'lot_id', true);
SELECT set_config('t.brand', public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001002','SYN-BR',current_date + 180,10,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004002') ->> 'lot_id', true);
SELECT set_config('t.er', public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001003','SYN-ER',current_date + 180,10,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004003') ->> 'lot_id', true);
SELECT set_config('t.s650', public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001004','SYN-650',current_date + 180,10,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004004') ->> 'lot_id', true);
SELECT set_config('t.met', public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001005','SYN-MET',current_date + 180,10,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004005') ->> 'lot_id', true);
SELECT set_config('t.small', public.api_receive_pharmacy_stock('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000001001','SYN-SMALL',current_date + 180,2,'tablet','Synthetic supplier','c2520000-0000-0000-0000-000000004006') ->> 'lot_id', true);
RESET ROLE;
SELECT is((SELECT quantity_on_hand FROM authz.pharmacy_inventory_lots WHERE id = current_setting('t.l1')::uuid), 20::numeric,
  'the received balance comes from the movement ledger');
SELECT is((SELECT count(*)::int FROM authz.pharmacy_inventory_lots WHERE facility_id = 'c2520000-0000-0000-0000-0000000000f2'
  AND request_id = 'c2520000-0000-0000-0000-000000004001'), 1, 'retries never duplicate a lot');
SELECT is((SELECT kind FROM authz.pharmacy_inventory_movements WHERE lot_id = current_setting('t.l1')::uuid), 'receive',
  'receipt is an attributable receive movement');

-- ── 14-25: dispense guards, partial fill, counselling and over-dispense ─────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
-- Matrix D92: the dispense form lists only the prescribed product's available lots.
SELECT ok((SELECT bool_and(x ->> 'id' IN (current_setting('t.l1'), current_setting('t.small'))) AND count(*) = 2
  FROM jsonb_array_elements(public.api_list_dispensable_lots('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001')) x),
  'the holding pharmacist sees exactly the prescribed product''s lots');
SELECT ok(NOT public.api_list_dispensable_lots('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001') @> jsonb_build_array(jsonb_build_object('id', current_setting('t.brand'))),
  'a substitute product''s lot is not offered');
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_list_dispensable_lots('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001')$$,
  'P0001', 'not_authorized', 'another pharmacy cannot list lots for a claim it does not hold');
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',%L,4,'tablet',false,'patient','c2520000-0000-0000-0000-000000005001','PharmA9!')$$, current_setting('t.l1')),
  'P0001', 'counseling_not_confirmed', 'handover without confirmed counselling is refused');
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',%L,4,'tablet',true,'proxy','c2520000-0000-0000-0000-000000005001','PharmA9!')$$, current_setting('t.l1')),
  'P0001', 'proxy_details_required', 'a proxy handover records who collected');
SELECT throws_ok($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001','c2520000-0000-0000-0000-000000003001',4,'tablet',true,'patient','c2520000-0000-0000-0000-000000005001','PharmA9!')$$,
  'P0001', 'lot_expired', 'an expired lot cannot be dispensed');
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',%L,3,'tablet',true,'patient','c2520000-0000-0000-0000-000000005001','PharmA9!')$$, current_setting('t.small')),
  'P0001', 'insufficient_stock', 'a lot cannot go below zero');
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',%L,4,'tablet',true,'patient','c2520000-0000-0000-0000-000000005001','wrong-password')$$, current_setting('t.l1')),
  'P0001', 'reauth_required', 'dispensing still requires a fresh step-up');
SELECT is(public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',current_setting('t.l1')::uuid,4,'tablet',true,'patient','c2520000-0000-0000-0000-000000005001','PharmA9!') ->> 'remaining_qty',
  '6', 'a partial fill records the open balance');
SELECT is(public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',current_setting('t.l1')::uuid,4,'tablet',true,'patient','c2520000-0000-0000-0000-000000005001','PharmA9!') ->> 'replayed',
  'true', 'a retried handover replays instead of dispensing twice');
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',%L,7,'tablet',true,'patient','c2520000-0000-0000-0000-000000005002','PharmA9!')$$, current_setting('t.l1')),
  'P0001', 'over_dispense', 'a second fill cannot exceed the authorised quantity');
RESET ROLE;
SELECT is((SELECT quantity_on_hand FROM authz.pharmacy_inventory_lots WHERE id = current_setting('t.l1')::uuid), 16::numeric,
  'the lot balance falls by exactly one dispense');
SELECT is((SELECT kind FROM authz.pharmacy_inventory_movements WHERE lot_id = current_setting('t.l1')::uuid AND dispense_id IS NOT NULL),
  'partial_dispense', 'the ledger marks the partial dispense');
SELECT ok((SELECT counseling_confirmed AND handover_recipient_type = 'patient' AND proxy_relationship_cipher IS NULL
  FROM authz.pharmacy_partial_fills WHERE medication_request_id = 'c2520000-0000-0000-0000-000000002001'),
  'counselling and the handover recipient are recorded with the fill');
SELECT throws_ok($$INSERT INTO authz.pharmacy_partial_fills (facility_id, medication_request_id, dispense_id, lot_id, fill_number,
    dispensed_qty, counseling_confirmed, handover_recipient_type, recorded_by, request_id, request_digest)
  SELECT facility_id, medication_request_id, dispense_id, lot_id, fill_number, 7, true, 'patient', recorded_by, gen_random_uuid(), 'x'
  FROM authz.pharmacy_partial_fills WHERE medication_request_id = 'c2520000-0000-0000-0000-000000002001'$$,
  'P0001', 'over_dispense', 'the ledger itself refuses fills above the authorised quantity');

-- ── 26-33: formulation and substitution governance ──────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',%L,6,'tablet',true,'patient','c2520000-0000-0000-0000-000000005003','PharmA9!',p_substitution_reason := 'Stock substitution')$$, current_setting('t.er')),
  'P0001', 'substitution_release_mismatch', 'immediate release can never be swapped for extended release');
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',%L,6,'tablet',true,'patient','c2520000-0000-0000-0000-000000005003','PharmA9!',p_substitution_reason := 'Stock substitution')$$, current_setting('t.s650')),
  'P0001', 'substitution_strength_mismatch', 'a different strength product is never treated as the same order');
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',%L,6,'tablet',true,'patient','c2520000-0000-0000-0000-000000005003','PharmA9!',p_substitution_reason := 'Stock substitution')$$, current_setting('t.met')),
  'P0001', 'substitution_ingredient_mismatch', 'a different active ingredient is refused');
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',%L,6,'tablet',true,'patient','c2520000-0000-0000-0000-000000005003','PharmA9!')$$, current_setting('t.brand')),
  'P0001', 'substitution_reason_required', 'a substitution needs a documented reason');
SELECT is(public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',current_setting('t.brand')::uuid,6,'tablet',true,'proxy','c2520000-0000-0000-0000-000000005003','PharmA9!',
    p_proxy_relationship := 'Adult family member', p_substitution_reason := 'Generic out of stock') ->> 'substituted',
  'true', 'an equivalent brand completes the order with a documented reason');
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002002',%L,1,'tablet',true,'patient','c2520000-0000-0000-0000-000000005004','PharmA9!')$$, current_setting('t.l1')),
  'P0001', 'formulation_unverifiable', 'a legacy order cannot be filled with a different formulary product');
RESET ROLE;
SELECT is((SELECT substitution_kind FROM authz.pharmacy_substitution_events WHERE medication_request_id = 'c2520000-0000-0000-0000-000000002001'),
  'generic_to_brand', 'the substitution audit names the kind');
SELECT is((SELECT status FROM public.medication_requests WHERE id = 'c2520000-0000-0000-0000-000000002001'), 'completed',
  'the remainder closes the prescription');
SELECT ok((SELECT proxy_relationship_cipher IS NOT NULL FROM authz.pharmacy_partial_fills
  WHERE request_id = 'c2520000-0000-0000-0000-000000005003'), 'the proxy relationship is stored encrypted');

-- ── 35-42: recall quarantine ────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT throws_ok(format($$SELECT public.api_quarantine_recalled_lot('c2520000-0000-0000-0000-0000000000f2',%L,'SYN-RECALL-1','c2520000-0000-0000-0000-000000006001')$$, current_setting('t.l1')),
  'P0001', 'not_authorized', 'another pharmacy cannot quarantine this lot');
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT set_config('t.recall', public.api_quarantine_recalled_lot('c2520000-0000-0000-0000-0000000000f2',current_setting('t.l1')::uuid,'SYN-RECALL-1','c2520000-0000-0000-0000-000000006001')::text, true);
SELECT is((current_setting('t.recall')::jsonb ->> 'affected_count')::int, 1, 'recall returns the dispenses to follow up');
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002004',%L,1,'tablet',true,'patient','c2520000-0000-0000-0000-000000005005','PharmA9!')$$, current_setting('t.l1')),
  'P0001', 'lot_not_available', 'a recalled lot cannot be dispensed');
RESET ROLE;
SELECT ok((current_setting('t.recall')::jsonb -> 'affected_dispense_ids') ? (SELECT dispense_id::text FROM authz.pharmacy_partial_fills
  WHERE request_id = 'c2520000-0000-0000-0000-000000005001'), 'the affected list names the exact dispense');
SELECT is((SELECT status FROM authz.pharmacy_inventory_lots WHERE id = current_setting('t.l1')::uuid), 'quarantined_recall',
  'the lot is quarantined atomically');
SELECT throws_ok(format($$INSERT INTO authz.pharmacy_inventory_movements (facility_id, lot_id, kind, quantity_delta, dispense_id, actor_uid, request_id)
  SELECT 'c2520000-0000-0000-0000-0000000000f2', %L, 'dispense', -1, dispense_id, recorded_by, gen_random_uuid()
  FROM authz.pharmacy_partial_fills WHERE request_id = 'c2520000-0000-0000-0000-000000005001'$$, current_setting('t.l1')),
  'P0001', 'lot_not_available', 'the ledger guard blocks a recalled lot on every write path');
SELECT throws_ok(format($$UPDATE authz.pharmacy_inventory_lots SET status = 'available' WHERE id = %L$$, current_setting('t.l1')),
  'P0001', 'pharmacy_quarantine_irreversible', 'a quarantine is never silently lifted');
SELECT ok((SELECT new_data ? 'affected_dispenses' AND new_data::text NOT ILIKE '%paracetamol%' AND new_data::text NOT ILIKE '%synthetic%'
  FROM authz.audit_log WHERE table_name = 'pharmacy_inventory_lots' AND new_data ->> 'operation' = 'recall_quarantine'),
  'the recall audit event carries identifiers and counts only');

-- ── 43-50: patient returns and refunds ──────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT set_config('t.brand_dispense', (SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002001',current_setting('t.brand')::uuid,6,'tablet',true,'proxy','c2520000-0000-0000-0000-000000005003','PharmA9!',
    p_proxy_relationship := 'Adult family member', p_substitution_reason := 'Generic out of stock') ->> 'dispense_id'), true);
SELECT throws_ok(format($$SELECT public.api_record_pharmacy_return('c2520000-0000-0000-0000-0000000000f2',%L,7,'patient_declined',0,'PKR','c2520000-0000-0000-0000-000000007001')$$, current_setting('t.brand_dispense')),
  'P0001', 'return_exceeds_dispensed', 'more cannot be returned than was handed over');
SELECT set_config('t.return', public.api_record_pharmacy_return('c2520000-0000-0000-0000-0000000000f2',current_setting('t.brand_dispense')::uuid,2,'patient_declined',120.50,'PKR','c2520000-0000-0000-0000-000000007001')::text, true);
SELECT is(public.api_record_pharmacy_return('c2520000-0000-0000-0000-0000000000f2',current_setting('t.brand_dispense')::uuid,2,'patient_declined',120.50,'PKR','c2520000-0000-0000-0000-000000007001') ->> 'replayed',
  'true', 'a retried refund replays instead of paying twice');
SELECT throws_ok(format($$SELECT public.api_record_pharmacy_return('c2520000-0000-0000-0000-0000000000f2',%L,2,'patient_declined',240,'PKR','c2520000-0000-0000-0000-000000007001')$$, current_setting('t.brand_dispense')),
  'P0001', 'request_conflict', 'a reused refund request with a different amount is refused');
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002003',%L,1,'tablet',true,'patient','c2520000-0000-0000-0000-000000005006','PharmA9!',p_substitution_reason := 'Returned stock')$$,
    current_setting('t.return')::jsonb ->> 'quarantine_lot_id'),
  'P0001', 'lot_not_available', 'a returned patient medicine is never re-shelved for sale');
RESET ROLE;
SELECT is((SELECT status FROM authz.pharmacy_inventory_lots WHERE id = (current_setting('t.return')::jsonb ->> 'quarantine_lot_id')::uuid),
  'quarantined_return', 'returned stock lands in quarantine');
SELECT is((SELECT count(*)::int FROM authz.pharmacy_returns WHERE dispense_id = current_setting('t.brand_dispense')::uuid), 1,
  'exactly one refund exists for the retried request');
SELECT throws_ok($$UPDATE authz.pharmacy_inventory_movements SET quantity_delta = 100 WHERE kind = 'receive'$$,
  'P0001', 'pharmacy_ledger_append_only', 'ledger movements cannot be rewritten');
SELECT throws_ok($$DELETE FROM authz.pharmacy_returns$$,
  'P0001', 'pharmacy_ledger_append_only', 'refund history cannot be deleted');

-- ── 51-55: restricted orders need explicit prescriber authorisation ────────────────────
INSERT INTO authz.medication_restriction_classes (formulary_code, restriction_class, source_reference, approved_by)
VALUES ('PARA-500', 'restricted', 'Synthetic test restriction register', 'c2520000-0000-0000-0000-0000000000d1');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT throws_ok(format($$SELECT public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002003',%L,2,'tablet',true,'patient','c2520000-0000-0000-0000-000000005007','PharmA9!',p_substitution_reason := 'Generic out of stock')$$, current_setting('t.brand')),
  'P0001', 'substitution_requires_prescriber_authorization', 'a restricted order cannot be substituted on pharmacist judgement alone');
SELECT throws_ok($$SELECT public.api_authorize_pharmacy_substitution('c2520000-0000-0000-0000-000000002003','c2520000-0000-0000-0000-000000001002','Brand acceptable')$$,
  'P0001', 'not_authorized', 'a pharmacist cannot self-authorise a restricted substitution');
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000d1","role":"authenticated"}', true);
SELECT is(public.api_authorize_pharmacy_substitution('c2520000-0000-0000-0000-000000002003','c2520000-0000-0000-0000-000000001002','Brand acceptable for this patient') ->> 'ok',
  'true', 'the prescriber records an explicit authorisation');
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT is(public.api_dispense_from_lot('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002003',current_setting('t.brand')::uuid,2,'tablet',true,'patient','c2520000-0000-0000-0000-000000005007','PharmA9!',p_substitution_reason := 'Generic out of stock') ->> 'remaining_qty',
  '2', 'the authorised substitution dispenses a partial fill');
RESET ROLE;
SELECT ok((SELECT restriction_class = 'restricted' AND prescriber_authorization_id IS NOT NULL FROM authz.pharmacy_substitution_events
  WHERE medication_request_id = 'c2520000-0000-0000-0000-000000002003'), 'the event binds the restriction to the prescriber authorisation');

-- ── 56-62: shift exceptions, ownership and tenant isolation ─────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT set_config('t.shift', public.api_list_pharmacy_shift_exceptions('c2520000-0000-0000-0000-0000000000f2')::text, true);
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(current_setting('t.shift')::jsonb -> 'unowned') u
  WHERE u ->> 'medication_request_id' = 'c2520000-0000-0000-0000-000000002005'), 'work left by an ended shift surfaces as unowned');
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(current_setting('t.shift')::jsonb -> 'partial_fills') u
  WHERE u ->> 'medication_request_id' = 'c2520000-0000-0000-0000-000000002003' AND (u ->> 'remaining_qty')::numeric = 2),
  'open partial-fill balances surface for the incoming shift');
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(current_setting('t.shift')::jsonb -> 'overdue_holds') u
  WHERE u ->> 'medication_request_id' = 'c2520000-0000-0000-0000-000000002006'), 'overdue operational holds surface');
SELECT throws_ok($$SELECT public.api_assign_prescription_owner('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002005','c2520000-0000-0000-0000-0000000000a3','c2520000-0000-0000-0000-000000008001')$$,
  'P0001', 'owner_not_eligible', 'work cannot be handed to someone off shift');
SELECT is(public.api_assign_prescription_owner('c2520000-0000-0000-0000-0000000000f2','c2520000-0000-0000-0000-000000002005','c2520000-0000-0000-0000-0000000000a2','c2520000-0000-0000-0000-000000008002','Taking over at handover') ->> 'owner_uid',
  'c2520000-0000-0000-0000-0000000000a2', 'the shift lead assigns an accountable owner');
SELECT ok(NOT EXISTS (SELECT 1 FROM jsonb_array_elements(public.api_list_pharmacy_shift_exceptions('c2520000-0000-0000-0000-0000000000f2') -> 'unowned') u
  WHERE u ->> 'medication_request_id' = 'c2520000-0000-0000-0000-000000002005'), 'an assigned prescription leaves the unowned queue');
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000b9","role":"authenticated"}', true);
SELECT throws_ok($$SELECT public.api_list_pharmacy_shift_exceptions('c2520000-0000-0000-0000-0000000000f2')$$,
  'P0001', 'not_authorized', 'another pharmacy cannot read this shift queue');
SELECT throws_ok($$SELECT public.api_get_pharmacy_inventory('c2520000-0000-0000-0000-0000000000f2')$$,
  'P0001', 'not_authorized', 'another pharmacy cannot read this stock ledger');
SELECT set_config('request.jwt.claims', '{"sub":"c2520000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
SELECT is(public.api_get_pharmacy_inventory('c2520000-0000-0000-0000-0000000000f2') ->> 'catalog_status', 'verified',
  'the inventory read reports the verified catalog source');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
