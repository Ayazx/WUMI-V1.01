-- ════════════════════════════════════════════════════════════════════════════
-- Phase-3 trends projection gate — PAT-03 (turned GREEN by Plan 03-05 …0052)
-- ════════════════════════════════════════════════════════════════════════════
-- Asserts the trends read projection Plan 03-05 (…0052) builds:
--   • public.api_get_my_trends() — one row per chartable metric = a distinct
--     (code_code, value_unit) with ≥2 quantity readings for the caller's OWN patient;
--     carries reading_count + latest value + band bounds (normal_low/normal_high)
--     resolved from public.reference_ranges (nullable — a band-less metric still charts).
--   • public.api_get_my_trend_series(p_code text, p_unit text) — the ordered series +
--     band bounds + low/avg/high aggregates for one metric.
-- Correctness invariant (PAT-03 / Pitfall 5 / T-03-17): a 1-reading metric and a
-- NON-quantity observation are EXCLUDED; only unit-grouped numerics with ≥2 readings surface.
-- Security invariant: both RPCs are plpgsql SECURITY DEFINER search_path='' and REVOKE'd
-- from PUBLIC/anon (the owner-decrypt discipline; T-03-16 — trends read ONLY through the RPC).
--
-- Fixed UUID cohort (readable prefix, distinct per file):
--   e3…01  trendsOwner (owns patient bd…01)
--   bd…01  the owner's patient row
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(12);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures — an owner with: a chartable metric (2 same-unit HR readings), a
-- single-reading metric (must be excluded), and a NON-quantity observation (a
-- codeable value — must be excluded, never plotted as a number).
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email)
VALUES
  ('00000000-0000-0000-0000-000000000000','e3000000-0000-0000-0000-000000000001','authenticated','authenticated','trendsowner@test.wumi');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name)
VALUES (
  'bd000000-0000-0000-0000-000000000001',
  'e3000000-0000-0000-0000-000000000001',
  authz.issue_app_id(),
  'Trends', 'Owner'
);

-- Chartable: 2 heart-rate readings, same unit (surfaces as a trend, reading_count=2).
INSERT INTO public.observations
  (patient_id, status, code_system, code_code, code_display, value_type, value_quantity, value_unit, effective_time)
VALUES
  ('bd000000-0000-0000-0000-000000000001','final','http://loinc.org','8867-4','Heart rate','quantity',72,'beats/min', now() - interval '5 days'),
  ('bd000000-0000-0000-0000-000000000001','final','http://loinc.org','8867-4','Heart rate','quantity',78,'beats/min', now() - interval '1 day');

-- NOT chartable: a single weight reading (1 reading only → excluded). Body weight
-- (29463-7) is also deliberately band-less in reference_ranges (trend-only), so even
-- with a 2nd reading it would surface with NULL band bounds — asserted below via a
-- dedicated 2-reading body-weight pair on a SECOND owner? No — keep this file's owner
-- single-weight to prove the ≥2 filter; the null-band path is covered by the seed-based
-- functional check in the plan (dev patient's 2 weight readings → null band).
INSERT INTO public.observations
  (patient_id, status, code_system, code_code, code_display, value_type, value_quantity, value_unit, effective_time)
VALUES
  ('bd000000-0000-0000-0000-000000000001','final','http://loinc.org','29463-7','Body weight','quantity',70,'kg', now() - interval '2 days');

-- NOT chartable: a NON-quantity (codeable) observation with ≥2 rows — must never chart
-- (Pitfall 5: a qualitative/coded result is not a number). Both the observation `code` and the
-- `value_codeable` code are FK-validated against public.codes (…0033), and public.codes has an
-- FK to public.code_systems — so register the parent system + the coded answer FIRST, and use an
-- ALREADY-SEEDED LOINC code (8310-5 Body temperature, seeded by …0050) as the observation code so
-- the observations_code_fk is satisfied. The point is value_type='codeable' → always excluded.
INSERT INTO public.code_systems (system, title, version) VALUES
  ('urn:wumi:test-answer','Wumi test qualitative answers (test fixture only)','v1')
ON CONFLICT (system) DO NOTHING;
INSERT INTO public.codes (system, code, display) VALUES
  ('urn:wumi:test-answer','present','Present')
ON CONFLICT (system, code) DO NOTHING;
INSERT INTO public.observations
  (patient_id, status, code_system, code_code, code_display, value_type,
   value_codeable_system, value_codeable_code, value_codeable_display, effective_time)
VALUES
  ('bd000000-0000-0000-0000-000000000001','final','http://loinc.org','8310-5','Body temperature (qualitative)','codeable',
   'urn:wumi:test-answer','present','Present', now() - interval '4 days'),
  ('bd000000-0000-0000-0000-000000000001','final','http://loinc.org','8310-5','Body temperature (qualitative)','codeable',
   'urn:wumi:test-answer','present','Present', now() - interval '3 days');

-- ══════════════════════════════════════════════════════════════════════════════
-- (a) The non-PHI reference_ranges lookup exists + is band-bearing (Plan 03-01 …0050).
-- ══════════════════════════════════════════════════════════════════════════════

-- 1. public.reference_ranges exists.
SELECT has_table(
  'public', 'reference_ranges',
  '(1) PAT-03 public.reference_ranges lookup exists (band-bounds source)'
);

-- 2. The heart-rate band (LOINC 8867-4) is seeded so a trend can resolve its band.
SELECT results_eq(
  $$SELECT normal_low::int, normal_high::int FROM public.reference_ranges
      WHERE loinc_code = '8867-4' AND unit = 'beats/min'$$,
  $$VALUES (60, 100)$$,
  '(2) PAT-03 the HR reference band (60–100 beats/min) is seeded for band resolution'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (b) The trends RPCs exist + are DEFINER + REVOKE'd (Plan 03-05 …0052).
-- ══════════════════════════════════════════════════════════════════════════════

-- 3. public.api_get_my_trends() exists.
SELECT has_function(
  'public', 'api_get_my_trends', ARRAY[]::text[],
  '(3) PAT-03 public.api_get_my_trends() exists (chartable-metric projection RPC)'
);

-- 4. public.api_get_my_trend_series(text, text) exists.
SELECT has_function(
  'public', 'api_get_my_trend_series', ARRAY['text','text'],
  '(4) PAT-03 public.api_get_my_trend_series(text, text) exists (per-metric series RPC)'
);

-- 5. api_get_my_trends is SECURITY DEFINER (never SECURITY INVOKER — the owner-decrypt
--    discipline; a SQL/invoker function would re-trigger RLS recursion, T-03-06).
SELECT is(
  (SELECT prosecdef FROM pg_proc WHERE proname = 'api_get_my_trends'),
  true,
  '(5) PAT-03 api_get_my_trends() is SECURITY DEFINER'
);

-- 6. api_get_my_trends is NOT executable by anon (REVOKE'd — T-03-16, only the owner-scoped
--    RPC reads trends; there is no anon trends surface).
SELECT is(
  has_function_privilege('anon', 'public.api_get_my_trends()', 'EXECUTE'),
  false,
  '(6) PAT-03 api_get_my_trends() is REVOKE''d from anon'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (c) The projection surfaces ONLY ≥2-reading numerics, unit-grouped, banded.
-- ══════════════════════════════════════════════════════════════════════════════

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"e3000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 7. As the owner, api_get_my_trends() surfaces EXACTLY the heart-rate metric (the only
--    ≥2-reading quantity), with reading_count=2 and the resolved band bounds (60/100) —
--    a strict shape assertion (not just a substring LIKE).
SELECT results_eq(
  $$SELECT
      elem->>'code_code'                AS code_code,
      elem->>'value_unit'               AS value_unit,
      (elem->>'reading_count')::int     AS reading_count,
      (elem->>'normal_low')::int        AS normal_low,
      (elem->>'normal_high')::int       AS normal_high
    FROM jsonb_array_elements(public.api_get_my_trends()) AS elem$$,
  $$VALUES ('8867-4','beats/min',2,60,100)$$,
  '(7) PAT-03 api_get_my_trends() surfaces ONLY the HR metric (≥2 readings), reading_count=2, band 60–100'
);

-- 8. The single-reading weight metric is EXCLUDED (< 2 readings never charts).
SELECT ok(
  (SELECT public.api_get_my_trends()::text) NOT LIKE '%29463-7%',
  '(8) PAT-03 api_get_my_trends() EXCLUDES the single-reading weight metric (needs ≥2)'
);

-- 9. The NON-quantity (codeable) observation is EXCLUDED even though it has ≥2 rows
--    (Pitfall 5 — a coded result is never plotted as a number). It carries code 8310-5 but
--    value_type='codeable', so it must NOT appear in the quantity-only projection.
SELECT ok(
  (SELECT public.api_get_my_trends()::text) NOT LIKE '%8310-5%',
  '(9) PAT-03 api_get_my_trends() EXCLUDES the non-quantity (codeable) observation'
);

-- 10. api_get_my_trend_series(HR) returns the ordered 2-point series (72 then 78, ascending
--     effective_time) — the exact values the detail chart plots.
SELECT results_eq(
  $$SELECT (pt->>'value')::numeric AS value
      FROM jsonb_array_elements(
        (public.api_get_my_trend_series('8867-4','beats/min'))->'points'
      ) AS pt$$,
  $$VALUES (72::numeric), (78::numeric)$$,
  '(10) PAT-03 api_get_my_trend_series(HR) returns the ordered 2-point series (72, 78)'
);

-- 11. api_get_my_trend_series(HR) carries the reference band (normal_high=100) + low/avg/high.
SELECT results_eq(
  $$SELECT
      (public.api_get_my_trend_series('8867-4','beats/min')->>'normal_low')::int  AS normal_low,
      (public.api_get_my_trend_series('8867-4','beats/min')->>'normal_high')::int AS normal_high,
      (public.api_get_my_trend_series('8867-4','beats/min')->>'low')::int         AS low,
      (public.api_get_my_trend_series('8867-4','beats/min')->>'high')::int        AS high$$,
  $$VALUES (60,100,72,78)$$,
  '(11) PAT-03 api_get_my_trend_series(HR) carries the band (60–100) + low/high (72/78)'
);

-- 12. A band-less metric still returns its series (null band bounds, never dropped). Body
--     weight (29463-7) has a single reading here, but the SERIES RPC has no ≥2 filter — it
--     returns whatever readings exist for the exact (code, unit); the band is null (unseeded).
SELECT is(
  (SELECT public.api_get_my_trend_series('29463-7','kg')->>'normal_high'),
  NULL,
  '(12) PAT-03 api_get_my_trend_series returns a band-less metric with NULL band bounds (never dropped)'
);

SELECT * FROM finish();

ROLLBACK;
