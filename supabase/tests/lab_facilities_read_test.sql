-- lab_facilities_read_test — public.api_list_lab_facilities (…0087, D5-01 named-lab picker).
-- Guards the RPC the clinician "Specific labs" selector calls. It is a SECURITY DEFINER read
-- (an ordering clinician is NOT a member of the labs, so a direct facilities select returns 0
-- rows — the DEFINER read is why the picker isn't empty). We INVOKE the wrapper end-to-end
-- (the "test the api_ wrapper" lesson, 2026-07-12): id + name of active labs, or not_authenticated.
--
-- W-17 (self-contained): every sibling test seeds its OWN fixtures inside the BEGIN block. This one
-- used to lean on the seed-only user d0…0004 + whatever labs seed.sql happened to insert — but
-- `db push` runs migrations ONLY (not seed.sql), so on a fresh DB the caller was NOT active and the
-- RPC RAISEd not_authorized. WORSE, the old length==count(active) check passed VACUOUSLY as 0==0
-- when no inactive lab was seeded, so a dropped `status='active'` filter went uncaught. We now seed
-- our OWN active lab + inactive lab + a lab-member user (a bare auth.users insert fires the signup
-- trigger → an ACTIVE user_coarse_roles row, so authz.is_active() is true) and prove the active
-- filter NON-VACUOUSLY: the projection INCLUDES the active lab, EXCLUDES the inactive one, and is
-- STRICTLY SMALLER than the total lab count (i.e. it really drops the inactive row).
--
-- NOTE (RLS): public.facilities has a member-scoped SELECT policy (…0010 has_facility_access), so the
-- count/total comparisons MUST run as the SUPERUSER (post-RESET ROLE) to see ALL labs — matching the
-- DEFINER RPC's own unrestricted view. Counting them as the authenticated caller would only see the
-- labs that user is a member of (the old test passed only because d0…0004 happened to be a member of
-- every seeded lab). So we capture the RPC output while authenticated, then compare as the superuser.
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.

BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(7);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained, superuser → RLS-bypassed). A bare auth.users insert fires the signup
-- trigger → an ACTIVE user_coarse_roles row, so authz.is_active() is true for the fixture caller.
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','9a000000-0000-0000-0000-000000000001','authenticated','authenticated','labfac_tech@test.wumi');

INSERT INTO public.facilities (id, name, type, status) VALUES
  ('9f000000-0000-0000-0000-000000000001','Lab Facilities Test — Active Lab',  'lab','active'),
  ('9f000000-0000-0000-0000-000000000002','Lab Facilities Test — Inactive Lab','lab','inactive');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('9a000000-0000-0000-0000-000000000001','9f000000-0000-0000-0000-000000000001','lab_technician');

-- Authenticate as our OWN active fixture user (NOT the seed-only d0…0004).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"9a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- (1) the RPC runs and returns (no ambiguity / error) for an authenticated, active caller.
SELECT lives_ok(
  $$ SELECT public.api_list_lab_facilities() $$,
  '(1) api_list_lab_facilities runs for an authenticated, active user'
);

-- Capture the DEFINER projection while authenticated; the count comparisons below run as the
-- superuser (facilities RLS would otherwise restrict a direct count to this user's own memberships).
SELECT set_config('wumi.labs', public.api_list_lab_facilities()::text, true);

RESET ROLE;

-- (2) it returns exactly the ACTIVE type=lab facilities (projection length == the true active count,
--     both measured unrestricted → they match; a mismatch means the projection over/under-returns).
SELECT is(
  jsonb_array_length(current_setting('wumi.labs')::jsonb),
  (SELECT count(*)::int FROM public.facilities WHERE type = 'lab' AND status = 'active'),
  '(2) returns exactly the active lab facilities'
);

-- (3) NON-VACUOUS proof of the status filter: the projection is STRICTLY SMALLER than the TOTAL lab
--     count — i.e. it really drops our inactive lab (a dropped `status='active'` filter would make
--     these equal, and this would FAIL). This is why the fixtures seed an inactive lab.
SELECT ok(
  jsonb_array_length(current_setting('wumi.labs')::jsonb)
    < (SELECT count(*)::int FROM public.facilities WHERE type = 'lab'),
  '(3) the projection is strictly smaller than the total lab count — the active filter drops the inactive lab'
);

-- (4) our seeded ACTIVE lab IS present in the projection.
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(current_setting('wumi.labs')::jsonb) elem
            WHERE elem ->> 'id' = '9f000000-0000-0000-0000-000000000001'),
  '(4) the projection INCLUDES our seeded active lab'
);

-- (5) our seeded INACTIVE lab is NOT in the projection (the active filter, proven on the real output).
SELECT ok(
  NOT EXISTS (SELECT 1 FROM jsonb_array_elements(current_setting('wumi.labs')::jsonb) elem
               WHERE elem ->> 'id' = '9f000000-0000-0000-0000-000000000002'),
  '(5) the projection EXCLUDES our seeded inactive lab (status=active filter proven, non-vacuously)'
);

-- (6) each element carries id + name (the non-PHI projection).
SELECT ok(
  COALESCE(
    (SELECT bool_and((elem ? 'id') AND (elem ? 'name'))
       FROM jsonb_array_elements(current_setting('wumi.labs')::jsonb) elem),
    false),
  '(6) each lab has id + name (non-PHI projection)'
);

-- (7) an unauthenticated caller (authenticated role, no jwt sub) is denied.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"role":"authenticated"}', true);
SELECT throws_ok(
  $$ SELECT public.api_list_lab_facilities() $$,
  'P0001', 'not_authenticated',
  '(7) an unauthenticated call is rejected (not_authenticated)'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
