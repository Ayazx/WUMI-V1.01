-- Manual configuration by an authorized deployment operator. Disabled by default.
CREATE TABLE authz.dental_whatsapp_connections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL UNIQUE REFERENCES public.facilities(id),
  account_id text NOT NULL CHECK (account_id ~ '^[0-9]{1,32}$'),
  number_id text NOT NULL UNIQUE CHECK (number_id ~ '^[0-9]{1,32}$'),
  enabled boolean NOT NULL DEFAULT false
);

CREATE TABLE authz.dental_whatsapp_preferences (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  patient_id uuid NOT NULL REFERENCES public.patients(id) ON DELETE CASCADE,
  contact_fingerprint text,
  opted_in boolean NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (organization_id, patient_id),
  CHECK (NOT opted_in OR contact_fingerprint IS NOT NULL)
);

CREATE TABLE authz.dental_whatsapp_dispatches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  connection_id uuid NOT NULL REFERENCES authz.dental_whatsapp_connections(id),
  appointment_id uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  start_time timestamptz NOT NULL,
  contact_fingerprint text NOT NULL,
  provider_message_id text UNIQUE CHECK (char_length(provider_message_id) BETWEEN 1 AND 256),
  state text NOT NULL DEFAULT 'claimed' CHECK (state IN (
    'claimed', 'accepted', 'sent', 'delivered', 'read', 'failed', 'unknown'
  )),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (appointment_id, start_time)
);

CREATE TABLE authz.dental_whatsapp_events (
  connection_id uuid NOT NULL REFERENCES authz.dental_whatsapp_connections(id),
  provider_event_id text NOT NULL CHECK (char_length(provider_event_id) BETWEEN 1 AND 256),
  received_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (connection_id, provider_event_id)
);

CREATE TABLE authz.dental_followup_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organization_id uuid NOT NULL REFERENCES public.facilities(id),
  appointment_id uuid NOT NULL REFERENCES public.appointments(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('callback', 'noshow', 'delivery_review')),
  owner_id uuid REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  closed_at timestamptz,
  disposition text CHECK (disposition IN ('patient_reached', 'unable_to_reach', 'resolved_in_portal')),
  UNIQUE (appointment_id, kind)
);

ALTER TABLE authz.dental_whatsapp_connections ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.dental_whatsapp_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.dental_whatsapp_dispatches ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.dental_whatsapp_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.dental_followup_items ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.dental_whatsapp_connections, authz.dental_whatsapp_preferences,
  authz.dental_whatsapp_dispatches, authz.dental_whatsapp_events, authz.dental_followup_items FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER dental_whatsapp_connection_audit AFTER INSERT OR UPDATE OR DELETE
  ON authz.dental_whatsapp_connections FOR EACH ROW EXECUTE FUNCTION authz.audit_row();
CREATE TRIGGER dental_followup_item_audit AFTER INSERT OR UPDATE OR DELETE
  ON authz.dental_followup_items FOR EACH ROW EXECUTE FUNCTION authz.audit_row();

CREATE FUNCTION authz.dental_whatsapp_contact(p_patient_id uuid)
RETURNS TABLE (number text, fingerprint text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT ltrim(u.phone, '+'),
    encode(extensions.digest(p.id::text || ':' || ltrim(u.phone, '+') || ':' ||
      extract(epoch FROM u.phone_confirmed_at)::text, 'sha256'), 'hex')
  FROM public.patients p
  JOIN auth.users u ON p.user_id = u.id
  WHERE p.id = p_patient_id AND authz.is_active(u.id)
    AND u.phone_confirmed_at IS NOT NULL AND ltrim(u.phone, '+') ~ '^[1-9][0-9]{7,14}$'
$$;

CREATE FUNCTION public.api_my_dental_whatsapp_preferences()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT authz.is_active(auth.uid()) THEN RETURN '[]'::jsonb; END IF;
  PERFORM authz.rate_limit('patient_self_read', 300, 3600);
  RETURN (SELECT coalesce(jsonb_agg(to_jsonb(row)), '[]'::jsonb)
  FROM (
    SELECT DISTINCT a.organization_id, a.patient_id, f.name,
      contact.fingerprint IS NOT NULL AS phone_verified,
      coalesce(pref.opted_in AND pref.contact_fingerprint = contact.fingerprint, false) AS opted_in,
      c.enabled AND authz.dental_enabled(f.id) AS available
    FROM public.appointments a
    JOIN public.dental_reservations r ON r.id = a.id
    JOIN public.facilities f ON f.id = a.organization_id
    JOIN authz.dental_whatsapp_connections c ON c.organization_id = f.id
    LEFT JOIN LATERAL authz.dental_whatsapp_contact(a.patient_id) contact ON true
    LEFT JOIN authz.dental_whatsapp_preferences pref ON pref.organization_id = f.id AND pref.patient_id = a.patient_id
    WHERE authz.is_active(auth.uid()) AND authz.is_patient_self(a.patient_id)
      AND (pref.id IS NOT NULL OR c.enabled AND authz.dental_enabled(f.id))
  ) row);
END
$$;

CREATE FUNCTION public.api_set_my_dental_whatsapp_preference(
  p_organization_id uuid, p_patient_id uuid, p_opt_in boolean
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_fingerprint text;
BEGIN
  IF p_opt_in IS NULL OR NOT authz.is_active(auth.uid()) OR NOT authz.is_patient_self(p_patient_id)
      OR NOT EXISTS (
        SELECT 1 FROM public.appointments a JOIN public.dental_reservations r ON r.id = a.id
        WHERE a.organization_id = p_organization_id AND a.patient_id = p_patient_id
      ) THEN
    RETURN false;
  END IF;
  IF p_opt_in THEN
    IF NOT authz.dental_enabled(p_organization_id) OR NOT EXISTS (
      SELECT 1 FROM authz.dental_whatsapp_connections c WHERE c.organization_id = p_organization_id AND c.enabled
    ) THEN
      RETURN false;
    END IF;
    SELECT fingerprint INTO v_fingerprint FROM authz.dental_whatsapp_contact(p_patient_id);
    IF v_fingerprint IS NULL THEN RETURN false; END IF;
  END IF;
  PERFORM authz.rate_limit('dental_whatsapp_preference', 15, 3600);
  INSERT INTO authz.dental_whatsapp_preferences (organization_id, patient_id, contact_fingerprint, opted_in)
  VALUES (p_organization_id, p_patient_id, v_fingerprint, p_opt_in)
  ON CONFLICT (organization_id, patient_id) DO UPDATE
    SET contact_fingerprint = EXCLUDED.contact_fingerprint, opted_in = EXCLUDED.opted_in, updated_at = now()
  RETURNING id INTO v_id;

  INSERT INTO authz.audit_log (actor_uid, actor_role, table_name, row_pk, action, new_data)
  VALUES (auth.uid(), authz.current_role_at(NULL), 'dental_whatsapp_preferences', v_id, 'UPDATE',
    jsonb_build_object('organization_id', p_organization_id, 'patient_id', p_patient_id, 'opted_in', p_opt_in));
  RETURN true;
END
$$;

-- Claim one intent per current appointment start. A claimed or ambiguous attempt
-- is reconciled by receipt or staff review and is never automatically replayed.
CREATE FUNCTION public.worker_claim_dental_whatsapp(p_account_id text, p_number_id text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  WITH eligible AS (
    SELECT a.id, a.start_time, c.id AS connection_id, contact.number, contact.fingerprint
    FROM public.appointments a
    JOIN public.dental_reservations r ON r.id = a.id AND r.active
    JOIN public.facilities f ON f.id = a.organization_id
    JOIN authz.dental_whatsapp_connections c ON c.organization_id = f.id AND c.enabled
    JOIN authz.dental_whatsapp_preferences p ON p.organization_id = f.id AND p.patient_id = a.patient_id AND p.opted_in
    CROSS JOIN LATERAL authz.dental_whatsapp_contact(a.patient_id) contact
    WHERE c.account_id = p_account_id AND c.number_id = p_number_id AND authz.dental_enabled(f.id)
      AND p.contact_fingerprint = contact.fingerprint AND a.status = 'booked'
      AND a.start_time > now() + interval '1 hour' AND a.start_time <= now() + interval '24 hours'
      AND (now() AT TIME ZONE f.timezone)::time >= time '09:00'
      AND (now() AT TIME ZONE f.timezone)::time < time '20:00'
      AND NOT EXISTS (
        SELECT 1 FROM authz.dental_whatsapp_dispatches d
        WHERE d.appointment_id = a.id AND d.start_time = a.start_time
      )
    ORDER BY a.start_time, a.id
    LIMIT 1
    FOR UPDATE OF a, c, p SKIP LOCKED
  ), claimed AS (
    INSERT INTO authz.dental_whatsapp_dispatches (connection_id, appointment_id, start_time, contact_fingerprint)
    SELECT connection_id, id, start_time, fingerprint FROM eligible
    ON CONFLICT (appointment_id, start_time) DO NOTHING RETURNING id, appointment_id
  )
  SELECT jsonb_build_object('intent_id', claimed.id, 'recipient', eligible.number)
  FROM claimed JOIN eligible ON claimed.appointment_id = eligible.id
$$;

CREATE FUNCTION public.worker_record_dental_whatsapp(
  p_account_id text, p_number_id text, p_intent_id uuid, p_provider_id text, p_state text
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_result uuid;
BEGIN
  IF p_state IS NULL OR p_state NOT IN ('accepted', 'sent', 'delivered', 'read', 'failed', 'unknown')
    OR (p_state NOT IN ('failed','unknown') AND p_provider_id IS NULL)
    OR char_length(p_provider_id) NOT BETWEEN 1 AND 256 THEN
    RETURN false;
  END IF;
  UPDATE authz.dental_whatsapp_dispatches d
    SET provider_message_id = coalesce(d.provider_message_id, p_provider_id),
      state = CASE
        WHEN d.state = 'read' OR d.state = 'delivered' AND p_state <> 'read' THEN d.state
        WHEN p_state = 'unknown' AND d.state <> 'claimed' THEN d.state
        WHEN p_state = 'accepted' AND d.state IN ('sent','failed') THEN d.state
        WHEN p_state = 'sent' AND d.state = 'failed' THEN d.state
        ELSE p_state
      END,
      updated_at = now()
  FROM authz.dental_whatsapp_connections c
  WHERE c.id = d.connection_id AND c.account_id = p_account_id AND c.number_id = p_number_id
    AND ((p_intent_id IS NOT NULL AND d.id = p_intent_id) OR
        (p_intent_id IS NULL AND d.provider_message_id = p_provider_id))
    AND (p_provider_id IS NULL OR d.provider_message_id IS NULL OR d.provider_message_id = p_provider_id)
  RETURNING d.id INTO v_result;
  RETURN v_result IS NOT NULL;
END
$$;

CREATE FUNCTION public.worker_dental_whatsapp_reply(
  p_account_id text, p_number_id text, p_event_id text, p_provider_id text, p_sender text, p_intent text
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  v_organization uuid;
  v_connection uuid;
BEGIN
  SELECT c.organization_id, c.id INTO v_organization, v_connection FROM authz.dental_whatsapp_connections c
    WHERE c.account_id = p_account_id AND c.number_id = p_number_id
      AND (c.enabled OR p_intent = 'stop');
  IF v_organization IS NULL OR p_sender IS NULL OR p_sender !~ '^[1-9][0-9]{7,14}$'
    OR p_event_id IS NULL OR char_length(p_event_id) NOT BETWEEN 1 AND 256
    OR p_intent IS NULL OR p_intent NOT IN ('stop','callback') THEN RETURN false; END IF;

  IF p_intent = 'callback' AND NOT EXISTS (
    SELECT 1 FROM authz.dental_whatsapp_dispatches d
    WHERE d.connection_id = v_connection AND d.provider_message_id = p_provider_id
  ) THEN
    -- An already-accepted reply can arrive while its outbound request is still
    -- settling. Retry briefly in that case and ignore unknown legacy contexts.
    IF EXISTS (
      SELECT 1 FROM authz.dental_whatsapp_dispatches d
      WHERE d.connection_id = v_connection AND d.state IN ('claimed','unknown')
        AND d.updated_at > now() - interval '10 minutes'
    ) THEN
      RAISE EXCEPTION 'reminder_correlation_pending' USING ERRCODE = 'P0001';
    END IF;
    RETURN false;
  END IF;

  INSERT INTO authz.dental_whatsapp_events (connection_id, provider_event_id)
  VALUES (v_connection, p_event_id) ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN false; END IF;

  IF p_intent = 'stop' THEN
    WITH candidates AS (
      SELECT p.id
      FROM authz.dental_whatsapp_preferences p
      CROSS JOIN LATERAL authz.dental_whatsapp_contact(p.patient_id) contact
      WHERE p.organization_id = v_organization AND p.opted_in AND contact.number = p_sender
        AND p.contact_fingerprint = contact.fingerprint
    ), opted_out AS (
      UPDATE authz.dental_whatsapp_preferences p
      SET opted_in = false, contact_fingerprint = NULL, updated_at = now()
      FROM candidates c WHERE p.id = c.id
      RETURNING p.id, p.patient_id
    )
    INSERT INTO authz.audit_log (table_name, row_pk, action, new_data)
    SELECT 'dental_whatsapp_preferences', id, 'UPDATE',
      jsonb_build_object('organization_id', v_organization, 'patient_id', patient_id, 'opted_in', false, 'source', 'whatsapp_stop')
    FROM opted_out;
    RETURN true;
  END IF;

  IF p_intent IS DISTINCT FROM 'callback' OR p_provider_id IS NULL THEN RETURN false; END IF;
  INSERT INTO authz.dental_followup_items (organization_id, appointment_id, kind)
  SELECT a.organization_id, a.id, 'callback'
  FROM authz.dental_whatsapp_dispatches d
  JOIN authz.dental_whatsapp_connections c ON c.id = d.connection_id
  JOIN public.appointments a ON a.id = d.appointment_id
  CROSS JOIN LATERAL authz.dental_whatsapp_contact(a.patient_id) contact
  JOIN authz.dental_whatsapp_preferences p ON p.organization_id = a.organization_id AND p.patient_id = a.patient_id
  WHERE a.organization_id = v_organization AND c.account_id = p_account_id AND c.number_id = p_number_id
    AND a.status = 'booked' AND a.start_time = d.start_time AND a.start_time > now()
    AND d.provider_message_id = p_provider_id AND contact.number = p_sender AND p.opted_in
    AND d.contact_fingerprint = contact.fingerprint AND p.contact_fingerprint = contact.fingerprint
  ON CONFLICT (appointment_id, kind) DO NOTHING;
  RETURN FOUND;
END
$$;

CREATE FUNCTION public.api_list_dental_whatsapp_followups(p_organization_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id) OR NOT authz.dental_enabled(p_organization_id) THEN
    RETURN NULL;
  END IF;
  PERFORM authz.rate_limit('dental_whatsapp_followup_read', 300, 3600);
  RETURN (SELECT coalesce(jsonb_agg(to_jsonb(row) || jsonb_build_object(
    'start_time', a.start_time, 'patient_name', nullif(concat_ws(' ', p.given_name, p.family_name), '')
  ) ORDER BY row.created_at DESC, row.appointment_id), '[]'::jsonb)
  FROM (
    SELECT a.id AS appointment_id, 'noshow'::text AS kind, a.updated_at AS created_at
    FROM public.appointments a JOIN public.dental_reservations d ON d.id = a.id
    WHERE a.organization_id = p_organization_id AND a.status = 'noshow'
      AND a.updated_at > now() - interval '30 days'
      AND NOT EXISTS (
        SELECT 1 FROM authz.dental_followup_items f WHERE f.appointment_id = a.id AND f.kind = 'noshow' AND f.closed_at IS NOT NULL
      )
    UNION
    SELECT f.appointment_id, f.kind, f.created_at
    FROM authz.dental_followup_items f WHERE f.organization_id = p_organization_id AND f.kind = 'callback' AND f.closed_at IS NULL
    UNION
    SELECT d.appointment_id, 'delivery_review'::text, d.updated_at
    FROM authz.dental_whatsapp_dispatches d
    JOIN authz.dental_whatsapp_connections c ON c.id = d.connection_id
    WHERE c.organization_id = p_organization_id
      AND (d.state IN ('failed','unknown') OR d.state = 'claimed' AND d.updated_at < now() - interval '10 minutes')
      AND NOT EXISTS (
        SELECT 1 FROM authz.dental_followup_items f
        WHERE f.appointment_id = d.appointment_id AND f.kind = 'delivery_review' AND f.closed_at IS NOT NULL
      )
    ORDER BY created_at DESC LIMIT 100
  ) row JOIN public.appointments a ON a.id = row.appointment_id
    JOIN public.patients p ON p.id = a.patient_id);
END
$$;

CREATE FUNCTION public.api_complete_dental_followup(
  p_organization_id uuid, p_appointment_id uuid, p_kind text, p_disposition text
)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  IF NOT authz.can_schedule_dental(p_organization_id) OR NOT authz.dental_enabled(p_organization_id)
    OR p_kind IS NULL OR p_kind NOT IN ('callback','noshow','delivery_review')
    OR p_disposition IS NULL OR p_disposition NOT IN ('patient_reached','unable_to_reach','resolved_in_portal')
    OR NOT EXISTS (
      SELECT 1 FROM public.appointments a JOIN public.dental_reservations r ON r.id = a.id
      WHERE a.id = p_appointment_id AND a.organization_id = p_organization_id
        AND (p_kind <> 'noshow' OR a.status = 'noshow')
    )
    OR (p_kind = 'callback' AND NOT EXISTS (
      SELECT 1 FROM authz.dental_followup_items WHERE appointment_id = p_appointment_id AND kind = 'callback'
    ))
    OR (p_kind = 'delivery_review' AND NOT EXISTS (
      SELECT 1 FROM authz.dental_whatsapp_dispatches d WHERE d.appointment_id = p_appointment_id
      AND (d.state IN ('failed','unknown') OR d.state = 'claimed' AND d.updated_at < now() - interval '10 minutes')
    )) THEN
    RETURN false;
  END IF;
  PERFORM authz.rate_limit('dental_followup_completion', 120, 3600);
  INSERT INTO authz.dental_followup_items (organization_id, appointment_id, kind, owner_id, closed_at, disposition)
  VALUES (p_organization_id, p_appointment_id, p_kind, auth.uid(), now(), p_disposition)
  ON CONFLICT (appointment_id, kind) DO UPDATE
    SET owner_id = EXCLUDED.owner_id, closed_at = EXCLUDED.closed_at, disposition = EXCLUDED.disposition
    WHERE dental_followup_items.closed_at IS NULL;
  RETURN FOUND;
END
$$;

REVOKE ALL ON FUNCTION authz.dental_whatsapp_contact(uuid),
  public.api_my_dental_whatsapp_preferences(), public.api_set_my_dental_whatsapp_preference(uuid, uuid, boolean),
  public.api_list_dental_whatsapp_followups(uuid), public.api_complete_dental_followup(uuid, uuid, text, text),
  public.worker_claim_dental_whatsapp(text, text),
  public.worker_record_dental_whatsapp(text, text, uuid, text, text),
  public.worker_dental_whatsapp_reply(text, text, text, text, text, text)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.api_my_dental_whatsapp_preferences(),
  public.api_set_my_dental_whatsapp_preference(uuid, uuid, boolean), public.api_list_dental_whatsapp_followups(uuid),
  public.api_complete_dental_followup(uuid, uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.worker_claim_dental_whatsapp(text, text),
  public.worker_record_dental_whatsapp(text, text, uuid, text, text),
  public.worker_dental_whatsapp_reply(text, text, text, text, text, text) TO service_role;
