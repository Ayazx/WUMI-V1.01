-- Operational dental materials and expenditure. No patient identifiers, payment
-- capture, or statutory accounting are part of this stock ledger.
INSERT INTO authz.permissions(permission, description) VALUES
  ('dental.stock.manage', 'Manage dental stock, purchasing and facility expenses'),
  ('dental.stock.use', 'View quantities and record dental material consumption')
ON CONFLICT DO NOTHING;

INSERT INTO authz.role_permissions(role, permission) VALUES
  ('clinic_admin', 'dental.stock.manage'), ('hospital_admin', 'dental.stock.manage'),
  ('doctor', 'dental.stock.use'), ('nurse', 'dental.stock.use')
ON CONFLICT DO NOTHING;

CREATE TABLE public.dental_stock_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  sku text NOT NULL CHECK (sku ~ '^[A-Z0-9][A-Z0-9._-]{0,39}$'),
  label text NOT NULL CHECK (char_length(btrim(label)) BETWEEN 1 AND 120),
  unit text NOT NULL CHECK (unit IN ('piece','pack','box','kit','bottle','cartridge')),
  reorder_point integer NOT NULL CHECK (reorder_point BETWEEN 0 AND 1000000),
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (organization_id, id),
  UNIQUE (organization_id, sku)
);

CREATE TABLE public.dental_purchase_orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  item_id uuid NOT NULL,
  supplier text NOT NULL CHECK (char_length(btrim(supplier)) BETWEEN 1 AND 120),
  order_ref text NOT NULL CHECK (char_length(btrim(order_ref)) BETWEEN 1 AND 80),
  quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND 1000000),
  received_quantity integer NOT NULL DEFAULT 0 CHECK (received_quantity >= 0 AND received_quantity <= quantity),
  unit_cost numeric(12,2) NOT NULL CHECK (unit_cost BETWEEN 0 AND 99999999),
  cancelled_at timestamptz,
  cancelled_by uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK ((cancelled_at IS NULL AND cancelled_by IS NULL) OR
    (cancelled_at IS NOT NULL AND cancelled_by IS NOT NULL AND received_quantity = 0)),
  FOREIGN KEY (organization_id, item_id) REFERENCES public.dental_stock_items(organization_id, id),
  UNIQUE (organization_id, order_ref),
  UNIQUE (organization_id, id)
);

CREATE TABLE public.dental_stock_lots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  purchase_id uuid NOT NULL,
  batch text NOT NULL CHECK (char_length(btrim(batch)) BETWEEN 1 AND 80),
  receipt_ref text NOT NULL CHECK (char_length(btrim(receipt_ref)) BETWEEN 1 AND 80),
  expires_on date CHECK (expires_on IS NULL OR isfinite(expires_on)),
  quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND 1000000),
  remaining integer NOT NULL CHECK (remaining >= 0 AND remaining <= quantity),
  unit_cost numeric(12,2) NOT NULL CHECK (unit_cost BETWEEN 0 AND 99999999),
  received_by uuid NOT NULL,
  received_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  request_id uuid NOT NULL,
  FOREIGN KEY (organization_id, purchase_id) REFERENCES public.dental_purchase_orders(organization_id, id),
  UNIQUE (organization_id, request_id),
  UNIQUE (organization_id, purchase_id, receipt_ref, batch),
  UNIQUE (organization_id, id)
);

CREATE TABLE public.dental_stock_usage (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  lot_id uuid NOT NULL,
  quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND 1000000),
  purpose text NOT NULL CHECK (purpose IN ('procedure','sterilization','damaged','expired','other')),
  recorded_by uuid NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  request_id uuid NOT NULL,
  FOREIGN KEY (organization_id, lot_id) REFERENCES public.dental_stock_lots(organization_id, id),
  UNIQUE (organization_id, request_id)
);

CREATE TABLE public.dental_facility_expenses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  category text NOT NULL CHECK (category IN ('external_lab','maintenance','rent','utilities','other')),
  vendor text NOT NULL CHECK (char_length(btrim(vendor)) BETWEEN 1 AND 120),
  receipt_ref text NOT NULL CHECK (char_length(btrim(receipt_ref)) BETWEEN 1 AND 80),
  expense_on date NOT NULL CHECK (isfinite(expense_on)),
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  recorded_by uuid NOT NULL,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (organization_id, vendor, receipt_ref)
);

CREATE INDEX dental_stock_lots_purchase_idx ON public.dental_stock_lots(organization_id, purchase_id);
CREATE INDEX dental_stock_lots_received_idx ON public.dental_stock_lots(organization_id, received_at DESC, id);
CREATE INDEX dental_usage_recorded_idx ON public.dental_stock_usage(organization_id, recorded_at DESC, id);
CREATE INDEX dental_purchase_created_idx ON public.dental_purchase_orders(organization_id, created_at DESC, id);
CREATE INDEX dental_expense_date_idx ON public.dental_facility_expenses(organization_id, expense_on DESC, id);

-- All writes use authenticated RPCs. Standard row guards stop changes during
-- incident freezes and retain attributable insert and update audit events.
DO $$
DECLARE table_name text;
BEGIN
  FOREACH table_name IN ARRAY ARRAY['dental_stock_items','dental_purchase_orders','dental_stock_lots',
    'dental_stock_usage','dental_facility_expenses'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', table_name);
    EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC, anon, authenticated', table_name);
    EXECUTE format('CREATE TRIGGER %I BEFORE INSERT OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION authz.rate_limit_write()',
      table_name || '_write_guard', table_name);
    EXECUTE format('CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION authz.audit_row()',
      table_name || '_audit', table_name);
  END LOOP;
END;
$$;

CREATE FUNCTION authz.require_dental_stock_access(p_organization_id uuid, p_manage boolean)
RETURNS void LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE
    OR authz.has_facility_access(p_organization_id) IS NOT TRUE
    OR (authz.has_permission('dental.stock.manage', p_organization_id) IS NOT TRUE
      AND (p_manage OR authz.has_permission('dental.stock.use', p_organization_id) IS NOT TRUE)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF NOT authz.dental_enabled(p_organization_id) THEN
    RAISE EXCEPTION 'dental_not_enabled' USING ERRCODE = 'P0001';
  END IF;
END;
$$;

CREATE FUNCTION public.api_add_dental_stock_item(
  p_organization_id uuid, p_sku text, p_label text, p_unit text, p_reorder_point integer
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_item public.dental_stock_items;
BEGIN
  PERFORM authz.require_dental_stock_access(p_organization_id, true);
  IF NOT COALESCE(upper(btrim(p_sku)) ~ '^[A-Z0-9][A-Z0-9._-]{0,39}$'
    AND char_length(btrim(p_label)) BETWEEN 1 AND 120
    AND p_unit IN ('piece','pack','box','kit','bottle','cartridge')
    AND p_reorder_point BETWEEN 0 AND 1000000, false) THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_item FROM public.dental_stock_items
  WHERE organization_id = p_organization_id AND sku = upper(btrim(p_sku));
  IF NOT FOUND THEN
    INSERT INTO public.dental_stock_items(organization_id,sku,label,unit,reorder_point,created_by)
    VALUES (p_organization_id,upper(btrim(p_sku)),btrim(p_label),p_unit,p_reorder_point,auth.uid())
    ON CONFLICT (organization_id,sku) DO NOTHING RETURNING * INTO v_item;
    IF NOT FOUND THEN
      SELECT * INTO v_item FROM public.dental_stock_items
      WHERE organization_id = p_organization_id AND sku = upper(btrim(p_sku));
    END IF;
  END IF;
  IF v_item.id IS NULL OR
    ROW(v_item.label,v_item.unit,v_item.reorder_point) IS DISTINCT FROM ROW(btrim(p_label),p_unit,p_reorder_point) THEN
    RAISE EXCEPTION 'stock_item_exists' USING ERRCODE = 'P0001';
  END IF;
  RETURN jsonb_build_object('ok',true,'item_id',v_item.id);
END;
$$;

CREATE FUNCTION public.api_create_dental_purchase(
  p_organization_id uuid, p_item_id uuid, p_supplier text, p_order_ref text,
  p_quantity integer, p_unit_cost numeric
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_purchase public.dental_purchase_orders;
BEGIN
  PERFORM authz.require_dental_stock_access(p_organization_id, true);
  IF NOT COALESCE(char_length(btrim(p_supplier)) BETWEEN 1 AND 120
    AND char_length(btrim(p_order_ref)) BETWEEN 1 AND 80
    AND p_quantity BETWEEN 1 AND 1000000 AND p_unit_cost BETWEEN 0 AND 99999999
    AND scale(p_unit_cost) <= 2, false) THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.dental_stock_items
    WHERE id = p_item_id AND organization_id = p_organization_id) THEN
    RAISE EXCEPTION 'stock_item_not_found' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_purchase FROM public.dental_purchase_orders
  WHERE organization_id = p_organization_id AND order_ref = btrim(p_order_ref);
  IF NOT FOUND THEN
    INSERT INTO public.dental_purchase_orders(organization_id, item_id, supplier, order_ref, quantity, unit_cost, created_by)
    VALUES (p_organization_id,p_item_id,btrim(p_supplier),btrim(p_order_ref),p_quantity,p_unit_cost,auth.uid())
    ON CONFLICT (organization_id,order_ref) DO NOTHING RETURNING * INTO v_purchase;
    IF NOT FOUND THEN
      SELECT * INTO v_purchase FROM public.dental_purchase_orders
      WHERE organization_id = p_organization_id AND order_ref = btrim(p_order_ref);
    END IF;
  END IF;
  IF v_purchase.id IS NULL OR ROW(v_purchase.item_id,v_purchase.supplier,v_purchase.quantity,v_purchase.unit_cost)
    IS DISTINCT FROM ROW(p_item_id,btrim(p_supplier),p_quantity,p_unit_cost) THEN
    RAISE EXCEPTION 'purchase_reference_exists' USING ERRCODE = 'P0001';
  END IF;
  RETURN jsonb_build_object('ok',true,'purchase_id',v_purchase.id);
END;
$$;

CREATE FUNCTION public.api_cancel_dental_purchase(p_organization_id uuid, p_purchase_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_purchase public.dental_purchase_orders;
BEGIN
  PERFORM authz.require_dental_stock_access(p_organization_id, true);
  SELECT * INTO v_purchase FROM public.dental_purchase_orders
  WHERE id = p_purchase_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'purchase_not_found' USING ERRCODE = 'P0001'; END IF;
  IF v_purchase.received_quantity > 0 THEN RAISE EXCEPTION 'purchase_has_receipts' USING ERRCODE = 'P0001'; END IF;
  IF v_purchase.cancelled_at IS NULL THEN
    UPDATE public.dental_purchase_orders SET cancelled_at = clock_timestamp(), cancelled_by = auth.uid()
    WHERE id = v_purchase.id AND organization_id = p_organization_id;
  END IF;
  RETURN jsonb_build_object('ok',true);
END;
$$;

CREATE FUNCTION public.api_receive_dental_stock(
  p_organization_id uuid, p_purchase_id uuid, p_batch text, p_receipt_ref text,
  p_expires_on date, p_quantity integer, p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_purchase public.dental_purchase_orders; v_lot public.dental_stock_lots;
BEGIN
  PERFORM authz.require_dental_stock_access(p_organization_id, true);
  IF NOT COALESCE(char_length(btrim(p_batch)) BETWEEN 1 AND 80
    AND char_length(btrim(p_receipt_ref)) BETWEEN 1 AND 80 AND p_request_id IS NOT NULL
    AND p_quantity BETWEEN 1 AND 1000000, false) THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_purchase FROM public.dental_purchase_orders
  WHERE id = p_purchase_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'purchase_not_found' USING ERRCODE = 'P0001'; END IF;
  SELECT * INTO v_lot FROM public.dental_stock_lots WHERE organization_id = p_organization_id AND request_id = p_request_id;
  IF NOT FOUND THEN
    SELECT * INTO v_lot FROM public.dental_stock_lots WHERE organization_id = p_organization_id
      AND purchase_id = p_purchase_id AND receipt_ref = btrim(p_receipt_ref) AND batch = btrim(p_batch);
  END IF;
  IF FOUND THEN
    IF ROW(v_lot.purchase_id,v_lot.batch,v_lot.receipt_ref,v_lot.expires_on,v_lot.quantity)
      IS DISTINCT FROM ROW(p_purchase_id,btrim(p_batch),btrim(p_receipt_ref),p_expires_on,p_quantity) THEN
      RAISE EXCEPTION 'receipt_reference_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok',true,'lot_id',v_lot.id);
  END IF;
  IF v_purchase.cancelled_at IS NOT NULL OR v_purchase.quantity - v_purchase.received_quantity < p_quantity THEN
    RAISE EXCEPTION 'purchase_quantity_unavailable' USING ERRCODE = 'P0001';
  END IF;
  IF p_expires_on IS NOT NULL AND
    (NOT isfinite(p_expires_on) OR p_expires_on < (clock_timestamp() AT TIME ZONE authz.facility_zone(p_organization_id))::date) THEN
    RAISE EXCEPTION 'expired_stock' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO public.dental_stock_lots(organization_id,purchase_id,batch,receipt_ref,expires_on,quantity,
    remaining,unit_cost,received_by,request_id)
  VALUES (p_organization_id,p_purchase_id,btrim(p_batch),btrim(p_receipt_ref),p_expires_on,p_quantity,
    p_quantity,v_purchase.unit_cost,auth.uid(),p_request_id) RETURNING * INTO v_lot;
  UPDATE public.dental_purchase_orders SET received_quantity = received_quantity + p_quantity
  WHERE id = v_purchase.id AND organization_id = p_organization_id;
  RETURN jsonb_build_object('ok',true,'lot_id',v_lot.id);
END;
$$;

CREATE FUNCTION public.api_use_dental_stock(
  p_organization_id uuid, p_lot_id uuid, p_quantity integer, p_purpose text, p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_lot public.dental_stock_lots; v_usage public.dental_stock_usage; v_expired boolean;
BEGIN
  PERFORM authz.require_dental_stock_access(p_organization_id, false);
  IF NOT COALESCE(p_quantity BETWEEN 1 AND 1000000 AND p_request_id IS NOT NULL
    AND p_purpose IN ('procedure','sterilization','damaged','expired','other'), false) THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_lot FROM public.dental_stock_lots
  WHERE id = p_lot_id AND organization_id = p_organization_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'stock_lot_not_found' USING ERRCODE = 'P0001'; END IF;
  SELECT * INTO v_usage FROM public.dental_stock_usage
  WHERE organization_id = p_organization_id AND request_id = p_request_id;
  IF FOUND THEN
    IF ROW(v_usage.lot_id,v_usage.quantity,v_usage.purpose) IS DISTINCT FROM ROW(p_lot_id,p_quantity,p_purpose) THEN
      RAISE EXCEPTION 'stock_request_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok',true,'usage_id',v_usage.id);
  END IF;
  v_expired := COALESCE(v_lot.expires_on < (clock_timestamp() AT TIME ZONE authz.facility_zone(p_organization_id))::date,false);
  IF v_expired AND p_purpose NOT IN ('expired','damaged') THEN
    RAISE EXCEPTION 'expired_stock' USING ERRCODE = 'P0001';
  END IF;
  IF NOT v_expired AND p_purpose = 'expired' THEN RAISE EXCEPTION 'stock_not_expired' USING ERRCODE = 'P0001'; END IF;
  UPDATE public.dental_stock_lots SET remaining = remaining - p_quantity
  WHERE id = p_lot_id AND organization_id = p_organization_id AND remaining >= p_quantity;
  IF NOT FOUND THEN RAISE EXCEPTION 'insufficient_stock' USING ERRCODE = 'P0001'; END IF;
  INSERT INTO public.dental_stock_usage(organization_id,lot_id,quantity,purpose,recorded_by,request_id)
  VALUES (p_organization_id,p_lot_id,p_quantity,p_purpose,auth.uid(),p_request_id) RETURNING * INTO v_usage;
  RETURN jsonb_build_object('ok',true,'usage_id',v_usage.id);
END;
$$;

CREATE FUNCTION public.api_record_dental_expense(
  p_organization_id uuid, p_category text, p_vendor text, p_receipt_ref text,
  p_expense_on date, p_amount numeric
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_expense public.dental_facility_expenses;
BEGIN
  PERFORM authz.require_dental_stock_access(p_organization_id,true);
  IF NOT COALESCE(p_category IN ('external_lab','maintenance','rent','utilities','other')
    AND char_length(btrim(p_vendor)) BETWEEN 1 AND 120 AND char_length(btrim(p_receipt_ref)) BETWEEN 1 AND 80
    AND isfinite(p_expense_on) AND p_expense_on <= (clock_timestamp() AT TIME ZONE authz.facility_zone(p_organization_id))::date
    AND p_amount BETWEEN 0.01 AND 9999999999.99 AND scale(p_amount) <= 2,false) THEN
    RAISE EXCEPTION 'invalid_arguments' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_expense FROM public.dental_facility_expenses
  WHERE organization_id = p_organization_id AND vendor = btrim(p_vendor) AND receipt_ref = btrim(p_receipt_ref);
  IF NOT FOUND THEN
    INSERT INTO public.dental_facility_expenses (organization_id,category,vendor,receipt_ref,expense_on,amount,recorded_by)
    VALUES (p_organization_id,p_category,btrim(p_vendor),btrim(p_receipt_ref),p_expense_on,p_amount,auth.uid())
    ON CONFLICT (organization_id,vendor,receipt_ref) DO NOTHING RETURNING * INTO v_expense;
    IF NOT FOUND THEN
      SELECT * INTO v_expense FROM public.dental_facility_expenses
      WHERE organization_id = p_organization_id AND vendor = btrim(p_vendor) AND receipt_ref = btrim(p_receipt_ref);
    END IF;
  END IF;
  IF v_expense.id IS NULL OR ROW(v_expense.category,v_expense.expense_on,v_expense.amount)
    IS DISTINCT FROM ROW(p_category,p_expense_on,p_amount) THEN
    RAISE EXCEPTION 'expense_reference_conflict' USING ERRCODE = 'P0001';
  END IF;
  RETURN jsonb_build_object('ok',true,'expense_id',v_expense.id);
END;
$$;

CREATE FUNCTION public.api_get_dental_stock(p_organization_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_manage boolean; v_today date; v_month date; v_zone text; v_result jsonb;
BEGIN
  PERFORM authz.require_dental_stock_access(p_organization_id,false);
  PERFORM authz.rate_limit('dental_stock_read',240,3600);
  v_manage := authz.has_permission('dental.stock.manage',p_organization_id);
  v_zone := authz.facility_zone(p_organization_id);
  v_today := (clock_timestamp() AT TIME ZONE v_zone)::date;
  v_month := date_trunc('month',v_today::timestamp)::date;
  SELECT jsonb_build_object('ok',true,'can_manage',v_manage,'today',v_today,'currency','PKR',
    'items', COALESCE((SELECT jsonb_agg(to_jsonb(i) ORDER BY i.label,i.id) FROM (
      SELECT si.id,si.sku,si.label,si.unit,si.reorder_point,
        COALESCE(sum(l.remaining) FILTER (WHERE l.expires_on IS NULL OR l.expires_on >= v_today),0) AS available
      FROM public.dental_stock_items si
      LEFT JOIN public.dental_purchase_orders p ON p.organization_id = si.organization_id AND p.item_id = si.id
      LEFT JOIN public.dental_stock_lots l ON l.organization_id = p.organization_id AND l.purchase_id = p.id
      WHERE si.organization_id = p_organization_id GROUP BY si.id ORDER BY si.label,si.id LIMIT 100
    ) i),'[]'::jsonb),
    'lots', COALESCE((SELECT jsonb_agg(to_jsonb(l) ORDER BY l.expires_on NULLS LAST,l.id) FROM (
      SELECT sl.id,sl.batch, sl.expires_on,sl.quantity,sl.remaining, si.label,si.unit
      FROM public.dental_stock_lots sl
      JOIN public.dental_purchase_orders p ON p.organization_id = sl.organization_id AND p.id = sl.purchase_id
      JOIN public.dental_stock_items si ON si.organization_id = p.organization_id AND si.id = p.item_id
      WHERE sl.organization_id = p_organization_id AND sl.remaining > 0
      ORDER BY sl.expires_on NULLS LAST,sl.id LIMIT 100
    ) l),'[]'::jsonb),
    'usage', COALESCE((SELECT jsonb_agg(to_jsonb(u) ORDER BY u.recorded_at DESC,u.id) FROM (
      SELECT su.id,su.quantity,su.purpose,su.recorded_at,l.batch,si.label
      FROM public.dental_stock_usage su JOIN public.dental_stock_lots l ON l.organization_id = su.organization_id AND l.id = su.lot_id
      JOIN public.dental_purchase_orders p ON p.organization_id = l.organization_id AND p.id = l.purchase_id
      JOIN public.dental_stock_items si ON si.organization_id = p.organization_id AND si.id = p.item_id
      WHERE su.organization_id = p_organization_id ORDER BY su.recorded_at DESC,su.id LIMIT 30
    ) u),'[]'::jsonb)
  ) INTO v_result;
  IF v_manage THEN
    v_result := v_result || jsonb_build_object(
      'purchases', COALESCE((SELECT jsonb_agg(to_jsonb(p) ORDER BY p.created_at DESC,p.id) FROM (
        SELECT po.id,po.order_ref,po.supplier,po.quantity,po.received_quantity,po.unit_cost,po.created_at,
          si.label,CASE WHEN po.cancelled_at IS NOT NULL THEN 'cancelled'
            WHEN po.received_quantity = po.quantity THEN 'received'
            WHEN po.received_quantity > 0 THEN 'part_received' ELSE 'ordered' END AS status
        FROM public.dental_purchase_orders po JOIN public.dental_stock_items si
          ON si.organization_id = po.organization_id AND si.id = po.item_id
        WHERE po.organization_id = p_organization_id ORDER BY po.created_at DESC,po.id LIMIT 100
      ) p),'[]'::jsonb),
      'receipts', COALESCE((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.received_at DESC,r.id) FROM (
        SELECT l.id,l.receipt_ref,l.batch,l.quantity,l.unit_cost,l.received_at,p.order_ref,p.supplier,i.label
        FROM public.dental_stock_lots l JOIN public.dental_purchase_orders p
          ON p.organization_id = l.organization_id AND p.id = l.purchase_id
        JOIN public.dental_stock_items i ON i.organization_id = p.organization_id AND i.id = p.item_id
        WHERE l.organization_id = p_organization_id ORDER BY l.received_at DESC,l.id LIMIT 30
      ) r),'[]'::jsonb),
      'expenses', COALESCE((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.expense_on DESC,e.id) FROM (
        SELECT id,category,vendor,receipt_ref,expense_on,amount FROM public.dental_facility_expenses
        WHERE organization_id = p_organization_id ORDER BY expense_on DESC,id LIMIT 30
      ) e),'[]'::jsonb),
      'month_procurement', (SELECT COALESCE(sum(quantity::numeric * unit_cost),0) FROM public.dental_stock_lots
        WHERE organization_id = p_organization_id AND received_at >= v_month::timestamp AT TIME ZONE v_zone),
      'month_expenses', (SELECT COALESCE(sum(amount),0) FROM public.dental_facility_expenses
        WHERE organization_id = p_organization_id AND expense_on >= v_month)
    );
  END IF;
  RETURN v_result;
END;
$$;

REVOKE ALL ON FUNCTION authz.require_dental_stock_access(uuid, boolean) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.api_add_dental_stock_item(uuid,text,text,text,integer),
  public.api_create_dental_purchase(uuid,uuid,text,text,integer,numeric),
  public.api_cancel_dental_purchase(uuid,uuid), public.api_receive_dental_stock(uuid,uuid,text,text,date,integer,uuid),
  public.api_use_dental_stock(uuid,uuid,integer,text,uuid),
  public.api_record_dental_expense(uuid,text,text,text,date,numeric), public.api_get_dental_stock(uuid)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_add_dental_stock_item(uuid,text,text,text,integer),
  public.api_create_dental_purchase(uuid,uuid,text,text,integer,numeric),
  public.api_cancel_dental_purchase(uuid,uuid), public.api_receive_dental_stock(uuid,uuid,text,text,date,integer,uuid),
  public.api_use_dental_stock(uuid,uuid,integer,text,uuid),
  public.api_record_dental_expense(uuid,text,text,text,date,numeric), public.api_get_dental_stock(uuid)
TO authenticated;
