-- Matrix D92: the web dispense form never drew from stock. api_dispense_from_lot (0252) was
-- unwired, so lot balances never fell, and a recall quarantine could not trace who received a
-- lot. This lists the lots a claimed prescription may be dispensed from, so the form can offer
-- them and dispense through the lot-tracked path. Only the exact prescribed product is listed:
-- governed substitution keeps its own flow.
CREATE OR REPLACE FUNCTION public.api_list_dispensable_lots(p_facility_id uuid, p_medication_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_mr public.medication_requests;
  v_prescribed jsonb;
BEGIN
  -- Same gate as dispensing: only the pharmacist holding the claim here sees which product it is.
  v_mr := authz.assert_holding_pharmacist(p_medication_request_id, p_facility_id);
  PERFORM authz.rate_limit('pharmacy_inventory_read', 600, 3600);
  SELECT s.product_snapshot INTO v_prescribed
  FROM authz.medication_request_catalog_selections s WHERE s.id = v_mr.id;

  RETURN (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', l.id, 'lot_number', l.lot_number,
      'expiry_date', l.expiry_date, 'quantity_on_hand', l.quantity_on_hand, 'unit', l.unit,
      'product', authz.catalog_product_snapshot(p, r) ->> 'display')
      ORDER BY l.expiry_date, l.lot_number, l.id), '[]'::jsonb)
    FROM authz.pharmacy_inventory_lots l
    JOIN authz.medication_catalog_products p ON p.id = l.catalog_product_id
    JOIN authz.medication_catalog_releases r ON r.id = p.release_id
    WHERE l.facility_id = p_facility_id AND l.status = 'available' AND l.source_dispense_id IS NULL
      AND l.expiry_date > current_date AND l.quantity_on_hand > 0
      AND CASE WHEN v_prescribed IS NOT NULL THEN p.id = (v_prescribed ->> 'id')::uuid
               ELSE v_mr.medication_code_system = 'urn:wumi:formulary'
                    AND p.formulary_system = 'urn:wumi:formulary'
                    AND p.formulary_code = v_mr.medication_code_code END);
END;
$$;
REVOKE ALL ON FUNCTION public.api_list_dispensable_lots(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_dispensable_lots(uuid, uuid) TO authenticated;
