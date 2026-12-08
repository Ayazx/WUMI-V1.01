-- FB-D40: patient self-service booking (migration 235, /patient/appointments/self-service) reads
-- authz.dental_online_team, which "a facility explicitly configures", but nothing could write that table:
-- no RPC, no screen. Pearl's patients always saw "This calendar or date is unavailable", and the page was
-- reachable only from a WhatsApp link. The studio's scheduler (the same gate as chairs and hours) now picks
-- the dentist, chair and assistant offered online, and patients can list the studios that take online
-- bookings. Booking, moving and cancelling stay in the existing transactional RPCs.
CREATE OR REPLACE FUNCTION public.api_set_dental_online_team(p_organization_id uuid, p_practitioner_id uuid,
  p_chair_id uuid, p_assistant_id uuid, p_enabled boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id)
     OR NOT (SELECT authz.has_permission('availability.write', p_organization_id)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  IF NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'dental_not_enabled');
  END IF;
  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  IF p_enabled IS NULL OR p_practitioner_id IS NULL OR p_chair_id IS NULL OR p_assistant_id IS NULL
     OR authz.valid_dental_resources(p_organization_id, p_chair_id, p_assistant_id) IS NOT TRUE
     OR NOT EXISTS (SELECT 1 FROM authz.dental_practitioners(p_organization_id) d WHERE d.id = p_practitioner_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'invalid_online_team');
  END IF;
  INSERT INTO authz.dental_online_team (organization_id, practitioner_id, chair_id, assistant_id, enabled)
  VALUES (p_organization_id, p_practitioner_id, p_chair_id, p_assistant_id, p_enabled)
  ON CONFLICT (organization_id) DO UPDATE SET practitioner_id = EXCLUDED.practitioner_id,
    chair_id = EXCLUDED.chair_id, assistant_id = EXCLUDED.assistant_id, enabled = EXCLUDED.enabled;
  RETURN jsonb_build_object('ok', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.api_set_dental_online_team(uuid,uuid,uuid,uuid,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_set_dental_online_team(uuid,uuid,uuid,uuid,boolean) TO authenticated;

-- Studios a signed-in patient can book online: switched on, dental enabled, team still valid.
CREATE OR REPLACE FUNCTION public.api_list_online_dental_studios()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF authz.is_active(auth.uid()) IS NOT TRUE THEN RETURN '[]'::jsonb; END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name) ORDER BY f.name)
    FROM authz.dental_online_team t JOIN public.facilities f ON f.id = t.organization_id
    WHERE t.enabled AND f.status = 'active' AND authz.dental_enabled(f.id) IS TRUE
      AND authz.valid_dental_resources(f.id, t.chair_id, t.assistant_id) IS TRUE
      AND EXISTS (SELECT 1 FROM authz.dental_practitioners(f.id) d WHERE d.id = t.practitioner_id)
  ), '[]'::jsonb);
END;
$function$;
REVOKE ALL ON FUNCTION public.api_list_online_dental_studios() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.api_list_online_dental_studios() TO authenticated;

CREATE OR REPLACE FUNCTION public.api_list_dental_resources(p_organization_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_authorized');
  END IF;
  IF NOT authz.dental_enabled(p_organization_id) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'dental_not_enabled');
  END IF;
  PERFORM authz.rate_limit('scheduling_read', 600, 3600);
  RETURN jsonb_build_object(
    'ok', true, 'can_manage', (SELECT authz.has_permission('availability.write', p_organization_id)),
    'practitioners', (
      SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY p.family_name, p.given_name, p.id), '[]'::jsonb)
      FROM authz.dental_practitioners(p_organization_id) p
    ),
    'resources', (
      SELECT COALESCE(jsonb_agg(to_jsonb(r) - 'organization_id' ORDER BY r.kind, r.label, r.id), '[]'::jsonb)
      FROM public.dental_resources r WHERE r.organization_id = p_organization_id
    ),
    'online_team', (
      SELECT jsonb_build_object('practitioner_id', t.practitioner_id, 'chair_id', t.chair_id,
        'assistant_id', t.assistant_id, 'enabled', t.enabled)
      FROM authz.dental_online_team t
      WHERE t.organization_id = p_organization_id
        AND (SELECT authz.has_permission('availability.write', p_organization_id))
    )
  );
END;
$function$;
