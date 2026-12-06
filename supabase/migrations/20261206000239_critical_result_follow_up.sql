-- Acknowledgement confirms receipt in the existing alert protocol. Record
-- subsequent clinical follow-up independently in a restricted, bound store.
CREATE TABLE authz.critical_result_follow_ups (
  alert_id uuid PRIMARY KEY REFERENCES public.lab_critical_alerts(id),
  recorded_by uuid NOT NULL REFERENCES auth.users(id),
  recorded_at timestamptz NOT NULL DEFAULT now(),
  action_cipher bytea NOT NULL
);
ALTER TABLE authz.critical_result_follow_ups ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.critical_result_follow_ups FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.api_record_critical_result_follow_up(
  p_organization_id uuid, p_alert_id uuid, p_acknowledged_at timestamptz, p_action text
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := (SELECT auth.uid());
  alert public.lab_critical_alerts;
  saved authz.critical_result_follow_ups;
BEGIN
  IF actor IS NULL OR p_organization_id IS NULL
     OR NOT COALESCE(authz.is_active(actor), false)
     OR NOT COALESCE(authz.has_permission('encounter.write', p_organization_id), false) THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('clinical_write', 120, 3600);

  SELECT a.* INTO alert FROM public.lab_critical_alerts a
  WHERE a.id = p_alert_id AND a.organization_id = p_organization_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF alert.status <> 'acknowledged' OR alert.acknowledged_at IS NULL
      OR alert.acknowledged_at IS DISTINCT FROM p_acknowledged_at
      OR EXISTS (
        SELECT 1 FROM public.lab_critical_alerts newer
        WHERE newer.diagnostic_report_id = alert.diagnostic_report_id
          AND newer.id <> alert.id AND newer.flagged_at >= alert.flagged_at
          AND newer.status <> 'acknowledged'
      ) THEN
    RAISE EXCEPTION 'critical_follow_up_changed' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO saved FROM authz.critical_result_follow_ups WHERE alert_id = alert.id;
  IF FOUND THEN
    RETURN jsonb_build_object('recorded', true, 'already_recorded', true, 'recorded_at', saved.recorded_at);
  END IF;
  IF p_action IS NULL OR char_length(btrim(p_action)) NOT BETWEEN 10 AND 4000 THEN
    RAISE EXCEPTION 'action_required' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO authz.critical_result_follow_ups (alert_id, recorded_by, action_cipher)
  VALUES (alert.id, actor, authz.encrypt_phi_bound(btrim(p_action), 'critical_result_follow_ups:' || alert.id::text))
  RETURNING * INTO saved;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (actor, authz.current_role_at(p_organization_id), 'critical_result_follow_ups', alert.id, 'INSERT',
    jsonb_build_object('organization_id', p_organization_id, 'diagnostic_report_id', alert.diagnostic_report_id));
  RETURN jsonb_build_object('recorded', true, 'already_recorded', false, 'recorded_at', saved.recorded_at);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_list_critical_follow_up_queue(p_organization_id uuid, p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  payload jsonb;
  items jsonb;
  can_record boolean;
BEGIN
  PERFORM authz.rate_limit('critical_follow_up_queue', 180, 3600);
  -- Reuse the established scoped, audited read and preserve its lab masking.
  payload := public.api_list_critical_results(p_organization_id, 'all', p_limit);
  can_record := COALESCE(authz.has_permission('encounter.write', p_organization_id), false);
  SELECT COALESCE(jsonb_agg(
    item.value || jsonb_build_object(
      'follow_up_recorded_at', f.recorded_at,
      'follow_up_action', CASE WHEN can_record AND a.organization_id = p_organization_id
        THEN authz.decrypt_phi_bound(f.action_cipher, 'critical_result_follow_ups:' || f.alert_id::text) END,
      'can_act', can_record AND a.organization_id = p_organization_id
    )
    ORDER BY item.ordinality), '[]'::jsonb)
  INTO items
  FROM jsonb_array_elements(payload->'items') WITH ORDINALITY item(value, ordinality)
  JOIN public.lab_critical_alerts a ON a.id = (item.value->>'alert_id')::uuid
  LEFT JOIN authz.critical_result_follow_ups f ON f.alert_id = a.id;
  RETURN jsonb_set(payload, '{items}', items);
END;
$$;

REVOKE ALL ON FUNCTION public.api_record_critical_result_follow_up(uuid,uuid,timestamptz,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.api_list_critical_follow_up_queue(uuid,integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_record_critical_result_follow_up(uuid,uuid,timestamptz,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.api_list_critical_follow_up_queue(uuid,integer) TO authenticated;
