-- WhatsApp/Voice channel readiness, staffed missed-call/lost-handoff queue,
-- and closed-loop operational follow-up assignments.
-- Production channels fail closed until sender, consent template, and calling
-- entitlements are explicitly verified.

INSERT INTO authz.permissions (permission, description) VALUES
  ('comms.handoff.manage', 'Manage staffed communications handoffs and closed-loop operational follow-ups')
ON CONFLICT (permission) DO NOTHING;

INSERT INTO authz.role_permissions (role, permission) VALUES
  ('clinic_admin', 'comms.handoff.manage'),
  ('hospital_admin', 'comms.handoff.manage'),
  ('receptionist', 'comms.handoff.manage')
ON CONFLICT (role, permission) DO NOTHING;

CREATE TABLE authz.facility_channel_configs (
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  channel text NOT NULL CHECK (channel IN ('whatsapp', 'voice')),
  sender_verified boolean NOT NULL DEFAULT false,
  consent_template_approved boolean NOT NULL DEFAULT false,
  calling_api_entitled boolean NOT NULL DEFAULT false,
  after_hours_blackout_policy jsonb NOT NULL DEFAULT '{}'::jsonb
    CHECK (jsonb_typeof(after_hours_blackout_policy) = 'object'),
  enabled boolean NOT NULL DEFAULT false,
  updated_by uuid REFERENCES auth.users(id),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (facility_id, channel),
  CHECK (
    enabled = false OR (
      sender_verified = true
      AND consent_template_approved = true
      AND (channel <> 'voice' OR calling_api_entitled = true)
    )
  )
);

CREATE TABLE authz.comms_handoff_queue (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  channel text NOT NULL CHECK (channel IN ('whatsapp', 'voice', 'portal')),
  reason_code text NOT NULL CHECK (reason_code IN (
    'missed_call', 'poor_audio', 'after_hours_blackout',
    'expired_channel_window', 'lost_handoff', 'unverified_caller'
  )),
  caller_ref_hash text NOT NULL CHECK (length(btrim(caller_ref_hash)) BETWEEN 8 AND 128),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'claimed', 'resolved', 'escalated')),
  version integer NOT NULL DEFAULT 1 CHECK (version >= 1),
  claimed_by uuid REFERENCES auth.users(id),
  claimed_at timestamptz,
  resolved_by uuid REFERENCES auth.users(id),
  resolved_at timestamptz,
  resolution_note_cipher bytea,
  request_id uuid,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (facility_id, request_id)
);

CREATE INDEX comms_handoff_queue_facility_status_idx
  ON authz.comms_handoff_queue (facility_id, status, created_at DESC);

CREATE TABLE authz.operational_follow_up_tasks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id) ON DELETE CASCADE,
  source_type text NOT NULL CHECK (source_type IN (
    'consultation_note', 'dental_recall', 'lab_followup', 'referral', 'downtime_reconcile'
  )),
  source_id uuid,
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 3 AND 160),
  assigned_to uuid REFERENCES auth.users(id),
  created_by uuid NOT NULL REFERENCES auth.users(id),
  due_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'completed', 'escalated', 'cancelled')),
  closure_note_cipher bytea,
  closed_by uuid REFERENCES auth.users(id),
  closed_at timestamptz,
  request_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (facility_id, created_by, request_id)
);

CREATE INDEX operational_follow_up_tasks_facility_due_idx
  ON authz.operational_follow_up_tasks (facility_id, status, due_at ASC);

ALTER TABLE authz.facility_channel_configs ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.comms_handoff_queue ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.operational_follow_up_tasks ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON authz.facility_channel_configs, authz.comms_handoff_queue,
  authz.operational_follow_up_tasks FROM PUBLIC, anon, authenticated;

CREATE TRIGGER facility_channel_configs_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.facility_channel_configs
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TRIGGER comms_handoff_queue_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.comms_handoff_queue
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE TRIGGER operational_follow_up_tasks_audit
  AFTER INSERT OR UPDATE OR DELETE ON authz.operational_follow_up_tasks
  FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE FUNCTION authz.can_manage_comms_handoff(p_facility_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT p_facility_id IS NOT NULL
    AND authz.is_active((SELECT auth.uid())) IS TRUE
    AND authz.has_facility_access(p_facility_id) IS TRUE
    AND authz.has_permission('comms.handoff.manage', p_facility_id) IS TRUE;
$$;
REVOKE ALL ON FUNCTION authz.can_manage_comms_handoff(uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.api_get_facility_comms_readiness(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_channels jsonb;
  v_open_handoffs integer;
  v_overdue_tasks integer;
BEGIN
  IF authz.can_manage_comms_handoff(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_inbox', 600, 3600);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'channel', ch.channel,
    'sender_verified', COALESCE(cfg.sender_verified, false),
    'consent_template_approved', COALESCE(cfg.consent_template_approved, false),
    'calling_api_entitled', COALESCE(cfg.calling_api_entitled, false),
    'enabled', COALESCE(cfg.enabled, false),
    'after_hours_blackout_policy', COALESCE(cfg.after_hours_blackout_policy, '{}'::jsonb),
    'updated_at', cfg.updated_at
  ) ORDER BY ch.channel), '[]'::jsonb)
  INTO v_channels
  FROM (VALUES ('whatsapp'), ('voice')) AS ch(channel)
  LEFT JOIN authz.facility_channel_configs cfg
    ON cfg.facility_id = p_facility_id AND cfg.channel = ch.channel;

  SELECT count(*) INTO v_open_handoffs
  FROM authz.comms_handoff_queue
  WHERE facility_id = p_facility_id AND status IN ('open', 'claimed', 'escalated');

  SELECT count(*) INTO v_overdue_tasks
  FROM authz.operational_follow_up_tasks
  WHERE facility_id = p_facility_id AND status = 'open' AND due_at < now();

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES ((SELECT auth.uid()), authz.current_role_at(p_facility_id), 'facilities', p_facility_id,
          'READ', jsonb_build_object('op', 'comms_readiness', 'facility_id', p_facility_id));

  RETURN jsonb_build_object(
    'ok', true,
    'channels', v_channels,
    'open_handoffs', v_open_handoffs,
    'overdue_tasks', v_overdue_tasks
  );
END;
$$;

CREATE FUNCTION public.api_list_comms_handoff_queue(p_facility_id uuid, p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_limit integer := LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100);
  v_handoffs jsonb;
  v_tasks jsonb;
BEGIN
  IF authz.can_manage_comms_handoff(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_inbox', 600, 3600);

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', h.id,
    'channel', h.channel,
    'reason_code', h.reason_code,
    'caller_ref_hash', h.caller_ref_hash,
    'status', h.status,
    'version', h.version,
    'claimed_by', h.claimed_by,
    'claimed_at', h.claimed_at,
    'resolved_at', h.resolved_at,
    'resolution_note', CASE WHEN h.resolution_note_cipher IS NOT NULL
      THEN authz.decrypt_phi_bound(h.resolution_note_cipher, 'comms_handoff:' || h.id::text) END,
    'created_at', h.created_at
  ) ORDER BY (h.status IN ('resolved')) ASC, h.created_at DESC), '[]'::jsonb)
  INTO v_handoffs
  FROM (
    SELECT * FROM authz.comms_handoff_queue
    WHERE facility_id = p_facility_id
    ORDER BY (status = 'resolved') ASC, created_at DESC
    LIMIT v_limit
  ) h;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', t.id,
    'source_type', t.source_type,
    'source_id', t.source_id,
    'title', t.title,
    'assigned_to', t.assigned_to,
    'due_at', t.due_at,
    'overdue', t.status = 'open' AND t.due_at < now(),
    'status', t.status,
    'closed_at', t.closed_at,
    'closure_note', CASE WHEN t.closure_note_cipher IS NOT NULL
      THEN authz.decrypt_phi_bound(t.closure_note_cipher, 'ops_followup:' || t.id::text) END,
    'created_at', t.created_at
  ) ORDER BY (t.status <> 'open') ASC, t.due_at ASC), '[]'::jsonb)
  INTO v_tasks
  FROM (
    SELECT * FROM authz.operational_follow_up_tasks
    WHERE facility_id = p_facility_id
    ORDER BY (status <> 'open') ASC, due_at ASC
    LIMIT v_limit
  ) t;

  RETURN jsonb_build_object('ok', true, 'handoffs', v_handoffs, 'tasks', v_tasks);
END;
$$;

CREATE FUNCTION public.api_resolve_comms_handoff(
  p_facility_id uuid,
  p_handoff_id uuid,
  p_action text,
  p_note text,
  p_expected_version integer
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_row authz.comms_handoff_queue;
  v_note text := btrim(COALESCE(p_note, ''));
BEGIN
  IF authz.can_manage_comms_handoff(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_action IS NULL OR p_action NOT IN ('claim', 'resolve', 'escalate')
     OR p_expected_version IS NULL OR p_expected_version < 1 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  IF p_action IN ('resolve', 'escalate') AND char_length(v_note) NOT BETWEEN 5 AND 2000 THEN
    RAISE EXCEPTION 'note_required' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_state_change', 300, 3600);

  SELECT * INTO v_row FROM authz.comms_handoff_queue
  WHERE id = p_handoff_id AND facility_id = p_facility_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_row.version <> p_expected_version THEN
    RAISE EXCEPTION 'conflict' USING ERRCODE = 'P0001';
  END IF;
  IF v_row.status = 'resolved' THEN
    RAISE EXCEPTION 'handoff_already_resolved' USING ERRCODE = 'P0001';
  END IF;

  IF p_action = 'claim' THEN
    UPDATE authz.comms_handoff_queue
    SET status = 'claimed', claimed_by = v_uid, claimed_at = clock_timestamp(),
        version = version + 1, updated_at = clock_timestamp()
    WHERE id = v_row.id RETURNING * INTO v_row;
  ELSIF p_action = 'escalate' THEN
    UPDATE authz.comms_handoff_queue
    SET status = 'escalated',
        resolution_note_cipher = authz.encrypt_phi_bound(v_note, 'comms_handoff:' || v_row.id::text),
        version = version + 1, updated_at = clock_timestamp()
    WHERE id = v_row.id RETURNING * INTO v_row;
  ELSE
    UPDATE authz.comms_handoff_queue
    SET status = 'resolved', resolved_by = v_uid, resolved_at = clock_timestamp(),
        resolution_note_cipher = authz.encrypt_phi_bound(v_note, 'comms_handoff:' || v_row.id::text),
        version = version + 1, updated_at = clock_timestamp()
    WHERE id = v_row.id RETURNING * INTO v_row;
  END IF;

  RETURN jsonb_build_object('ok', true, 'id', v_row.id, 'status', v_row.status, 'version', v_row.version);
END;
$$;

CREATE FUNCTION public.api_create_operational_follow_up(
  p_facility_id uuid,
  p_source_type text,
  p_source_id uuid,
  p_title text,
  p_due_at timestamptz,
  p_request_id uuid
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_title text := btrim(COALESCE(p_title, ''));
  v_existing authz.operational_follow_up_tasks;
  v_id uuid;
BEGIN
  IF authz.can_manage_comms_handoff(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_request_id IS NULL OR p_due_at IS NULL OR NOT isfinite(p_due_at)
     OR p_source_type NOT IN ('consultation_note', 'dental_recall', 'lab_followup', 'referral', 'downtime_reconcile')
     OR char_length(v_title) NOT BETWEEN 3 AND 160 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_state_change', 300, 3600);
  PERFORM pg_advisory_xact_lock(hashtextextended(p_facility_id::text || '|' || v_uid::text || '|' || p_request_id::text, 256));

  SELECT * INTO v_existing FROM authz.operational_follow_up_tasks
  WHERE facility_id = p_facility_id AND created_by = v_uid AND request_id = p_request_id;
  IF FOUND THEN
    IF v_existing.source_type IS DISTINCT FROM p_source_type
       OR v_existing.source_id IS DISTINCT FROM p_source_id
       OR v_existing.title IS DISTINCT FROM v_title THEN
      RAISE EXCEPTION 'idempotency_conflict' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('ok', true, 'id', v_existing.id, 'reused', true);
  END IF;

  INSERT INTO authz.operational_follow_up_tasks (
    facility_id, source_type, source_id, title, assigned_to, created_by, due_at, request_id
  ) VALUES (
    p_facility_id, p_source_type, p_source_id, v_title, v_uid, v_uid, p_due_at, p_request_id
  ) RETURNING id INTO v_id;

  RETURN jsonb_build_object('ok', true, 'id', v_id, 'reused', false);
END;
$$;

CREATE FUNCTION public.api_complete_operational_follow_up(
  p_facility_id uuid,
  p_task_id uuid,
  p_status text,
  p_closure_note text
)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_task authz.operational_follow_up_tasks;
  v_note text := btrim(COALESCE(p_closure_note, ''));
BEGIN
  IF authz.can_manage_comms_handoff(p_facility_id) IS NOT TRUE THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF p_status NOT IN ('completed', 'escalated', 'cancelled')
     OR char_length(v_note) NOT BETWEEN 5 AND 2000 THEN
    RAISE EXCEPTION 'invalid_argument' USING ERRCODE = 'P0001';
  END IF;
  PERFORM authz.rate_limit('staff_state_change', 300, 3600);

  SELECT * INTO v_task FROM authz.operational_follow_up_tasks
  WHERE id = p_task_id AND facility_id = p_facility_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized' USING ERRCODE = 'P0001';
  END IF;
  IF v_task.status <> 'open' THEN
    RETURN jsonb_build_object('ok', true, 'id', v_task.id, 'status', v_task.status, 'changed', false);
  END IF;

  UPDATE authz.operational_follow_up_tasks
  SET status = p_status,
      closure_note_cipher = authz.encrypt_phi_bound(v_note, 'ops_followup:' || v_task.id::text),
      closed_by = v_uid,
      closed_at = clock_timestamp(),
      updated_at = clock_timestamp()
  WHERE id = v_task.id RETURNING * INTO v_task;

  RETURN jsonb_build_object('ok', true, 'id', v_task.id, 'status', v_task.status, 'changed', true);
END;
$$;

REVOKE ALL ON FUNCTION public.api_get_facility_comms_readiness(uuid),
  public.api_list_comms_handoff_queue(uuid, integer),
  public.api_resolve_comms_handoff(uuid, uuid, text, text, integer),
  public.api_create_operational_follow_up(uuid, text, uuid, text, timestamptz, uuid),
  public.api_complete_operational_follow_up(uuid, uuid, text, text)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.api_get_facility_comms_readiness(uuid),
  public.api_list_comms_handoff_queue(uuid, integer),
  public.api_resolve_comms_handoff(uuid, uuid, text, text, integer),
  public.api_create_operational_follow_up(uuid, text, uuid, text, timestamptz, uuid),
  public.api_complete_operational_follow_up(uuid, uuid, text, text)
TO authenticated;
