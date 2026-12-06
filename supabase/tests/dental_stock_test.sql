BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(25);

INSERT INTO auth.users(instance_id,id,aud,role,email) VALUES
  ('00000000-0000-0000-0000-000000000000','83200000-0000-0000-0000-000000000001','authenticated','authenticated','stock-admin@test.example'),
  ('00000000-0000-0000-0000-000000000000','83200000-0000-0000-0000-000000000002','authenticated','authenticated','stock-nurse@test.example'),
  ('00000000-0000-0000-0000-000000000000','83200000-0000-0000-0000-000000000003','authenticated','authenticated','stock-other@test.example');
INSERT INTO public.facilities(id,name,type) VALUES
  ('83200000-1000-0000-0000-000000000001','Dental inventory fixture','clinic'),
  ('83200000-1000-0000-0000-000000000002','Unrelated facility fixture','clinic');
INSERT INTO public.facility_memberships(user_id,facility_id,role) VALUES
  ('83200000-0000-0000-0000-000000000001','83200000-1000-0000-0000-000000000001','clinic_admin'),
  ('83200000-0000-0000-0000-000000000002','83200000-1000-0000-0000-000000000001','nurse'),
  ('83200000-0000-0000-0000-000000000003','83200000-1000-0000-0000-000000000002','clinic_admin');

SELECT set_config('test.org','83200000-1000-0000-0000-000000000001',true);
SELECT set_config('test.foreign','83200000-1000-0000-0000-000000000002',true);
SELECT ok(NOT has_function_privilege('anon','public.api_get_dental_stock(uuid)','execute')
  AND NOT has_table_privilege('authenticated','public.dental_stock_lots','UPDATE')
  AND NOT has_table_privilege('authenticated','public.dental_facility_expenses','SELECT'),
  'Anonymous reads and authenticated direct access remain closed');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"83200000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);

SELECT throws_ok($$SELECT public.api_get_dental_stock(current_setting('test.org')::uuid)$$,
  'P0001','dental_not_enabled','Stock is gated to an enabled facility');
RESET ROLE;
INSERT INTO authz.dental_enabled_facilities(organization_id)
VALUES ('83200000-1000-0000-0000-000000000001'), ('83200000-1000-0000-0000-000000000002');
SET LOCAL ROLE authenticated;

SELECT set_config('test.item',public.api_add_dental_stock_item(current_setting('test.org')::uuid,
  'synthetic-kit','Fixture kit','kit',3)->>'item_id',true);
SELECT ok(current_setting('test.item')::uuid IS NOT NULL,'Administrator registers a material');
SELECT is(public.api_add_dental_stock_item(current_setting('test.org')::uuid,
  'SYNTHETIC-KIT','Fixture kit','kit',3)->>'item_id',current_setting('test.item'),
  'Material registration is idempotent by scoped SKU');

SELECT set_config('test.order',public.api_create_dental_purchase(current_setting('test.org')::uuid,
  current_setting('test.item')::uuid,'Fixture Supplier','SYNTHETIC-PO-1',10,1250.25)->>'purchase_id',true);
SELECT ok(current_setting('test.order')::uuid IS NOT NULL,'Purchase order retains the material and quoted unit cost');
SELECT throws_ok($$SELECT public.api_create_dental_purchase(current_setting('test.org')::uuid,
  current_setting('test.item')::uuid,'Fixture Supplier','SYNTHETIC-PO-1',11,1250.25)$$,
  'P0001','purchase_reference_exists','A changed order cannot reuse a reference');

SELECT set_config('test.req',gen_random_uuid()::text,true);
SELECT set_config('test.lot',public.api_receive_dental_stock(current_setting('test.org')::uuid,
  current_setting('test.order')::uuid,'BATCH-1','FIXTURE-RECEIPT-1',current_date+10,6,current_setting('test.req')::uuid)->>'lot_id',true);
SELECT is(public.api_get_dental_stock(current_setting('test.org')::uuid)#>>'{purchases,0,status}',
  'part_received','Partial receipt leaves order open');
SELECT is(public.api_receive_dental_stock(current_setting('test.org')::uuid, current_setting('test.order')::uuid,
  'BATCH-1','FIXTURE-RECEIPT-1',current_date+10,6,current_setting('test.req')::uuid)->>'lot_id',
  current_setting('test.lot'),'Retry returns original receipt without incrementing stock');
SELECT throws_ok($$SELECT public.api_receive_dental_stock(current_setting('test.org')::uuid,
  current_setting('test.order')::uuid,'BATCH-2','FIXTURE-RECEIPT-2',current_date+10,5,gen_random_uuid())$$,
  'P0001','purchase_quantity_unavailable','Receipt cannot exceed ordered quantity');
SELECT throws_ok($$SELECT public.api_receive_dental_stock(current_setting('test.org')::uuid,
  current_setting('test.order')::uuid,'BATCH-2','FIXTURE-RECEIPT-2',current_date-4,4,gen_random_uuid())$$,
  'P0001','expired_stock','Expired delivery cannot enter active stock');
SELECT throws_ok($$SELECT public.api_cancel_dental_purchase(current_setting('test.org')::uuid,
  current_setting('test.order')::uuid)$$,'P0001','purchase_has_receipts','Partial receipts cannot disappear through order cancellation');

SELECT is(public.api_receive_dental_stock(current_setting('test.org')::uuid,
  current_setting('test.order')::uuid,'BATCH-2','FIXTURE-RECEIPT-2',current_date+20,4,gen_random_uuid())->>'ok',
  'true','Second lot completes order');
SELECT is(public.api_get_dental_stock(current_setting('test.org')::uuid)#>>'{purchases,0,status}',
  'received','Order reflects both received lots');

SELECT set_config('request.jwt.claims','{"sub":"83200000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}',true);
SELECT ok(
  public.api_get_dental_stock(current_setting('test.org')::uuid) ? 'lots'
  AND NOT (public.api_get_dental_stock(current_setting('test.org')::uuid) ?| ARRAY['purchases','receipts','expenses','month_procurement']),
  'Nurse reads balances without purchasing or expense data');
SELECT set_config('test.use',gen_random_uuid()::text,true);
SELECT set_config('test.usage',public.api_use_dental_stock(current_setting('test.org')::uuid,
  current_setting('test.lot')::uuid,4,'procedure',current_setting('test.use')::uuid)->>'usage_id',true);
SELECT ok(current_setting('test.usage')::uuid IS NOT NULL,'Nurse can issue stock to an operating purpose');
SELECT is(public.api_use_dental_stock(current_setting('test.org')::uuid,
  current_setting('test.lot')::uuid,4,'procedure',current_setting('test.use')::uuid)->>'usage_id',
  current_setting('test.usage'),'An exact issue retry does not consume twice');
SELECT throws_ok($$SELECT public.api_use_dental_stock(current_setting('test.org')::uuid,
  current_setting('test.lot')::uuid,3,'procedure',gen_random_uuid())$$,
  'P0001','insufficient_stock','Issue cannot exceed the remaining lot quantity');
SELECT is(public.api_get_dental_stock(current_setting('test.org')::uuid)#>>'{items,0,available}',
  '6','Lot retries and refused over-issue leave correct inventory balance');
SELECT throws_ok($$SELECT public.api_cancel_dental_purchase(current_setting('test.org')::uuid,
  current_setting('test.order')::uuid)$$,'P0001','not_authorized','Nurse cannot administer purchase orders');

SELECT set_config('request.jwt.claims','{"sub":"83200000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
SELECT set_config('test.expense',public.api_record_dental_expense(current_setting('test.org')::uuid,
  'external_lab','Fixture vendor','FIXTURE-LAB-RECEIPT',current_date-1,1800.50)->>'expense_id',true);
SELECT ok(current_setting('test.expense')::uuid IS NOT NULL,'Facility administrator records an operating expense');
SELECT is(public.api_record_dental_expense(current_setting('test.org')::uuid,
  'external_lab','Fixture vendor','FIXTURE-LAB-RECEIPT',current_date-1,1800.50)->>'expense_id',
  current_setting('test.expense'),'Exact expense receipt retry does not double-count');

SELECT set_config('request.jwt.claims','{"sub":"83200000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}',true);
SELECT throws_ok($$SELECT public.api_get_dental_stock(current_setting('test.org')::uuid)$$,
  'P0001','not_authorized','External facility administrator cannot read target inventory');
SELECT throws_ok($$SELECT public.api_use_dental_stock(current_setting('test.foreign')::uuid,
  current_setting('test.lot')::uuid,1,'procedure',gen_random_uuid())$$,
  'P0001','stock_lot_not_found','Stock cannot move through another facility context');

RESET ROLE;
SELECT set_config('request.jwt.claims','{"sub":"83200000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}',true);
INSERT INTO public.facility_freezes(organization_id,frozen,frozen_by,reason)
VALUES (current_setting('test.org')::uuid,true,auth.uid(),'Synthetic exercise');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_use_dental_stock(current_setting('test.org')::uuid,
  current_setting('test.lot')::uuid,1,'procedure',gen_random_uuid())$$,
  'P0001','facility_frozen','An incident freeze stops stock issues');
RESET ROLE;
SELECT ok(EXISTS(SELECT 1 FROM authz.audit_log WHERE table_name = 'dental_stock_usage'
 AND actor_uid = '83200000-0000-0000-0000-000000000002'), 'Stock issue has an attributable audit event');
SELECT * FROM finish();
ROLLBACK;
