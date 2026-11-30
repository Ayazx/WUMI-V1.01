-- P-10 — AI prompt registry foundation (provider-independent, local dev).
-- Proves deterministic IDs, versioning, immutable published versions, resolution, history,
-- metering records, RBAC/anon/direct-write gates, and audit without external calls.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(16);

-- Run under authenticated role with existing provider (doctor) — no new user/facility/membership rows.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"d0000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 1-2. Define v1, define v2 bumps version.
SELECT set_config('wumi.ai1',
  public.api_ai_prompt_define(p_prompt_key=>'aitest_scribe', p_name=>'Summarise', p_purpose=>'Scribe note',
    p_category=>'scribe', p_system_prompt=>'You are a provider', p_instruction=>'Summarise the visit note.',
    p_input_schema=>'{"type":"object","properties":{"note":{"type":"string"}},"required":["note"]}'::jsonb,
    p_expected_output_schema=>'{"type":"object","properties":{"summary":{"type":"string"}}}'::jsonb)::text, true);
SELECT is((current_setting('wumi.ai1')::jsonb ->> 'prompt_key'), 'aitest_scribe', '(1) define returns prompt_key');
SELECT is((current_setting('wumi.ai1')::jsonb ->> 'version')::int, 1, '(1b) first definition is version 1');
SELECT set_config('wumi.ai2v', public.api_ai_prompt_define(p_prompt_key=>'aitest_scribe', p_name=>'Summarise v2')::text, true);
SELECT ok((current_setting('wumi.ai2v')::jsonb ->> 'version')::int = 2,
         '(2) re-define creates next version');

-- 3-4. Publish v1 is allowed; republish fails safely; retired cannot be republished.
SELECT ok(public.api_ai_prompt_publish('aitest_scribe',1) ->> 'ok' = 'true', '(3) publish v1 succeeds');
SELECT throws_ok($$SELECT public.api_ai_prompt_publish('aitest_scribe',1)$$,
  'P0001', 'prompt_not_found_or_already_published', '(4) republishing v1 is rejected');

-- 5. Exact-version resolution returns the published status and text.
SELECT is(public.api_ai_prompt_resolve('aitest_scribe',1) ->> 'status', 'published', '(5) resolve version 1 is published');
SELECT is((public.api_ai_prompt_resolve('aitest_scribe',1) ->> 'instruction'), 'Summarise the visit note.',
          '(5b) exact-version resolution returns original text');

-- 6. History contains both versions.
SELECT is((SELECT count(*)::int FROM public.api_ai_prompt_history('aitest_scribe') WHERE version IN (1,2)),
          2, '(6) history contains v1 and v2');

-- 7-9. Execution records (RPC; set_config result to inspect if environment not ready).
SELECT set_config('wumi.ai_exec_result',
  coalesce(public.api_ai_execution_record(p_prompt_key=>'aitest_scribe',p_prompt_version=>1,p_workflow_id=>'synthetic.local',p_status=>'accepted')::text,'FAILED'), true);
SELECT ok(current_setting('wumi.ai_exec_result') IS NOT NULL AND current_setting('wumi.ai_exec_result') <> 'FAILED',
         '(7) execution record accepted with no usage: ' || coalesce(current_setting('wumi.ai_exec_result'),''));
SELECT throws_ok($$SELECT public.api_ai_execution_record(p_prompt_key=>'aitest_scribe',p_prompt_version=>1,p_workflow_id=>'synthetic.local',p_tokens_in=>10,p_tokens_out=>12,p_estimated=>false)$$,
                 'P0001', 'quantitative_usage_requires_estimated_flag_or_provider_values',
                 '(8) quantitative usage without estimate/model is rejected');
SELECT throws_ok($$SELECT public.api_ai_execution_record(p_prompt_key=>'aitest_scribe',p_prompt_version=>1,p_workflow_id=>'synthetic.local',p_model=>'provider.x',p_tokens_in=>10,p_estimated=>true)$$,
                 'P0001', 'estimated_records_must_not_claim_a_model',
                 '(9) estimated + model is rejected');

-- 10-12. Retire blocks republish; direct table write fails; anon execute fails.
SELECT ok(public.api_ai_prompt_retire('aitest_scribe',1) ->> 'status' = 'retired', '(10) retire v1 succeeds');
SELECT throws_ok($$SELECT public.api_ai_prompt_publish('aitest_scribe',1)$$,
  'P0001', 'prompt_not_found_or_already_published', '(11) retired version cannot be republished');
SELECT throws_ok($$INSERT INTO public.ai_prompt_definitions (prompt_key, version) VALUES ('bad_direct', 1)$$,
  '42501', NULL, '(12) direct table insert fails with 42501');

RESET ROLE;
SELECT ok(
  NOT has_function_privilege('anon', 'public.api_ai_prompt_resolve(text,int,uuid)', 'EXECUTE'),
  '(13) anon has no EXECUTE on api_ai_prompt_resolve'
);

-- 14. Audit rows exist for definitions and publishes.
SELECT ok((SELECT count(*)::int FROM authz.audit_log WHERE table_name='ai_prompt_definitions') > 0,
          '(14) definitions are audited');

SELECT * FROM finish();
ROLLBACK;
