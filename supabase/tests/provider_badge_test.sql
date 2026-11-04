-- ════════════════════════════════════════════════════════════════════════════
-- Provider-badge proof suite (Plan 04-10, DF-45 / D4-06 — migration …0066)
-- ════════════════════════════════════════════════════════════════════════════
-- Proves the provider-badge RPCs at the DATABASE level:
--   • api_get_my_provider_badge issues an OPAQUE token stored on practitioners.badge_token
--     (the NAMED home column, Review LOW), returns identity-only (name/role/facility — no PHI),
--     and is idempotent (mint only on first issue).
--   • api_resolve_provider_badge(token) → the provider's MINIMAL identity only (never contact/PHI);
--     an unknown token, and a token whose owner is not an active clinical provider, resolve to
--     nothing (T-04-38).
--   • api_regenerate_provider_badge_token rotates it (the OLD token stops resolving, T-04-52) and
--     is rate-limited (10 / rolling hour / caller).
--   • the badge is provider-only (a patient caller → not_authorized).
-- Run: `supabase test db`.
--
-- Hermeticity: like every other suite, this creates its OWN fixtures inside BEGIN…ROLLBACK (it
-- does NOT lean on seed.sql, which runs only on a local `db reset`) so it also passes on a
-- migrations-only shadow DB. Tokens are stashed in transaction-local GUCs (bt.*) to compare the
-- same/old/new token across statements.
--
-- pgTAP RLS rule (ENGINEERING.md "What NOT to Use"): denied SELECTs return 0 rows silently — deny
-- proofs assert found=false / row counts / EXISTS; throws_ok is used only for actual RAISEs.
--
-- JWT context per user (mirrors grantee_search_test.sql):
--   SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims', '{"sub":"<uuid>"}', true);
--
-- Fixed UUIDs (b7…/fb… — distinct from a0/b0, 11/22/f0, c0/10/d0, e0/ea/eb, f1/fa and the d0…
-- seed cohort, to avoid any cross-file collision):
--   b7…01  btPatient  (patient-role caller — the scanning patient)
--   b7…02  btDoctor   (doctor, active — 'Dr Bartholomew Badge', the badge owner)
--   fb…01  Badgewick Family Clinic (active facility, type 'clinic')
-- 'Bartholomew'/'Badgewick' are fixture-unique — no seed/migration row matches them.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(13);

-- ══════════════════════════════════════════════════════════════════════════════
-- Fixtures — inserting auth.users fires authz.on_signup (each user atomically gets a
-- user_coarse_roles patient/active row + a profiles row from raw_user_meta_data).
-- ══════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
VALUES
  ('00000000-0000-0000-0000-000000000000','b7000000-0000-0000-0000-000000000001','authenticated','authenticated','bt.patient@test.wumi', '{"display_name":"Bartholomew Scanning Patient"}'),
  ('00000000-0000-0000-0000-000000000000','b7000000-0000-0000-0000-000000000002','authenticated','authenticated','bt.doctor@test.wumi',  '{"display_name":"Dr Bartholomew Badge"}');

-- Refine the badge owner's coarse role (btPatient deliberately STAYS patient/active).
UPDATE authz.user_coarse_roles SET role = 'doctor' WHERE user_id = 'b7000000-0000-0000-0000-000000000002';

INSERT INTO public.facilities (id, name, type, status) VALUES
  ('fb000000-0000-0000-0000-000000000001', 'Badgewick Family Clinic', 'clinic', 'active');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('b7000000-0000-0000-0000-000000000002', 'fb000000-0000-0000-0000-000000000001', 'doctor');

-- ══════════════════════════════════════════════════════════════════════════════
-- (A) Issue — as the DOCTOR (badge owner)
-- ══════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"b7000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- Stash the issued token (this call also UPSERT-CREATES the doctor's practitioner self-row).
SELECT set_config('bt.t1', public.api_get_my_provider_badge() ->> 'badge_token', true);

-- 1. The issued badge token is a non-empty opaque string.
SELECT ok(
  length(current_setting('bt.t1')) > 0,
  '(1) api_get_my_provider_badge issues a non-empty opaque badge token'
);

-- 2. The token is persisted on practitioners.badge_token (the NAMED home column, Review LOW).
RESET ROLE;
SELECT is(
  (SELECT badge_token FROM public.practitioners WHERE user_id = 'b7000000-0000-0000-0000-000000000002'),
  current_setting('bt.t1'),
  '(2) the badge token is stored on practitioners.badge_token (the named home column)'
);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"b7000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 3. Idempotent: a second call returns the SAME token (mint only on first issue, like card_token).
SELECT is(
  public.api_get_my_provider_badge() ->> 'badge_token',
  current_setting('bt.t1'),
  '(3) a second api_get_my_provider_badge returns the SAME token (idempotent — no re-mint)'
);

-- 4. The projection is identity-only — name/role/facility, and NO contact/PHI key.
SELECT ok(
  (public.api_get_my_provider_badge() ->> 'role') = 'doctor'
  AND (public.api_get_my_provider_badge() ->> 'label') = 'Dr Bartholomew Badge'
  AND (public.api_get_my_provider_badge() ->> 'facility_name') = 'Badgewick Family Clinic'
  AND NOT (public.api_get_my_provider_badge() ? 'email')
  AND NOT (public.api_get_my_provider_badge() ? 'phone')
  AND NOT (public.api_get_my_provider_badge() ? 'cnic'),
  '(4) T-04-36 the badge carries minimal identity (name/role/facility) and NO contact/PHI'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (B) Resolve — as the PATIENT (the scanner)
-- ══════════════════════════════════════════════════════════════════════════════
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"b7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 5. Resolving the token → the provider's minimal identity + the grantee_user_id the standard
--    api_grant_consent consumes (no forked grant path — T-04-37).
SELECT ok(
  (public.api_resolve_provider_badge(current_setting('bt.t1')) ->> 'found')::boolean = true
  AND (public.api_resolve_provider_badge(current_setting('bt.t1')) ->> 'grantee_user_id') = 'b7000000-0000-0000-0000-000000000002'
  AND (public.api_resolve_provider_badge(current_setting('bt.t1')) ->> 'label') = 'Dr Bartholomew Badge'
  AND (public.api_resolve_provider_badge(current_setting('bt.t1')) ->> 'role') = 'doctor'
  AND (public.api_resolve_provider_badge(current_setting('bt.t1')) ->> 'facility_name') = 'Badgewick Family Clinic',
  '(5) T-04-38 resolve returns the provider''s minimal identity + grantee_user_id for the grant'
);

-- 6. The resolve projection carries NO contact/PHI key (minimal projection, like …0045).
SELECT ok(
  NOT (public.api_resolve_provider_badge(current_setting('bt.t1')) ? 'email')
  AND NOT (public.api_resolve_provider_badge(current_setting('bt.t1')) ? 'phone')
  AND NOT (public.api_resolve_provider_badge(current_setting('bt.t1')) ? 'cnic'),
  '(6) T-04-38 the resolve projection never carries contact/PHI'
);

-- 7. An unknown token resolves to nothing.
SELECT is(
  (public.api_resolve_provider_badge('no-such-badge-token') ->> 'found')::boolean,
  false,
  '(7) an unknown token resolves to nothing (found=false)'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (C) Rotation — as the DOCTOR; the OLD token must stop resolving (T-04-52)
-- ══════════════════════════════════════════════════════════════════════════════
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"b7000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- Stash the rotated token.
SELECT set_config('bt.t2', public.api_regenerate_provider_badge_token(), true);

-- 8. Rotation yields a DIFFERENT token.
SELECT isnt(
  current_setting('bt.t2'),
  current_setting('bt.t1'),
  '(8) T-04-52 api_regenerate_provider_badge_token yields a new, different token'
);

RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"b7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 9. The OLD token no longer resolves (a copied/compromised badge is retired on rotation).
SELECT is(
  (public.api_resolve_provider_badge(current_setting('bt.t1')) ->> 'found')::boolean,
  false,
  '(9) T-04-52 the OLD token stops resolving after rotation'
);

-- 10. The NEW token resolves to the same provider.
SELECT is(
  public.api_resolve_provider_badge(current_setting('bt.t2')) ->> 'grantee_user_id',
  'b7000000-0000-0000-0000-000000000002',
  '(10) the NEW token resolves to the same provider'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (D) Authorization + account-existence — a patient has no badge; a pending owner disappears
-- ══════════════════════════════════════════════════════════════════════════════

-- 11. A PATIENT caller cannot issue a provider badge (still in the patient context).
SELECT throws_ok(
  $$SELECT public.api_get_my_provider_badge()$$,
  'P0001',
  'not_authorized',
  '(11) a patient caller cannot issue a provider badge (provider-only)'
);

-- Flip the badge owner to status='pending' INSIDE this transaction (T-04-38).
RESET ROLE;
UPDATE authz.user_coarse_roles SET status = 'pending'
WHERE user_id = 'b7000000-0000-0000-0000-000000000002';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"b7000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

-- 12. A token whose owner is no longer an ACTIVE clinical provider resolves to nothing.
SELECT is(
  (public.api_resolve_provider_badge(current_setting('bt.t2')) ->> 'found')::boolean,
  false,
  '(12) T-04-38 a token whose owner is pending/inactive resolves to nothing'
);

-- ══════════════════════════════════════════════════════════════════════════════
-- (E) Rate limit — the trip MUST be the LAST RPC call
-- ══════════════════════════════════════════════════════════════════════════════
-- Restore the owner to active (so the gate passes and the rate limit is the thing that trips),
-- and pin the caller's rotation counter at the cap inside a live window.
RESET ROLE;
UPDATE authz.user_coarse_roles SET status = 'active'
WHERE user_id = 'b7000000-0000-0000-0000-000000000002';
UPDATE authz.provider_badge_rotation_rate_limit
SET call_count = 10, window_start = now()
WHERE user_id = 'b7000000-0000-0000-0000-000000000002';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"b7000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

-- 13. The rotation beyond the 10/rolling-hour cap raises rate_limited.
SELECT throws_ok(
  $$SELECT public.api_regenerate_provider_badge_token()$$,
  'P0001',
  'rate_limited',
  '(13) T-04-52 the rotation beyond the 10/rolling-hour cap raises rate_limited'
);

SELECT * FROM finish();

ROLLBACK;
