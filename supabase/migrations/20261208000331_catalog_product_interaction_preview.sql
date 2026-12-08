-- FB-D30: a registered (DRAP) product told the prescriber "Interactions are checked by the pharmacy",
-- then api_create_catalog_medication_request refused it as contraindicated_blocked after she had filled
-- the whole form. The generic formulary path previews interactions (D72) from the product's
-- ingredients; a registered product had no way to name its ingredients to the browser. This returns the
-- same ingredient list the prescribing RPC checks, so the form can show the same preview.
CREATE OR REPLACE FUNCTION public.api_catalog_product_ingredients(p_product_id uuid)
RETURNS text[] LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_out text[];
BEGIN
  IF v_uid IS NULL OR NOT (SELECT authz.is_active(v_uid)) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  SELECT authz.resolve_ingredient_rxcuis(p.formulary_system, p.formulary_code, NULL)
    INTO v_out
  FROM authz.medication_catalog_products p
  WHERE p.id = p_product_id AND p.withdrawn_at IS NULL;
  RETURN COALESCE(v_out, ARRAY[]::text[]);
END;
$$;
REVOKE ALL ON FUNCTION public.api_catalog_product_ingredients(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_catalog_product_ingredients(uuid) TO authenticated;
