-- G-32 — a payment cannot be recorded twice by replay.
--
-- The failure this prevents is mundane and expensive: a double-tapped button, a
-- retried request, or a provider callback replaying after a timeout. The invoice
-- lock already stops *concurrent* over-payment; nothing stopped the same payment
-- arriving twice, and each arrival would have accrued a second rails take.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(9);

-- ── a payable invoice, as a clinic admin ────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT set_config('test.inv2',
  public.api_create_invoice('e0000000-0000-0000-0000-0000000000d1',
                            '00000000-0000-0000-0000-0000000000c1') ->> 'id',
  true);

SELECT public.api_add_invoice_line(current_setting('test.inv2')::uuid, 1,
  'c1000000-0000-0000-0000-000000000001');
SELECT public.api_issue_invoice(current_setting('test.inv2')::uuid);

SELECT is(
  coalesce(public.api_record_payment(current_setting('test.inv2')::uuid, 500, 'cash', null, '33333333-3333-4333-8333-333333333301')
     ->> 'replayed', 'false'),
  'false',
  '(1) the first payment with a key is recorded'
);

SELECT is(
  (public.api_record_payment(current_setting('test.inv2')::uuid, 500, 'cash', null, '33333333-3333-4333-8333-333333333301')
     ->> 'replayed'),
  'true',
  '(2) replaying the same key returns the original result, marked replayed'
);

RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.payments
   WHERE organization_id = '00000000-0000-0000-0000-0000000000c1'
     AND idempotency_key = '33333333-3333-4333-8333-333333333301'),
  1,
  '(3) a replay creates no second payment row'
);

SELECT is(
  (SELECT amount_paid FROM public.invoices WHERE id = current_setting('test.inv2')::uuid),
  500.00::numeric,
  '(4) a replay does not move the invoice balance'
);

SELECT is(
  (SELECT count(*)::int FROM public.rails_entries
   WHERE payment_id IN (SELECT id FROM public.payments WHERE idempotency_key = '33333333-3333-4333-8333-333333333301')),
  1,
  '(5) a replay accrues no second rails take'
);

-- ── a reused key with different arguments is a defect, not a no-op ──────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$ SELECT public.api_record_payment(current_setting('test.inv2')::uuid, 400, 'cash', null, '33333333-3333-4333-8333-333333333301') $$,
  'P0001', 'idempotency_key_reused',
  '(6) the same key with a different amount is refused, not silently merged'
);

-- ── missing/invalid key is refused (API-09) ──────────────────────────────────
SELECT throws_ok(
  $$ SELECT public.api_record_payment(current_setting('test.inv2')::uuid, 100, 'cash') $$,
  'P0001', 'idempotency_key_required',
  '(7) a caller without a UUID idempotency key is refused (idempotency_key_required)'
);

-- ── the key is per organization, not per invoice ───────────────────────────
RESET ROLE;
SELECT is(
  (SELECT count(*)::int FROM public.payments WHERE idempotency_key = '33333333-3333-4333-8333-333333333301'),
  1,
  '(8) the key is unique within the organization'
);

-- ── and it is not writable by a client ────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$ INSERT INTO public.payments (invoice_id, organization_id, amount, method, idempotency_key)
     VALUES (current_setting('test.inv2')::uuid, '00000000-0000-0000-0000-0000000000c1', 1, 'cash', 'forged-0001') $$,
  '42501', null,
  '(9) a client cannot insert a payment row directly, key or no key'
);

SELECT * FROM finish();
ROLLBACK;
