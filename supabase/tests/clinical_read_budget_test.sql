-- Matrix D73 (…0290): the general clinical_read budget fits a full outpatient list; stricter limits
-- on the same bucket still bite.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SELECT plan(4);
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','a8000000-0000-0000-0000-000000000001','authenticated','authenticated','budget@test.wumi');
SELECT set_config('request.jwt.claims', '{"sub":"a8000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT lives_ok($$ SELECT count(authz.rate_limit('clinical_read', 600, 3600)) FROM generate_series(1, 700) $$,
  '700 chart reads in an hour pass the general budget');
-- FB-D46 (migration 338): a stricter cap counts its own calls, so chart reads no longer use it up.
SELECT lives_ok($$ SELECT count(authz.rate_limit('clinical_read', 120, 3600)) FROM generate_series(1, 120) $$,
  'after 700 chart reads the certificate verifier still has its own 120/hour');
SELECT throws_ok($$ SELECT authz.rate_limit('clinical_read', 120, 3600) $$, 'P0001', 'rate_limited',
  'the certificate verifier''s stricter 120/hour limit still applies');
SELECT throws_ok($$ SELECT count(authz.rate_limit('clinical_read', 600, 3600)) FROM generate_series(1, 2400) $$, 'P0001', 'rate_limited',
  'the general budget still ends at 3000/hour');
SELECT * FROM finish();
ROLLBACK;
