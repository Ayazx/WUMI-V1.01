-- All organizations, identities and regulator-labeled products below are synthetic.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions, pg_catalog;
SELECT plan(32);

CREATE TEMP TABLE rx_market_fixture ON COMMIT DROP AS
SELECT gen_random_uuid() AS doctor, gen_random_uuid() AS nurse, gen_random_uuid() AS owner,
  gen_random_uuid() AS patient, gen_random_uuid() AS clinic, gen_random_uuid() AS us_clinic,
  gen_random_uuid() AS pk_org, gen_random_uuid() AS us_org, gen_random_uuid() AS visit,
  gen_random_uuid() AS other_visit, gen_random_uuid() AS pk_release, gen_random_uuid() AS us_release,
  gen_random_uuid() AS product, gen_random_uuid() AS near_product, gen_random_uuid() AS us_product,
  gen_random_uuid() AS request_key, NULL::jsonb AS catalog, NULL::uuid AS written;
GRANT SELECT, UPDATE ON rx_market_fixture TO authenticated;

INSERT INTO auth.users (instance_id,id,aud,role,email)
SELECT '00000000-0000-0000-0000-000000000000',a.id,'authenticated','authenticated',
       'catalog-test-' || a.id || '@example.invalid'
FROM rx_market_fixture f CROSS JOIN LATERAL (VALUES (f.doctor),(f.nurse),(f.owner)) a(id);
UPDATE authz.user_coarse_roles SET status = 'active'
WHERE user_id IN (SELECT doctor FROM rx_market_fixture UNION SELECT nurse FROM rx_market_fixture UNION SELECT owner FROM rx_market_fixture);

INSERT INTO public.organizations (id,name,legal_registration_no,country_code,verification_status)
SELECT pk_org, 'Synthetic Catalog PK', 'synthetic-catalog-pk', 'PK', 'verified' FROM rx_market_fixture
UNION ALL
SELECT us_org, 'Synthetic Catalog US', 'synthetic-catalog-us', 'US', 'verified' FROM rx_market_fixture;
INSERT INTO public.facilities (id, name, type, organization_id)
SELECT clinic,'Synthetic Catalog Clinic','clinic',pk_org FROM rx_market_fixture
UNION ALL
SELECT us_clinic,'Synthetic Other Market Clinic','clinic',us_org FROM rx_market_fixture;
INSERT INTO public.facility_memberships (user_id,facility_id,role)
SELECT doctor,clinic,'doctor' FROM rx_market_fixture
UNION ALL
SELECT nurse,clinic,'nurse' FROM rx_market_fixture;
INSERT INTO public.patients (id,user_id,app_id,given_name,family_name,gender,birth_date,managing_organization,record_sharing_posture)
SELECT patient,owner,authz.issue_app_id(),'Synthetic','Catalog','other',DATE '1990-04-01',clinic,'private' FROM rx_market_fixture;
INSERT INTO public.encounters (id,patient_id,organization_id,status,class_code,period_start,recorded_by)
SELECT visit,patient,clinic,'in-progress','AMB',now(),doctor FROM rx_market_fixture
UNION ALL
SELECT other_visit,patient,us_clinic,'in-progress','AMB',now(),doctor FROM rx_market_fixture;
INSERT INTO public.consents (patient_id,grantee_type,grantee_facility_id,scope,status,granted_by)
SELECT patient,'facility',clinic,'whole','active',owner FROM rx_market_fixture;

SELECT ok(NOT has_table_privilege('authenticated', 'authz.medication_catalog_products', 'INSERT'), 'clients cannot approve products');
SELECT ok(NOT has_table_privilege('authenticated', 'authz.medication_request_catalog_selections', 'UPDATE'), 'clients cannot rewrite selected product provenance');
SELECT ok(NOT has_function_privilege('anon', 'public.api_search_market_medications(uuid,text)', 'EXECUTE'), 'anonymous search forbidden');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',doctor,'role','authenticated')::text,true) FROM rx_market_fixture;
SELECT is(public.api_search_market_medications(visit,'synthetic') ->> 'status', 'unavailable', 'no verified source is unavailable without generic mislabeling') FROM rx_market_fixture;
RESET ROLE;

INSERT INTO authz.medication_catalog_releases (id,country_code,authority,source_url,source_version,verified_by,verified_at,valid_until)
SELECT pk_release,'PK','DRAP','https://example.invalid/synthetic','synthetic-pk-1',doctor,now() - interval '1 day',now() + interval '1 day' FROM rx_market_fixture
UNION ALL
SELECT us_release,'US','FDA','https://example.invalid/synthetic','synthetic-us-1',doctor,now() - interval '1 day',now() + interval '1 day' FROM rx_market_fixture;
INSERT INTO authz.medication_catalog_products
  (id,release_id,registration_id,generic_name,brand_name,manufacturer,strength,dosage_form,route,release_characteristic,formulary_code)
SELECT product,pk_release,'SYNTHETIC-1','Paracetamol','Synthetic example','Synthetic maker','500 mg','tablet','oral','immediate release','PARA-500' FROM rx_market_fixture
UNION ALL
SELECT near_product,pk_release,'SYNTHETIC-2','Paracetamol','Synthetic example','Synthetic maker','650 mg','tablet','oral','modified release','PARA-650' FROM rx_market_fixture
UNION ALL
SELECT us_product,us_release,'SYNTHETIC-US','Paracetamol','Synthetic example','Synthetic maker','500 mg','tablet','oral','immediate release','PARA-500' FROM rx_market_fixture;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',nurse,'role','authenticated')::text,true) FROM rx_market_fixture;
SELECT throws_ok(format('SELECT public.api_search_market_medications(%L,%L)', visit, 'synthetic'),'P0001','not_authorized','nurse cannot browse prescriber catalog in patient context') FROM rx_market_fixture;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',doctor,'role','authenticated')::text,true) FROM rx_market_fixture;
SELECT throws_ok(format('SELECT public.api_search_market_medications(%L,%L)', other_visit, 'synthetic'),'P0001','not_authorized','cannot search from a foreign encounter') FROM rx_market_fixture;
UPDATE rx_market_fixture SET catalog = public.api_search_market_medications(visit,'synthetic');
SELECT is(catalog ->> 'country_code','PK','country comes from the prescribing site') FROM rx_market_fixture;
SELECT is(jsonb_array_length(catalog -> 'products'),2,'two exact PK variants are listed without the US product') FROM rx_market_fixture;
SELECT is(jsonb_array_length(public.api_search_market_medications(visit,'%_') -> 'products'),0,'search pattern metacharacters are literal') FROM rx_market_fixture;
SELECT is(jsonb_array_length(public.api_search_market_medications(visit,'paracetamol') -> 'products'),2,'search matches generic name') FROM rx_market_fixture;
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(catalog -> 'products') p
  WHERE p ->> 'id' = near_product::text AND p ->> 'display' LIKE '%650 mg%modified release%'),'near-name item exposes strength and release type') FROM rx_market_fixture;

SELECT throws_ok(format($stmt$SELECT public.api_create_catalog_medication_request(%L,%L,%L,%L,1,'tablet','oral','OD',5,5,'tablet',0,NULL)$stmt$,
  visit,us_product,catalog -> 'products' -> 0 ->> 'selection_signature',request_key),
  'P0001','medication_product_unavailable','US SKU cannot be prescribed under a PK encounter') FROM rx_market_fixture;
SELECT throws_ok(format($stmt$SELECT public.api_create_catalog_medication_request(%L,%L,%L,%L,1,'tablet','oral','OD',5,5,'tablet',0,NULL)$stmt$,
  visit,product,'tampered',request_key),'P0001','medication_product_unavailable','a stale selection is rejected') FROM rx_market_fixture;
SELECT throws_ok(format($stmt$SELECT public.api_create_catalog_medication_request(%L,%L,%L,%L,1,'tablet','inhaled','OD',5,5,'tablet',0,NULL)$stmt$,
  visit,product,(SELECT p ->> 'selection_signature' FROM jsonb_array_elements(catalog -> 'products') p WHERE p ->> 'id' = product::text),request_key),
  'P0001','medication_route_mismatch','a changed route is rejected') FROM rx_market_fixture;

SELECT throws_ok(format($stmt$SELECT public.api_create_catalog_medication_request(%L,%L,%L,%L,1,'tablet','oral','OD',5,5,'tablet',0,NULL,
  p_visibility_scope := 'targeted', p_target_pharmacy_ids := ARRAY[%L]::uuid[])$stmt$,
  visit,product,(SELECT p ->> 'selection_signature' FROM jsonb_array_elements(catalog -> 'products') p WHERE p ->> 'id' = product::text),request_key,us_clinic),
  'P0001','pharmacy_market_mismatch','registered order cannot target another market') FROM rx_market_fixture;

UPDATE rx_market_fixture f
SET written = public.api_create_catalog_medication_request(visit,product,
  (SELECT p ->> 'selection_signature' FROM jsonb_array_elements(catalog -> 'products') p WHERE p ->> 'id' = f.product::text),
  request_key,1,'tablet','oral','OD',5,5,'tablet',0,NULL);
SELECT ok(written IS NOT NULL,'exact approved product can be issued') FROM rx_market_fixture;
SELECT is(public.api_create_catalog_medication_request(visit,product,
  (SELECT p ->> 'selection_signature' FROM jsonb_array_elements(catalog -> 'products') p WHERE p ->> 'id' = product::text),
  request_key,1,'tablet','oral','OD',5,5,'tablet',0,NULL),written, 'retry returns the same prescription') FROM rx_market_fixture;
SELECT throws_ok(format($stmt$SELECT public.api_create_catalog_medication_request(%L,%L,%L,%L,1,'tablet','oral','OD',5,6,'tablet',0,NULL)$stmt$,
  visit,product,(SELECT p ->> 'selection_signature' FROM jsonb_array_elements(catalog -> 'products') p WHERE p ->> 'id' = product::text),request_key),
  'P0001','idempotency_conflict','retry key rejects a changed dispense quantity') FROM rx_market_fixture;
RESET ROLE;

SELECT is((SELECT count(*) FROM public.medication_requests mr WHERE mr.encounter_id = f.visit),1::bigint,'retry does not duplicate request') FROM rx_market_fixture f;
SELECT is((SELECT dispense_unit FROM public.medication_requests WHERE id = written),'tablet','dispense unit is explicit for partial fills') FROM rx_market_fixture;
SELECT is((SELECT medication_code_code FROM public.medication_requests WHERE id = written),'PARA-500','exact product retains the existing safety mapping') FROM rx_market_fixture;
SELECT is((SELECT product_snapshot ->> 'source_version' FROM authz.medication_request_catalog_selections WHERE id = written),
  'synthetic-pk-1','signed selection pins catalog version') FROM rx_market_fixture;
SELECT throws_ok(format('UPDATE public.medication_requests SET medication_code_display = %L WHERE id = %L','Changed label',written),
  'P0001','prescription_product_immutable','issued product cannot be silently replaced') FROM rx_market_fixture;
UPDATE authz.medication_catalog_releases SET withdrawn_at = now() WHERE id IN (SELECT pk_release FROM rx_market_fixture);

SET LOCAL ROLE authenticated;
SELECT is(public.api_search_market_medications(visit,'synthetic') ->> 'status','unavailable','withdrawn release is suppressed') FROM rx_market_fixture;
RESET ROLE;
-- A held prescription stays in the same pharmacy's work queue. Operational
-- resumption must not satisfy or bypass a clinical safety hold.
ALTER TABLE rx_market_fixture ADD COLUMN pharmacy uuid DEFAULT gen_random_uuid();
ALTER TABLE rx_market_fixture ADD COLUMN pharmacist uuid DEFAULT gen_random_uuid();
INSERT INTO auth.users (instance_id,id,aud,role,email)
SELECT '00000000-0000-0000-0000-000000000000',pharmacist,'authenticated','authenticated',
       'catalog-pharmacist-' || pharmacist || '@example.invalid' FROM rx_market_fixture;
UPDATE authz.user_coarse_roles SET status = 'active' WHERE user_id IN (SELECT pharmacist FROM rx_market_fixture);
INSERT INTO public.facilities (id,name,type,organization_id)
SELECT pharmacy,'Synthetic Claiming Pharmacy','pharmacy',pk_org FROM rx_market_fixture;
INSERT INTO public.facility_memberships (user_id,facility_id,role)
SELECT pharmacist,pharmacy,'pharmacist' FROM rx_market_fixture;
SELECT throws_ok(format('UPDATE public.medication_requests SET accepted_by_org = %L WHERE id = %L',us_clinic,written),
  'P0001','pharmacy_market_mismatch','registered order claim requires a same-market verified pharmacy') FROM rx_market_fixture;
UPDATE public.medication_requests m SET accepted_by_org = f.pharmacy, accepted_by = f.pharmacist
FROM rx_market_fixture f WHERE m.id = f.written;

SET LOCAL ROLE authenticated;
SELECT throws_ok(format('SELECT public.api_manage_pharmacy_operational_hold(%L,%L,%L,%L)',written,pharmacy,'hold','No stock'),
  'P0001','not_authorized','the prescriber cannot manage a claimed pharmacy hold') FROM rx_market_fixture;
SELECT set_config('request.jwt.claims',jsonb_build_object('sub',pharmacist,'role','authenticated')::text,true) FROM rx_market_fixture;
SELECT is(public.api_manage_pharmacy_operational_hold(written,pharmacy,'hold','No stock') ->> 'status','on-hold','claiming pharmacist can hold for stock') FROM rx_market_fixture;
SELECT is(public.api_manage_pharmacy_operational_hold(written,pharmacy,'hold','No stock') ->> 'changed','false','duplicate hold is a no-op') FROM rx_market_fixture;
RESET ROLE;
INSERT INTO public.medication_safety_holds (medication_request_id,patient_id,organization_id,findings,result_digest,placed_by)
SELECT written,patient,pharmacy,'[]'::jsonb,'synthetic-digest',pharmacist FROM rx_market_fixture;
SET LOCAL ROLE authenticated;
SELECT throws_ok(format('SELECT public.api_manage_pharmacy_operational_hold(%L,%L,%L,%L)',written,pharmacy,'resume','Stock received'),
  'P0001','pharmacy_clinical_hold_open','stock resolution cannot clear an open clinical hold') FROM rx_market_fixture;
RESET ROLE;
UPDATE public.medication_safety_holds SET status = 'released' WHERE medication_request_id IN (SELECT written FROM rx_market_fixture);
SET LOCAL ROLE authenticated;
SELECT is(public.api_manage_pharmacy_operational_hold(written,pharmacy,'resume','Stock received') ->> 'status','active','resolved stock issue returns the script to review') FROM rx_market_fixture;
SELECT is(public.api_manage_pharmacy_operational_hold(written,pharmacy,'resume','Stock received') ->> 'changed','false','resume retry does not duplicate the event') FROM rx_market_fixture;
RESET ROLE;
SELECT ok(EXISTS (
  SELECT 1 FROM authz.audit_log a WHERE a.row_pk=f.written
  AND a.new_data ->> 'operation' = 'resume_operational_hold'
  AND a.new_data ->> 'reason_cipher' IS NOT NULL
  AND a.new_data::text NOT LIKE '%Stock received%'),'resumption reason is encrypted in the audit event')
FROM rx_market_fixture f;

SELECT * FROM finish();
ROLLBACK;
