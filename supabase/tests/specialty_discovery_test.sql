-- ════════════════════════════════════════════════════════════════════════════
-- Phase-7 Scheduling & Atomic Booking — SPECIALTY CATALOGUE + THE THREE
-- DISCOVERY PATHS (APPT-01 / D7-09 / D7-10 / D7-40) · FLIPPED by plan 07-09.
-- ════════════════════════════════════════════════════════════════════════════
-- STATUS: LIVE. Created as a SKIP-GATED stub in Plan 07-01 (Wave 0) before the
-- catalogue existed; the single `skip` it carried was an UNRUN check reporting
-- NOTHING (M-025), and plan 07-09 replaces it with the 34 assertions below.
--
-- ── WHY THIS IS ITS OWN FILE (07-VALIDATION.md is explicit) ─────────────────
-- So 07-09 never APPENDs to a same-wave sibling's file. 07-05 also lands in
-- wave 4 and owns appointment_booking_test.sql; two plans editing one suite in
-- one wave is how a plan count and its assertions rot apart.
--
-- ── THE ONE QUESTION THAT DISCRIMINATES (M-017) ─────────────────────────────
-- "Only bookable specialties surface to patients" names a MECHANISM. Confirming
-- the is_bookable column EXISTS is transcription. Rows (2) and (5) are the pair
-- that actually discriminates: the gate is TRUE for a clinical subject and
-- FALSE for a basic-science one, and a specialty the gate excludes returns ZERO
-- discovery hits even though the row exists and matches its display name
-- EXACTLY — because the PMDC Appendix III list this catalogue is READ out of
-- (07-SPECIALTY-SOURCE.md, D7-40) contains both, and a gate that is TRUE for
-- everything is not a gate. Row (8) asks the same question of
-- `taking_appointments`: TRUE for a doctor who publishes hours, FALSE for an
-- equally real, equally active doctor at the same clinic who does not.
--
-- ── DATA GATE (M-001 / the Phase-4 precedent) ───────────────────────────────
-- The project forbids inventing codes. Row (1) proves every catalogue row
-- carries its PMDC source locator and that snomed_code is NULL everywhere
-- (DF-98). Row (3) proves something stronger: every stored code is
-- REPRODUCIBLE from the regulation's own wording by the derivation function, so
-- a hand-typed code could not survive here — it would not equal its own
-- derivation. Row (15) closes the runtime half: no client can insert one.
-- Do not let a future edit introduce a fabricated code to make an assertion
-- convenient — the fixtures below derive every code they use.
--
-- ── M-003: TEST THE BYPASS, NOT THE MECHANICS OF THE ALLOWED PATH ───────────
-- Rows (14) and (15) enumerate the OTHER doors into both new tables — INSERT,
-- UPDATE and DELETE, because a table with two shut and one open is still
-- client-writable — and prove each is shut BEHAVIOURALLY, as a real
-- `authenticated` client, rather than by reading the policy text. Row (16) is
-- the T-07-28 elevation (one doctor editing a colleague's record) and row (17)
-- is the admin branch's facility scope: a globally-evaluated staff.manage check
-- would have admitted the out-of-facility admin, so the REFUSAL is asserted
-- alongside the same-facility SUCCESS in row (18).
--
-- ── SCOPING (M-038, the lesson 07-05 paid for, applied in both directions) ───
-- • The audit assertion in row (13) is scoped to THIS suite's own actor uid. A
--   DB-wide "no unexpected audit row" probe is green on a pristine `db reset`
--   and RED the moment any sibling harness legitimately runs, because
--   authz.audit_log is append-only by design.
-- • Every COUNT below is scoped to this suite's own fixtures, and the fixture
--   doctors deliberately carry specialties the dev seed does NOT use
--   (Dermatology / Nephrology / Cardiology vs the seed's Family Medicine +
--   Pediatrics). `supabase test db` runs against the SEEDED local database but
--   `--linked` runs against cloud, where `db push` never applies seed.sql — an
--   assertion that counted the seeded Dev Doctor would be green locally and RED
--   on the cloud pass, for a reason that has nothing to do with the code.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(34);

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures (self-contained → cloud-portable). Prefixes 5b…/f5…/c5…/b5…/d5…
--   5b…01  DOCTOR A "Ayesha Qureshi" — 'doctor' at f5…01, practitioner c5…01,
--          PUBLISHES HOURS. Carries TWO specialties (Dermatology primary +
--          Nephrology) so "multi-valued" is exercised rather than asserted.
--   5b…02  DOCTOR B "Bilal Qureshi" — 'doctor' at f5…01, practitioner c5…02,
--          Cardiology, NO availability. An equally real, equally active doctor:
--          the FALSE half of row (8) and the refused actor in row (16). The
--          shared surname is what lets one query address exactly this pair.
--   5b…03  PATIENT — the ordinary discovery caller. Every discovery assertion
--          runs as this account, never as a privileged one.
--   5b…04  CLINIC ADMIN at f5…01 — holds staff.manage AND shares a facility
--          with the targets, so authz.can_admin_user is TRUE for them.
--   5b…05  PENDING DOCTOR at f5…01 with NO practitioners row — the onboarding
--          case row (18) covers.
--   5b…06  CLINIC ADMIN AT ANOTHER FACILITY (f5…02) — holds staff.manage but
--          shares NO facility with the targets. The M-017 discriminator, row (17).
--   f5…01  'Specialty Test Clinic'   f5…02  'Specialty Other Clinic'
-- INSERT INTO auth.users fires authz.on_signup → a patient/active coarse role
-- plus a profiles row from raw_user_meta_data.display_name; the coarse roles are
-- then set explicitly below (the provider_badge_test idiom).
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email, raw_user_meta_data) VALUES
  ('00000000-0000-0000-0000-000000000000','5b000000-0000-0000-0000-000000000001','authenticated','authenticated','spec_doc_a@test.wumi','{"display_name":"Ayesha Qureshi"}'),
  ('00000000-0000-0000-0000-000000000000','5b000000-0000-0000-0000-000000000002','authenticated','authenticated','spec_doc_b@test.wumi','{"display_name":"Bilal Qureshi"}'),
  ('00000000-0000-0000-0000-000000000000','5b000000-0000-0000-0000-000000000003','authenticated','authenticated','spec_patient@test.wumi','{"display_name":"Spec Patient"}'),
  ('00000000-0000-0000-0000-000000000000','5b000000-0000-0000-0000-000000000004','authenticated','authenticated','spec_admin@test.wumi','{"display_name":"Spec Admin"}'),
  ('00000000-0000-0000-0000-000000000000','5b000000-0000-0000-0000-000000000005','authenticated','authenticated','spec_pending_doc@test.wumi','{"display_name":"Chaudhry Pending"}'),
  ('00000000-0000-0000-0000-000000000000','5b000000-0000-0000-0000-000000000006','authenticated','authenticated','spec_otheradmin@test.wumi','{"display_name":"Other Admin"}');

UPDATE authz.user_coarse_roles SET role = 'doctor'
  WHERE user_id IN ('5b000000-0000-0000-0000-000000000001','5b000000-0000-0000-0000-000000000002');
UPDATE authz.user_coarse_roles SET role = 'clinic_admin'
  WHERE user_id IN ('5b000000-0000-0000-0000-000000000004','5b000000-0000-0000-0000-000000000006');
UPDATE authz.user_coarse_roles SET role = 'doctor', status = 'pending', requested_role = 'doctor'
  WHERE user_id = '5b000000-0000-0000-0000-000000000005';

INSERT INTO public.facilities (id, name, type) VALUES
  ('f5000000-0000-0000-0000-000000000001','Specialty Test Clinic','clinic'),
  ('f5000000-0000-0000-0000-000000000002','Specialty Other Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('5b000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001','doctor'),
  ('5b000000-0000-0000-0000-000000000002','f5000000-0000-0000-0000-000000000001','doctor'),
  ('5b000000-0000-0000-0000-000000000004','f5000000-0000-0000-0000-000000000001','clinic_admin'),
  ('5b000000-0000-0000-0000-000000000005','f5000000-0000-0000-0000-000000000001','doctor'),
  ('5b000000-0000-0000-0000-000000000006','f5000000-0000-0000-0000-000000000002','clinic_admin');

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('c5000000-0000-0000-0000-000000000001','5b000000-0000-0000-0000-000000000001','Ayesha','Qureshi'),
  ('c5000000-0000-0000-0000-000000000002','5b000000-0000-0000-0000-000000000002','Bilal','Qureshi');
-- Deliberately NO practitioners row for 5b…05 — row (18) proves the admin path creates it.

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date)
VALUES ('b5000000-0000-0000-0000-000000000001','5b000000-0000-0000-0000-000000000003',
        authz.issue_app_id(),'Spec','Patient','female','1994-05-02');

-- Doctor A publishes hours every weekday; doctor B publishes none. effective_from is far in the
-- past and effective_to is NULL, so the rule is live whatever day this suite runs (M-027).
INSERT INTO public.practitioner_availability
  (id, practitioner_id, organization_id, weekday, starts_at_local, ends_at_local,
   slot_minutes, effective_from, effective_to, active)
SELECT ('d5000000-0000-0000-0000-00000000000' || wd::text)::uuid,
       'c5000000-0000-0000-0000-000000000001','f5000000-0000-0000-0000-000000000001',
       wd::smallint, time '09:00', time '13:00', 30, date '2020-01-01', NULL, true
FROM generate_series(0, 6) AS wd;

-- Codes are DERIVED here too (M-001): a fixture cannot drift from the catalogue by a typo, and a
-- catalogue rename fails LOUDLY on the FK instead of silently seeding nothing.
INSERT INTO public.practitioner_specialties (practitioner_id, specialty_code, is_primary)
VALUES
  ('c5000000-0000-0000-0000-000000000001', authz.pmdc_specialty_code('Dermatology'), true),
  ('c5000000-0000-0000-0000-000000000001', authz.pmdc_specialty_code('Nephrology'),  false),
  ('c5000000-0000-0000-0000-000000000002', authz.pmdc_specialty_code('Cardiology'),  true);

-- ════════════════════════════════════════════════════════════════════════════
-- (1) PROVENANCE — every row cites the document; snomed_code is empty (DF-98);
--     "Public Health" is deduped to ONE row that still records BOTH printed
--     ordinals, so the dedup is auditable rather than looking like a slip.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  ARRAY[
    (SELECT count(*)::int FROM public.specialties),
    (SELECT count(*)::int FROM public.specialties
      WHERE position('pmdc.pk/Documents/law/Approved' in source) = 0 AND source <> 'PMDC approval'),
    (SELECT count(*)::int FROM public.specialties WHERE snomed_code IS NOT NULL),
    (SELECT count(*)::int FROM public.specialties WHERE display = 'Public Health'),
    (SELECT count(*)::int FROM public.specialties
      WHERE display = 'Public Health'
        AND position('basic subjects #13' in source) > 0
        AND position('basic subjects #19' in source) > 0)
  ],
  ARRAY[57, 0, 0, 1, 1],
  '(1) D7-40 provenance: all 57 catalogue rows carry a PMDC Appendix III source locator, ZERO '
  'carry a populated snomed_code (DF-98 reserved-and-empty), and "Public Health" — printed TWICE '
  'by the source — is ONE row whose own source still records BOTH ordinals (#13 and #19)');

-- ════════════════════════════════════════════════════════════════════════════
-- (2) M-017 — THE is_bookable GATE DISCRIMINATES. Named subjects on both sides,
--     plus both population counts: a gate TRUE for every row is not a gate.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  ARRAY[
    (SELECT is_bookable FROM public.specialties WHERE display = 'Pediatrics'),
    (SELECT is_bookable FROM public.specialties WHERE display = 'Anatomy'),
    (SELECT is_bookable FROM public.specialties WHERE display = 'Clinical Oncology'),
    (SELECT count(*) > 0 FROM public.specialties WHERE is_bookable),
    (SELECT count(*) > 0 FROM public.specialties WHERE NOT is_bookable)
  ],
  ARRAY[true, false, true, true, true],
  '(2) D7-10 the is_bookable gate DISCRIMINATES: TRUE for the clinical subject Pediatrics, FALSE '
  'for the basic-science subject Anatomy, TRUE for Clinical Oncology (clinical despite PMDC '
  'printing it in the BASIC list) — and BOTH populations are non-empty, so it is a real gate and '
  'not a column that happens to be TRUE everywhere (M-017)');

SELECT is(
  ARRAY[
    (SELECT count(*) FILTER (WHERE is_bookable)::int FROM public.specialties),
    (SELECT count(*) FILTER (WHERE NOT is_bookable)::int FROM public.specialties)
  ],
  ARRAY[40, 17],
  '(2b) …and the split is exactly 40 bookable / 17 not — 39 clinical subjects plus Clinical '
  'Oncology — so a rule change that quietly widened or narrowed bookability turns this RED');

-- ════════════════════════════════════════════════════════════════════════════
-- (3) NO CODE IS HAND-AUTHORABLE (M-001, the strong form). Every stored code
--     equals its own derivation from its own display: the catalogue is
--     REPRODUCIBLE from the regulation's wording, so a code typed by hand would
--     have to coincidentally equal the slug function's output to survive.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT count(*)::int FROM public.specialties s
    WHERE s.code IS DISTINCT FROM authz.pmdc_specialty_code(s.display)),
  0,
  '(3) M-001: every one of the 57 codes is reproducible from its own display by '
  'authz.pmdc_specialty_code — the catalogue is DERIVED from the regulation''s wording, so there '
  'is no code anyone could have mistyped');

-- ════════════════════════════════════════════════════════════════════════════
-- DISCOVERY — every assertion below runs as the PATIENT (5b…03), the real caller.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5b000000-0000-0000-0000-000000000003","role":"authenticated"}', true);

-- ════════════════════════════════════════════════════════════════════════════
-- (4) MODE 1 — SPECIALTY-FIRST, on what a patient actually types. "skin
--     specialist" is an ALIAS; it shares no substring with "Dermatology", so a
--     match proves the alias path rather than a coincidence.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT ARRAY[e->>'type', e->>'code', e->>'display', e->>'alias_hint', e->>'doctor_count']
     FROM jsonb_array_elements(public.api_search_providers('skin specialist','specialty')) e),
  ARRAY['specialty','dermatology','Dermatology','skin specialist','1'],
  '(4) D7-09 mode 1 (specialty-first): a patient typing the ALIAS "skin specialist" — which is not '
  'a substring of "Dermatology" — gets the Dermatology row back, carrying the matched alias as the '
  '"also called" hint and a live count of 1 doctor taking appointments');

-- ════════════════════════════════════════════════════════════════════════════
-- (5) ONLY BOOKABLE SPECIALTIES SURFACE — the other half of the M-017 pair.
--     Each excluded query matches its display name EXACTLY and the row EXISTS
--     (proved by row 1), yet a patient sees nothing. Paired with a positive
--     control so an RPC that returned [] for everything would still fail.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  ARRAY[
    jsonb_array_length(public.api_search_providers('anatomy','specialty')),
    jsonb_array_length(public.api_search_providers('public health','specialty')),
    jsonb_array_length(public.api_search_providers('physiology','specialty')),
    jsonb_array_length(public.api_search_providers('dermatology','specialty'))
  ],
  ARRAY[0, 0, 0, 1],
  '(5) D7-10: the basic-science subjects Anatomy, Public Health and Physiology return ZERO rows to '
  'patient discovery even though each row EXISTS and matches its display EXACTLY — while the '
  'clinical subject Dermatology returns 1, so this is the filter working and not a dead RPC');

-- ════════════════════════════════════════════════════════════════════════════
-- (6) MODE 2 — PROVIDER-FIRST. Multi-valued is exercised: doctor A's TWO
--     specialties come back, PRIMARY FIRST, with the facility she works at.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT ARRAY[
     e->>'type',
     e->>'label',
     e->'specialties'->>0,
     e->'specialties'->>1,
     jsonb_array_length(e->'specialties')::text,
     e->'organizations'->0->>'name']
     FROM jsonb_array_elements(public.api_search_providers('ayesha','provider')) e),
  ARRAY['provider','Ayesha Qureshi','Dermatology','Nephrology','2','Specialty Test Clinic'],
  '(6) D7-09 mode 2 (provider-first): a name search returns the doctor with BOTH her specialties '
  '(D7-10 multi-valued), PRIMARY first, and the clinic she publishes hours at');

-- ════════════════════════════════════════════════════════════════════════════
-- (7) MODE 3 — FACILITY-FIRST, with a real count of doctors taking appointments
--     there. Doctor B is a member of the SAME clinic but publishes no hours, so
--     a count of 1 rather than 2 is what proves the count means what it says.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT ARRAY[e->>'type', e->>'label', e->>'sublabel', e->>'doctor_count']
     FROM jsonb_array_elements(public.api_search_providers('Specialty Test','facility')) e),
  ARRAY['facility','Specialty Test Clinic','clinic','1'],
  '(7) D7-09 mode 3 (facility-first): the clinic surfaces with doctor_count = 1 — doctor B is a '
  'member of the same clinic with a specialty and a practitioner row, so a count of 2 would mean '
  'the number counts MEMBERSHIP rather than published availability');

-- ════════════════════════════════════════════════════════════════════════════
-- (8) M-017 AGAIN, ON `taking_appointments`. Two doctors identical in every way
--     discovery can see — active role, practitioner row, specialty, same clinic
--     — differing ONLY in whether they publish hours.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  ARRAY[
    (SELECT (e->>'taking_appointments')::boolean
       FROM jsonb_array_elements(public.api_search_providers('ayesha','provider')) e),
    (SELECT (e->>'taking_appointments')::boolean
       FROM jsonb_array_elements(public.api_search_providers('bilal','provider')) e)
  ],
  ARRAY[true, false],
  '(8) the taking_appointments flag DISCRIMINATES: TRUE for the doctor with an active, '
  'currently-effective availability rule and FALSE for an equally active doctor who has a '
  'practitioner row, a specialty and a facility membership but no published hours (M-017)');

-- ════════════════════════════════════════════════════════════════════════════
-- (9) SPECIALTY → ITS DOCTORS (the "tap a specialty, then pick a doctor" step).
--     Both fixture doctors match the surname query; only p_specialty_code
--     narrows it, so the parameter is proven to be a filter and not a no-op.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  ARRAY[
    jsonb_array_length(public.api_search_providers('qureshi','provider', NULL, 'dermatology')),
    jsonb_array_length(public.api_search_providers('qureshi','provider', NULL, 'cardiology')),
    jsonb_array_length(public.api_search_providers('qureshi','provider'))
  ],
  ARRAY[1, 1, 2],
  '(9) D7-09: p_specialty_code narrows the provider list to that specialty''s doctors — 1 for '
  'Dermatology, a DIFFERENT 1 for Cardiology, 2 unnarrowed — so the narrowing is a real filter '
  'and not a passthrough that happens to return everything');

-- ════════════════════════════════════════════════════════════════════════════
-- (10) THE HONEST-EMPTY CASE the UI-SPEC requires ("No doctors are taking
--      appointments in {X} yet"). A bookable specialty nobody practises must
--      report doctor_count 0 and yield an EMPTY ARRAY — never null, never an
--      error — so the client has no empty-vs-error ambiguity to guess at.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  ARRAY[
    (SELECT e->>'doctor_count'
       FROM jsonb_array_elements(public.api_search_providers('neurosurgery','specialty')) e),
    jsonb_typeof(public.api_search_providers('qureshi','provider', NULL, 'neurosurgery')),
    jsonb_array_length(public.api_search_providers('qureshi','provider', NULL, 'neurosurgery'))::text,
    jsonb_typeof(public.api_search_providers('zzzznosuchthing','specialty'))
  ],
  ARRAY['0','array','0','array'],
  '(10) the honest-empty case: a BOOKABLE specialty with no doctors reports doctor_count 0 and '
  'yields an EMPTY ARRAY, and a no-match query is likewise an array — so the UI renders "no '
  'doctors yet" from data instead of inferring it from a null');

-- ════════════════════════════════════════════════════════════════════════════
-- (11) ENUMERATION RESISTANCE (T-07-26, the `…0045` shape). A wildcard-laden
--      query is treated as LITERAL text, and a short name search is refused
--      rather than silently answered.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  ARRAY[
    jsonb_array_length(public.api_search_providers('%%%','specialty')),
    jsonb_array_length(public.api_search_providers('%%%','provider')),
    jsonb_array_length(public.api_search_providers('___','facility'))
  ],
  ARRAY[0, 0, 0],
  '(11) T-07-26: LIKE metacharacters are ESCAPED — "%%%" and "___" match NOTHING in all three '
  'modes, where unescaped each would have matched every row in the directory. (A bare "%" is not '
  'used for the provider branch because it never gets that far: it is one character, so (11b) '
  'refuses it first.)');

SELECT throws_ok(
  $$SELECT public.api_search_providers('qu','provider')$$,
  'P0001', 'query_too_short',
  '(11b) T-07-26: a 2-character provider-name search is REFUSED, so prefix-enumeration of the '
  'doctor directory cannot start (the `…0045:159` minimum)');

-- ════════════════════════════════════════════════════════════════════════════
-- (12) THE PROJECTION LEAKS NO PHI (T-07-26). Asserted against the ACTUAL
--      returned payload text in all three modes — not against the SELECT list,
--      which is what a reader would check and a refactor would silently change.
-- ════════════════════════════════════════════════════════════════════════════
SELECT is(
  (SELECT count(*)::int
     FROM (VALUES
       (public.api_search_providers('', 'specialty')::text),
       (public.api_search_providers('', 'provider')::text),
       (public.api_search_providers('', 'facility')::text),
       (public.api_search_providers('qureshi','provider')::text)
     ) AS p(payload)
    WHERE position('spec_doc_a@test.wumi' in lower(p.payload)) > 0
       OR position('spec_doc_b@test.wumi' in lower(p.payload)) > 0
       OR position('@test.wumi'           in lower(p.payload)) > 0
       OR position('cnic'                 in lower(p.payload)) > 0),
  0,
  '(12) T-07-26: NONE of the three modes'' payloads contain either doctor''s email address, any '
  '@test.wumi address at all, or the string "cnic" — the projection carries name/specialty/clinic '
  'labels only, checked against the real returned text');

RESET ROLE;

-- ════════════════════════════════════════════════════════════════════════════
-- (13) THE CAPTURE RPC, SELF PATH: a doctor replaces her own specialty set
--      WHOLESALE (the dropped codes really disappear), exactly one primary
--      survives, and ONE audit row naming her is written.
--      Scoped to this actor's uid (M-038) — never a DB-wide audit probe.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5b000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT lives_ok(
  $$SELECT public.api_set_practitioner_specialties(
      NULL, ARRAY['urology','cardiology'], 'cardiology')$$,
  '(13-pre) the doctor''s own capture call succeeds (the SELF addressing mode: no practitioner id, '
  'no target user — she is the subject)');

RESET ROLE;

SELECT is(
  ARRAY[
    (SELECT string_agg(ps.specialty_code, ',' ORDER BY ps.specialty_code)
       FROM public.practitioner_specialties ps
      WHERE ps.practitioner_id = 'c5000000-0000-0000-0000-000000000001'),
    (SELECT string_agg(ps.specialty_code, ',')
       FROM public.practitioner_specialties ps
      WHERE ps.practitioner_id = 'c5000000-0000-0000-0000-000000000001' AND ps.is_primary),
    (SELECT count(*)::text FROM authz.audit_log al
      WHERE al.actor_uid = '5b000000-0000-0000-0000-000000000001'
        AND al.table_name = 'practitioner_specialties')
  ],
  ARRAY['cardiology,urology','cardiology','1'],
  '(13) the SELF capture path REPLACES the whole set — the previously-held dermatology and '
  'nephrology rows are GONE, exactly one primary remains, and ONE authz.audit_log row scoped to '
  'this actor records it (the RPC is the join table''s only writer, so that row is the whole trail)');

-- ════════════════════════════════════════════════════════════════════════════
-- (14) M-003 BYPASS — public.practitioner_specialties. Enumerate the OTHER
--      doors and prove each is shut, behaviourally, as a real client. The
--      doctor below OWNS the row she attacks, so these are the write BOUNDARY
--      failing, not authority: RLS would let her read it, and she still cannot
--      write it by any route except the RPC.
--
--      ⚠ WHICH WALL EACH ROW ACTUALLY PINS — MEASURED, not assumed (2026-07-28,
--      by re-GRANTing INSERT/UPDATE/DELETE on the table and re-running):
--        • (14b) and (14c) went RED. For UPDATE and DELETE the GRANT is the ONLY
--          wall — RLS with no matching policy silently affects ZERO ROWS rather
--          than raising, so nothing is thrown and throws_ok fails. These two
--          rows are what pin the REVOKE.
--        • (14) stayed GREEN, because INSERT has TWO walls: with the grant open,
--          the absent INSERT policy still RAISEs 42501. So (14) asserts the
--          OUTCOME ("a client cannot insert") rather than one mechanism — which
--          is the right thing for a boundary test to assert, but it is stated
--          here so nobody reads it as proof of the GRANT.
--      The same asymmetry applies to rows (15)/(15b)/(15c) on the catalogue.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"5b000000-0000-0000-0000-000000000001","role":"authenticated"}', true);

SELECT is(
  ARRAY[
    (SELECT count(*)::int FROM public.practitioner_specialties ps
      WHERE ps.practitioner_id IN ('c5000000-0000-0000-0000-000000000001',
                                   'c5000000-0000-0000-0000-000000000002')),
    (SELECT count(*)::int FROM public.specialties)
  ],
  ARRAY[3, 57],
  '(14-pre) the client CAN READ both tables (this suite''s 3 join rows and all 57 catalogue rows '
  'are visible) — so every refusal below is the WRITE door being shut, not the table being '
  'invisible to this caller');

SELECT throws_ok(
  $$INSERT INTO public.practitioner_specialties (practitioner_id, specialty_code)
    VALUES ('c5000000-0000-0000-0000-000000000001','urology')$$,
  '42501', NULL,
  '(14) M-003: a direct client INSERT into public.practitioner_specialties is DENIED (42501, no '
  'write GRANT) — api_set_practitioner_specialties is the only writer, even for the practitioner '
  'who owns the row');

SELECT throws_ok(
  $$UPDATE public.practitioner_specialties SET is_primary = true
     WHERE practitioner_id = 'c5000000-0000-0000-0000-000000000001'$$,
  '42501', NULL,
  '(14b) M-003: a direct client UPDATE is DENIED (42501) — a doctor cannot silently promote a '
  'specialty to primary behind the RPC''s back, which would also defeat the one-primary index');

SELECT throws_ok(
  $$DELETE FROM public.practitioner_specialties
     WHERE practitioner_id = 'c5000000-0000-0000-0000-000000000001'$$,
  '42501', NULL,
  '(14c) M-003: a direct client DELETE is DENIED (42501) — the third door, checked because a '
  'table with INSERT and UPDATE shut and DELETE open is still client-writable');

-- ════════════════════════════════════════════════════════════════════════════
-- (15) M-003 BYPASS — public.specialties. The catalogue's whole integrity story
--      (a source locator per row, no invented codes) rests on clients being
--      unable to write it. An INSERT here is EXACTLY how a fabricated specialty
--      would enter the system at runtime, so it is proven, not assumed.
-- ════════════════════════════════════════════════════════════════════════════
SELECT throws_ok(
  $$INSERT INTO public.specialties (code, display, system, source)
    VALUES ('invented-specialty','Invented Specialty',
            'https://wumihealth.pk/fhir/CodeSystem/pmdc-specialty','PMDC approval')$$,
  '42501', NULL,
  '(15) M-003 / M-001: a client CANNOT insert a specialty (42501) — the seeded, source-cited '
  'catalogue is unreachable from the app, which is what makes "no fabricated code" hold at RUNTIME '
  'and not merely inside the migration');

SELECT throws_ok(
  $$UPDATE public.specialties SET is_bookable = true WHERE code = 'anatomy'$$,
  '42501', NULL,
  '(15b) M-003: a client CANNOT flip is_bookable (42501) — otherwise the D7-10 discovery gate '
  'would be client-editable and rows (2) and (5) would prove nothing at runtime');

SELECT throws_ok(
  $$DELETE FROM public.specialties WHERE code = 'anatomy'$$,
  '42501', NULL,
  '(15c) M-003: a client CANNOT delete a catalogue row (42501) — the third door');

-- ════════════════════════════════════════════════════════════════════════════
-- (16) T-07-28 ELEVATION: one doctor setting ANOTHER doctor's specialties.
--      Doctor B is active, a real practitioner, and a colleague at the same
--      clinic — every ingredient present except authority.
-- ════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"5b000000-0000-0000-0000-000000000002","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_set_practitioner_specialties(
      'c5000000-0000-0000-0000-000000000001', ARRAY['urology'])$$,
  'P0001', 'not_authorized',
  '(16) T-07-28: an ACTIVE doctor at the SAME clinic is REFUSED when setting a colleague''s '
  'specialties — being a real practitioner is not authority over another practitioner''s record');

-- ════════════════════════════════════════════════════════════════════════════
-- (17) M-017 ON THE ADMIN BRANCH: staff.manage alone is not enough — the admin
--      must also share a facility with the target (authz.can_admin_user). The
--      REFUSAL here and the SUCCESS in (18) are the pair that discriminates; a
--      globally-evaluated permission check would have admitted BOTH admins.
-- ════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"5b000000-0000-0000-0000-000000000006","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_set_practitioner_specialties(
      'c5000000-0000-0000-0000-000000000001', ARRAY['urology'])$$,
  'P0001', 'not_authorized',
  '(17) M-017: a clinic admin who HOLDS staff.manage but belongs to a DIFFERENT facility is '
  'REFUSED — the authority is can_admin_user (a shared facility), not a global permission check');

-- ════════════════════════════════════════════════════════════════════════════
-- (18) THE ADMIN APPROVE-WITH-ROLE CAPTURE PATH — the only point in the product
--      where a doctor's declared specialties can actually be RECORDED at
--      onboarding, because at sign-up there is no session and no practitioners
--      row. The target is the PENDING doctor who has no practitioner row, so
--      this also proves the resolve-or-create limb (the `…0066:154` idiom).
-- ════════════════════════════════════════════════════════════════════════════
SELECT set_config('request.jwt.claims',
  '{"sub":"5b000000-0000-0000-0000-000000000004","role":"authenticated"}', true);

SELECT is(
  (SELECT ARRAY[
     (r->>'practitioner_created'),
     (r->'specialties'->0->>'code'),
     (r->'specialties'->0->>'is_primary'),
     jsonb_array_length(r->'specialties')::text]
   FROM (SELECT public.api_set_practitioner_specialties(
                  NULL,
                  ARRAY['otorhinolaryngology-ent','pain-medicine'],
                  'otorhinolaryngology-ent',
                  '5b000000-0000-0000-0000-000000000005') AS r) x),
  ARRAY['true','otorhinolaryngology-ent','true','2'],
  '(18) the SAME-FACILITY admin succeeds where (17) was refused, and records the specialties for a '
  'PENDING doctor who had NO practitioners row — the row is CREATED (practitioner_created=true), '
  'both codes land and the chosen primary is first. This is what makes "captured at onboarding" '
  'real rather than a form field with nowhere to write to');

-- ════════════════════════════════════════════════════════════════════════════
-- (19) THE REFUSALS THAT MAKE SPECIALTY MANDATORY AND UNINVENTABLE. Each is a
--      distinct way a caller could otherwise weaken the attribute.
--      (19)-(19c) run as the same-facility admin, whose authority is already
--      established by (18), so each failure is the named validation and not a
--      permission check in disguise.
-- ════════════════════════════════════════════════════════════════════════════
SELECT throws_ok(
  $$SELECT public.api_set_practitioner_specialties(
      'c5000000-0000-0000-0000-000000000001', ARRAY[]::text[], NULL)$$,
  'P0001', 'specialties_required',
  '(19) D7-10: an EMPTY specialty set is REFUSED rather than silently clearing the record — '
  'specialty is a MANDATORY doctor attribute, so "none" is not a valid answer');

SELECT throws_ok(
  $$SELECT public.api_set_practitioner_specialties(
      'c5000000-0000-0000-0000-000000000001', ARRAY['cardiology','made-up-specialty'])$$,
  'P0001', 'unknown_specialty_code: made-up-specialty',
  '(19b) M-001: an unrecognised code is REFUSED BY NAME and nothing is written — a client cannot '
  'introduce a specialty by simply sending one, and the error names exactly which code failed');

SELECT throws_ok(
  $$SELECT public.api_set_practitioner_specialties(
      'c5000000-0000-0000-0000-000000000001', ARRAY['cardiology'], 'urology')$$,
  'P0001', 'primary_not_in_set',
  '(19c) a primary that is not in the submitted set is REFUSED — otherwise a doctor could carry a '
  'primary specialty they do not hold');

-- The patient targets HERSELF, so authority passes trivially (the self branch) and the refusal can
-- only be the doctor check — which is also what stops the resolve-or-create limb minting a
-- practitioner row for a patient account.
SELECT set_config('request.jwt.claims',
  '{"sub":"5b000000-0000-0000-0000-000000000003","role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_set_practitioner_specialties(NULL, ARRAY['cardiology'])$$,
  'P0001', 'target_not_doctor',
  '(19d) a PATIENT calling the capture RPC for herself — where the authority check trivially '
  'passes — is REFUSED as not-a-doctor, so the resolve-or-create limb can never mint a '
  'practitioner row for a patient account');

RESET ROLE;

-- Read RLS-BYPASSED on purpose: as the patient, p_practitioners_select hides every row she does
-- not own, so a count run in her session would be 0 whether or not the row exists — an assertion
-- that cannot go RED is not an assertion (M-025).
SELECT is(
  (SELECT count(*)::int FROM public.practitioners p
    WHERE p.user_id = '5b000000-0000-0000-0000-000000000003'),
  0,
  '(19e) …and no practitioners row was created for her as a side effect — the refusal happens '
  'BEFORE the resolve-or-create, which is the part that would have been silently damaging');

-- ════════════════════════════════════════════════════════════════════════════
-- (20) THE HEADER GATE ON BOTH RPCs — an unauthenticated caller gets nothing.
--      `authenticated` role with a jwt carrying no `sub` is exactly what an
--      unauthenticated PostgREST request looks like to the function.
-- ════════════════════════════════════════════════════════════════════════════
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"role":"authenticated"}', true);

SELECT throws_ok(
  $$SELECT public.api_search_providers('anything','specialty')$$,
  'P0001', 'not_authenticated',
  '(20) the discovery RPC refuses an unauthenticated caller (not_authenticated) — the provider '
  'directory is not a public endpoint');

SELECT throws_ok(
  $$SELECT public.api_set_practitioner_specialties(NULL, ARRAY['cardiology'])$$,
  'P0001', 'not_authenticated',
  '(20b) …and so does the capture RPC');

SELECT throws_ok(
  $$SELECT public.api_search_providers('anything','no-such-mode')$$,
  'P0001', 'not_authenticated',
  '(20c) …and the auth gate runs BEFORE the mode validation, so an unauthenticated caller cannot '
  'even learn which discovery modes exist');

RESET ROLE;

SELECT * FROM finish();

ROLLBACK;
