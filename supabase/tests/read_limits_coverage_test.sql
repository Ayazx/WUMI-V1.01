-- P-06 / G-18 + G-30 + G-35 — the read-limit remainder: coverage, per-user budgets, no role exemption,
-- and exact signature preservation. The signature checks matter: an earlier wrapper guessed parameter
-- names (p_kinds / p_facility), which broke every named-argument caller while passing positional tests.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(17);

INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','cc100000-0000-0000-0000-000000000001','authenticated','authenticated','rlc_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','cc100000-0000-0000-0000-000000000002','authenticated','authenticated','rlc_doc2@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','cc100000-0000-0000-0000-000000000003','authenticated','authenticated','rlc_super@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('cc200000-0000-0000-0000-000000000001','Read Limits — Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('cc100000-0000-0000-0000-000000000001','cc200000-0000-0000-0000-000000000001','doctor'),
  ('cc100000-0000-0000-0000-000000000002','cc200000-0000-0000-0000-000000000001','doctor'),
  ('cc100000-0000-0000-0000-000000000003', NULL, 'super_admin');

SELECT set_config('request.jwt.claims',
  json_build_object('sub','cc100000-0000-0000-0000-000000000001')::text, true);

-- (1)-(4) The wrapper's calling contract is copied from the catalog, not guessed.
SELECT ok(
  public.api_has_permission(p_permission => 'encounter.write') IS NOT NULL,
  '(1) a named-argument call reaches the wrapped read through the original parameter name');

SELECT is(
  pg_get_function_arguments('public.api_has_permission(text,uuid)'::regprocedure),
  'p_permission text, p_facility_id uuid DEFAULT NULL::uuid',
  '(2) the wrapper kept the original names AND default');

SELECT is(
  pg_get_function_identity_arguments('public.api_get_my_access_history(int,int,text)'::regprocedure),
  'p_limit integer, p_offset integer, p_type text',
  '(3) page/type parameters kept their names (not p_kinds)');

SELECT is(
  pg_get_function_identity_arguments('public.api_get_lab_results(text,text,int,int)'::regprocedure),
  'p_status_filter text, p_search text, p_limit integer, p_offset integer',
  '(4) the lab filter/search parameters kept their names');

-- (5) The read charged exactly one unit of its bucket.
SELECT is(
  (SELECT attempt_count FROM public.rate_limit_counters
    WHERE actor_uid = 'cc100000-0000-0000-0000-000000000001' AND bucket = 'perm_check'),
  1,
  '(5) one wrapped read charges one unit');

-- (6) The N+1th call in the window is refused. Preload the ceiling rather than issuing 2000 calls.
INSERT INTO public.rate_limit_counters (actor_uid, bucket, window_start, attempt_count)
VALUES ('cc100000-0000-0000-0000-000000000001', 'perm_check',
        to_timestamp(floor(extract(epoch from now()) / 3600) * 3600), 2000)
ON CONFLICT (actor_uid, bucket, window_start) DO UPDATE SET attempt_count = 2000;

SELECT throws_ok(
  $$SELECT public.api_has_permission('encounter.write')$$,
  'P0001', 'rate_limited',
  '(6) the call after a read bucket is exhausted raises rate_limited');

-- (7)-(8) A second user has their own budget: one person's burst does not silence a colleague.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','cc100000-0000-0000-0000-000000000002')::text, true);
SELECT ok(
  public.api_has_permission('encounter.write') IS NOT NULL,
  '(7) a different caller still gets an answer');
SELECT is(
  (SELECT attempt_count FROM public.rate_limit_counters
    WHERE actor_uid = 'cc100000-0000-0000-0000-000000000002' AND bucket = 'perm_check'),
  1,
  '(8) the second caller starts at one — budgets are per user');

-- (9) A super_admin is a user, not an exemption.
INSERT INTO public.rate_limit_counters (actor_uid, bucket, window_start, attempt_count)
VALUES ('cc100000-0000-0000-0000-000000000003', 'perm_check',
        to_timestamp(floor(extract(epoch from now()) / 3600) * 3600), 2000)
ON CONFLICT (actor_uid, bucket, window_start) DO UPDATE SET attempt_count = 2000;
SELECT set_config('request.jwt.claims',
  json_build_object('sub','cc100000-0000-0000-0000-000000000003')::text, true);
SELECT throws_ok(
  $$SELECT public.api_has_permission('encounter.write')$$,
  'P0001', 'rate_limited',
  '(9) a super_admin is throttled like anyone else — no role bypass');

-- (10)-(11) The internal is not a second door, and an auditing read stays VOLATILE (G-87).
SELECT is(
  has_function_privilege('authenticated',
    'public.api_has_permission_unbudgeted(text,uuid)', 'execute'),
  false,
  '(10) the unbudgeted internal is not executable by a client');
SELECT is(
  (SELECT p.provolatile::text FROM pg_proc p
    WHERE p.oid = 'public.api_get_encounter_visit(uuid)'::regprocedure),
  'v',
  '(11) the wrapper is VOLATILE — charging a bucket INSERTs, and the delegated read may audit too');

-- (12)-(15) The coverage gate and its pinned exceptions.
SELECT lives_ok(
  $$SELECT authz.rate_limit_coverage_gate()$$,
  '(12) the coverage gate passes: no unwired client-callable read without a reasoned pin');
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM authz.rate_limit_unwired() u
    WHERE NOT u.writes
      AND NOT EXISTS (SELECT 1 FROM authz.rate_limit_exemptions() e WHERE e.fn = u.fn)
  ),
  '(13) the client-callable unwired READ list is empty apart from the pinned entries');
SELECT is(
  (SELECT array_agg(fn ORDER BY fn) FROM authz.rate_limit_exemptions()),
  ARRAY['api_list_specialties','api_record_login_attempt','api_record_reset_attempt']::text[],
  '(14) exactly three functions are pinned — no blanket exemption crept in');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM authz.rate_limit_exemptions() WHERE reason IS NULL OR btrim(reason) = '')
  AND NOT EXISTS (
    SELECT 1 FROM authz.rate_limit_exemptions() e
    WHERE NOT EXISTS (
      SELECT 1 FROM authz.rate_limit_unwired() u WHERE u.fn = e.fn AND NOT u.writes
    )
  ),
  '(15) every pin carries a reason and is still genuinely unwired (no dead entry)');

-- (16) Scope guard: a writing RPC stays on the trigger's budget, with no second read charge.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'api_dispense_medication'
      AND p.prosrc LIKE '%authz.rate_limit(%'
  ),
  '(16) write RPCs keep the single table-trigger charge, not a duplicate read budget');

-- (17) A RETURNS TABLE wrapper still delegates to its internal.
SELECT set_config('request.jwt.claims',
  json_build_object('sub','cc100000-0000-0000-0000-000000000001')::text, true);
SELECT lives_ok(
  $$SELECT * FROM public.api_list_my_sessions()$$,
  '(17) a TABLE-returning wrapper delegates correctly');

SELECT * FROM finish();
ROLLBACK;
