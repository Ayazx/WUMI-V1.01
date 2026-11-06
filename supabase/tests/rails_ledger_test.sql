-- Engine 2 — rails ledger. The take has to be a row, not a claim: every collected
-- payment accrues 2.5% (or the facility's configured rate) in the same transaction,
-- the ledger is append-only, and no patient can read it.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(7);

SELECT has_table('public', 'rails_entries', '(1) rails_entries exists');
SELECT has_table('public', 'rail_rates', '(2) rail_rates exists');

-- ── clinic admin records PKR 800 of cash ────────────────────────────────────
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'clinic.admin@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT set_config('test.inv',
  public.api_create_invoice('e0000000-0000-0000-0000-0000000000d1',
                            '00000000-0000-0000-0000-0000000000c1') ->> 'id', true);
SELECT public.api_add_invoice_line(current_setting('test.inv')::uuid, 1,
  'c1000000-0000-0000-0000-000000000002');
SELECT public.api_issue_invoice(current_setting('test.inv')::uuid);

SELECT is(
  (public.api_record_payment(current_setting('test.inv')::uuid, 800, 'cash') ->> 'rail_fee')::numeric,
  20.00::numeric,
  '(3) a PKR 800 collection accrues a PKR 20 take (2.5%)'
);

SELECT is(
  (SELECT count(*)::int FROM public.rails_entries
   WHERE invoice_id = current_setting('test.inv')::uuid),
  1,
  '(4) exactly one ledger row exists per payment'
);

-- Default rate applies when the facility has no negotiated term, and the read
-- path rolls entries up into totals.
SELECT ok(
  (public.api_get_rails_ledger('00000000-0000-0000-0000-0000000000c1') #>> '{totals,fees}')::numeric
    >= 20.00::numeric
  AND (public.api_get_rails_ledger('00000000-0000-0000-0000-0000000000c1') #>> '{rate}')::numeric
    = 0.025::numeric,
  '(5) the ledger reports the 2.5% rate and totals at least this take'
);

-- Append-only: no UPDATE policy exists, so an authenticated caller cannot rewrite it.
UPDATE public.rails_entries SET fee_amount = 0 WHERE true;

SELECT is(
  (SELECT count(*)::int FROM public.rails_entries WHERE fee_amount = 0),
  0,
  '(6) an authenticated caller cannot rewrite a ledger row'
);

-- ── the patient's side ──────────────────────────────────────────────────────
RESET ROLE;
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'patient@wumihealth.dev'))::text, true);
SET LOCAL ROLE authenticated;

SELECT throws_ok(
  $$ SELECT public.api_get_rails_ledger('00000000-0000-0000-0000-0000000000c1') $$,
  'P0001', 'not_authorized',
  '(7) a patient cannot read the rails ledger'
);

SELECT * FROM finish();

ROLLBACK;
