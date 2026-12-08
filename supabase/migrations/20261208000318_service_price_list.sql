-- Matrix round 2: clinics edit their own price list. service_catalog had a read RPC only, so prices
-- could be set by SQL alone. billing.manage at the facility lists every item (inactive too) and
-- adds, edits or retires one. A retired item leaves issued invoice lines untouched.

CREATE OR REPLACE FUNCTION public.api_list_service_prices(p_organization_id uuid)
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  IF NOT authz.is_active(auth.uid()) OR NOT authz.has_permission('billing.manage', p_organization_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('service_price_read', 600, 3600);
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', c.id, 'code', c.code, 'display', c.display, 'category', c.category,
      'unit_price', c.unit_price, 'currency', c.currency, 'active', c.active, 'updated_at', c.updated_at
    ) ORDER BY c.active DESC, c.category, c.display)
    FROM public.service_catalog c WHERE c.organization_id = p_organization_id), '[]'::jsonb);
END
$$;

CREATE OR REPLACE FUNCTION public.api_save_service_price(
  p_organization_id uuid, p_id uuid, p_code text, p_display text, p_category text,
  p_unit_price numeric, p_active boolean DEFAULT true)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_code text := upper(btrim(COALESCE(p_code, '')));
  v_display text := btrim(COALESCE(p_display, ''));
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'not_authenticated' USING ERRCODE = 'P0001'; END IF;
  IF NOT authz.is_active(v_uid) OR NOT authz.has_permission('billing.manage', p_organization_id) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('service_price_write', 120, 3600);
  IF v_code !~ '^[A-Z0-9][A-Z0-9-]{1,39}$' THEN RAISE EXCEPTION 'invalid_service_code' USING ERRCODE = 'P0001'; END IF;
  IF length(v_display) NOT BETWEEN 1 AND 120 OR v_display ~ '[[:cntrl:]]' THEN
    RAISE EXCEPTION 'invalid_service_name' USING ERRCODE = 'P0001';
  END IF;
  IF p_category IS NULL OR p_category NOT IN ('consultation', 'lab', 'pharmacy', 'procedure', 'other') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF p_unit_price IS NULL OR p_unit_price < 0 OR p_unit_price > 10000000 OR p_unit_price <> round(p_unit_price, 2) THEN
    RAISE EXCEPTION 'invalid_amount' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.service_catalog c WHERE c.organization_id = p_organization_id
             AND c.code = v_code AND c.id IS DISTINCT FROM p_id) THEN
    RAISE EXCEPTION 'service_code_taken' USING ERRCODE = 'P0001';
  END IF;

  IF p_id IS NULL THEN
    INSERT INTO public.service_catalog (organization_id, code, display, category, unit_price, active)
    VALUES (p_organization_id, v_code, v_display, p_category, p_unit_price, COALESCE(p_active, true))
    RETURNING id INTO v_id;
  ELSE
    UPDATE public.service_catalog SET code = v_code, display = v_display, category = p_category,
      unit_price = p_unit_price, active = COALESCE(p_active, true), updated_at = now()
    WHERE id = p_id AND organization_id = p_organization_id
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN RAISE EXCEPTION 'service_not_found' USING ERRCODE = 'P0001'; END IF;
  END IF;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, authz.current_role_at(p_organization_id), 'service_catalog', v_id,
    CASE WHEN p_id IS NULL THEN 'INSERT' ELSE 'UPDATE' END,
    jsonb_build_object('code', v_code, 'category', p_category, 'unit_price', p_unit_price, 'active', COALESCE(p_active, true)));
  RETURN v_id;
END
$$;

REVOKE ALL ON FUNCTION public.api_list_service_prices(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_save_service_price(uuid, uuid, text, text, text, numeric, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_service_prices(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_save_service_price(uuid, uuid, text, text, text, numeric, boolean) TO authenticated;
