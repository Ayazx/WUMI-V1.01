-- Transport events are provider assertions, never patient identity attestations.
-- 0256's generic audit trigger assumes an id column; channel configs have a
-- composite key. Preserve auditing using the actual facility key and safe fields.
CREATE FUNCTION authz.voice_audit_channel_configuration()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE item authz.facility_channel_configs;
BEGIN
  IF TG_OP='DELETE' THEN item := OLD; ELSE item := NEW; END IF;
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES (auth.uid(),authz.current_role_at(item.facility_id),'facility_channel_configs',
    item.facility_id,TG_OP,jsonb_build_object('channel',item.channel,'enabled',item.enabled));
  RETURN item;
END;
$$;
REVOKE ALL ON FUNCTION authz.voice_audit_channel_configuration() FROM PUBLIC,anon,authenticated,service_role;
DROP TRIGGER facility_channel_configs_audit ON authz.facility_channel_configs;
CREATE TRIGGER facility_channel_configs_audit AFTER INSERT OR UPDATE OR DELETE ON authz.facility_channel_configs
  FOR EACH ROW EXECUTE FUNCTION authz.voice_audit_channel_configuration();

CREATE TABLE authz.voice_call_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  facility_id uuid NOT NULL REFERENCES public.facilities(id),
  provider text NOT NULL CHECK (provider IN ('meta_calling','twilio','livekit')),
  provider_call_id text NOT NULL CHECK (length(provider_call_id) BETWEEN 1 AND 256 AND provider_call_id ~ '^[a-zA-Z0-9_./=+-]+$'),
  caller_ref_hash text NOT NULL CHECK (caller_ref_hash ~ '^[0-9a-f]{64}$'),
  callback_cipher bytea,
  direction text NOT NULL CHECK (direction IN ('inbound','outbound')),
  status text NOT NULL CHECK (status IN ('ringing','active','disambiguating','transferred','completed','missed','blackout_queued')),
  audio_quality_score numeric CHECK (audio_quality_score BETWEEN 0 AND 1),
  transcript_summary_cipher bytea,
  handoff_id uuid REFERENCES authz.comms_handoff_queue(id),
  started_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  ended_at timestamptz,
  request_id uuid NOT NULL,
  UNIQUE (facility_id,provider,provider_call_id),
  UNIQUE (facility_id,id),
  CHECK (status NOT IN ('completed','missed') OR ended_at IS NOT NULL),
  CHECK (ended_at IS NULL OR status IN ('completed','missed','blackout_queued'))
);
CREATE INDEX voice_call_sessions_recent ON authz.voice_call_sessions(facility_id,started_at DESC,id);

CREATE TABLE authz.voice_event_receipts (
  facility_id uuid NOT NULL,
  provider text NOT NULL,
  request_id uuid NOT NULL,
  input_digest text NOT NULL,
  session_id uuid NOT NULL,
  result jsonb NOT NULL,
  PRIMARY KEY (facility_id,provider,request_id),
  FOREIGN KEY (facility_id,session_id) REFERENCES authz.voice_call_sessions(facility_id,id)
);
CREATE TABLE authz.voice_ingress_budget (
  facility_id uuid NOT NULL,
  minute_start timestamptz NOT NULL,
  attempts integer NOT NULL,
  PRIMARY KEY (facility_id,minute_start)
);

ALTER TABLE authz.voice_call_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.voice_event_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE authz.voice_ingress_budget ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON authz.voice_call_sessions,authz.voice_event_receipts,authz.voice_ingress_budget FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION authz.voice_service()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT COALESCE(NULLIF(current_setting('request.jwt.claims',true),'')::jsonb->>'role',
    current_setting('request.jwt.claim.role',true),'') = 'service_role'
$$;

-- Service-role JWTs have no auth.uid(). Keep their rate budget facility-scoped.
CREATE FUNCTION authz.voice_service_budget(facility uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_minute timestamptz := date_trunc('minute',clock_timestamp());
  used integer;
BEGIN
  -- Retain only the current and recent per-facility counters.
  INSERT INTO authz.voice_ingress_budget AS b VALUES (facility,v_minute,1)
    ON CONFLICT (facility_id,minute_start) DO UPDATE SET attempts=b.attempts+1
    RETURNING attempts INTO used;
  IF used > 240 THEN RAISE EXCEPTION 'rate_limited'; END IF;
  DELETE FROM authz.voice_ingress_budget b
    WHERE b.facility_id=facility AND b.minute_start<date_trunc('minute',now())-interval '1 minute';
END;
$$;

-- An empty object means no blackout. Malformed configured policies close
-- automation. Days are ISO weekdays and overnight windows belong to their start day.
CREATE FUNCTION authz.voice_blackout(policy jsonb, at_time timestamptz)
RETURNS boolean LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE
  local_time timestamp;
  day_now int;
  previous_day int;
  start_time time;
  finish_time time;
  rule jsonb;
  weekday jsonb;
  blocked boolean := false;
BEGIN
  IF policy='{}'::jsonb THEN RETURN false; END IF;
  IF jsonb_typeof(policy) IS DISTINCT FROM 'object'
    OR jsonb_typeof(policy->'windows') IS DISTINCT FROM 'array'
    OR NOT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name=policy->>'timezone') THEN RETURN true; END IF;
  IF jsonb_array_length(policy->'windows') NOT BETWEEN 1 AND 32 THEN RETURN true; END IF;
  local_time := at_time AT TIME ZONE (policy->>'timezone');
  day_now := extract(isodow FROM local_time);
  previous_day := (day_now+5)%7+1;
  FOR rule IN SELECT value FROM jsonb_array_elements(policy->'windows') LOOP
    IF jsonb_typeof(rule->'days') IS DISTINCT FROM 'array'
      OR COALESCE(rule->>'start','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
      OR COALESCE(rule->>'end','') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' THEN RETURN true; END IF;
    IF jsonb_array_length(rule->'days') NOT BETWEEN 1 AND 7 THEN RETURN true; END IF;
    FOR weekday IN SELECT value FROM jsonb_array_elements(rule->'days') LOOP
      IF jsonb_typeof(weekday)<>'number' OR weekday::text !~ '^[1-7]$' THEN RETURN true; END IF;
    END LOOP;
    start_time := (rule->>'start')::time;
    finish_time := (rule->>'end')::time;
    IF start_time=finish_time THEN RETURN true; END IF;
    blocked := blocked OR CASE WHEN start_time<finish_time THEN
      rule->'days' @> to_jsonb(ARRAY[day_now]) AND local_time::time>=start_time AND local_time::time<finish_time
    ELSE (rule->'days' @> to_jsonb(ARRAY[day_now]) AND local_time::time>=start_time)
      OR (rule->'days' @> to_jsonb(ARRAY[previous_day]) AND local_time::time<finish_time) END;
  END LOOP;
  RETURN blocked;
END;
$$;

CREATE FUNCTION authz.voice_audit(facility uuid,target uuid, action_name text, event text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  INSERT INTO authz.audit_log(actor_uid,actor_role,table_name,row_pk,action,new_data)
  VALUES (auth.uid(),CASE WHEN authz.voice_service() THEN 'voice_runtime' ELSE authz.current_role_at(facility) END,
    'voice_call_sessions',target,action_name,jsonb_build_object('facility_id',facility,'event',event))
$$;

CREATE FUNCTION authz.voice_queue(session authz.voice_call_sessions, reason text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE queue_id uuid;
BEGIN
  IF session.handoff_id IS NOT NULL THEN RETURN session.handoff_id; END IF;
  INSERT INTO authz.comms_handoff_queue(facility_id,channel,reason_code,caller_ref_hash,request_id)
  VALUES (session.facility_id,'voice',reason,session.caller_ref_hash,session.id)
  ON CONFLICT (facility_id,request_id) DO NOTHING RETURNING id INTO queue_id;
  IF queue_id IS NULL THEN
    SELECT id INTO STRICT queue_id FROM authz.comms_handoff_queue
      WHERE facility_id=session.facility_id AND request_id=session.id
        AND channel='voice' AND caller_ref_hash=session.caller_ref_hash;
  END IF;
  UPDATE authz.voice_call_sessions SET handoff_id=queue_id WHERE id=session.id;
  RETURN queue_id;
END;
$$;

CREATE FUNCTION public.api_record_voice_call_event(
  p_facility_id uuid,p_provider text,p_call_id text,p_caller_hash text,p_direction text,
  p_event text,p_score numeric,p_intent text,p_callback text,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  channel authz.facility_channel_configs;
  session authz.voice_call_sessions;
  receipt authz.voice_event_receipts;
  fingerprint text;
  reason text;
  new_status text;
  new_id uuid;
  answer jsonb;
BEGIN
  IF NOT authz.voice_service() THEN RAISE EXCEPTION 'not_authorized'; END IF;
  IF p_facility_id IS NULL OR p_request_id IS NULL
    OR NOT COALESCE(p_provider IN ('meta_calling','twilio','livekit'),false)
    OR NOT COALESCE(length(p_call_id) BETWEEN 1 AND 256 AND p_call_id ~ '^[a-zA-Z0-9_./=+-]+$',false)
    OR NOT COALESCE(p_caller_hash ~ '^[0-9a-f]{64}$',false)
    OR NOT COALESCE(p_direction IN ('inbound','outbound'),false)
    OR NOT COALESCE(p_event IN ('ringing','connected','media','ended','missed','identity_ambiguous','operator_requested','transfer_confirmed'),false)
    OR (p_score IS NOT NULL AND p_score NOT BETWEEN 0 AND 1)
    OR (p_intent IS NOT NULL AND (p_event<>'media' OR p_intent NOT IN ('book','reschedule','cancel')))
    OR (p_callback IS NOT NULL AND p_callback !~ '^\+[1-9][0-9]{7,14}$') THEN RAISE EXCEPTION 'invalid_argument'; END IF;

  PERFORM authz.voice_service_budget(p_facility_id);
  SELECT * INTO channel FROM authz.facility_channel_configs c WHERE c.facility_id=p_facility_id AND c.channel='voice' FOR SHARE;
  IF channel.enabled IS NOT TRUE OR channel.sender_verified IS NOT TRUE
    OR channel.consent_template_approved IS NOT TRUE OR channel.calling_api_entitled IS NOT TRUE
    OR NOT EXISTS (SELECT 1 FROM public.facilities WHERE id=p_facility_id AND status='active') THEN
    PERFORM authz.voice_audit(p_facility_id,p_facility_id,'INSERT','voice_channel_disabled');
    -- A normal denial result commits the audit rather than rolling it back.
    RETURN jsonb_build_object('ok',false,'code','voice_channel_disabled');
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(concat_ws(':','voice_receipt',p_facility_id,p_provider,p_request_id),258));
  fingerprint := encode(sha256(convert_to(jsonb_build_array(p_call_id,p_caller_hash,p_direction,p_event,
    p_score,p_intent,p_callback IS NOT NULL)::text,'UTF8')),'hex');
  SELECT * INTO receipt FROM authz.voice_event_receipts
    WHERE facility_id=p_facility_id AND provider=p_provider AND request_id=p_request_id;
  IF FOUND THEN
    IF receipt.input_digest<>fingerprint THEN RAISE EXCEPTION 'idempotency_conflict'; END IF;
    RETURN receipt.result || jsonb_build_object('replayed',true);
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(concat_ws(':','voice_call',p_facility_id,p_provider,p_call_id),258));
  SELECT * INTO session FROM authz.voice_call_sessions
    WHERE facility_id=p_facility_id AND provider=p_provider AND provider_call_id=p_call_id FOR UPDATE;
  IF FOUND AND (session.direction<>p_direction OR session.caller_ref_hash<>p_caller_hash)
    THEN RAISE EXCEPTION 'voice_call_identity_conflict'; END IF;
  IF NOT FOUND THEN
    IF p_event='transfer_confirmed' THEN RAISE EXCEPTION 'voice_transfer_unconfirmed'; END IF;
    new_id := gen_random_uuid();
    INSERT INTO authz.voice_call_sessions(id,facility_id,provider,provider_call_id,caller_ref_hash,
      callback_cipher,direction,status,request_id)
    VALUES (new_id,p_facility_id,p_provider,p_call_id,p_caller_hash,
      CASE WHEN p_callback IS NOT NULL THEN authz.encrypt_phi_bound(p_callback,'voice_callback:'||new_id) END,
      p_direction,'ringing',p_request_id) RETURNING * INTO session;
  END IF;

  new_status := session.status;
  IF session.ended_at IS NULL THEN
    IF p_event='transfer_confirmed' THEN
      IF session.status='blackout_queued' OR NOT EXISTS (SELECT 1 FROM authz.comms_handoff_queue q
        WHERE q.id=session.handoff_id AND q.facility_id=session.facility_id AND q.status='claimed' AND q.claimed_by IS NOT NULL)
        THEN RAISE EXCEPTION 'voice_transfer_unconfirmed'; END IF;
      new_status := 'transferred';
    ELSIF session.status NOT IN ('transferred','blackout_queued') AND session.handoff_id IS NULL
      AND authz.voice_blackout(channel.after_hours_blackout_policy,clock_timestamp()) THEN
      new_status := 'blackout_queued'; reason := 'after_hours_blackout';
    ELSIF p_event='missed' THEN
      IF session.status NOT IN ('blackout_queued','transferred') THEN new_status := 'missed'; reason := 'missed_call'; END IF;
    ELSIF p_event='ended' THEN
      IF session.status<>'blackout_queued' THEN
        new_status := CASE WHEN session.status='ringing' THEN 'missed' ELSE 'completed' END;
        IF session.handoff_id IS NULL AND session.status<>'transferred' THEN
          reason := CASE WHEN session.status='ringing' THEN 'missed_call' ELSE 'unverified_caller' END;
        END IF;
      END IF;
    ELSIF session.status NOT IN ('transferred','blackout_queued') THEN
      IF p_event='media' AND (p_score IS NULL OR p_score<0.55) THEN
        new_status := 'disambiguating'; reason := 'poor_audio';
      ELSIF p_event IN ('connected','media','identity_ambiguous','operator_requested') THEN
        new_status := 'disambiguating';
        IF p_event='identity_ambiguous' OR p_intent IS NOT NULL THEN reason := 'unverified_caller';
        ELSIF p_event='operator_requested' THEN reason := 'lost_handoff'; END IF;
      END IF;
    END IF;

    IF reason IS NOT NULL THEN session.handoff_id := authz.voice_queue(session,reason); END IF;
    UPDATE authz.voice_call_sessions SET status=new_status,
      ended_at=CASE WHEN new_status IN ('missed','completed')
        OR (new_status='blackout_queued' AND p_event IN ('missed','ended')) THEN clock_timestamp() END,
      audio_quality_score=CASE WHEN p_event='media' AND p_score IS NOT NULL THEN p_score ELSE audio_quality_score END,
      callback_cipher=COALESCE(callback_cipher,CASE WHEN p_callback IS NOT NULL
        THEN authz.encrypt_phi_bound(p_callback,'voice_callback:'||session.id) END),
      transcript_summary_cipher=COALESCE(transcript_summary_cipher,
        CASE WHEN p_intent IS NOT NULL AND p_score>=0.55 AND new_status='disambiguating'
          THEN authz.encrypt_phi_bound(p_intent,'voice_summary:'||session.id) END)
      WHERE id=session.id RETURNING * INTO session;
  END IF;

  PERFORM authz.voice_audit(p_facility_id,session.id,CASE WHEN new_id IS NULL THEN 'UPDATE' ELSE 'INSERT' END,p_event);
  answer := jsonb_build_object('ok',true,'id',session.id,'status',session.status,'handoff_id',session.handoff_id,
    'identity_verified',false);
  INSERT INTO authz.voice_event_receipts VALUES (p_facility_id,p_provider,p_request_id,fingerprint,session.id,answer);
  RETURN answer;
END;
$$;

-- Staff request a callback through the existing 0256 queue lifecycle.
CREATE FUNCTION public.api_escalate_voice_call_to_handoff(p_facility_id uuid,p_session_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  session authz.voice_call_sessions;
  linked uuid;
BEGIN
  IF authz.can_manage_comms_handoff(p_facility_id) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('voice_staff_handoff',120,3600);
  IF p_request_id IS NULL THEN RAISE EXCEPTION 'invalid_argument'; END IF;
  SELECT * INTO session FROM authz.voice_call_sessions WHERE id=p_session_id AND facility_id=p_facility_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  linked := authz.voice_queue(session,'lost_handoff');
  IF session.handoff_id IS NULL THEN PERFORM authz.voice_audit(p_facility_id,session.id,'UPDATE','staff_handoff'); END IF;
  RETURN jsonb_build_object('ok',true,'id',session.id,'handoff_id',linked);
END;
$$;

CREATE FUNCTION public.api_list_voice_call_sessions(p_facility_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  channel authz.facility_channel_configs;
BEGIN
  IF authz.can_manage_comms_handoff(p_facility_id) IS NOT TRUE THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('voice_staff_monitor',300,3600);
  SELECT * INTO channel FROM authz.facility_channel_configs c WHERE c.facility_id=p_facility_id AND c.channel='voice';
  PERFORM authz.voice_audit(p_facility_id,p_facility_id,'READ','voice_monitor');
  RETURN jsonb_build_object('enabled',COALESCE(channel.enabled,false),
    'blackout',authz.voice_blackout(COALESCE(channel.after_hours_blackout_policy,'{}'),clock_timestamp()),
    'policy',COALESCE(channel.after_hours_blackout_policy,'{}'),'sessions',(
    SELECT COALESCE(jsonb_agg(jsonb_build_object('id',s.id,'provider',s.provider,'direction',s.direction,
      'status',s.status,'audio_quality_score',s.audio_quality_score,'started_at',s.started_at,'ended_at',s.ended_at,
      'handoff_id',s.handoff_id,'handoff_reason',q.reason_code,'handoff_status',q.status,'handoff_version',q.version,
      'has_callback',s.callback_cipher IS NOT NULL,'claimed_by_me',q.claimed_by=auth.uid(),
      'booking_intent',CASE WHEN s.transcript_summary_cipher IS NOT NULL
        THEN authz.decrypt_phi_bound(s.transcript_summary_cipher,'voice_summary:'||s.id) END)
      ORDER BY s.started_at DESC,s.id),'[]'::jsonb)
    FROM (SELECT * FROM authz.voice_call_sessions WHERE facility_id=p_facility_id ORDER BY started_at DESC,id LIMIT 75) s
    LEFT JOIN authz.comms_handoff_queue q ON q.id=s.handoff_id AND q.facility_id=s.facility_id));
END;
$$;

CREATE FUNCTION public.api_get_claimed_voice_callback(p_facility_id uuid,p_session_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE session authz.voice_call_sessions;
BEGIN
  IF authz.can_manage_comms_handoff(p_facility_id) IS NOT TRUE OR
    COALESCE(NULLIF(current_setting('request.jwt.claims',true),'')::jsonb->>'aal','')<>'aal2'
    THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.rate_limit('voice_callback_reveal',60,3600);
  SELECT s.* INTO session FROM authz.voice_call_sessions s JOIN authz.comms_handoff_queue q
    ON q.id=s.handoff_id AND q.facility_id=s.facility_id
    WHERE s.id=p_session_id AND s.facility_id=p_facility_id AND q.status='claimed' AND q.claimed_by=auth.uid()
    FOR SHARE OF q;
  IF NOT FOUND THEN RAISE EXCEPTION 'not_authorized'; END IF;
  PERFORM authz.voice_audit(p_facility_id,session.id,'READ','voice_callback_reveal');
  RETURN jsonb_build_object('destination',CASE WHEN session.callback_cipher IS NOT NULL
    THEN authz.decrypt_phi_bound(session.callback_cipher,'voice_callback:'||session.id) END);
END;
$$;

REVOKE ALL ON FUNCTION authz.voice_service(),authz.voice_service_budget(uuid),authz.voice_blackout(jsonb,timestamptz),
  authz.voice_audit(uuid,uuid,text,text),authz.voice_queue(authz.voice_call_sessions,text)
  FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.api_record_voice_call_event(uuid,text,text,text,text,text,numeric,text,text,uuid),
  public.api_escalate_voice_call_to_handoff(uuid,uuid,uuid),public.api_list_voice_call_sessions(uuid),
  public.api_get_claimed_voice_callback(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.api_record_voice_call_event(uuid,text,text,text,text,text,numeric,text,text,uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.api_escalate_voice_call_to_handoff(uuid,uuid,uuid),public.api_list_voice_call_sessions(uuid),
  public.api_get_claimed_voice_callback(uuid,uuid) TO authenticated;
