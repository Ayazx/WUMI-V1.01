-- G-80 — the provider who ORDERED a test reads its result; nobody else does without a labs grant.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(5);

-- Seeded fixture: the dev encounter d4 was recorded by doctor@ (…0002); the lab released a report
-- against its order. Read as that doctor.
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);

-- (1) The rule itself: the order belongs to an encounter this caller recorded.
SELECT is(
  (SELECT authz.ordered_by_caller(sr.id)
     FROM public.service_requests sr
     JOIN public.diagnostic_reports dr ON dr.service_request_id = sr.id
    WHERE dr.status = 'final'
      AND sr.encounter_id = 'ec000000-0000-0000-0000-0000000000d4'
    LIMIT 1),
  true,
  '(1) ordered_by_caller is true for an order on the caller''s own encounter');

-- (2) The result reaches Recent results — the whole point of G-80. Before the fix this list was
--     empty for the ordering clinician because the report belongs to the LAB's organisation and the
--     patient had not granted labs.
SELECT cmp_ok(
  (SELECT count(*)::int
     FROM jsonb_array_elements(
            public.api_get_clinician_summary('e0000000-0000-0000-0000-0000000000d1')
              -> 'summary' -> 'recent_results') r
    WHERE r ->> 'kind' = 'diagnostic_report'),
  '>', 0,
  '(2) the ordering clinician''s summary lists at least one diagnostic report');

-- (3) A report is not nameless: it inherits its order's code. A blank line is not a result.
SELECT is(
  (SELECT dr.code_display IS NOT NULL AND dr.code_display <> ''
     FROM public.diagnostic_reports dr
     JOIN public.service_requests sr ON sr.id = dr.service_request_id
    WHERE dr.status = 'final'
    LIMIT 1),
  true,
  '(3) a report carries the order''s display name');

-- (4) NEGATIVE: a clinician at a DIFFERENT organisation with no labs consent must not see it. This is
--     the boundary the rule must not cross — it is a treatment relationship, not a labs grant.
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'lab.admin@wumihealth.dev'))::text, true);

SELECT is(
  (SELECT authz.ordered_by_caller(sr.id)
     FROM public.service_requests sr
     JOIN public.diagnostic_reports dr ON dr.service_request_id = sr.id
    WHERE dr.status = 'final'
      AND sr.encounter_id = 'ec000000-0000-0000-0000-0000000000d4'
    LIMIT 1),
  false,
  '(4) DENY: a clinician who did not record the encounter gains nothing from the rule');

-- (5) And the labs consent still governs everyone else: the rule is additive, not a bypass.
SELECT set_config('request.jwt.claims',
  json_build_object('sub', (SELECT id FROM auth.users WHERE email = 'doctor@wumihealth.dev'))::text, true);

SELECT is(
  (SELECT authz.has_category_consent('e0000000-0000-0000-0000-0000000000d1', 'labs')),
  false,
  '(5) the patient has granted no labs consent — so (2) passed on the ordering rule alone');

SELECT * FROM finish();
ROLLBACK;
