BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(41);

\set clinic 00000000-0000-0000-0000-0000000000c1
\set other 25800000-0000-4000-8000-000000000002
\set admin d0000000-0000-0000-0000-000000000007
\set doctor d0000000-0000-0000-0000-000000000002
\set other_admin d0000000-0000-0000-0000-000000000008

INSERT INTO public.facilities(id,name,type) VALUES (:'other','Synthetic Voice Tenant B','clinic');
INSERT INTO public.facility_memberships(user_id,facility_id,role) VALUES (:'other_admin',:'other','hospital_admin');
INSERT INTO authz.facility_channel_configs(facility_id,channel,sender_verified,consent_template_approved,calling_api_entitled,enabled)
VALUES (:'clinic','voice',true,true,true,false),(:'other','voice',true,true,true,true)
ON CONFLICT (facility_id,channel) DO UPDATE SET enabled=excluded.enabled, sender_verified=true,
  calling_api_entitled=true,consent_template_approved=true,after_hours_blackout_policy='{}';

CREATE FUNCTION pg_temp.actor(uid uuid, role text, aal text DEFAULT 'aal2') RETURNS text LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims',jsonb_build_object('sub',uid,'role',role,'aal',aal)::text,true)
$$;
CREATE FUNCTION pg_temp.scope() RETURNS uuid LANGUAGE sql AS $$
  SELECT current_setting('wumi.voice_facility')::uuid
$$;
CREATE FUNCTION pg_temp.event(kind text, call_id text DEFAULT 'call-synthetic-one', score numeric DEFAULT NULL,
  intent text DEFAULT NULL, request_id uuid DEFAULT gen_random_uuid(), caller text DEFAULT repeat('a',64),
  callback text DEFAULT '+12025550111') RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.api_record_voice_call_event(pg_temp.scope(),'twilio',call_id,caller,'inbound',kind,score,intent,callback,request_id)
$$;

SELECT set_config('wumi.voice_facility',:'clinic',true);
SELECT pg_temp.actor(:'doctor','authenticated');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT pg_temp.event('ringing')$$,'42501',NULL,'Browser staff cannot call provider ingestion');
SELECT throws_ok($$SELECT public.api_list_voice_call_sessions(pg_temp.scope())$$,'P0001','not_authorized','Doctor without communications permission cannot monitor');
RESET ROLE;
SELECT pg_temp.actor(NULL,'service_role');
SET LOCAL ROLE service_role;
SELECT is(pg_temp.event('ringing')->>'code','voice_channel_disabled','Disabled facility refuses call creation');
RESET ROLE;
SELECT is((SELECT count(*) FROM authz.voice_call_sessions WHERE facility_id=:'clinic'),0::bigint,'No disabled channel session');
SELECT is((SELECT count(*) FROM authz.audit_log WHERE row_pk=:'clinic' AND new_data->>'event'='voice_channel_disabled'),
  1::bigint,'Disabled denial commits audit');
UPDATE authz.facility_channel_configs SET enabled=true WHERE facility_id=:'clinic' AND channel='voice';

SET LOCAL ROLE service_role;
SELECT throws_ok($$SELECT pg_temp.event('ringing',caller=>'+12025550111')$$,'P0001','invalid_argument','Raw telephone cannot become caller reference');
SELECT throws_ok($$SELECT pg_temp.event('media',score=>1.1)$$,'P0001','invalid_argument','Reject out-of-bounds score');
SELECT throws_ok($$SELECT pg_temp.event('connected',intent=>'book')$$,'P0001','invalid_argument','Booking intent must be a media event');
SELECT throws_ok($$SELECT pg_temp.event('ringing',callback=>'raw note')$$,'P0001','invalid_argument','Reject malformed callback destination');
SELECT set_config('wumi.voice_request',gen_random_uuid()::text,true);
SELECT set_config('wumi.voice_session',pg_temp.event('ringing',request_id=>current_setting('wumi.voice_request')::uuid)->>'id',true);
SELECT is(pg_temp.event('ringing',request_id=>current_setting('wumi.voice_request')::uuid)->>'id',
  current_setting('wumi.voice_session'),'Retry returns same session');
SELECT is(pg_temp.event('ringing',request_id=>current_setting('wumi.voice_request')::uuid)->>'replayed','true','Replay identified');
SELECT throws_ok($$SELECT pg_temp.event('connected',request_id=>current_setting('wumi.voice_request')::uuid)$$,
  'P0001','idempotency_conflict','Altered event cannot reuse receipt');
SELECT throws_ok($$SELECT pg_temp.event('connected',caller=>repeat('b',64))$$,
  'P0001','voice_call_identity_conflict','Call cannot swap caller reference');
SELECT is(pg_temp.event('connected')->>'status','disambiguating','Connected call still needs identity verification');
SELECT is(pg_temp.event('connected')->>'identity_verified','false','Provider connection cannot prove identity');
SELECT throws_ok($$SELECT pg_temp.event('transfer_confirmed')$$,'P0001','voice_transfer_unconfirmed','No transfer without a claimed handoff');
SELECT set_config('wumi.voice_handoff',pg_temp.event('media',score=>0.54)->>'handoff_id',true);
SELECT is(pg_temp.event('media',score=>0.52)->>'handoff_id',current_setting('wumi.voice_handoff'),'Low confidence reuses staffed handoff');
SELECT is(pg_temp.event('identity_ambiguous')->>'handoff_id',current_setting('wumi.voice_handoff'),'Ambiguity does not create duplicate');
SELECT is(pg_temp.event('missed','call-synthetic-missed')->>'status','missed','Missed leg records terminal state');
SELECT is(pg_temp.event('ringing','call-synthetic-missed')->>'status','missed','Late ringing cannot reopen missed session');
SELECT ok(pg_temp.event('media','call-synthetic-booking',0.8,'book')->>'handoff_id' IS NOT NULL,'Booking intent creates identity-safe handoff');
SELECT set_config('wumi.voice_facility',:'other',true);
SELECT isnt(pg_temp.event('ringing')->>'id',current_setting('wumi.voice_session'),'Same provider call ID has separate tenant session');
RESET ROLE;

SELECT set_config('wumi.voice_facility',:'clinic',true);
SELECT is((SELECT reason_code FROM authz.comms_handoff_queue WHERE id=current_setting('wumi.voice_handoff')::uuid),'poor_audio','Handoff uses poor audio reason');
SELECT is((SELECT count(*) FROM authz.comms_handoff_queue WHERE facility_id=:'clinic' AND request_id=current_setting('wumi.voice_session')::uuid),
  1::bigint,'Exactly one handoff row');
SELECT ok(NOT EXISTS (SELECT 1 FROM authz.audit_log WHERE table_name IN ('voice_call_sessions','comms_handoff_queue')
  AND COALESCE(new_data::text,'') LIKE '%12025550111%'),'Contact never appears in audit payload');
SELECT ok((SELECT callback_cipher IS NOT NULL FROM authz.voice_call_sessions WHERE id=current_setting('wumi.voice_session')::uuid),
  'Callback stored encrypted');
SELECT pg_temp.actor(:'admin','authenticated');
SET LOCAL ROLE authenticated;
SELECT is(jsonb_array_length(public.api_list_voice_call_sessions(pg_temp.scope())->'sessions'),3,'Monitor only shows selected facility sessions');
SELECT ok(public.api_list_voice_call_sessions(pg_temp.scope())::text NOT LIKE '%12025550111%','Monitor payload omits raw numbers');
SELECT is((SELECT item->>'booking_intent' FROM jsonb_array_elements(public.api_list_voice_call_sessions(pg_temp.scope())->'sessions') item
  WHERE item->>'booking_intent' IS NOT NULL),'book','Monitor shows only bounded booking intent');
SELECT throws_ok(format('SELECT public.api_list_voice_call_sessions(%L)',:'other'),'P0001','not_authorized','Cross-facility monitor denied');
SELECT throws_ok($$SELECT public.api_get_claimed_voice_callback(pg_temp.scope(),current_setting('wumi.voice_session')::uuid)$$,
  'P0001','not_authorized','AAL2 staff still need a claimed callback');
SELECT public.api_resolve_comms_handoff(pg_temp.scope(),current_setting('wumi.voice_handoff')::uuid,'claim',NULL,1);
SELECT is(public.api_get_claimed_voice_callback(pg_temp.scope(),current_setting('wumi.voice_session')::uuid)->>'destination',
  '+12025550111','Assigned staff can reveal the encrypted callback at AAL2');
SELECT is(public.api_escalate_voice_call_to_handoff(pg_temp.scope(),current_setting('wumi.voice_session')::uuid,gen_random_uuid())->>'handoff_id',
  current_setting('wumi.voice_handoff'),'Staff escalation reuses linked handoff');
RESET ROLE;
SELECT pg_temp.actor(:'admin','authenticated','aal1');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.api_get_claimed_voice_callback(pg_temp.scope(),current_setting('wumi.voice_session')::uuid)$$,
  'P0001','not_authorized','AAL1 cannot reveal even a claimed callback');
RESET ROLE;
SELECT pg_temp.actor(NULL,'service_role');
SET LOCAL ROLE service_role;
SELECT is(pg_temp.event('transfer_confirmed')->>'status','transferred','Signed bridge confirmation with a claimed handoff records transfer');
SELECT is(pg_temp.event('ended')->>'status','completed','Transferred call can complete');
RESET ROLE;

UPDATE authz.facility_channel_configs SET after_hours_blackout_policy='{"timezone":"UTC","windows":[
  {"days":[1,2,3,4,5,6,7],"start":"00:00","end":"12:00"},
  {"days":[1,2,3,4,5,6,7],"start":"12:00","end":"00:00"}]}' WHERE facility_id=:'clinic' AND channel='voice';
SET LOCAL ROLE service_role;
SELECT is(pg_temp.event('ringing','call-blackout')->>'status','blackout_queued','Configured blackout queues callback at ringing');
SELECT is(pg_temp.event('ended','call-blackout')->>'status','blackout_queued','Blackout marker persists after hangup');
RESET ROLE;
SELECT is((SELECT q.reason_code FROM authz.voice_call_sessions s JOIN authz.comms_handoff_queue q ON q.id=s.handoff_id
  WHERE s.facility_id=:'clinic' AND provider_call_id='call-blackout'),'after_hours_blackout','Durable blackout callback reason');
SELECT ok((SELECT ended_at IS NOT NULL FROM authz.voice_call_sessions WHERE facility_id=:'clinic' AND provider_call_id='call-blackout'),
  'Blackout session records actual termination');
SELECT ok(NOT has_function_privilege('anon','public.api_list_voice_call_sessions(uuid)','EXECUTE'),'Anonymous monitor access revoked');
SELECT * FROM finish();
ROLLBACK;
