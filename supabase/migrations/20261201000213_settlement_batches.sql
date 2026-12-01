-- 20261201000213_settlement_batches.sql
--
-- Wumi Rails settlement: daily / weekly clinic batches, the platform fee, and a reconciliation
-- that must come out at exactly zero before a batch can be settled.
--
-- ── What existed ────────────────────────────────────────────────────────────────────────────
-- Every collected payment accrues one rails_entries row in the same transaction (…0132):
-- fee_amount = round(amount × rate, 2), rate = the facility's rail_rates row or 0.025. Entries
-- carried a status of accrued / invoiced / settled, but nothing ever moved one past 'accrued', and
-- nothing checked the ledger against the payments and invoices it was derived from.
--
-- ── The rounding question, answered once ────────────────────────────────────────────────────
-- Per-payment fees are each rounded to the paisa. PKR 999 × 2.5% is 24.975, which the ledger holds
-- as 24.98; a batch of such payments drifts upward by half a paisa apiece. So the settled fee is
-- NOT the sum of the rounded ledger rows. It is computed once per batch, in exact numeric
-- arithmetic, from the unrounded products:
--
--     platform_fee = round( Σ (payment.amount × ledger.rate), 2 )
--
-- For a batch at the standard rate that is exactly round(gross × 0.025, 2). The difference from
-- the ledger's own total is stored on the batch as rounding_adjustment — a visible line, bounded
-- by half a paisa per payment — so the batch states both figures and how they reconcile:
--
--     ledger_fee_total + rounding_adjustment = platform_fee        net_payable = gross − platform_fee
--
-- ── Reconciliation ("zero drift") ───────────────────────────────────────────────────────────
-- A batch is 'reconciled' only if every one of these is exactly zero:
--   • payments in the batch with no ledger row, or belonging to another facility
--   • Σ |ledger.base_amount − payment.amount|
--   • Σ |ledger.fee_amount − round(ledger.base_amount × ledger.rate, 2)|
--   • Σ |invoice.amount_paid − Σ of that invoice's payments|   (the ledger-to-invoice leg)
--   • invoices whose status disagrees with their own totals, and payments sitting on void invoices
--   • more than one currency in the batch
-- …and the rounding adjustment is inside its bound. Anything else is stored as an 'exception'
-- batch with the failing figures, holds no payments, and cannot be settled.
--
-- ── The ledger is never edited ──────────────────────────────────────────────────────────────
-- …0132 promised "once an entry exists it is never edited", but only by withholding a client
-- grant. A guard trigger now refuses UPDATE and DELETE for every writer. Settlement therefore does
-- NOT flip rails_entries.status: an entry's settlement state is DERIVED from the batch that holds
-- its payment (reconciled batch → 'invoiced', settled batch → 'settled') and api_get_rails_ledger
-- reports that derived state. Settling a week of payments is one row written, not one per payment.
--
-- Depends on: …0131 (invoices, payments), …0132 (rails_entries, rail_rates), …0113 (facility
-- timezone), …0210 (authz.append_only_guard).

-- ── 1. the ledger is append-only for every writer ───────────────────────────────────────────
DROP TRIGGER IF EXISTS rails_entries_append_only ON public.rails_entries;
CREATE TRIGGER rails_entries_append_only
  BEFORE UPDATE OR DELETE ON public.rails_entries
  FOR EACH ROW EXECUTE FUNCTION authz.append_only_guard();

-- ── 2. batches ──────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.settlement_batches (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id     uuid NOT NULL REFERENCES public.facilities(id) ON DELETE RESTRICT,
  period_kind         text NOT NULL CHECK (period_kind IN ('daily', 'weekly')),
  period_start        date NOT NULL,
  period_end          date NOT NULL,
  window_start        timestamptz NOT NULL,
  window_end          timestamptz NOT NULL,
  currency            char(3) NOT NULL DEFAULT 'PKR',
  payment_count       integer NOT NULL CHECK (payment_count >= 0),
  invoice_count       integer NOT NULL CHECK (invoice_count >= 0),
  gross_collected     numeric(14, 2) NOT NULL CHECK (gross_collected >= 0),
  fee_rate            numeric(6, 5),
  ledger_fee_total    numeric(14, 2) NOT NULL,
  rounding_adjustment numeric(14, 2) NOT NULL DEFAULT 0,
  platform_fee        numeric(14, 2) NOT NULL CHECK (platform_fee >= 0),
  net_payable         numeric(14, 2) NOT NULL,
  status              text NOT NULL CHECK (status IN ('reconciled', 'exception', 'settled')),
  reconciliation      jsonb NOT NULL,
  created_by          uuid NOT NULL,
  created_at          timestamptz NOT NULL DEFAULT now(),
  settled_by          uuid,
  settled_at          timestamptz,
  CONSTRAINT settlement_batches_period_chk CHECK (period_end >= period_start AND window_end > window_start),
  -- The two identities a statement must satisfy, enforced by the table itself.
  CONSTRAINT settlement_batches_fee_identity CHECK (ledger_fee_total + rounding_adjustment = platform_fee),
  CONSTRAINT settlement_batches_net_identity CHECK (net_payable = gross_collected - platform_fee),
  CONSTRAINT settlement_batches_settled_chk  CHECK ((status = 'settled') = (settled_at IS NOT NULL AND settled_by IS NOT NULL))
);

-- One LIVE batch per facility, cadence and period. Exception batches are evidence, not a claim on
-- the period, so a corrected run can follow them.
CREATE UNIQUE INDEX IF NOT EXISTS settlement_batches_period_uq
  ON public.settlement_batches (organization_id, period_kind, period_start)
  WHERE status IN ('reconciled', 'settled');
CREATE INDEX IF NOT EXISTS idx_settlement_batches_org
  ON public.settlement_batches (organization_id, period_start DESC);

CREATE TABLE IF NOT EXISTS public.settlement_batch_items (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_id        uuid NOT NULL REFERENCES public.settlement_batches(id) ON DELETE CASCADE,
  organization_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE RESTRICT,
  payment_id      uuid NOT NULL REFERENCES public.payments(id) ON DELETE RESTRICT,
  invoice_id      uuid NOT NULL REFERENCES public.invoices(id) ON DELETE RESTRICT,
  rails_entry_id  uuid NOT NULL REFERENCES public.rails_entries(id) ON DELETE RESTRICT,
  amount          numeric(12, 2) NOT NULL CHECK (amount > 0),
  rate            numeric(6, 5) NOT NULL,
  fee_amount      numeric(12, 2) NOT NULL,
  received_at     timestamptz NOT NULL,
  -- A payment is settled once, whichever cadence picks it up first.
  CONSTRAINT settlement_batch_items_payment_uq UNIQUE (payment_id)
);

CREATE INDEX IF NOT EXISTS idx_settlement_batch_items_batch ON public.settlement_batch_items (batch_id);

ALTER TABLE public.settlement_batches     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.settlement_batch_items ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.settlement_batches     FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.settlement_batch_items FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.settlement_batches     TO authenticated;
GRANT SELECT ON public.settlement_batch_items TO authenticated;

-- Settlement statements are finance: billing.manage at the facility, and nobody else — not general
-- facility staff, and never a patient.
DROP POLICY IF EXISTS p_settlement_batches_select ON public.settlement_batches;
CREATE POLICY p_settlement_batches_select ON public.settlement_batches
  FOR SELECT TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('billing.manage', settlement_batches.organization_id))
  );

DROP POLICY IF EXISTS p_settlement_batch_items_select ON public.settlement_batch_items;
CREATE POLICY p_settlement_batch_items_select ON public.settlement_batch_items
  FOR SELECT TO authenticated
  USING (
    (SELECT authz.is_active((SELECT auth.uid())))
    AND (SELECT authz.has_permission('billing.manage', settlement_batch_items.organization_id))
  );

-- A batch's money never changes after it is written, and a settled batch never changes at all.
CREATE OR REPLACE FUNCTION authz.settlement_batches_guard()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_mutable text[] := ARRAY['status', 'reconciliation', 'settled_by', 'settled_at'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'settlement_batches is append-only' USING ERRCODE = 'P0001';
  END IF;
  IF OLD.status = 'settled' THEN
    RAISE EXCEPTION 'settlement_batches: a settled batch is final' USING ERRCODE = 'P0001';
  END IF;
  IF (to_jsonb(NEW) - v_mutable) IS DISTINCT FROM (to_jsonb(OLD) - v_mutable) THEN
    RAISE EXCEPTION 'settlement_batches is append-only' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION authz.settlement_batches_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS settlement_batches_guard ON public.settlement_batches;
CREATE TRIGGER settlement_batches_guard
  BEFORE UPDATE OR DELETE ON public.settlement_batches
  FOR EACH ROW EXECUTE FUNCTION authz.settlement_batches_guard();

-- A line is never edited. It can be removed only with its batch (cascade) or when that batch has
-- been demoted to 'exception' — which is what frees its payments for a corrected run.
CREATE OR REPLACE FUNCTION authz.settlement_batch_items_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' AND (
       pg_trigger_depth() > 1
       OR EXISTS (SELECT 1 FROM public.settlement_batches b
                  WHERE b.id = OLD.batch_id AND b.status = 'exception')) THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION 'settlement_batch_items is append-only' USING ERRCODE = 'P0001';
END;
$$;

REVOKE ALL ON FUNCTION authz.settlement_batch_items_guard() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS settlement_batch_items_guard ON public.settlement_batch_items;
CREATE TRIGGER settlement_batch_items_guard
  BEFORE UPDATE OR DELETE ON public.settlement_batch_items
  FOR EACH ROW EXECUTE FUNCTION authz.settlement_batch_items_guard();

DROP TRIGGER IF EXISTS settlement_batches_audit ON public.settlement_batches;
CREATE TRIGGER settlement_batches_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.settlement_batches
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS settlement_batch_items_audit ON public.settlement_batch_items;
CREATE TRIGGER settlement_batch_items_audit
  AFTER INSERT OR UPDATE OR DELETE ON public.settlement_batch_items
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

DROP TRIGGER IF EXISTS rate_limit_write ON public.settlement_batches;
CREATE TRIGGER rate_limit_write
  BEFORE INSERT OR UPDATE ON public.settlement_batches
  FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write();

-- settlement_batch_items deliberately carries NO rate_limit_write trigger. Cutting a batch is ONE
-- action by one manager; the write budget (240/min) is charged once, on the batch row above, which
-- is also where the facility-freeze check runs. Charging per line would make any batch of a few
-- hundred payments fail every time it was attempted.

-- ── 3. the reconciliation ───────────────────────────────────────────────────────────────────
-- One function computes every figure and every check for a given set of payments. Creating a
-- batch, verifying it later and settling it all call THIS, so the three can never disagree about
-- what "reconciled" means. Everything is numeric: no float touches money.
CREATE OR REPLACE FUNCTION authz.settlement_reconcile(
  p_organization_id uuid,
  p_payment_ids     uuid[]
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_requested   integer := COALESCE(array_length(p_payment_ids, 1), 0);
  v_t           record;
  v_inv         record;
  v_contract    numeric(6, 5);
  v_platform    numeric(14, 2);
  v_adjustment  numeric(14, 2);
  v_bound       numeric;
  v_reconciled  boolean;
BEGIN
  SELECT COALESCE((SELECT r.rate FROM public.rail_rates r WHERE r.organization_id = p_organization_id), 0.025)
    INTO v_contract;

  SELECT
    count(*)::int                                                      AS payment_count,
    count(DISTINCT pay.invoice_id)::int                                AS invoice_count,
    COALESCE(sum(pay.amount), 0)::numeric(14, 2)                       AS gross,
    count(*) FILTER (WHERE e.id IS NULL)::int                          AS missing_ledger,
    COALESCE(sum(e.base_amount), 0)::numeric(14, 2)                    AS ledger_base,
    COALESCE(sum(e.fee_amount), 0)::numeric(14, 2)                     AS ledger_fee,
    COALESCE(sum(pay.amount * e.rate), 0)                              AS fee_exact,
    COALESCE(sum(abs(e.base_amount - pay.amount)), 0)                  AS base_drift,
    COALESCE(sum(abs(e.fee_amount - round(e.base_amount * e.rate, 2))), 0) AS fee_drift,
    count(DISTINCT e.currency)::int                                    AS currencies,
    min(e.currency)                                                    AS currency,
    count(DISTINCT e.rate)::int                                        AS rates,
    min(e.rate)                                                        AS rate,
    count(*) FILTER (WHERE e.rate IS DISTINCT FROM v_contract)::int    AS off_contract
  INTO v_t
  FROM public.payments pay
  LEFT JOIN public.rails_entries e ON e.payment_id = pay.id AND e.kind = 'rail_fee'
  WHERE pay.id = ANY (COALESCE(p_payment_ids, '{}'::uuid[]))
    AND pay.organization_id = p_organization_id;

  -- The ledger-to-invoice leg: each invoice touched by the batch must agree with the lifetime sum
  -- of its own payments, and with its own status.
  SELECT
    COALESCE(sum(abs(i.amount_paid - paid.total)), 0)                        AS paid_drift,
    count(*) FILTER (WHERE i.status = 'void')::int                           AS void_invoices,
    count(*) FILTER (WHERE i.status <> authz.invoice_status_for(i))::int     AS status_mismatch
  INTO v_inv
  FROM public.invoices i
  CROSS JOIN LATERAL (
    SELECT COALESCE(sum(p2.amount), 0) AS total FROM public.payments p2 WHERE p2.invoice_id = i.id
  ) paid
  WHERE i.id IN (
    SELECT pay.invoice_id FROM public.payments pay
    WHERE pay.id = ANY (COALESCE(p_payment_ids, '{}'::uuid[]))
      AND pay.organization_id = p_organization_id);

  v_platform   := round(v_t.fee_exact, 2);
  v_adjustment := v_platform - v_t.ledger_fee;
  v_bound      := 0.005 * v_t.payment_count;

  v_reconciled :=
        v_t.payment_count = v_requested
    AND v_t.missing_ledger = 0
    AND v_t.base_drift = 0
    AND v_t.fee_drift = 0
    AND v_t.currencies <= 1
    AND v_inv.paid_drift = 0
    AND v_inv.void_invoices = 0
    AND v_inv.status_mismatch = 0
    AND abs(v_adjustment) <= v_bound;

  RETURN jsonb_build_object(
    'payment_count',       v_t.payment_count,
    'invoice_count',       v_t.invoice_count,
    'currency',            COALESCE(v_t.currency, 'PKR'),
    'gross_collected',     v_t.gross,
    'ledger_base_total',   v_t.ledger_base,
    'ledger_fee_total',    v_t.ledger_fee,
    'fee_exact',           v_t.fee_exact,
    'platform_fee',        v_platform,
    'rounding_adjustment', v_adjustment,
    'net_payable',         v_t.gross - v_platform,
    'fee_rate',            CASE WHEN v_t.rates = 1 THEN v_t.rate END,
    'contract_rate',       v_contract,
    'checks', jsonb_build_object(
      'payments_not_found_or_foreign',   v_requested - v_t.payment_count,
      'payments_without_ledger_entry',   v_t.missing_ledger,
      'ledger_base_vs_payments_drift',   v_t.base_drift,
      'ledger_fee_vs_recomputed_drift',  v_t.fee_drift,
      'invoice_paid_vs_payments_drift',  v_inv.paid_drift,
      'payments_on_void_invoices',       v_inv.void_invoices,
      'invoice_status_mismatches',       v_inv.status_mismatch,
      'currencies_in_batch',             v_t.currencies,
      'entries_off_contract_rate',       v_t.off_contract,
      'rounding_adjustment_bound',       v_bound,
      'rounding_adjustment_within_bound', abs(v_adjustment) <= v_bound),
    'drift_total', v_t.base_drift + v_t.fee_drift + v_inv.paid_drift,
    'reconciled',  v_reconciled
  );
END;
$$;

REVOKE ALL ON FUNCTION authz.settlement_reconcile(uuid, uuid[]) FROM PUBLIC, anon, authenticated;

-- The batch as a client sees it.
CREATE OR REPLACE FUNCTION authz.settlement_batch_json(p_batch public.settlement_batches)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'id',                  p_batch.id,
    'organization_id',     p_batch.organization_id,
    'period_kind',         p_batch.period_kind,
    'period_start',        p_batch.period_start,
    'period_end',          p_batch.period_end,
    'currency',            p_batch.currency,
    'payment_count',       p_batch.payment_count,
    'invoice_count',       p_batch.invoice_count,
    'gross_collected',     p_batch.gross_collected,
    'fee_rate',            p_batch.fee_rate,
    'ledger_fee_total',    p_batch.ledger_fee_total,
    'rounding_adjustment', p_batch.rounding_adjustment,
    'platform_fee',        p_batch.platform_fee,
    'net_payable',         p_batch.net_payable,
    'status',              p_batch.status,
    'reconciliation',      p_batch.reconciliation,
    'created_at',          p_batch.created_at,
    'settled_at',          p_batch.settled_at);
$$;

REVOKE ALL ON FUNCTION authz.settlement_batch_json(public.settlement_batches) FROM PUBLIC, anon, authenticated;

-- billing.manage at the named facility, or refuse.
CREATE OR REPLACE FUNCTION authz.assert_billing_manager(p_organization_id uuid)
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF NOT (SELECT authz.is_active(v_uid))
     OR p_organization_id IS NULL
     OR NOT (SELECT authz.has_permission('billing.manage', p_organization_id)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  RETURN v_uid;
END;
$$;

REVOKE ALL ON FUNCTION authz.assert_billing_manager(uuid) FROM PUBLIC, anon, authenticated;

-- ── 4. api_create_settlement_batch ──────────────────────────────────────────────────────────
-- p_period_kind 'daily'  → the facility-local calendar day p_period_start.
-- p_period_kind 'weekly' → the seven facility-local days starting p_period_start, a Monday.
-- The period must have ENDED: a batch cut while money is still arriving would strand the rest.
CREATE OR REPLACE FUNCTION public.api_create_settlement_batch(
  p_organization_id uuid,
  p_period_kind     text,
  p_period_start    date
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid          uuid;
  v_zone         text;
  v_days         integer;
  v_window_start timestamptz;
  v_window_end   timestamptz;
  v_existing     public.settlement_batches;
  v_ids          uuid[];
  v_rec          jsonb;
  v_batch        public.settlement_batches;
BEGIN
  v_uid := authz.assert_billing_manager(p_organization_id);

  IF p_period_kind IS NULL OR p_period_kind NOT IN ('daily', 'weekly') THEN
    RAISE EXCEPTION 'invalid_period_kind' USING ERRCODE = 'P0001';
  END IF;
  IF p_period_start IS NULL
     OR (p_period_kind = 'weekly' AND extract(isodow FROM p_period_start) <> 1) THEN
    RAISE EXCEPTION 'invalid_period_start' USING ERRCODE = 'P0001';
  END IF;

  v_days         := CASE p_period_kind WHEN 'daily' THEN 1 ELSE 7 END;
  v_zone         := authz.facility_zone(p_organization_id);
  v_window_start := p_period_start::timestamp AT TIME ZONE v_zone;
  v_window_end   := (p_period_start + v_days)::timestamp AT TIME ZONE v_zone;

  IF v_window_end > now() THEN
    RAISE EXCEPTION 'period_not_closed' USING ERRCODE = 'P0001';
  END IF;

  -- Two managers pressing the button together must produce one batch, not a unique violation.
  PERFORM pg_advisory_xact_lock(
    hashtextextended(p_organization_id::text || '|' || p_period_kind || '|' || p_period_start::text, 0));

  SELECT b.* INTO v_existing
  FROM public.settlement_batches b
  WHERE b.organization_id = p_organization_id
    AND b.period_kind = p_period_kind
    AND b.period_start = p_period_start
    AND b.status IN ('reconciled', 'settled');
  IF v_existing.id IS NOT NULL THEN
    RETURN jsonb_build_object('created', false, 'reason', 'already_exists',
                              'batch', authz.settlement_batch_json(v_existing));
  END IF;

  -- Every payment collected in the window that no batch has claimed yet.
  SELECT array_agg(pay.id ORDER BY pay.received_at, pay.id) INTO v_ids
  FROM public.payments pay
  WHERE pay.organization_id = p_organization_id
    AND pay.received_at >= v_window_start
    AND pay.received_at <  v_window_end
    AND NOT EXISTS (SELECT 1 FROM public.settlement_batch_items it WHERE it.payment_id = pay.id);

  IF v_ids IS NULL THEN
    RETURN jsonb_build_object('created', false, 'reason', 'no_collections',
                              'period_kind', p_period_kind, 'period_start', p_period_start);
  END IF;

  v_rec := authz.settlement_reconcile(p_organization_id, v_ids);

  INSERT INTO public.settlement_batches (
    organization_id, period_kind, period_start, period_end, window_start, window_end, currency,
    payment_count, invoice_count, gross_collected, fee_rate, ledger_fee_total, rounding_adjustment,
    platform_fee, net_payable, status, reconciliation, created_by)
  VALUES (
    p_organization_id, p_period_kind, p_period_start, p_period_start + (v_days - 1),
    v_window_start, v_window_end, (v_rec ->> 'currency')::char(3),
    (v_rec ->> 'payment_count')::int, (v_rec ->> 'invoice_count')::int,
    (v_rec ->> 'gross_collected')::numeric, (v_rec ->> 'fee_rate')::numeric,
    (v_rec ->> 'ledger_fee_total')::numeric, (v_rec ->> 'rounding_adjustment')::numeric,
    (v_rec ->> 'platform_fee')::numeric, (v_rec ->> 'net_payable')::numeric,
    CASE WHEN (v_rec ->> 'reconciled')::boolean THEN 'reconciled' ELSE 'exception' END,
    v_rec, v_uid)
  RETURNING * INTO v_batch;

  -- Only a reconciled batch claims its payments. An exception batch is a report of what is wrong.
  IF v_batch.status = 'reconciled' THEN
    INSERT INTO public.settlement_batch_items (
      batch_id, organization_id, payment_id, invoice_id, rails_entry_id, amount, rate, fee_amount, received_at)
    SELECT v_batch.id, p_organization_id, pay.id, pay.invoice_id, e.id, pay.amount, e.rate, e.fee_amount, pay.received_at
    FROM public.payments pay
    JOIN public.rails_entries e ON e.payment_id = pay.id AND e.kind = 'rail_fee'
    WHERE pay.id = ANY (v_ids);
  END IF;

  RETURN jsonb_build_object(
    'created',    true,
    'reconciled', v_batch.status = 'reconciled',
    'batch',      authz.settlement_batch_json(v_batch));
END;
$$;

REVOKE ALL ON FUNCTION public.api_create_settlement_batch(uuid, text, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_create_settlement_batch(uuid, text, date) TO authenticated;

-- ── 5. api_verify_settlement_batch ──────────────────────────────────────────────────────────
-- Re-runs the reconciliation against the ledger, payments and invoices AS THEY ARE NOW, and checks
-- the batch's stored figures against its own items. Read-only: it reports, it does not repair.
CREATE OR REPLACE FUNCTION public.api_verify_settlement_batch(
  p_batch_id        uuid,
  p_organization_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid    uuid;
  v_batch  public.settlement_batches;
  v_ids    uuid[];
  v_rec    jsonb;
  v_count  integer;
  v_gross  numeric;
  v_ledger numeric;
  v_exact  numeric;
  v_stored boolean;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  v_uid := authz.assert_billing_manager(p_organization_id);

  SELECT b.* INTO v_batch
  FROM public.settlement_batches b
  WHERE b.id = p_batch_id AND b.organization_id = p_organization_id;
  IF v_batch.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT array_agg(it.payment_id), count(*)::int,
         COALESCE(sum(it.amount), 0), COALESCE(sum(it.fee_amount), 0), COALESCE(sum(it.amount * it.rate), 0)
    INTO v_ids, v_count, v_gross, v_ledger, v_exact
  FROM public.settlement_batch_items it
  WHERE it.batch_id = p_batch_id;

  v_rec := authz.settlement_reconcile(p_organization_id, v_ids);

  -- The stored statement must equal the sum of its own lines, to the paisa.
  v_stored := v_batch.status = 'exception'
           OR (    v_batch.payment_count    = v_count
               AND v_batch.gross_collected  = v_gross
               AND v_batch.ledger_fee_total = v_ledger
               AND v_batch.platform_fee     = round(v_exact, 2)
               AND v_batch.gross_collected  = (v_rec ->> 'gross_collected')::numeric
               AND v_batch.platform_fee     = (v_rec ->> 'platform_fee')::numeric
               AND v_batch.net_payable      = (v_rec ->> 'net_payable')::numeric);

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(p_organization_id)), 'settlement_batches', p_batch_id, 'READ',
          jsonb_build_object('op', 'verify_settlement_batch', 'organization_id', p_organization_id));

  RETURN jsonb_build_object(
    'batch_id',                   p_batch_id,
    'status',                     v_batch.status,
    'verified',                   v_batch.status <> 'exception'
                                  AND (v_rec ->> 'reconciled')::boolean AND v_stored,
    'stored_totals_match_items',  v_stored,
    'drift_total',                (v_rec ->> 'drift_total')::numeric,
    'reconciliation',             CASE WHEN v_batch.status = 'exception' THEN v_batch.reconciliation ELSE v_rec END
  );
END;
$$;

REVOKE ALL ON FUNCTION public.api_verify_settlement_batch(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_verify_settlement_batch(uuid, uuid) TO authenticated;

-- ── 6. api_settle_settlement_batch ──────────────────────────────────────────────────────────
-- Marks the batch settled — but only after reconciling AGAIN, because the figures that were true
-- when the batch was cut may not be true now. A batch that no longer reconciles is demoted to
-- 'exception', its payments are released for a corrected run, and the failure is reported; that
-- outcome is RETURNED, not raised, so the demotion is not rolled back with the error.
CREATE OR REPLACE FUNCTION public.api_settle_settlement_batch(
  p_batch_id        uuid,
  p_organization_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid   uuid;
  v_batch public.settlement_batches;
  v_ids   uuid[];
  v_rec   jsonb;
BEGIN
  v_uid := authz.assert_billing_manager(p_organization_id);

  SELECT b.* INTO v_batch
  FROM public.settlement_batches b
  WHERE b.id = p_batch_id AND b.organization_id = p_organization_id
  FOR UPDATE;
  IF v_batch.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  IF v_batch.status = 'settled' THEN
    RETURN jsonb_build_object('settled', true, 'already_settled', true,
                              'batch', authz.settlement_batch_json(v_batch));
  END IF;
  IF v_batch.status <> 'reconciled' THEN
    RAISE EXCEPTION 'batch_not_settleable' USING ERRCODE = 'P0001';
  END IF;

  SELECT array_agg(it.payment_id) INTO v_ids
  FROM public.settlement_batch_items it WHERE it.batch_id = p_batch_id;

  v_rec := authz.settlement_reconcile(p_organization_id, v_ids);

  IF NOT (v_rec ->> 'reconciled')::boolean
     OR (v_rec ->> 'gross_collected')::numeric <> v_batch.gross_collected
     OR (v_rec ->> 'platform_fee')::numeric    <> v_batch.platform_fee THEN
    UPDATE public.settlement_batches SET status = 'exception', reconciliation = v_rec
     WHERE id = p_batch_id
    RETURNING * INTO v_batch;
    DELETE FROM public.settlement_batch_items WHERE batch_id = p_batch_id;
    RETURN jsonb_build_object('settled', false, 'reason', 'reconciliation_failed',
                              'batch', authz.settlement_batch_json(v_batch));
  END IF;

  UPDATE public.settlement_batches SET status = 'settled', settled_by = v_uid, settled_at = now()
   WHERE id = p_batch_id
  RETURNING * INTO v_batch;

  RETURN jsonb_build_object('settled', true, 'already_settled', false,
                            'batch', authz.settlement_batch_json(v_batch));
END;
$$;

REVOKE ALL ON FUNCTION public.api_settle_settlement_batch(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_settle_settlement_batch(uuid, uuid) TO authenticated;

-- ── 7. reads ────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.api_list_settlement_batches(
  p_organization_id uuid,
  p_limit           integer DEFAULT 30
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid     uuid;
  v_batches jsonb;
  v_totals  jsonb;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  v_uid := authz.assert_billing_manager(p_organization_id);

  SELECT COALESCE(jsonb_agg(authz.settlement_batch_json(b) - 'reconciliation'
                            ORDER BY b.period_start DESC, b.created_at DESC), '[]'::jsonb)
  INTO v_batches
  FROM (
    SELECT * FROM public.settlement_batches sb
    WHERE sb.organization_id = p_organization_id
    ORDER BY sb.period_start DESC, sb.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 30), 1), 200)
  ) b;

  SELECT jsonb_build_object(
           'batches',         count(*) FILTER (WHERE sb.status <> 'exception'),
           'exceptions',      count(*) FILTER (WHERE sb.status = 'exception'),
           'gross_collected', COALESCE(sum(sb.gross_collected) FILTER (WHERE sb.status <> 'exception'), 0),
           'platform_fee',    COALESCE(sum(sb.platform_fee)    FILTER (WHERE sb.status <> 'exception'), 0),
           'net_payable',     COALESCE(sum(sb.net_payable)     FILTER (WHERE sb.status <> 'exception'), 0),
           'settled_fee',     COALESCE(sum(sb.platform_fee)    FILTER (WHERE sb.status = 'settled'), 0),
           'awaiting_settlement_fee',
                              COALESCE(sum(sb.platform_fee)    FILTER (WHERE sb.status = 'reconciled'), 0))
  INTO v_totals
  FROM public.settlement_batches sb
  WHERE sb.organization_id = p_organization_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(p_organization_id)), 'settlement_batches', NULL, 'READ',
          jsonb_build_object('op', 'list_settlement_batches', 'organization_id', p_organization_id));

  RETURN jsonb_build_object('organization_id', p_organization_id, 'totals', v_totals, 'batches', v_batches);
END;
$$;

REVOKE ALL ON FUNCTION public.api_list_settlement_batches(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_settlement_batches(uuid, integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.api_get_settlement_batch(
  p_batch_id        uuid,
  p_organization_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid   uuid;
  v_batch public.settlement_batches;
  v_items jsonb;
BEGIN
  PERFORM authz.rate_limit('clinical_read', 600, 3600);
  v_uid := authz.assert_billing_manager(p_organization_id);

  SELECT b.* INTO v_batch
  FROM public.settlement_batches b
  WHERE b.id = p_batch_id AND b.organization_id = p_organization_id;
  IF v_batch.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'payment_id',     it.payment_id,
           'invoice_id',     it.invoice_id,
           'invoice_number', i.number,
           'rails_entry_id', it.rails_entry_id,
           'amount',         it.amount,
           'rate',           it.rate,
           'fee_amount',     it.fee_amount,
           'received_at',    it.received_at
         ) ORDER BY it.received_at, it.payment_id), '[]'::jsonb)
  INTO v_items
  FROM public.settlement_batch_items it
  JOIN public.invoices i ON i.id = it.invoice_id
  WHERE it.batch_id = p_batch_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, (SELECT authz.current_role_at(p_organization_id)), 'settlement_batches', p_batch_id, 'READ',
          jsonb_build_object('op', 'get_settlement_batch', 'organization_id', p_organization_id));

  RETURN jsonb_build_object('batch', authz.settlement_batch_json(v_batch), 'items', v_items);
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_settlement_batch(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_get_settlement_batch(uuid, uuid) TO authenticated;

-- ── 8. the ledger read reports the DERIVED settlement state ─────────────────────────────────
CREATE OR REPLACE FUNCTION authz.rails_entry_status(p_payment_id uuid, p_stored_status text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(
    (SELECT CASE b.status WHEN 'settled' THEN 'settled' ELSE 'invoiced' END
       FROM public.settlement_batch_items it
       JOIN public.settlement_batches b ON b.id = it.batch_id
      WHERE it.payment_id = p_payment_id
        AND b.status IN ('reconciled', 'settled')),
    p_stored_status);
$$;

REVOKE ALL ON FUNCTION authz.rails_entry_status(uuid, text) FROM PUBLIC, anon, authenticated;

-- …0132's read, unchanged except that `status` — per entry and in the totals — comes from
-- authz.rails_entry_status, and the totals gain 'invoiced' (in a reconciled batch, not yet settled).
CREATE OR REPLACE FUNCTION public.api_get_rails_ledger_unbudgeted(
  p_organization_id uuid,
  p_limit integer DEFAULT 50
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $fn$
declare
  v_uid     uuid;
  v_entries jsonb;
  v_totals  jsonb;
  v_rate    numeric(6, 5);
begin
  v_uid := (select auth.uid());
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not (
    (select authz.has_permission('billing.manage', p_organization_id))
    or (select authz.has_facility_access(p_organization_id))
  ) then
    raise exception 'not_authorized' using errcode = 'P0001';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', e.id, 'kind', e.kind, 'source', e.source,
           'base_amount', e.base_amount, 'rate', e.rate, 'fee_amount', e.fee_amount,
           'currency', e.currency, 'status', authz.rails_entry_status(e.payment_id, e.status),
           'invoice_number', i.number, 'accrued_at', e.accrued_at
         ) order by e.accrued_at desc), '[]'::jsonb)
  into v_entries
  from (
    select * from public.rails_entries
    where organization_id = p_organization_id
    order by accrued_at desc
    limit least(coalesce(p_limit, 50), 500)
  ) e
  left join public.invoices i on i.id = e.invoice_id;

  select jsonb_build_object(
           'entries', count(*),
           'base', coalesce(sum(x.base_amount), 0),
           'fees', coalesce(sum(x.fee_amount), 0),
           'accrued', coalesce(sum(x.fee_amount) filter (where x.derived_status = 'accrued'), 0),
           'invoiced', coalesce(sum(x.fee_amount) filter (where x.derived_status = 'invoiced'), 0),
           'settled', coalesce(sum(x.fee_amount) filter (where x.derived_status = 'settled'), 0)
         )
  into v_totals
  from (
    select e.base_amount, e.fee_amount,
           authz.rails_entry_status(e.payment_id, e.status) as derived_status
    from public.rails_entries e
    where e.organization_id = p_organization_id
  ) x;

  select rate into v_rate from public.rail_rates where organization_id = p_organization_id;

  insert into authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  values (v_uid, (select authz.current_role_at(p_organization_id)), 'rails_entries', null,
          'READ', jsonb_build_object('op', 'get_rails_ledger',
                                     'organization_id', p_organization_id));

  return jsonb_build_object(
    'rate', coalesce(v_rate, 0.025),
    'totals', v_totals,
    'entries', v_entries);
end
$fn$;
