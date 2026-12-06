-- Pharmacy lifecycle: verified lot/expiry stock, lot-tracked dispensing with partial
-- fills, counselling and handover, governed generic/brand substitution, recall
-- quarantine, patient returns/refunds, and shift-exception reconciliation.
-- (PH01-PH07, ST09, ST10, A10)
--
-- Nothing here invents a product, price, schedule or restriction list. Stock can only
-- be received against a product from the facility market's current verified catalog
-- release (0243), so a deployment without an installed snapshot fails closed. The
-- restricted/controlled register is empty until an authorised operator installs it.

INSERT INTO authz.permissions (permission, description) VALUES
  ('pharmacy.inventory.manage', 'Receive, adjust, quarantine and return pharmacy stock'),
  ('pharmacy.shift.manage', 'Assign accountable owners for outstanding pharmacy work')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('pharmacist', 'pharmacy.inventory.manage'),
  ('pharmacist', 'pharmacy.shift.manage')
ON CONFLICT (role, permission) DO NOTHING;

-- ── Registers installed by authorised operators (no fabricated content) ─────────────────
CREATE TABLE authz.medication_restriction_classes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  formulary_system text NOT NULL DEFAULT 'urn:wumi:formulary' CHECK (formulary_system = 'urn:wumi:formulary'),
  formulary_code text NOT NULL,
  restriction_class text NOT NULL CHECK (restriction_class IN ('controlled', 'restricted')),
  source_reference text NOT NULL CHECK (length(btrim(source_reference)) BETWEEN 3 AND 300),
  approved_by uuid NOT NULL REFERENCES auth.users(id),
  approved_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (formulary_system, formulary_code),
  FOREIGN KEY (formulary_system, formulary_code) REFERENCES public.codes(system, code)
);

-- ── Stock ledger ─────────────────────────────────────────────────────────────────────────
CREATE TABLE authz.pharmacy_inventory_lots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  catalog_product_id uuid NOT NULL REFERENCES authz.medication_catalog_products(id),
  formulary_code text NOT NULL,
  lot_number text NOT NULL CHECK (length(btrim(lot_number)) BETWEEN 1 AND 80),
  expiry_date date NOT NULL CHECK (isfinite(expiry_date)),
  quantity_on_hand numeric NOT NULL DEFAULT 0 CHECK (quantity_on_hand >= 0),
  unit text NOT NULL CHECK (length(btrim(unit)) BETWEEN 1 AND 50),
  status text NOT NULL DEFAULT 'available'
    CHECK (status IN ('available', 'quarantined_recall', 'quarantined_return', 'expired', 'depleted')),
  supplier_ref text NOT NULL CHECK (length(btrim(supplier_ref)) BETWEEN 1 AND 120),
  source_dispense_id uuid REFERENCES public.medication_dispenses(id),
  recall_reference text CHECK (recall_reference IS NULL OR length(btrim(recall_reference)) BETWEEN 3 AND 120),
  received_by uuid NOT NULL REFERENCES auth.users(id),
  received_at timestamptz NOT NULL DEFAULT now(),
  request_id uuid NOT NULL,
  request_digest text NOT NULL,
  UNIQUE (facility_id, request_id),
  UNIQUE (facility_id, id),
  -- A returned patient medicine is never re-shelved: its lot row is quarantined for life.
  CHECK (source_dispense_id IS NULL OR status IN ('quarantined_return', 'depleted'))
);
CREATE INDEX pharmacy_inventory_lots_lookup
  ON authz.pharmacy_inventory_lots (facility_id, catalog_product_id, lot_number);
CREATE INDEX pharmacy_inventory_lots_expiry
  ON authz.pharmacy_inventory_lots (facility_id, expiry_date) WHERE status = 'available';

CREATE TABLE authz.pharmacy_inventory_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL,
  lot_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('receive', 'dispense', 'partial_dispense', 'return', 'recall_quarantine', 'adjustment')),
  quantity_delta numeric NOT NULL,
  dispense_id uuid REFERENCES public.medication_dispenses(id),
  reason_cipher bytea,
  actor_uid uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  request_id uuid NOT NULL,
  FOREIGN KEY (facility_id, lot_id) REFERENCES authz.pharmacy_inventory_lots(facility_id, id),
  UNIQUE (facility_id, request_id),
  CHECK (CASE kind
    WHEN 'receive' THEN quantity_delta > 0
    WHEN 'return' THEN quantity_delta > 0
    WHEN 'dispense' THEN quantity_delta < 0 AND dispense_id IS NOT NULL
    WHEN 'partial_dispense' THEN quantity_delta < 0 AND dispense_id IS NOT NULL
    WHEN 'recall_quarantine' THEN quantity_delta = 0
    ELSE quantity_delta <> 0 AND reason_cipher IS NOT NULL END)
);
CREATE INDEX pharmacy_inventory_movements_lot ON authz.pharmacy_inventory_movements (lot_id, created_at DESC);
CREATE INDEX pharmacy_inventory_movements_dispense ON authz.pharmacy_inventory_movements (dispense_id)
  WHERE dispense_id IS NOT NULL;

-- ── Dispense-side lifecycle ──────────────────────────────────────────────────────────────
CREATE TABLE authz.pharmacy_partial_fills (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  medication_request_id uuid NOT NULL REFERENCES public.medication_requests(id),
  dispense_id uuid NOT NULL UNIQUE REFERENCES public.medication_dispenses(id),
  lot_id uuid NOT NULL,
  fill_number integer NOT NULL CHECK (fill_number >= 1),
  dispensed_qty numeric NOT NULL CHECK (dispensed_qty > 0),
  remaining_qty numeric CHECK (remaining_qty IS NULL OR remaining_qty >= 0),
  counseling_confirmed boolean NOT NULL CHECK (counseling_confirmed),
  handover_recipient_type text NOT NULL CHECK (handover_recipient_type IN ('patient', 'proxy')),
  proxy_relationship_cipher bytea,
  recorded_by uuid NOT NULL REFERENCES auth.users(id),
  recorded_at timestamptz NOT NULL DEFAULT now(),
  request_id uuid NOT NULL,
  request_digest text NOT NULL,
  FOREIGN KEY (facility_id, lot_id) REFERENCES authz.pharmacy_inventory_lots(facility_id, id),
  UNIQUE (facility_id, request_id),
  CHECK ((handover_recipient_type = 'proxy') = (proxy_relationship_cipher IS NOT NULL))
);
CREATE INDEX pharmacy_partial_fills_request ON authz.pharmacy_partial_fills (medication_request_id, fill_number);

CREATE TABLE authz.pharmacy_substitution_authorizations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  medication_request_id uuid NOT NULL REFERENCES public.medication_requests(id),
  catalog_product_id uuid NOT NULL REFERENCES authz.medication_catalog_products(id),
  authorized_by uuid NOT NULL REFERENCES auth.users(id),
  authorized_at timestamptz NOT NULL DEFAULT now(),
  reason_cipher bytea NOT NULL,
  UNIQUE (medication_request_id, catalog_product_id)
);

CREATE TABLE authz.pharmacy_substitution_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  medication_request_id uuid NOT NULL REFERENCES public.medication_requests(id),
  dispense_id uuid NOT NULL UNIQUE REFERENCES public.medication_dispenses(id),
  prescribed_product jsonb NOT NULL,
  dispensed_catalog_product_id uuid NOT NULL REFERENCES authz.medication_catalog_products(id),
  substitution_kind text NOT NULL CHECK (substitution_kind IN ('generic_to_brand', 'brand_to_generic', 'brand_to_brand', 'generic_to_generic')),
  ingredient_rxcuis text[] NOT NULL CHECK (cardinality(ingredient_rxcuis) > 0),
  dosage_form text NOT NULL,
  release_characteristic text NOT NULL,
  restriction_class text,
  prescriber_authorization_id uuid REFERENCES authz.pharmacy_substitution_authorizations(id),
  reason_cipher bytea NOT NULL,
  recorded_by uuid NOT NULL REFERENCES auth.users(id),
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK (restriction_class IS NULL OR prescriber_authorization_id IS NOT NULL)
);
CREATE INDEX pharmacy_substitution_events_facility ON authz.pharmacy_substitution_events (facility_id, recorded_at DESC);

CREATE TABLE authz.pharmacy_returns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  dispense_id uuid NOT NULL REFERENCES public.medication_dispenses(id),
  source_lot_id uuid NOT NULL,
  quarantine_lot_id uuid NOT NULL,
  quantity numeric NOT NULL CHECK (quantity > 0),
  reason_code text NOT NULL CHECK (reason_code IN
    ('adverse_reaction', 'prescription_changed', 'dispensing_error', 'patient_declined', 'recall', 'other')),
  refund_amount numeric(12,2) NOT NULL CHECK (refund_amount >= 0),
  currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  recorded_by uuid NOT NULL REFERENCES auth.users(id),
  recorded_at timestamptz NOT NULL DEFAULT now(),
  request_id uuid NOT NULL,
  request_digest text NOT NULL,
  FOREIGN KEY (facility_id, source_lot_id) REFERENCES authz.pharmacy_inventory_lots(facility_id, id),
  FOREIGN KEY (facility_id, quarantine_lot_id) REFERENCES authz.pharmacy_inventory_lots(facility_id, id),
  UNIQUE (facility_id, request_id)
);
CREATE INDEX pharmacy_returns_dispense ON authz.pharmacy_returns (dispense_id);

CREATE TABLE authz.pharmacy_prescription_owners (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  medication_request_id uuid NOT NULL REFERENCES public.medication_requests(id),
  owner_uid uuid NOT NULL REFERENCES auth.users(id),
  assigned_by uuid NOT NULL REFERENCES auth.users(id),
  assigned_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  note_cipher bytea,
  request_id uuid NOT NULL,
  UNIQUE (facility_id, request_id)
);
CREATE INDEX pharmacy_prescription_owners_current
  ON authz.pharmacy_prescription_owners (medication_request_id, assigned_at DESC);

-- Every new table is reached only through the RPCs below; facility freeze, write budget
-- and attributable audit apply to every write.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['medication_restriction_classes', 'pharmacy_inventory_lots',
    'pharmacy_inventory_movements', 'pharmacy_partial_fills', 'pharmacy_substitution_authorizations',
    'pharmacy_substitution_events', 'pharmacy_returns', 'pharmacy_prescription_owners'] LOOP
    EXECUTE format('ALTER TABLE authz.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON authz.%I FROM PUBLIC, anon, authenticated', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE INSERT OR UPDATE ON authz.%I FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write()',
      t || '_write_guard', t);
    EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON authz.%I FOR EACH ROW EXECUTE FUNCTION authz.audit_row()',
      t || '_audit', t);
  END LOOP;
END;
$$;

-- Ledger history is append-only, including for privileged sessions.
CREATE FUNCTION authz.pharmacy_ledger_append_only()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'pharmacy_ledger_append_only' USING ERRCODE = 'P0001';
END;
$$;
REVOKE ALL ON FUNCTION authz.pharmacy_ledger_append_only() FROM PUBLIC, anon, authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['pharmacy_inventory_movements', 'pharmacy_partial_fills',
    'pharmacy_substitution_events', 'pharmacy_returns', 'pharmacy_prescription_owners'] LOOP
    EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE OR DELETE ON authz.%I FOR EACH ROW EXECUTE FUNCTION authz.pharmacy_ledger_append_only()',
      t || '_append_only', t);
  END LOOP;
END;
$$;

-- Lot identity never changes after receipt; only status, balance and recall reference move.
CREATE FUNCTION authz.guard_pharmacy_lot_identity()
RETURNS trigger LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'pharmacy_ledger_append_only' USING ERRCODE = 'P0001';
  END IF;
  IF (NEW.facility_id, NEW.catalog_product_id, NEW.formulary_code, NEW.lot_number, NEW.expiry_date, NEW.unit,
      NEW.supplier_ref, NEW.source_dispense_id, NEW.received_by, NEW.received_at, NEW.request_id, NEW.request_digest)
     IS DISTINCT FROM
     (OLD.facility_id, OLD.catalog_product_id, OLD.formulary_code, OLD.lot_number, OLD.expiry_date, OLD.unit,
      OLD.supplier_ref, OLD.source_dispense_id, OLD.received_by, OLD.received_at, OLD.request_id, OLD.request_digest) THEN
    RAISE EXCEPTION 'pharmacy_lot_identity_immutable' USING ERRCODE = 'P0001';
  END IF;
  -- A quarantine is never silently lifted back to sale.
  IF OLD.status IN ('quarantined_recall', 'quarantined_return') AND NEW.status IN ('available') THEN
    RAISE EXCEPTION 'pharmacy_quarantine_irreversible' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.guard_pharmacy_lot_identity() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER pharmacy_inventory_lots_identity
  BEFORE UPDATE OR DELETE ON authz.pharmacy_inventory_lots
  FOR EACH ROW EXECUTE FUNCTION authz.guard_pharmacy_lot_identity();

-- The single path that changes a balance. Every insert path is covered, so the dispense
-- guard cannot be bypassed by a future caller.
CREATE FUNCTION authz.apply_pharmacy_movement()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_lot authz.pharmacy_inventory_lots;
BEGIN
  SELECT l.* INTO v_lot FROM authz.pharmacy_inventory_lots l
  WHERE l.id = NEW.lot_id AND l.facility_id = NEW.facility_id
  FOR UPDATE;
  IF v_lot.id IS NULL THEN
    RAISE EXCEPTION 'lot_not_found' USING ERRCODE = 'P0001';
  END IF;

  IF NEW.kind IN ('dispense', 'partial_dispense') THEN
    -- Hard safety guard: never supply from a recalled, returned, expired or empty lot.
    IF v_lot.status <> 'available' THEN
      RAISE EXCEPTION 'lot_not_available' USING ERRCODE = 'P0001';
    END IF;
    IF v_lot.expiry_date <= current_date THEN
      RAISE EXCEPTION 'lot_expired' USING ERRCODE = 'P0001';
    END IF;
  ELSIF NEW.kind = 'receive' AND (v_lot.status <> 'available' OR v_lot.expiry_date <= current_date) THEN
    RAISE EXCEPTION 'expired_stock' USING ERRCODE = 'P0001';
  ELSIF NEW.kind = 'return' AND v_lot.status <> 'quarantined_return' THEN
    RAISE EXCEPTION 'return_must_be_quarantined' USING ERRCODE = 'P0001';
  END IF;

  IF v_lot.quantity_on_hand + NEW.quantity_delta < 0 THEN
    RAISE EXCEPTION 'insufficient_stock' USING ERRCODE = 'P0001';
  END IF;

  UPDATE authz.pharmacy_inventory_lots
     SET quantity_on_hand = quantity_on_hand + NEW.quantity_delta,
         status = CASE
           WHEN status = 'available' AND quantity_on_hand + NEW.quantity_delta = 0 THEN 'depleted'
           WHEN status = 'depleted' AND quantity_on_hand + NEW.quantity_delta > 0 THEN 'available'
           ELSE status END
   WHERE id = v_lot.id;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.apply_pharmacy_movement() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER pharmacy_inventory_movements_apply
  BEFORE INSERT ON authz.pharmacy_inventory_movements
  FOR EACH ROW EXECUTE FUNCTION authz.apply_pharmacy_movement();

-- Over-dispense guard at the ledger, under the prescription row lock, so concurrent
-- partial fills on one prescription serialise and can never exceed the per-fill quantity.
CREATE FUNCTION authz.guard_pharmacy_partial_fill()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_authorized numeric;
  v_already numeric;
BEGIN
  SELECT mr.dispense_quantity INTO v_authorized
  FROM public.medication_requests mr WHERE mr.id = NEW.medication_request_id
  FOR UPDATE;
  SELECT COALESCE(sum(pf.dispensed_qty), 0) INTO v_already
  FROM authz.pharmacy_partial_fills pf
  WHERE pf.medication_request_id = NEW.medication_request_id AND pf.fill_number = NEW.fill_number;
  IF v_authorized IS NOT NULL AND v_already + NEW.dispensed_qty > v_authorized THEN
    RAISE EXCEPTION 'over_dispense' USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION authz.guard_pharmacy_partial_fill() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER pharmacy_partial_fills_guard
  BEFORE INSERT ON authz.pharmacy_partial_fills
  FOR EACH ROW EXECUTE FUNCTION authz.guard_pharmacy_partial_fill();

-- ── Helpers ──────────────────────────────────────────────────────────────────────────────
CREATE FUNCTION authz.require_pharmacy_inventory_access(p_facility_id uuid, p_permission text)
RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  IF p_facility_id IS NULL
     OR authz.is_active((SELECT auth.uid())) IS NOT TRUE
     OR authz.has_facility_access(p_facility_id) IS NOT TRUE
     OR authz.has_permission(p_permission, p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION authz.require_pharmacy_inventory_access(uuid, text) FROM PUBLIC, anon, authenticated;

-- Normalised release characteristic: an unstated release is immediate release; anything
-- else is kept distinct so IR and ER can never compare equal.
CREATE FUNCTION authz.normalize_release_characteristic(p text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = ''
AS $$
  SELECT CASE
    WHEN p IS NULL OR btrim(p) = '' THEN 'immediate'
    WHEN lower(regexp_replace(btrim(p), '[^A-Za-z]+', ' ', 'g')) IN ('ir', 'immediate', 'immediate release', 'conventional')
      THEN 'immediate'
    ELSE lower(regexp_replace(btrim(p), '\s+', ' ', 'g')) END;
$$;

CREATE FUNCTION authz.normalize_product_text(p text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = ''
AS $$ SELECT lower(regexp_replace(btrim(COALESCE(p, '')), '\s+', ' ', 'g')); $$;

CREATE FUNCTION authz.sorted_text_array(p text[])
RETURNS text[] LANGUAGE sql IMMUTABLE SET search_path = ''
AS $$ SELECT COALESCE(array_agg(DISTINCT x ORDER BY x), '{}'::text[]) FROM unnest(p) x; $$;

-- Returns NULL when the candidate may be supplied for the prescribed product, else the
-- refusal code. Same normalised ingredients, strength, route, dosage form AND release.
CREATE FUNCTION authz.pharmacy_substitution_refusal(p_prescribed jsonb, p_candidate authz.medication_catalog_products)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_prescribed_ingredients text[];
  v_candidate_ingredients text[];
BEGIN
  IF p_prescribed IS NULL OR p_prescribed ->> 'dosage_form' IS NULL THEN
    RETURN 'formulation_unverifiable';
  END IF;
  v_prescribed_ingredients := authz.sorted_text_array(
    authz.resolve_ingredient_rxcuis('urn:wumi:formulary', p_prescribed ->> 'formulary_code', NULL));
  v_candidate_ingredients := authz.sorted_text_array(
    authz.resolve_ingredient_rxcuis(p_candidate.formulary_system, p_candidate.formulary_code, NULL));
  IF cardinality(v_prescribed_ingredients) = 0 OR v_prescribed_ingredients IS DISTINCT FROM v_candidate_ingredients THEN
    RETURN 'substitution_ingredient_mismatch';
  END IF;
  IF authz.normalize_release_characteristic(p_prescribed ->> 'release_characteristic')
     IS DISTINCT FROM authz.normalize_release_characteristic(p_candidate.release_characteristic) THEN
    RETURN 'substitution_release_mismatch';
  END IF;
  IF authz.normalize_product_text(p_prescribed ->> 'dosage_form') <> authz.normalize_product_text(p_candidate.dosage_form) THEN
    RETURN 'substitution_form_mismatch';
  END IF;
  IF authz.normalize_product_text(p_prescribed ->> 'strength') <> authz.normalize_product_text(p_candidate.strength) THEN
    RETURN 'substitution_strength_mismatch';
  END IF;
  IF authz.normalize_product_text(p_prescribed ->> 'route') <> authz.normalize_product_text(p_candidate.route) THEN
    RETURN 'substitution_route_mismatch';
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION authz.pharmacy_substitution_refusal(jsonb, authz.medication_catalog_products)
  FROM PUBLIC, anon, authenticated;

-- ── PH01 / PH06: receive verified stock ──────────────────────────────────────────────────
CREATE FUNCTION public.api_receive_pharmacy_stock(
  p_facility_id uuid, p_catalog_product_id uuid, p_lot_number text, p_expiry_date date,
  p_quantity numeric, p_unit text, p_supplier_ref text, p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_digest text;
  v_lot authz.pharmacy_inventory_lots;
  v_product authz.medication_catalog_products;
BEGIN
  PERFORM authz.require_pharmacy_inventory_access(p_facility_id, 'pharmacy.inventory.manage');
  PERFORM authz.rate_limit('pharmacy_inventory_write', 300, 3600);
  IF p_request_id IS NULL OR p_catalog_product_id IS NULL OR p_expiry_date IS NULL
     OR p_quantity IS NULL OR NOT p_quantity BETWEEN 0.000001 AND 10000000
     OR length(btrim(COALESCE(p_lot_number, ''))) NOT BETWEEN 1 AND 80
     OR length(btrim(COALESCE(p_unit, ''))) NOT BETWEEN 1 AND 50
     OR length(btrim(COALESCE(p_supplier_ref, ''))) NOT BETWEEN 1 AND 120 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_digest := encode(sha256(convert_to(jsonb_build_array(p_catalog_product_id, btrim(p_lot_number), p_expiry_date,
    p_quantity, btrim(p_unit), btrim(p_supplier_ref))::text, 'UTF8')), 'hex');

  SELECT l.* INTO v_lot FROM authz.pharmacy_inventory_lots l
  WHERE l.facility_id = p_facility_id AND l.request_id = p_request_id;
  IF v_lot.id IS NOT NULL THEN
    IF v_lot.request_digest <> v_digest THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'lot_id', v_lot.id, 'replayed', true);
  END IF;

  IF p_expiry_date <= current_date THEN
    RAISE EXCEPTION 'expired_stock' USING ERRCODE = 'P0001';
  END IF;

  -- Fail closed: only a product from the facility market's current verified release.
  SELECT p.* INTO v_product
  FROM authz.medication_catalog_products p
  JOIN authz.medication_catalog_releases r ON r.id = p.release_id
  JOIN public.facilities f ON f.id = p_facility_id
  JOIN public.organizations o ON o.id = f.organization_id
  WHERE p.id = p_catalog_product_id AND p.withdrawn_at IS NULL
    AND r.withdrawn_at IS NULL AND r.verified_at <= statement_timestamp() AND r.valid_until > statement_timestamp()
    AND o.verification_status = 'verified' AND r.country_code = upper(btrim(o.country_code));
  IF v_product.id IS NULL THEN
    RAISE EXCEPTION 'catalog_product_unverified' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.pharmacy_inventory_lots (facility_id, catalog_product_id, formulary_code, lot_number,
    expiry_date, unit, supplier_ref, received_by, request_id, request_digest)
  VALUES (p_facility_id, v_product.id, v_product.formulary_code, btrim(p_lot_number), p_expiry_date,
    btrim(p_unit), btrim(p_supplier_ref), v_uid, p_request_id, v_digest)
  ON CONFLICT (facility_id, request_id) DO NOTHING
  RETURNING * INTO v_lot;
  IF v_lot.id IS NULL THEN
    RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO authz.pharmacy_inventory_movements (facility_id, lot_id, kind, quantity_delta, actor_uid, request_id)
  VALUES (p_facility_id, v_lot.id, 'receive', p_quantity, v_uid, p_request_id);
  RETURN jsonb_build_object('ok', true, 'lot_id', v_lot.id, 'replayed', false);
END;
$$;

-- ── PH06: counted adjustment (count correction, destruction of quarantined stock) ───────
CREATE FUNCTION public.api_adjust_pharmacy_stock(
  p_facility_id uuid, p_lot_id uuid, p_quantity_delta numeric, p_reason text, p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_existing authz.pharmacy_inventory_movements;
BEGIN
  PERFORM authz.require_pharmacy_inventory_access(p_facility_id, 'pharmacy.inventory.manage');
  PERFORM authz.rate_limit('pharmacy_inventory_write', 300, 3600);
  IF p_request_id IS NULL OR p_lot_id IS NULL OR p_quantity_delta IS NULL OR p_quantity_delta = 0
     OR abs(p_quantity_delta) > 10000000 OR length(btrim(COALESCE(p_reason, ''))) NOT BETWEEN 5 AND 600 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  SELECT m.* INTO v_existing FROM authz.pharmacy_inventory_movements m
  WHERE m.facility_id = p_facility_id AND m.request_id = p_request_id;
  IF v_existing.id IS NOT NULL THEN
    IF v_existing.kind <> 'adjustment' OR v_existing.lot_id <> p_lot_id OR v_existing.quantity_delta <> p_quantity_delta THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'movement_id', v_existing.id, 'replayed', true);
  END IF;
  -- Adding units only ever corrects a count; it never makes a quarantined lot saleable.
  IF p_quantity_delta > 0 AND NOT EXISTS (
    SELECT 1 FROM authz.pharmacy_inventory_lots l
    WHERE l.id = p_lot_id AND l.facility_id = p_facility_id AND l.source_dispense_id IS NULL) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO authz.pharmacy_inventory_movements (facility_id, lot_id, kind, quantity_delta, reason_cipher, actor_uid, request_id)
  VALUES (p_facility_id, p_lot_id, 'adjustment', p_quantity_delta,
    authz.encrypt_phi_bound(btrim(p_reason), 'pharmacy_inventory_movements:' || p_request_id::text), v_uid, p_request_id)
  RETURNING * INTO v_existing;
  RETURN jsonb_build_object('ok', true, 'movement_id', v_existing.id, 'replayed', false);
END;
$$;

-- ── ST10 / PH04: prescriber authorisation for a restricted-order substitution ───────────
CREATE FUNCTION public.api_authorize_pharmacy_substitution(
  p_medication_request_id uuid, p_catalog_product_id uuid, p_reason text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_mr public.medication_requests;
  v_prescriber uuid;
  v_auth authz.pharmacy_substitution_authorizations;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001';
  END IF;
  SELECT mr.* INTO v_mr FROM public.medication_requests mr WHERE mr.id = p_medication_request_id FOR UPDATE;
  SELECT e.recorded_by INTO v_prescriber FROM public.encounters e WHERE e.id = v_mr.encounter_id;
  -- Only the prescribing clinician, still entitled to write orders at the ordering facility.
  IF v_mr.id IS NULL OR authz.is_active(v_uid) IS NOT TRUE OR v_prescriber IS DISTINCT FROM v_uid
     OR authz.has_permission('medication_request.write', v_mr.organization_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_mr.intent <> 'order' OR v_mr.status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'prescription_not_actionable' USING ERRCODE = 'P0001';
  END IF;
  IF length(btrim(COALESCE(p_reason, ''))) NOT BETWEEN 5 AND 600
     OR NOT EXISTS (SELECT 1 FROM authz.medication_catalog_products p WHERE p.id = p_catalog_product_id AND p.withdrawn_at IS NULL) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO authz.pharmacy_substitution_authorizations (medication_request_id, catalog_product_id, authorized_by, reason_cipher)
  VALUES (v_mr.id, p_catalog_product_id, v_uid,
    authz.encrypt_phi_bound(btrim(p_reason), 'pharmacy_substitution_authorizations:' || v_mr.id::text))
  ON CONFLICT (medication_request_id, catalog_product_id) DO NOTHING
  RETURNING * INTO v_auth;
  IF v_auth.id IS NULL THEN
    SELECT a.* INTO v_auth FROM authz.pharmacy_substitution_authorizations a
    WHERE a.medication_request_id = v_mr.id AND a.catalog_product_id = p_catalog_product_id;
  END IF;
  RETURN jsonb_build_object('ok', true, 'authorization_id', v_auth.id);
END;
$$;

-- ── PH03 / PH04 / A10: lot-tracked dispense with partial fill, counselling, handover ────
CREATE FUNCTION public.api_dispense_from_lot(
  p_facility_id uuid,
  p_medication_request_id uuid,
  p_lot_id uuid,
  p_quantity numeric,
  p_quantity_unit text,
  p_counseling_confirmed boolean,
  p_handover_recipient_type text,
  p_request_id uuid,
  p_stepup_password text,
  p_proxy_relationship text DEFAULT NULL,
  p_substitution_reason text DEFAULT NULL,
  p_interaction_ack jsonb DEFAULT NULL,
  p_interaction_override_note text DEFAULT NULL,
  p_expected_result_digest text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_mr public.medication_requests;
  v_digest text;
  v_prior authz.pharmacy_partial_fills;
  v_lot authz.pharmacy_inventory_lots;
  v_product authz.medication_catalog_products;
  v_release authz.medication_catalog_releases;
  v_snapshot jsonb;
  v_prescribed jsonb;
  v_refusal text;
  v_restriction text;
  v_authorization uuid;
  v_ingredients text[];
  v_is_substitution boolean := false;
  v_result jsonb;
  v_dispense_id uuid;
  v_remaining numeric;
BEGIN
  -- Locks the prescription FOR UPDATE and proves this pharmacist holds it here.
  v_mr := authz.assert_holding_pharmacist(p_medication_request_id, p_facility_id);
  PERFORM authz.rate_limit('pharmacy_lot_dispense', 300, 3600);
  IF p_request_id IS NULL OR p_lot_id IS NULL OR p_quantity IS NULL OR p_quantity <= 0
     OR p_handover_recipient_type IS NULL OR p_handover_recipient_type NOT IN ('patient', 'proxy') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF p_counseling_confirmed IS NOT TRUE THEN
    RAISE EXCEPTION 'counseling_not_confirmed' USING ERRCODE = 'P0001';
  END IF;
  IF p_handover_recipient_type = 'proxy' AND length(btrim(COALESCE(p_proxy_relationship, ''))) NOT BETWEEN 2 AND 120 THEN
    RAISE EXCEPTION 'proxy_details_required' USING ERRCODE = 'P0001';
  END IF;

  v_digest := encode(sha256(convert_to(jsonb_build_array(p_medication_request_id, p_lot_id, p_quantity,
    lower(btrim(COALESCE(p_quantity_unit, ''))), p_handover_recipient_type, btrim(COALESCE(p_proxy_relationship, '')),
    btrim(COALESCE(p_substitution_reason, '')))::text, 'UTF8')), 'hex');
  SELECT pf.* INTO v_prior FROM authz.pharmacy_partial_fills pf
  WHERE pf.facility_id = p_facility_id AND pf.request_id = p_request_id;
  IF v_prior.id IS NOT NULL THEN
    IF v_prior.request_digest <> v_digest THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'replayed', true, 'dispense_id', v_prior.dispense_id,
      'fill_number', v_prior.fill_number, 'dispensed_qty', v_prior.dispensed_qty, 'remaining_qty', v_prior.remaining_qty);
  END IF;

  SELECT l.* INTO v_lot FROM authz.pharmacy_inventory_lots l
  WHERE l.id = p_lot_id AND l.facility_id = p_facility_id FOR UPDATE;
  IF v_lot.id IS NULL THEN
    RAISE EXCEPTION 'lot_not_found' USING ERRCODE = 'P0001';
  END IF;
  IF v_lot.status <> 'available' THEN
    RAISE EXCEPTION 'lot_not_available' USING ERRCODE = 'P0001';
  END IF;
  IF v_lot.expiry_date <= current_date THEN
    RAISE EXCEPTION 'lot_expired' USING ERRCODE = 'P0001';
  END IF;
  IF v_lot.quantity_on_hand < p_quantity THEN
    RAISE EXCEPTION 'insufficient_stock' USING ERRCODE = 'P0001';
  END IF;
  IF lower(btrim(COALESCE(p_quantity_unit, ''))) <> lower(v_lot.unit) THEN
    RAISE EXCEPTION 'unit_mismatch' USING ERRCODE = 'P0001';
  END IF;

  SELECT p.* INTO v_product FROM authz.medication_catalog_products p WHERE p.id = v_lot.catalog_product_id;
  SELECT r.* INTO v_release FROM authz.medication_catalog_releases r WHERE r.id = v_product.release_id;
  v_snapshot := authz.catalog_product_snapshot(v_product, v_release);
  SELECT s.product_snapshot INTO v_prescribed FROM authz.medication_request_catalog_selections s WHERE s.id = v_mr.id;

  IF v_prescribed IS NOT NULL THEN
    v_is_substitution := (v_prescribed ->> 'id')::uuid IS DISTINCT FROM v_product.id;
  ELSE
    -- A legacy generic order: the same formulary product is the prescribed item; any other
    -- product has no verified formulation to compare against and is refused.
    IF v_mr.medication_code_system IS DISTINCT FROM 'urn:wumi:formulary'
       OR v_mr.medication_code_code IS DISTINCT FROM v_product.formulary_code THEN
      RAISE EXCEPTION 'formulation_unverifiable' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  v_ingredients := authz.resolve_ingredient_rxcuis(v_product.formulary_system, v_product.formulary_code, NULL);
  IF v_is_substitution THEN
    v_refusal := authz.pharmacy_substitution_refusal(v_prescribed, v_product);
    IF v_refusal IS NOT NULL THEN
      RAISE EXCEPTION '%', v_refusal USING ERRCODE = 'P0001';
    END IF;
    IF length(btrim(COALESCE(p_substitution_reason, ''))) NOT BETWEEN 5 AND 600 THEN
      RAISE EXCEPTION 'substitution_reason_required' USING ERRCODE = 'P0001';
    END IF;
    SELECT rc.restriction_class INTO v_restriction
    FROM authz.medication_restriction_classes rc
    WHERE rc.formulary_code IN (v_prescribed ->> 'formulary_code', v_product.formulary_code)
    ORDER BY (rc.restriction_class = 'controlled') DESC LIMIT 1;
    IF v_restriction IS NOT NULL THEN
      SELECT a.id INTO v_authorization FROM authz.pharmacy_substitution_authorizations a
      WHERE a.medication_request_id = v_mr.id AND a.catalog_product_id = v_product.id;
      IF v_authorization IS NULL THEN
        RAISE EXCEPTION 'substitution_requires_prescriber_authorization' USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END IF;

  -- The established dispense path keeps step-up, safety re-check against the dispensed
  -- product, fill-episode accounting and the over-dispense guard.
  v_result := public.api_dispense_medication(
    p_medication_request_id := v_mr.id,
    p_quantity_value := p_quantity,
    p_quantity_unit := v_lot.unit,
    p_dispensed_brand_text := v_product.brand_name,
    p_dispensed_code_system := v_product.formulary_system,
    p_dispensed_code_code := v_product.formulary_code,
    p_dispensed_code_display := v_snapshot ->> 'display',
    p_dispensed_ingredient_rxcuis := v_ingredients,
    p_interaction_ack := p_interaction_ack,
    p_interaction_override_note := p_interaction_override_note,
    p_expected_result_digest := p_expected_result_digest,
    p_idempotency_key := 'lot:' || p_facility_id::text || ':' || p_request_id::text,
    p_stepup_password := p_stepup_password);
  v_dispense_id := (v_result ->> 'dispense_id')::uuid;
  IF (v_result ->> 'idempotent_replay')::boolean THEN
    RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
  END IF;
  v_remaining := CASE WHEN v_result ->> 'fill_authorized' IS NULL THEN NULL
    ELSE GREATEST((v_result ->> 'fill_authorized')::numeric - (v_result ->> 'dispensed_this_fill')::numeric, 0) END;

  INSERT INTO authz.pharmacy_inventory_movements (facility_id, lot_id, kind, quantity_delta, dispense_id, actor_uid, request_id)
  VALUES (p_facility_id, v_lot.id, CASE WHEN COALESCE(v_remaining, 0) > 0 THEN 'partial_dispense' ELSE 'dispense' END,
    -p_quantity, v_dispense_id, v_uid, p_request_id);

  INSERT INTO authz.pharmacy_partial_fills (facility_id, medication_request_id, dispense_id, lot_id, fill_number,
    dispensed_qty, remaining_qty, counseling_confirmed, handover_recipient_type, proxy_relationship_cipher,
    recorded_by, request_id, request_digest)
  VALUES (p_facility_id, v_mr.id, v_dispense_id, v_lot.id, (v_result ->> 'fill_number')::int,
    p_quantity, v_remaining, true, p_handover_recipient_type,
    CASE WHEN p_handover_recipient_type = 'proxy'
      THEN authz.encrypt_phi_bound(btrim(p_proxy_relationship), 'pharmacy_partial_fills:' || v_dispense_id::text) END,
    v_uid, p_request_id, v_digest);

  IF v_is_substitution THEN
    INSERT INTO authz.pharmacy_substitution_events (facility_id, medication_request_id, dispense_id, prescribed_product,
      dispensed_catalog_product_id, substitution_kind, ingredient_rxcuis, dosage_form, release_characteristic,
      restriction_class, prescriber_authorization_id, reason_cipher, recorded_by)
    VALUES (p_facility_id, v_mr.id, v_dispense_id, v_prescribed, v_product.id,
      CASE WHEN v_prescribed ->> 'brand_name' IS NULL AND v_product.brand_name IS NOT NULL THEN 'generic_to_brand'
           WHEN v_prescribed ->> 'brand_name' IS NOT NULL AND v_product.brand_name IS NULL THEN 'brand_to_generic'
           WHEN v_product.brand_name IS NOT NULL THEN 'brand_to_brand' ELSE 'generic_to_generic' END,
      authz.sorted_text_array(v_ingredients), authz.normalize_product_text(v_product.dosage_form),
      authz.normalize_release_characteristic(v_product.release_characteristic), v_restriction, v_authorization,
      authz.encrypt_phi_bound(btrim(p_substitution_reason), 'pharmacy_substitution_events:' || v_dispense_id::text), v_uid);
  END IF;

  RETURN jsonb_build_object('ok', true, 'replayed', false, 'dispense_id', v_dispense_id,
    'fill_number', (v_result ->> 'fill_number')::int, 'dispensed_qty', p_quantity, 'remaining_qty', v_remaining,
    'substituted', v_is_substitution, 'prescription_status', v_result ->> 'prescription_status');
END;
$$;

-- ── PH06: recall quarantine ──────────────────────────────────────────────────────────────
CREATE FUNCTION public.api_quarantine_recalled_lot(
  p_facility_id uuid, p_lot_id uuid, p_recall_reference text, p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_lot authz.pharmacy_inventory_lots;
  v_lot_ids uuid[];
  v_dispense_ids uuid[];
  r record;
  i int := 0;
BEGIN
  PERFORM authz.require_pharmacy_inventory_access(p_facility_id, 'pharmacy.inventory.manage');
  PERFORM authz.rate_limit('pharmacy_inventory_write', 300, 3600);
  IF p_request_id IS NULL OR length(btrim(COALESCE(p_recall_reference, ''))) NOT BETWEEN 3 AND 120 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  SELECT l.* INTO v_lot FROM authz.pharmacy_inventory_lots l
  WHERE l.id = p_lot_id AND l.facility_id = p_facility_id FOR UPDATE;
  IF v_lot.id IS NULL THEN
    RAISE EXCEPTION 'lot_not_found' USING ERRCODE = 'P0001';
  END IF;

  -- The manufacturer lot is the recall unit: every receipt of it at this facility.
  FOR r IN
    SELECT l.id, l.status FROM authz.pharmacy_inventory_lots l
    WHERE l.facility_id = p_facility_id AND l.catalog_product_id = v_lot.catalog_product_id
      AND l.lot_number = v_lot.lot_number
    ORDER BY l.id FOR UPDATE
  LOOP
    v_lot_ids := array_append(v_lot_ids, r.id);
    IF r.status NOT IN ('quarantined_recall') THEN
      UPDATE authz.pharmacy_inventory_lots
         SET status = CASE WHEN status = 'quarantined_return' THEN status ELSE 'quarantined_recall' END,
             recall_reference = btrim(p_recall_reference)
       WHERE id = r.id;
      i := i + 1;
      INSERT INTO authz.pharmacy_inventory_movements (facility_id, lot_id, kind, quantity_delta, actor_uid, request_id)
      VALUES (p_facility_id, r.id, 'recall_quarantine', 0, v_uid,
        CASE WHEN i = 1 THEN p_request_id ELSE md5(p_request_id::text || ':recall:' || r.id::text)::uuid END)
      ON CONFLICT (facility_id, request_id) DO NOTHING;
    END IF;
  END LOOP;

  SELECT COALESCE(array_agg(DISTINCT m.dispense_id ORDER BY m.dispense_id), '{}'::uuid[]) INTO v_dispense_ids
  FROM authz.pharmacy_inventory_movements m
  WHERE m.lot_id = ANY (v_lot_ids) AND m.kind IN ('dispense', 'partial_dispense');

  -- Identifiers and counts only: the audit trail carries no patient or product text.
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_facility_id), 'pharmacy_inventory_lots', v_lot.id, 'UPDATE',
    jsonb_build_object('operation', 'recall_quarantine', 'facility_id', p_facility_id,
      'lots_quarantined', cardinality(v_lot_ids), 'affected_dispenses', cardinality(v_dispense_ids)));

  RETURN jsonb_build_object('ok', true, 'quarantined_lot_ids', to_jsonb(v_lot_ids),
    'affected_dispense_ids', to_jsonb(v_dispense_ids), 'affected_count', cardinality(v_dispense_ids));
END;
$$;

-- ── PH06: patient return and refund ──────────────────────────────────────────────────────
CREATE FUNCTION public.api_record_pharmacy_return(
  p_facility_id uuid, p_dispense_id uuid, p_quantity numeric, p_reason_code text,
  p_refund_amount numeric, p_currency text, p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_digest text;
  v_prior authz.pharmacy_returns;
  v_fill authz.pharmacy_partial_fills;
  v_source authz.pharmacy_inventory_lots;
  v_quarantine authz.pharmacy_inventory_lots;
  v_returned numeric;
BEGIN
  PERFORM authz.require_pharmacy_inventory_access(p_facility_id, 'pharmacy.inventory.manage');
  PERFORM authz.rate_limit('pharmacy_inventory_write', 300, 3600);
  IF p_request_id IS NULL OR p_dispense_id IS NULL OR p_quantity IS NULL OR p_quantity <= 0
     OR p_reason_code IS NULL OR p_reason_code NOT IN
       ('adverse_reaction', 'prescription_changed', 'dispensing_error', 'patient_declined', 'recall', 'other')
     OR p_refund_amount IS NULL OR p_refund_amount < 0 OR scale(p_refund_amount) > 2 OR p_refund_amount > 99999999
     OR COALESCE(p_currency, '') !~ '^[A-Z]{3}$' THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  v_digest := encode(sha256(convert_to(jsonb_build_array(p_dispense_id, p_quantity, p_reason_code,
    p_refund_amount, p_currency)::text, 'UTF8')), 'hex');
  SELECT rt.* INTO v_prior FROM authz.pharmacy_returns rt
  WHERE rt.facility_id = p_facility_id AND rt.request_id = p_request_id;
  IF v_prior.id IS NOT NULL THEN
    IF v_prior.request_digest <> v_digest THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'replayed', true, 'return_id', v_prior.id,
      'quarantine_lot_id', v_prior.quarantine_lot_id);
  END IF;

  SELECT pf.* INTO v_fill FROM authz.pharmacy_partial_fills pf
  WHERE pf.dispense_id = p_dispense_id AND pf.facility_id = p_facility_id;
  IF v_fill.id IS NULL THEN
    RAISE EXCEPTION 'dispense_not_lot_tracked' USING ERRCODE = 'P0001';
  END IF;
  -- Serialise every return for this dispense on its source lot.
  SELECT l.* INTO v_source FROM authz.pharmacy_inventory_lots l WHERE l.id = v_fill.lot_id FOR UPDATE;
  SELECT COALESCE(sum(rt.quantity), 0) INTO v_returned FROM authz.pharmacy_returns rt WHERE rt.dispense_id = p_dispense_id;
  IF v_returned + p_quantity > v_fill.dispensed_qty THEN
    RAISE EXCEPTION 'return_exceeds_dispensed' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.pharmacy_inventory_lots (facility_id, catalog_product_id, formulary_code, lot_number, expiry_date,
    unit, status, supplier_ref, source_dispense_id, received_by, request_id, request_digest)
  VALUES (p_facility_id, v_source.catalog_product_id, v_source.formulary_code, v_source.lot_number, v_source.expiry_date,
    v_source.unit, 'quarantined_return', 'patient-return', p_dispense_id, v_uid,
    md5(p_request_id::text || ':return-lot')::uuid, v_digest)
  RETURNING * INTO v_quarantine;
  INSERT INTO authz.pharmacy_inventory_movements (facility_id, lot_id, kind, quantity_delta, dispense_id, actor_uid, request_id)
  VALUES (p_facility_id, v_quarantine.id, 'return', p_quantity, p_dispense_id, v_uid, p_request_id);
  INSERT INTO authz.pharmacy_returns (facility_id, dispense_id, source_lot_id, quarantine_lot_id, quantity, reason_code,
    refund_amount, currency, recorded_by, request_id, request_digest)
  VALUES (p_facility_id, p_dispense_id, v_source.id, v_quarantine.id, p_quantity, p_reason_code,
    p_refund_amount, p_currency, v_uid, p_request_id, v_digest)
  RETURNING * INTO v_prior;
  RETURN jsonb_build_object('ok', true, 'replayed', false, 'return_id', v_prior.id,
    'quarantine_lot_id', v_quarantine.id);
END;
$$;

-- ── PH07: shift ownership and exceptions ─────────────────────────────────────────────────
CREATE FUNCTION authz.pharmacy_current_owner(p_medication_request_id uuid, p_facility_id uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT COALESCE(
    (SELECT o.owner_uid FROM authz.pharmacy_prescription_owners o
      WHERE o.medication_request_id = p_medication_request_id AND o.facility_id = p_facility_id
      ORDER BY o.assigned_at DESC, o.id DESC LIMIT 1),
    (SELECT mr.accepted_by FROM public.medication_requests mr WHERE mr.id = p_medication_request_id));
$$;
REVOKE ALL ON FUNCTION authz.pharmacy_current_owner(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- An owner counts only while they remain an active, in-window pharmacist here.
CREATE FUNCTION authz.is_accountable_pharmacist(p_uid uuid, p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT p_uid IS NOT NULL AND COALESCE(authz.is_active(p_uid), false) AND EXISTS (
    SELECT 1 FROM public.facility_memberships fm
    WHERE fm.user_id = p_uid AND fm.facility_id = p_facility_id AND fm.role = 'pharmacist'
      AND fm.valid_from <= now() AND (fm.valid_until IS NULL OR fm.valid_until > now()));
$$;
REVOKE ALL ON FUNCTION authz.is_accountable_pharmacist(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.api_assign_prescription_owner(
  p_facility_id uuid, p_medication_request_id uuid, p_owner_uid uuid, p_request_id uuid, p_note text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_existing authz.pharmacy_prescription_owners;
  v_mr public.medication_requests;
BEGIN
  PERFORM authz.require_pharmacy_inventory_access(p_facility_id, 'pharmacy.shift.manage');
  PERFORM authz.rate_limit('pharmacy_shift_write', 300, 3600);
  IF p_request_id IS NULL OR p_owner_uid IS NULL
     OR (p_note IS NOT NULL AND length(btrim(p_note)) > 600) THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  SELECT o.* INTO v_existing FROM authz.pharmacy_prescription_owners o
  WHERE o.facility_id = p_facility_id AND o.request_id = p_request_id;
  IF v_existing.id IS NOT NULL THEN
    IF v_existing.medication_request_id <> p_medication_request_id OR v_existing.owner_uid <> p_owner_uid THEN
      RAISE EXCEPTION 'request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'replayed', true, 'owner_uid', v_existing.owner_uid);
  END IF;
  SELECT mr.* INTO v_mr FROM public.medication_requests mr
  WHERE mr.id = p_medication_request_id AND mr.accepted_by_org = p_facility_id FOR UPDATE;
  IF v_mr.id IS NULL THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_mr.intent <> 'order' OR v_mr.status NOT IN ('active', 'on-hold') THEN
    RAISE EXCEPTION 'prescription_not_actionable' USING ERRCODE = 'P0001';
  END IF;
  IF NOT authz.is_accountable_pharmacist(p_owner_uid, p_facility_id) THEN
    RAISE EXCEPTION 'owner_not_eligible' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO authz.pharmacy_prescription_owners (facility_id, medication_request_id, owner_uid, assigned_by, note_cipher, request_id)
  VALUES (p_facility_id, v_mr.id, p_owner_uid, v_uid,
    CASE WHEN length(btrim(COALESCE(p_note, ''))) > 0
      THEN authz.encrypt_phi_bound(btrim(p_note), 'pharmacy_prescription_owners:' || p_request_id::text) END,
    p_request_id);
  RETURN jsonb_build_object('ok', true, 'replayed', false, 'owner_uid', p_owner_uid);
END;
$$;

CREATE FUNCTION public.api_list_pharmacy_shift_exceptions(p_facility_id uuid, p_hold_overdue_hours integer DEFAULT 8)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_open jsonb;
  v_partial jsonb;
  v_holds jsonb;
  v_subs jsonb;
  v_staff jsonb;
BEGIN
  PERFORM authz.require_pharmacy_inventory_access(p_facility_id, 'medication_dispense.write');
  PERFORM authz.rate_limit('pharmacy_shift_read', 600, 3600);
  IF p_hold_overdue_hours IS NULL OR p_hold_overdue_hours NOT BETWEEN 1 AND 168 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;

  WITH open_rx AS (
    SELECT mr.id, mr.status, mr.priority, mr.medication_code_display, mr.accepted_at, mr.updated_at,
           mr.dispense_quantity, mr.dispense_unit,
           authz.pharmacy_current_owner(mr.id, p_facility_id) AS owner_uid
    FROM public.medication_requests mr
    WHERE mr.accepted_by_org = p_facility_id AND mr.intent = 'order' AND mr.status IN ('active', 'on-hold')
  )
  SELECT
    COALESCE(jsonb_agg(jsonb_build_object('medication_request_id', o.id, 'status', o.status, 'priority', o.priority,
        'medication', o.medication_code_display, 'accepted_at', o.accepted_at, 'previous_owner_uid', o.owner_uid)
      ORDER BY o.accepted_at NULLS FIRST, o.id)
      FILTER (WHERE NOT authz.is_accountable_pharmacist(o.owner_uid, p_facility_id)), '[]'::jsonb),
    COALESCE(jsonb_agg(jsonb_build_object('medication_request_id', o.id, 'status', o.status,
        'medication', o.medication_code_display, 'on_hold_since', o.updated_at, 'owner_uid', o.owner_uid)
      ORDER BY o.updated_at, o.id)
      FILTER (WHERE o.status = 'on-hold' AND o.updated_at < now() - make_interval(hours => p_hold_overdue_hours)), '[]'::jsonb)
  INTO v_open, v_holds
  FROM open_rx o;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('medication_request_id', b.medication_request_id,
      'medication', b.medication_code_display, 'fill_number', b.fill_number, 'dispensed_qty', b.dispensed,
      'authorized_qty', b.dispense_quantity, 'remaining_qty', b.dispense_quantity - b.dispensed,
      'unit', b.dispense_unit, 'last_fill_at', b.last_fill_at) ORDER BY b.last_fill_at, b.medication_request_id), '[]'::jsonb)
  INTO v_partial
  FROM (
    SELECT pf.medication_request_id, mr.medication_code_display, mr.dispense_quantity, mr.dispense_unit,
           pf.fill_number, sum(pf.dispensed_qty) AS dispensed, max(pf.recorded_at) AS last_fill_at
    FROM authz.pharmacy_partial_fills pf
    JOIN public.medication_requests mr ON mr.id = pf.medication_request_id
    WHERE pf.facility_id = p_facility_id AND mr.status IN ('active', 'on-hold') AND mr.dispense_quantity IS NOT NULL
      AND pf.fill_number = (SELECT max(x.fill_number) FROM authz.pharmacy_partial_fills x
                             WHERE x.medication_request_id = pf.medication_request_id)
    GROUP BY pf.medication_request_id, mr.medication_code_display, mr.dispense_quantity, mr.dispense_unit, pf.fill_number
    HAVING sum(pf.dispensed_qty) < mr.dispense_quantity
  ) b;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', s.id, 'medication_request_id', s.medication_request_id,
      'dispense_id', s.dispense_id, 'substitution_kind', s.substitution_kind,
      'prescribed', s.prescribed_product ->> 'display',
      'dispensed', authz.catalog_product_snapshot(p, r) ->> 'display',
      'dosage_form', s.dosage_form, 'release_characteristic', s.release_characteristic,
      'restriction_class', s.restriction_class, 'prescriber_authorized', s.prescriber_authorization_id IS NOT NULL,
      'recorded_at', s.recorded_at) ORDER BY s.recorded_at DESC), '[]'::jsonb)
  INTO v_subs
  FROM (SELECT * FROM authz.pharmacy_substitution_events WHERE facility_id = p_facility_id
        ORDER BY recorded_at DESC LIMIT 50) s
  JOIN authz.medication_catalog_products p ON p.id = s.dispensed_catalog_product_id
  JOIN authz.medication_catalog_releases r ON r.id = p.release_id;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('user_id', fm.user_id,
      'label', COALESCE(NULLIF(btrim(pr.display_name), ''), 'Pharmacist ' || left(fm.user_id::text, 8)))
      ORDER BY COALESCE(pr.display_name, ''), fm.user_id), '[]'::jsonb)
  INTO v_staff
  FROM public.facility_memberships fm
  LEFT JOIN public.profiles pr ON pr.id = fm.user_id
  WHERE fm.facility_id = p_facility_id AND fm.role = 'pharmacist'
    AND authz.is_accountable_pharmacist(fm.user_id, p_facility_id);

  RETURN jsonb_build_object('ok', true, 'generated_at', now(),
    'can_assign', authz.has_permission('pharmacy.shift.manage', p_facility_id),
    'unowned', v_open, 'partial_fills', v_partial, 'overdue_holds', v_holds,
    'substitutions', v_subs, 'pharmacists', v_staff);
END;
$$;

-- ── Inventory read model ─────────────────────────────────────────────────────────────────
CREATE FUNCTION public.api_get_pharmacy_inventory(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_lots jsonb;
  v_movements jsonb;
  v_returns jsonb;
  v_products jsonb;
  v_release authz.medication_catalog_releases;
  v_dispenses jsonb;
BEGIN
  PERFORM authz.require_pharmacy_inventory_access(p_facility_id, 'medication_dispense.write');
  PERFORM authz.rate_limit('pharmacy_inventory_read', 600, 3600);

  SELECT r.* INTO v_release
  FROM public.facilities f
  JOIN public.organizations o ON o.id = f.organization_id AND o.verification_status = 'verified'
  JOIN authz.medication_catalog_releases r ON r.country_code = upper(btrim(o.country_code))
  WHERE f.id = p_facility_id AND r.withdrawn_at IS NULL
    AND r.verified_at <= statement_timestamp() AND r.valid_until > statement_timestamp();

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', l.id,
      'product', authz.catalog_product_snapshot(p, r) ->> 'display', 'catalog_product_id', l.catalog_product_id,
      'lot_number', l.lot_number, 'expiry_date', l.expiry_date, 'quantity_on_hand', l.quantity_on_hand, 'unit', l.unit,
      'status', CASE WHEN l.status = 'available' AND l.expiry_date <= current_date THEN 'expired' ELSE l.status END,
      'supplier_ref', l.supplier_ref, 'recall_reference', l.recall_reference, 'received_at', l.received_at,
      'is_return', l.source_dispense_id IS NOT NULL)
      ORDER BY (l.status = 'available') DESC, l.expiry_date, l.lot_number, l.id), '[]'::jsonb)
  INTO v_lots
  FROM (SELECT * FROM authz.pharmacy_inventory_lots WHERE facility_id = p_facility_id
        AND (status <> 'depleted' OR received_at > now() - interval '30 days')
        ORDER BY expiry_date, id LIMIT 200) l
  JOIN authz.medication_catalog_products p ON p.id = l.catalog_product_id
  JOIN authz.medication_catalog_releases r ON r.id = p.release_id;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', m.id, 'lot_id', m.lot_id, 'lot_number', l.lot_number,
      'kind', m.kind, 'quantity_delta', m.quantity_delta, 'dispense_id', m.dispense_id, 'created_at', m.created_at)
      ORDER BY m.created_at DESC, m.id), '[]'::jsonb)
  INTO v_movements
  FROM (SELECT * FROM authz.pharmacy_inventory_movements WHERE facility_id = p_facility_id
        ORDER BY created_at DESC, id LIMIT 50) m
  JOIN authz.pharmacy_inventory_lots l ON l.id = m.lot_id;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', rt.id, 'dispense_id', rt.dispense_id, 'quantity', rt.quantity,
      'reason_code', rt.reason_code, 'refund_amount', rt.refund_amount, 'currency', rt.currency,
      'quarantine_lot_id', rt.quarantine_lot_id, 'recorded_at', rt.recorded_at) ORDER BY rt.recorded_at DESC), '[]'::jsonb)
  INTO v_returns
  FROM (SELECT * FROM authz.pharmacy_returns WHERE facility_id = p_facility_id ORDER BY recorded_at DESC LIMIT 50) rt;

  -- Lot-tracked dispenses still eligible for a return (balance outstanding).
  SELECT COALESCE(jsonb_agg(jsonb_build_object('dispense_id', pf.dispense_id, 'lot_number', l.lot_number,
      'dispensed_qty', pf.dispensed_qty, 'returned_qty', COALESCE(rq.qty, 0), 'unit', l.unit,
      'recorded_at', pf.recorded_at) ORDER BY pf.recorded_at DESC), '[]'::jsonb)
  INTO v_dispenses
  FROM (SELECT * FROM authz.pharmacy_partial_fills WHERE facility_id = p_facility_id
        ORDER BY recorded_at DESC LIMIT 50) pf
  JOIN authz.pharmacy_inventory_lots l ON l.id = pf.lot_id
  LEFT JOIN LATERAL (SELECT sum(x.quantity) AS qty FROM authz.pharmacy_returns x WHERE x.dispense_id = pf.dispense_id) rq ON true
  WHERE COALESCE(rq.qty, 0) < pf.dispensed_qty;

  IF v_release.id IS NOT NULL THEN
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id', p.id, 'display', authz.catalog_product_snapshot(p, v_release) ->> 'display')
        ORDER BY p.generic_name, p.brand_name NULLS FIRST, p.strength, p.id), '[]'::jsonb)
    INTO v_products
    FROM (SELECT * FROM authz.medication_catalog_products WHERE release_id = v_release.id AND withdrawn_at IS NULL
          ORDER BY generic_name, brand_name NULLS FIRST, strength, id LIMIT 300) p;
  END IF;

  RETURN jsonb_build_object('ok', true, 'today', current_date,
    'can_manage', authz.has_permission('pharmacy.inventory.manage', p_facility_id),
    'catalog_status', CASE WHEN v_release.id IS NULL THEN 'unavailable' ELSE 'verified' END,
    'catalog', CASE WHEN v_release.id IS NULL THEN NULL ELSE jsonb_build_object('authority', v_release.authority,
      'source_version', v_release.source_version, 'valid_until', v_release.valid_until) END,
    'products', COALESCE(v_products, '[]'::jsonb), 'lots', v_lots, 'movements', v_movements,
    'returns', v_returns, 'returnable_dispenses', v_dispenses);
END;
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.api_receive_pharmacy_stock(uuid,uuid,text,date,numeric,text,text,uuid)',
    'public.api_adjust_pharmacy_stock(uuid,uuid,numeric,text,uuid)',
    'public.api_authorize_pharmacy_substitution(uuid,uuid,text)',
    'public.api_dispense_from_lot(uuid,uuid,uuid,numeric,text,boolean,text,uuid,text,text,text,jsonb,text,text)',
    'public.api_quarantine_recalled_lot(uuid,uuid,text,uuid)',
    'public.api_record_pharmacy_return(uuid,uuid,numeric,text,numeric,text,uuid)',
    'public.api_assign_prescription_owner(uuid,uuid,uuid,uuid,text)',
    'public.api_list_pharmacy_shift_exceptions(uuid,integer)',
    'public.api_get_pharmacy_inventory(uuid)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
  FOREACH f IN ARRAY ARRAY[
    'authz.normalize_release_characteristic(text)', 'authz.normalize_product_text(text)',
    'authz.sorted_text_array(text[])'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', f);
  END LOOP;
END;
$$;
