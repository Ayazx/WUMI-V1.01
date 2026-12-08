-- Matrix round 2 (D25, owner decision 8 Dec 2026): a Wumi super admin switches dental on or off per
-- clinic or hospital. Solo dental practices are still switched on at approval. Turning dental off
-- hides the dental desks; recorded dental data stays.

CREATE OR REPLACE FUNCTION public.api_list_dental_facilities()
RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  PERFORM authz.require_flag_operator();
  PERFORM authz.rate_limit('dental_switch_read', 600, 3600);
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'type', f.type,
      'enabled', authz.dental_enabled(f.id)) ORDER BY f.name)
    FROM public.facilities f
    WHERE f.type IN ('clinic', 'hospital', 'dental') AND f.status = 'active'), '[]'::jsonb);
END
$$;

CREATE OR REPLACE FUNCTION public.api_set_dental_enabled(p_facility_id uuid, p_enabled boolean, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := authz.require_flag_operator();
  v_reason text := NULLIF(btrim(COALESCE(p_reason, '')), '');
BEGIN
  PERFORM authz.rate_limit('dental_switch_write', 60, 3600);
  IF p_enabled IS NULL OR NOT EXISTS (SELECT 1 FROM public.facilities f WHERE f.id = p_facility_id
      AND f.type IN ('clinic', 'hospital', 'dental') AND f.status = 'active') THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF v_reason IS NULL OR length(v_reason) < 5 THEN RAISE EXCEPTION 'reason_required' USING ERRCODE = 'P0001'; END IF;
  IF length(v_reason) > 500 THEN RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001'; END IF;

  IF p_enabled THEN
    INSERT INTO authz.dental_enabled_facilities (organization_id) VALUES (p_facility_id) ON CONFLICT DO NOTHING;
  ELSE
    DELETE FROM authz.dental_enabled_facilities WHERE organization_id = p_facility_id;
  END IF;
  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (v_uid, 'super_admin', 'dental_enabled_facilities', p_facility_id, 'UPDATE',
    jsonb_build_object('enabled', p_enabled, 'reason', v_reason));
  RETURN jsonb_build_object('id', p_facility_id, 'enabled', p_enabled);
END
$$;

REVOKE ALL ON FUNCTION public.api_list_dental_facilities() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_set_dental_enabled(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_dental_facilities() TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_set_dental_enabled(uuid, boolean, text) TO authenticated;
