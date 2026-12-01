-- 20261201000213_settlement_batches.sql pgTAP test suite:
-- rails_entries_append_only blocking UPDATE/DELETE, api_create_settlement_batch
-- (closed-window check, exact 2.5% math + rounding adjustment, idempotency),
-- api_verify_settlement_batch, api_settle_settlement_batch + settled immutability,
-- api_list_settlement_batches / api_get_settlement_batch, and derived ledger status.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(15);

-- Fixtures (prefix 95...)
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000', '95000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'sb_admin@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '95000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'sb_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000', '95000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'sb_pat@test.wumi');

INSERT INTO public.facilities (id, name, type, timezone) VALUES
  ('95000000-0000-0000-0000-0000000000f1', 'Settlement Test Clinic', 'clinic', 'Asia/Karachi');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('95000000-0000-0000-0000-000000000001', '95000000-0000-0000-0000-0000000000f1', 'clinic_admin'),
  ('95000000-0000-0000-0000-000000000002', '95000000-0000-0000-0000-0000000000f1', 'doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('95000000-0000-0000-0000-0000000000b1', '95000000-0000-0000-0000-000000000003', authz.issue_app_id(), 'Billing', 'Patient', 'male', '1985-03-03');

-- Seed two paid invoices + payments + rails_entries on a closed past day (today - 3 days in Asia/Karachi):
-- Payment 1: PKR 999.00 -> ledger fee round(999 * 0.025, 2) = 24.98 (exact = 24.975)
-- Payment 2: PKR 999.00 -> ledger fee round(999 * 0.025, 2) = 24.98 (exact = 24.975)
-- Batch gross = 1998.00, exact platform_fee = round(49.95, 2) = 49.95,
-- ledger_fee_total = 49.96, rounding_adjustment = -0.01, net_payable = 1948.05!
DO $$
DECLARE
  v_day date := ((now() AT TIME ZONE 'Asia/Karachi')::date - 3);
  v_ts  timestamptz := (v_day::timestamp + time '11:00') AT TIME ZONE 'Asia/Karachi';
BEGIN
  PERFORM set_config('test.closed_day', v_day::text, true);
  PERFORM set_config('test.today', ((now() AT TIME ZONE 'Asia/Karachi')::date)::text, true);

  INSERT INTO public.invoices (id, organization_id, patient_id, number, status, currency, subtotal, total, amount_paid, issued_at, created_by)
  VALUES
    ('95000000-0000-0000-0000-000000000101', '95000000-0000-0000-0000-0000000000f1', '95000000-0000-0000-0000-0000000000b1',
     'INV-SB-001', 'paid', 'PKR', 999.00, 999.00, 999.00, v_ts, '95000000-0000-0000-0000-000000000001'),
    ('95000000-0000-0000-0000-000000000102', '95000000-0000-0000-0000-0000000000f1', '95000000-0000-0000-0000-0000000000b1',
     'INV-SB-002', 'paid', 'PKR', 999.00, 999.00, 999.00, v_ts + interval '1 hour', '95000000-0000-0000-0000-000000000001');

  INSERT INTO public.payments (id, invoice_id, organization_id, amount, method, received_by, received_at, idempotency_key)
  VALUES
    ('95000000-0000-0000-0000-000000000201', '95000000-0000-0000-0000-000000000101', '95000000-0000-0000-0000-0000000000f1',
     999.00, 'cash', '95000000-0000-0000-0000-000000000001', v_ts + interval '5 minutes', 'sb-pay-1'),
    ('95000000-0000-0000-0000-000000000202', '95000000-0000-0000-0000-000000000102', '95000000-0000-0000-0000-0000000000f1',
     999.00, 'card', '95000000-0000-0000-0000-000000000001', v_ts + interval '65 minutes', 'sb-pay-2');

  INSERT INTO public.rails_entries (id, organization_id, payment_id, invoice_id, kind, source, base_amount, rate, fee_amount, currency, status, accrued_at)
  VALUES
    ('95000000-0000-0000-0000-000000000301', '95000000-0000-0000-0000-0000000000f1', '95000000-0000-0000-0000-000000000201', '95000000-0000-0000-0000-000000000101',
     'rail_fee', 'payment', 999.00, 0.02500, 24.98, 'PKR', 'accrued', v_ts + interval '5 minutes'),
    ('95000000-0000-0000-0000-000000000302', '95000000-0000-0000-0000-0000000000f1', '95000000-0000-0000-0000-000000000202', '95000000-0000-0000-0000-000000000102',
     'rail_fee', 'payment', 999.00, 0.02500, 24.98, 'PKR', 'accrued', v_ts + interval '65 minutes');
END $$;

-- (1)-(2) rails_entries_append_only blocks UPDATE and DELETE even as table owner
SELECT throws_ok(
  $$UPDATE public.rails_entries SET status = 'settled' WHERE id = '95000000-0000-0000-0000-000000000301'$$,
  'P0001', 'rails_entries is append-only',
  '(1) UPDATE on rails_entries is blocked by append_only_guard'
);

SELECT throws_ok(
  $$DELETE FROM public.rails_entries WHERE id = '95000000-0000-0000-0000-000000000301'$$,
  'P0001', 'rails_entries is append-only',
  '(2) direct DELETE on rails_entries is blocked by append_only_guard'
);

-- (3) Doctor without billing.manage cannot create settlement batch
SELECT set_config('request.jwt.claims', '{"sub":"95000000-0000-0000-0000-000000000002","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$SELECT public.api_create_settlement_batch('95000000-0000-0000-0000-0000000000f1', 'daily', current_setting('test.closed_day')::date)$$,
  'P0001', 'not_authorized',
  '(3) doctor without billing.manage cannot call api_create_settlement_batch'
);

-- Switch to clinic_admin (has billing.manage)
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"95000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;

-- (4) Open (unclosed) period (today) is refused with period_not_closed
SELECT throws_ok(
  $$SELECT public.api_create_settlement_batch('95000000-0000-0000-0000-0000000000f1', 'daily', current_setting('test.today')::date)$$,
  'P0001', 'period_not_closed',
  '(4) creating a daily batch for an unclosed day raises period_not_closed'
);

-- (5) Weekly batch starting on a non-Monday raises invalid_period_start
SELECT throws_ok(
  $$SELECT public.api_create_settlement_batch('95000000-0000-0000-0000-0000000000f1', 'weekly', date '2026-01-06')$$,
  'P0001', 'invalid_period_start',
  '(5) weekly batch starting on Tuesday raises invalid_period_start'
);

-- (6) Create closed daily batch: exact 2.5% math + -0.01 rounding adjustment + reconciled status
SELECT set_config('test.batch_res',
  public.api_create_settlement_batch(
    '95000000-0000-0000-0000-0000000000f1',
    'daily',
    current_setting('test.closed_day')::date
  )::text, true);

SELECT ok(
  (current_setting('test.batch_res')::jsonb ->> 'created')::boolean = true
  AND (current_setting('test.batch_res')::jsonb ->> 'reconciled')::boolean = true
  AND (current_setting('test.batch_res')::jsonb #>> '{batch,gross_collected}')::numeric = 1998.00
  AND (current_setting('test.batch_res')::jsonb #>> '{batch,ledger_fee_total}')::numeric = 49.96
  AND (current_setting('test.batch_res')::jsonb #>> '{batch,rounding_adjustment}')::numeric = -0.01
  AND (current_setting('test.batch_res')::jsonb #>> '{batch,platform_fee}')::numeric = 49.95
  AND (current_setting('test.batch_res')::jsonb #>> '{batch,net_payable}')::numeric = 1948.05
  AND (current_setting('test.batch_res')::jsonb #>> '{batch,status}') = 'reconciled',
  '(6) api_create_settlement_batch computes exact 2.5% fee (49.95), -0.01 rounding adjustment, and 1948.05 net_payable'
);

-- (7) Idempotency: re-calling for the same period returns created=false, reason=already_exists
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_create_settlement_batch(
        '95000000-0000-0000-0000-0000000000f1',
        'daily',
        current_setting('test.closed_day')::date
      ) AS j
    )
    SELECT (j ->> 'created')::boolean = false
       AND (j ->> 'reason') = 'already_exists'
       AND (j #>> '{batch,id}') = (current_setting('test.batch_res')::jsonb #>> '{batch,id}')
    FROM r
  ),
  '(7) repeated api_create_settlement_batch is idempotent (already_exists)'
);

-- (8) api_verify_settlement_batch confirms verified=true and zero drift
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_verify_settlement_batch(
        (current_setting('test.batch_res')::jsonb #>> '{batch,id}')::uuid,
        '95000000-0000-0000-0000-0000000000f1'
      ) AS j
    )
    SELECT (j ->> 'verified')::boolean = true
       AND (j ->> 'stored_totals_match_items')::boolean = true
       AND (j ->> 'drift_total')::numeric = 0
    FROM r
  ),
  '(8) api_verify_settlement_batch confirms zero drift and stored totals match items'
);

-- (9) Derived rails ledger state reports 'invoiced' while batch is reconciled
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_get_rails_ledger('95000000-0000-0000-0000-0000000000f1', 50) AS j
    )
    SELECT (j #>> '{totals,invoiced}')::numeric = 49.96
       AND (j #>> '{totals,settled}')::numeric = 0
    FROM r
  ),
  '(9) api_get_rails_ledger derives status=invoiced for payments in a reconciled batch'
);

-- (10) api_settle_settlement_batch settles the batch cleanly
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_settle_settlement_batch(
        (current_setting('test.batch_res')::jsonb #>> '{batch,id}')::uuid,
        '95000000-0000-0000-0000-0000000000f1'
      ) AS j
    )
    SELECT (j ->> 'settled')::boolean = true
       AND (j ->> 'already_settled')::boolean = false
       AND (j #>> '{batch,status}') = 'settled'
       AND (j #>> '{batch,settled_at}') IS NOT NULL
    FROM r
  ),
  '(10) api_settle_settlement_batch transitions reconciled batch to settled'
);

-- (11) Second settle call is idempotent (already_settled=true)
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_settle_settlement_batch(
        (current_setting('test.batch_res')::jsonb #>> '{batch,id}')::uuid,
        '95000000-0000-0000-0000-0000000000f1'
      ) AS j
    )
    SELECT (j ->> 'settled')::boolean = true
       AND (j ->> 'already_settled')::boolean = true
    FROM r
  ),
  '(11) repeated api_settle_settlement_batch returns already_settled=true'
);

-- (12) Derived rails ledger state reports 'settled' after settlement
SELECT ok(
  (
    WITH r AS (
      SELECT public.api_get_rails_ledger('95000000-0000-0000-0000-0000000000f1', 50) AS j
    )
    SELECT (j #>> '{totals,settled}')::numeric = 49.96
       AND (j #>> '{totals,invoiced}')::numeric = 0
    FROM r
  ),
  '(12) api_get_rails_ledger derives status=settled after batch settlement'
);

-- (13) api_list_settlement_batches and api_get_settlement_batch return accurate totals and 2 items
SELECT ok(
  (
    WITH l AS (
      SELECT public.api_list_settlement_batches('95000000-0000-0000-0000-0000000000f1', 30) AS j
    ),
    g AS (
      SELECT public.api_get_settlement_batch(
        (current_setting('test.batch_res')::jsonb #>> '{batch,id}')::uuid,
        '95000000-0000-0000-0000-0000000000f1'
      ) AS j
    )
    SELECT (l.j #>> '{totals,batches}')::int = 1
       AND (l.j #>> '{totals,settled_fee}')::numeric = 49.95
       AND jsonb_array_length(g.j -> 'items') = 2
    FROM l, g
  ),
  '(13) api_list_settlement_batches and api_get_settlement_batch return expected totals and items'
);

-- (14)-(15) Settled batch is immutable and cannot be updated or deleted even as table owner
RESET ROLE;
SELECT throws_ok(
  $$UPDATE public.settlement_batches SET status = 'exception' WHERE id = (current_setting('test.batch_res')::jsonb #>> '{batch,id}')::uuid$$,
  'P0001', 'settlement_batches: a settled batch is final',
  '(14) settled batch refuses UPDATE via settlement_batches_guard'
);

SELECT throws_ok(
  $$DELETE FROM public.settlement_batches WHERE id = (current_setting('test.batch_res')::jsonb #>> '{batch,id}')::uuid$$,
  'P0001', 'settlement_batches is append-only',
  '(15) settlement_batches refuses DELETE via settlement_batches_guard'
);

SELECT * FROM finish();
ROLLBACK;
