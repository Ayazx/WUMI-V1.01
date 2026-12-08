-- Engine 1 billing core — schema, RPC gates, lifecycle and immutability.
-- Money is the one place where a wrong write is unrecoverable, so the tests cover
-- the deny paths (who may not bill, who may not list, what may not be edited) and
-- the full draft → issued → partially_paid → paid walk.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(18);

-- ── substrate ───────────────────────────────────────────────────────────────
SELECT has_table('public', 'invoices', '(1) invoices exists');
SELECT has_table('public', 'invoice_lines', '(2) invoice_lines exists');
SELECT has_table('public', 'payments', '(3) payments exists');
SELECT has_table('public', 'service_catalog', '(4) service_catalog exists');

-- ── anonymous ───────────────────────────────────────────────────────────────
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":null}', true);

SELECT throws_ok(
  $$ SELECT public.api_create_invoice('e0000000-0000-0000-0000-0000000000d1',
                                      '00000000-0000-0000-0000-0000000000c1') $$,
  'P0001', 'not_authenticated',
  '(5) an unauthenticated caller cannot open an invoice'
);

-- ── a clinician may treat, not bill ─────────────────────────────────────────
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$ SELECT public.api_create_invoice('e0000000-0000-0000-0000-0000000000d1',
                                      '00000000-0000-0000-0000-0000000000c1') $$,
  'P0001', 'not_authorized',
  '(6) a doctor without billing.manage cannot open an invoice'
);

-- ── clinic admin: the full lifecycle ────────────────────────────────────────
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT is(
  (public.api_create_invoice('e0000000-0000-0000-0000-0000000000d1',
                             '00000000-0000-0000-0000-0000000000c1') ->> 'status'),
  'draft',
  '(7) a clinic admin opens a draft invoice'
);

SELECT set_config('test.inv',
  public.api_create_invoice('e0000000-0000-0000-0000-0000000000d1',
                            '00000000-0000-0000-0000-0000000000c1') ->> 'id',
  true);

SELECT is(
  (public.api_add_invoice_line(current_setting('test.inv')::uuid, 1,
     'c1000000-0000-0000-0000-000000000001') ->> 'total')::numeric,
  1500.00::numeric,
  '(8) a catalog line prices itself and rolls up the total'
);

SELECT is(
  (public.api_add_invoice_line(current_setting('test.inv')::uuid, 2,
     'c1000000-0000-0000-0000-000000000002') ->> 'total')::numeric,
  3100.00::numeric,
  '(9) quantity multiplies the unit price'
);

SELECT throws_ok(
  format('SELECT public.api_add_invoice_line(%L, 1, NULL, %L, -500)', current_setting('test.inv'), 'Synthetic charge'),
  'P0001', 'invalid_amount', '(9a) a negative unit price is refused by name');
SELECT throws_ok(
  format('SELECT public.api_add_invoice_line(%L, 0, NULL, %L, 500)', current_setting('test.inv'), 'Synthetic charge'),
  'P0001', 'invalid_quantity', '(9b) a zero quantity is refused by name');

SELECT is(
  (public.api_issue_invoice(current_setting('test.inv')::uuid) ->> 'status'),
  'issued',
  '(10) a priced draft can be issued'
);

SELECT is(
  (public.api_add_invoice_line(current_setting('test.inv')::uuid, 1,
     'c1000000-0000-0000-0000-000000000005') ->> 'reason'),
  'not_draft',
  '(11) an issued invoice refuses new lines (append-only history)'
);

SELECT is(
  (public.api_record_payment(current_setting('test.inv')::uuid, 1000, 'cash', NULL, '11111111-1111-4111-8111-111111111101') ->> 'status'),
  'partially_paid',
  '(12) a part payment moves the invoice to partially_paid'
);

SELECT is(
  (public.api_record_payment(current_setting('test.inv')::uuid, 99999, 'cash', NULL, '11111111-1111-4111-8111-111111111102') ->> 'reason'),
  'exceeds_outstanding',
  '(13) a payment larger than the outstanding balance is refused'
);

SELECT is(
  (public.api_record_payment(current_setting('test.inv')::uuid, 2100, 'card', 'POS-1', '11111111-1111-4111-8111-111111111103') ->> 'status'),
  'paid',
  '(14) settling the balance marks the invoice paid'
);

SELECT is(
  (public.api_void_invoice(current_setting('test.inv')::uuid, 'test') ->> 'reason'),
  'has_payments',
  '(15) an invoice that took money cannot be voided'
);

-- ── the patient's side of the same row ──────────────────────────────────────
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'patient@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$ SELECT public.api_list_invoices('00000000-0000-0000-0000-0000000000c1') $$,
  'P0001', 'not_authorized',
  '(16) a patient cannot list the facility ledger'
);

SELECT * FROM finish();

ROLLBACK;
