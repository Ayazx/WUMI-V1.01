-- ════════════════════════════════════════════════════════════════════════════
-- Phase-7 Scheduling & Atomic Booking — THE REMINDER SERVER HALF
-- (APPT-03 / D7-22 / D7-23 / D7-24 / D7-25).
-- ════════════════════════════════════════════════════════════════════════════
-- STATUS: GREENED by plan 07-10 (wave 6). The seven Wave-0 skip rows are now real
-- assertions; 07-10 appended 24 more, so plan(7) became plan(31). Plan 07-17
-- (wave 8) then FLIPPED row (10) from a pinned GAP to the fixed behaviour and
-- appended (32)-(33), so plan(31) became plan(33). ZERO skipped rows remain in
-- this file — and repo-wide, because these seven were the last.
--
-- ── WHAT 07-17 CHANGED HERE, AND WHY ROW (10) WAS UPDATED RATHER THAN DELETED ─
-- Row (10) PINNED DF-110: a dependent booked by proxy (D7-08) has no account of
-- their own, `…0121` resolved the recipient as `patients.user_id`, and so the
-- appointment produced NO reminder at any lead. The founder directed that gap
-- fixed inside Phase 7, so `…0123` resolves the recipient through
-- `authz.patient_notice_recipient` — the patient's own account, else their
-- ACTIVE proxy. Deleting the row would have deleted the only assertion about
-- that path; it now asserts the NEW behaviour with its ORIGINAL premise intact
-- (`patients.user_id` is still NULL), so it still discriminates the proxy path
-- from "the fixture quietly grew an account".
--
-- ── THE PROPERTY THIS FILE PROTECTS ─────────────────────────────────────────
-- A `*/5` cron tick re-runs over the same due window roughly twelve times an
-- hour. Every notification produced by `…0121` is therefore gated on a CLAIM —
-- an insert into a dedup ledger with ON CONFLICT DO NOTHING — and is written
-- only if that insert actually took a row. This suite proves the claim keys
-- work by RUNNING THE TICK TWICE and counting, never by reading the DDL.
--
-- ── WHY THE FIXTURE OFFSETS ARE WHAT THEY ARE (each one blocked by ONE guard) ─
-- `now()` is the TRANSACTION timestamp and is therefore constant for this whole
-- file, so an offset from `now()` is exact, not approximate. Every negative case
-- below is blocked by EXACTLY ONE predicate, with the other two TRUE — measured
-- against the real predicate before the fixtures were written, not reasoned
-- about afterwards (a case blocked by two guards cannot tell you which one
-- works):
--   a1 +2h    lead 180  due=T future=T fresh=T  -> WRITES        (3h default)
--   a1 +2h    lead 1440 due=T future=T fresh=F  -> blocked by the STALENESS CAP
--   a2 +20h   lead 1440 due=T future=T fresh=T  -> WRITES        (24h default)
--   a2 +20h   lead 180  due=F                   -> not yet due
--   a3 +1h30  lead 180  due=T future=T fresh=T  -> WRITES to the ACTIVE PROXY   (…0123)
--   a4 +1h    lead 90   due=T future=T fresh=T  -> WRITES        (CUSTOM lead)
--   a5 +2h    lead 180  (all three TRUE)        -> blocked ONLY by status=cancelled
--   a6 -1h    lead 180  due=T future=F fresh=T  -> blocked ONLY by the PAST guard
--   a8 +2h30  lead 180  due=T future=T fresh=T  -> blocked ONLY by an EMPTY pref
--   a9 +2h    lead 180  due=T future=T fresh=T  -> WRITES **ONCE**, to the patient's
--                                                  OWN account, though an ACTIVE proxy
--                                                  also exists                  (…0123)
--   aa +1h    lead 180  due=T future=T fresh=T  -> blocked ONLY by the relationship
--                                                  being INACTIVE               (…0123)
-- Expected total for the reminder cohort: EXACTLY FIVE rows.
-- (a9/aa live on their OWN practitioner 7c…04 so they cannot contend with the
--  offsets above for the per-practitioner `…0114` EXCLUDE.)
--
-- ── D7-24 IS TWO INDEPENDENT HALVES ─────────────────────────────────────────
-- Rows (11)-(12) are the SERVER half. The Dart-composed device-notification
-- strings are a SEPARATE, independently-failing surface with its own test,
-- `test/features/appointments/notification_text_test.dart` (07-15). Proving one
-- half says nothing about the other.
--
-- ⚠ THE NON-PHI NEEDLE IS BUILT FROM `specialties.display`, NOT FROM `aliases`,
--   AND THAT IS A MEASURED CHOICE (M-025's false-RED limb). All 57 seeded
--   `display` values were checked against the three real titles: zero matches.
--   The `aliases` array, however, contains the three-letter `ent`, which is a
--   substring of "Appointm-ent- reminder" — an alias-based needle would report a
--   PHI leak that does not exist, forever. Do not "improve" this needle by
--   adding aliases to it.
--
-- ── HOW THE DIGEST HOUR IS PROBED WITHOUT A WALL-CLOCK DEPENDENCY (M-027) ────
-- `provider_digest_tick` takes the digest hour as a parameter precisely so the
-- gate is testable at any time of day. `time '24:00:00'` is a legal PostgreSQL
-- value and is strictly GREATER than every possible time-of-day (measured on
-- this stack), and `time '00:00:00'` is less than or equal to every one. So
-- tick(24:00) is a deterministic "not yet" and tick(00:00) a deterministic
-- "already" — on any clock, in any zone, including the cloud run.
--
-- ── WHY EVERY COUNT IS COHORT-SCOPED (M-038, the 07-05 lesson) ──────────────
-- A probe WIDER than its claim is a false-RED generator: an assertion scoped to
-- the whole database is green on a pristine reset and RED the moment a sibling
-- harness legitimately commits rows. `…0121` also schedules a LIVE `*/5` job on
-- this database, so `public.notifications` can genuinely gain rows while this
-- file runs. Every count below is therefore scoped to THIS file's own fixture
-- ids, never to a bare `count(*)`.
--
-- Transaction-wrapped (BEGIN/ROLLBACK) → safe on cloud via `supabase test db --linked`.
-- ════════════════════════════════════════════════════════════════════════════

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;

SELECT plan(33);

-- ════════════════════════════════════════════════════════════════════════════
-- Fixtures. Prefixes 7a…(users) 7f…(facilities) 7c…(practitioners)
--           7b…(patients) 7e…(appointments).
--
--   REMINDER COHORT   — practitioner 7c…03 at facility 7f…03, appointments 7e…a*.
--   PROVIDER COHORT   — practitioners 7c…01 / 7c…02 at facilities 7f…01 / 7f…02,
--                       appointments 7e…b*.
--   The two cohorts use DISJOINT practitioners on purpose: the `…0114` EXCLUDE
--   constraint is per-practitioner and zone-blind, so mixing absolute offsets
--   (`now() + 2h`) with facility-local wall times (`today 09:00 PKT`) on one
--   practitioner would collide unpredictably depending on the hour of the run.
--
--   INSERT INTO auth.users fires authz.on_signup → user_coarse_roles
--   status='active', so authz.is_active() passes with no extra setup.
-- ════════════════════════════════════════════════════════════════════════════
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000001','authenticated','authenticated','rem_pat1@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000002','authenticated','authenticated','rem_pat2@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000004','authenticated','authenticated','rem_pat4@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000005','authenticated','authenticated','rem_pat5@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000006','authenticated','authenticated','rem_pat6@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000007','authenticated','authenticated','rem_pat7@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000008','authenticated','authenticated','rem_pat8@test.wumi'),
  -- 07-17 (…0123 / DF-110): the GUARDIAN who is the active proxy for 7b…03 and 7b…09 and the
  -- INACTIVE former proxy for 7b…10; the dependent 7b…09's OWN account; and 7c…04's user.
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000009','authenticated','authenticated','rem_guardian@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000010','authenticated','authenticated','rem_claimed@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000014','authenticated','authenticated','rem_doc4@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000011','authenticated','authenticated','rem_doc1@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000012','authenticated','authenticated','rem_doc2@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','7a000000-0000-0000-0000-000000000013','authenticated','authenticated','rem_doc3@test.wumi');

-- Distinctive multi-syllable names, so the non-PHI needle in row (12) is a real
-- search and not a match against a common word.
INSERT INTO public.facilities (id, name, timezone) VALUES
  ('7f000000-0000-0000-0000-000000000001','Reminder Test Cardiology Clinic','Asia/Karachi'),
  ('7f000000-0000-0000-0000-000000000002','Reminder Test Riverside Hospital','Asia/Karachi'),
  ('7f000000-0000-0000-0000-000000000003','Reminder Test Northgate Polyclinic','Asia/Karachi');

-- 7c…01's user is a member of BOTH 7f…01 and 7f…02 — the two-facility digest (18).
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('7a000000-0000-0000-0000-000000000011','7f000000-0000-0000-0000-000000000001','doctor'),
  ('7a000000-0000-0000-0000-000000000011','7f000000-0000-0000-0000-000000000002','doctor'),
  ('7a000000-0000-0000-0000-000000000012','7f000000-0000-0000-0000-000000000001','doctor'),
  ('7a000000-0000-0000-0000-000000000013','7f000000-0000-0000-0000-000000000003','doctor');

INSERT INTO public.practitioners (id, user_id, given_name, family_name) VALUES
  ('7c000000-0000-0000-0000-000000000001','7a000000-0000-0000-0000-000000000011','Farrukh','Zulfiqar'),
  ('7c000000-0000-0000-0000-000000000002','7a000000-0000-0000-0000-000000000012','Nadia','Bhattacharya'),
  ('7c000000-0000-0000-0000-000000000003','7a000000-0000-0000-0000-000000000013','Imtiaz','Qureshi'),
  -- 07-17: a4th practitioner so the two NEW appointments below contend with nothing.
  ('7c000000-0000-0000-0000-000000000004','7a000000-0000-0000-0000-000000000014','Sanober','Jatoi');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('7b000000-0000-0000-0000-000000000001','7a000000-0000-0000-0000-000000000001',authz.issue_app_id(),'Mehrunnisa','Chaudhry','female','1990-03-04'),
  ('7b000000-0000-0000-0000-000000000002','7a000000-0000-0000-0000-000000000002',authz.issue_app_id(),'Shahzeb','Kiyani','male','1985-07-19'),
  -- 7b…03 has NO account at all (a dependent booked by proxy, D7-08) — row (10).
  ('7b000000-0000-0000-0000-000000000003',NULL,                                  authz.issue_app_id(),'Rukhsana','Bugti','female','2016-01-22'),
  ('7b000000-0000-0000-0000-000000000004','7a000000-0000-0000-0000-000000000004',authz.issue_app_id(),'Tehmina','Warraich','female','1978-11-30'),
  ('7b000000-0000-0000-0000-000000000005','7a000000-0000-0000-0000-000000000005',authz.issue_app_id(),'Adnan','Soomro','male','1996-05-08'),
  ('7b000000-0000-0000-0000-000000000006','7a000000-0000-0000-0000-000000000006',authz.issue_app_id(),'Yasmeen','Marwat','female','1965-09-14'),
  ('7b000000-0000-0000-0000-000000000007','7a000000-0000-0000-0000-000000000007',authz.issue_app_id(),'Kamran','Lashari','male','1988-02-02'),
  ('7b000000-0000-0000-0000-000000000008','7a000000-0000-0000-0000-000000000008',authz.issue_app_id(),'Sitara','Panhwar','female','1999-12-25'),
  -- 07-17 (…0123). 7b…09 is a dependent who HAS SINCE CLAIMED an account AND still carries an
  -- ACTIVE proxy row — the "never two" case. 7b…10 has no account and only an INACTIVE relation.
  ('7b000000-0000-0000-0000-000000000009','7a000000-0000-0000-0000-000000000010',authz.issue_app_id(),'Zohaib','Talpur','male','2008-04-17'),
  ('7b000000-0000-0000-0000-000000000010',NULL,                                  authz.issue_app_id(),'Nasreen','Achakzai','female','2015-06-03');

-- ── 07-17 (…0123 / DF-110) — the three relationships the new recipient resolver is measured on.
--    ACTIVE for the account-less 7b…03 (row 10), ACTIVE for the account-HOLDING 7b…09 (row 32,
--    the "never two" case), INACTIVE for the account-less 7b…10 (row 33, the DENY).
INSERT INTO public.patient_relationships (patient_id, proxy_user_id, relationship, status) VALUES
  ('7b000000-0000-0000-0000-000000000003','7a000000-0000-0000-0000-000000000009','child','active'),
  ('7b000000-0000-0000-0000-000000000009','7a000000-0000-0000-0000-000000000009','child','active'),
  ('7b000000-0000-0000-0000-000000000010','7a000000-0000-0000-0000-000000000009','other','inactive');

-- 7b…04 chooses a CUSTOM lead (90 minutes, which is none of the D7-23 defaults).
-- 7b…08 chooses NONE — the "reminders off" state 07-UI-SPEC:512 explicitly allows.
--
-- ⚠ 7b…07 (the PROVIDER cohort's patient) IS ALSO SET TO "OFF", AND THAT ROW IS
--   LOAD-BEARING — DO NOT DELETE IT. `reminders_tick()` returns a DATABASE-WIDE
--   count, so without this row the provider cohort's own appointments would feed
--   the reminder tick too, and row (2)'s comparison of the tick's self-reported
--   count against the ledger would depend on the HOUR OF THE RUN. Measured, not
--   theorised: at 12:52 PKT the 13:00 appointment 7e…b5 is inside its 3h lead, so
--   the tick returns 4; three hours later it returns 3 and the same assertion
--   passes by timing luck. That is the M-027 / M-038 shape (an order- or
--   clock-dependent green, and a probe wider than its claim) which has already
--   failed this project once on the CLOUD run, where the clock is different.
INSERT INTO public.reminder_preferences (user_id, lead_minutes) VALUES
  ('7a000000-0000-0000-0000-000000000004', ARRAY[90]),
  ('7a000000-0000-0000-0000-000000000008', ARRAY[]::int[]),
  ('7a000000-0000-0000-0000-000000000007', ARRAY[]::int[]);

-- ── REMINDER COHORT (practitioner 7c…03, facility 7f…03) ────────────────────
--    Live windows are disjoint: -1h, +1h, +1h30, +2h, +2h30, +20h. 7e…a5 is
--    `cancelled`, hence OUTSIDE the …0114 EXCLUDE predicate, which is why it may
--    legally overlap 7e…a1 — and is itself a small demonstration of D7-18.
INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone)
VALUES
  ('7e000000-0000-0000-0000-0000000000a1','7b000000-0000-0000-0000-000000000001',
   '7f000000-0000-0000-0000-000000000003','7c000000-0000-0000-0000-000000000003','booked',
   now() + interval '2 hours',    now() + interval '2 hours 30 minutes', 'Asia/Karachi'),
  ('7e000000-0000-0000-0000-0000000000a2','7b000000-0000-0000-0000-000000000002',
   '7f000000-0000-0000-0000-000000000003','7c000000-0000-0000-0000-000000000003','booked',
   now() + interval '20 hours',   now() + interval '20 hours 30 minutes','Asia/Karachi'),
  ('7e000000-0000-0000-0000-0000000000a3','7b000000-0000-0000-0000-000000000003',
   '7f000000-0000-0000-0000-000000000003','7c000000-0000-0000-0000-000000000003','booked',
   now() + interval '90 minutes', now() + interval '120 minutes',        'Asia/Karachi'),
  ('7e000000-0000-0000-0000-0000000000a4','7b000000-0000-0000-0000-000000000004',
   '7f000000-0000-0000-0000-000000000003','7c000000-0000-0000-0000-000000000003','booked',
   now() + interval '1 hour',     now() + interval '90 minutes',         'Asia/Karachi'),
  ('7e000000-0000-0000-0000-0000000000a5','7b000000-0000-0000-0000-000000000005',
   '7f000000-0000-0000-0000-000000000003','7c000000-0000-0000-0000-000000000003','cancelled',
   now() + interval '2 hours',    now() + interval '2 hours 30 minutes', 'Asia/Karachi'),
  ('7e000000-0000-0000-0000-0000000000a6','7b000000-0000-0000-0000-000000000006',
   '7f000000-0000-0000-0000-000000000003','7c000000-0000-0000-0000-000000000003','booked',
   now() - interval '1 hour',     now() - interval '30 minutes',         'Asia/Karachi'),
  ('7e000000-0000-0000-0000-0000000000a8','7b000000-0000-0000-0000-000000000008',
   '7f000000-0000-0000-0000-000000000003','7c000000-0000-0000-0000-000000000003','booked',
   now() + interval '150 minutes',now() + interval '180 minutes',        'Asia/Karachi'),
  -- 07-17 (…0123), on practitioner 7c…04 so neither can collide with the offsets above.
  ('7e000000-0000-0000-0000-0000000000a9','7b000000-0000-0000-0000-000000000009',
   '7f000000-0000-0000-0000-000000000003','7c000000-0000-0000-0000-000000000004','booked',
   now() + interval '2 hours',    now() + interval '2 hours 30 minutes', 'Asia/Karachi'),
  ('7e000000-0000-0000-0000-0000000000aa','7b000000-0000-0000-0000-000000000010',
   '7f000000-0000-0000-0000-000000000003','7c000000-0000-0000-0000-000000000004','booked',
   now() + interval '1 hour',     now() + interval '90 minutes',         'Asia/Karachi');

-- ── PROVIDER COHORT (7c…01 at 7f…01 + 7f…02; 7c…02 at 7f…01) ────────────────
--    Start times are FACILITY-LOCAL wall clocks resolved through an EXPLICIT
--    zone (M-027) — never a bare date_trunc(now()), which is the `…0072` bug.
--    created_at / updated_at are set EXPLICITLY because "affecting today" is a
--    statement about WHEN THE CHANGE HAPPENED, and 7e…b5 must have happened
--    before today for row (21) to discriminate.
INSERT INTO public.appointments
  (id, patient_id, organization_id, practitioner_id, status, start_time, end_time, timezone,
   created_at, updated_at)
VALUES
  -- b1 + b2: TWO DISTINCT appointments, SAME provider, SAME facility, SAME day,
  --          both booked TODAY. This pair is the discriminator for row (19).
  ('7e000000-0000-0000-0000-0000000000b1','7b000000-0000-0000-0000-000000000007',
   '7f000000-0000-0000-0000-000000000001','7c000000-0000-0000-0000-000000000001','booked',
   (((now() AT TIME ZONE 'Asia/Karachi')::date + time '09:00') AT TIME ZONE 'Asia/Karachi'),
   (((now() AT TIME ZONE 'Asia/Karachi')::date + time '09:30') AT TIME ZONE 'Asia/Karachi'),
   'Asia/Karachi', now(), now()),
  ('7e000000-0000-0000-0000-0000000000b2','7b000000-0000-0000-0000-000000000007',
   '7f000000-0000-0000-0000-000000000001','7c000000-0000-0000-0000-000000000001','booked',
   (((now() AT TIME ZONE 'Asia/Karachi')::date + time '10:00') AT TIME ZONE 'Asia/Karachi'),
   (((now() AT TIME ZONE 'Asia/Karachi')::date + time '10:30') AT TIME ZONE 'Asia/Karachi'),
   'Asia/Karachi', now(), now()),
  -- b3: the SAME provider at the OTHER facility — the discriminator for row (18).
  ('7e000000-0000-0000-0000-0000000000b3','7b000000-0000-0000-0000-000000000007',
   '7f000000-0000-0000-0000-000000000002','7c000000-0000-0000-0000-000000000001','booked',
   (((now() AT TIME ZONE 'Asia/Karachi')::date + time '11:00') AT TIME ZONE 'Asia/Karachi'),
   (((now() AT TIME ZONE 'Asia/Karachi')::date + time '11:30') AT TIME ZONE 'Asia/Karachi'),
   'Asia/Karachi', now(), now()),
  -- b4: a CANCELLATION made today, of an appointment starting today.
  ('7e000000-0000-0000-0000-0000000000b4','7b000000-0000-0000-0000-000000000007',
   '7f000000-0000-0000-0000-000000000001','7c000000-0000-0000-0000-000000000002','cancelled',
   (((now() AT TIME ZONE 'Asia/Karachi')::date + time '12:00') AT TIME ZONE 'Asia/Karachi'),
   (((now() AT TIME ZONE 'Asia/Karachi')::date + time '12:30') AT TIME ZONE 'Asia/Karachi'),
   'Asia/Karachi', now() - interval '3 days', now()),
  -- b5: booked TWO DAYS AGO for today. It belongs in the digest and NOT in an
  --     alert — the discriminator for row (21).
  ('7e000000-0000-0000-0000-0000000000b5','7b000000-0000-0000-0000-000000000007',
   '7f000000-0000-0000-0000-000000000001','7c000000-0000-0000-0000-000000000002','booked',
   (((now() AT TIME ZONE 'Asia/Karachi')::date + time '13:00') AT TIME ZONE 'Asia/Karachi'),
   (((now() AT TIME ZONE 'Asia/Karachi')::date + time '13:30') AT TIME ZONE 'Asia/Karachi'),
   'Asia/Karachi', now() - interval '2 days', now() - interval '2 days');

-- ════════════════════════════════════════════════════════════════════════════
-- SECTION A — public.reminders_tick (W0 rows 1-4).
-- ════════════════════════════════════════════════════════════════════════════

-- THE FIRST TICK. Its return value is captured, so the assertions can check what
-- the function SAYS it did against what the tables SHOW it did.
--
-- The ledger is counted IMMEDIATELY BEFORE the tick as well — see row (2) for why a
-- bare count on the far side is not enough once this database contains appointments
-- that are not this file's.
SELECT set_config('wumi.rem_before',
                  (SELECT count(*) FROM public.appointment_reminders)::text, true);
SELECT set_config('wumi.rem_tick1', public.reminders_tick()::text, true);

-- 1. [W0 row 1a, FLIPPED] Exactly one reminder per (appointment, lead), and exactly
--    the three the fixture design predicts — no more, no fewer, no substitutions.
SELECT is(
  (SELECT COALESCE(array_agg(r.appointment_id::text || '/' || r.lead_minutes::text
                             ORDER BY r.appointment_id::text, r.lead_minutes), ARRAY[]::text[])
     FROM public.appointment_reminders r
    WHERE r.appointment_id::text LIKE '7e000000-0000-0000-0000-0000000000a%'),
  ARRAY[
    '7e000000-0000-0000-0000-0000000000a1/180',
    '7e000000-0000-0000-0000-0000000000a2/1440',
    -- …a3 is the DF-110 fix: an account-less dependent, reminded through the ACTIVE proxy (…0123).
    '7e000000-0000-0000-0000-0000000000a3/180',
    '7e000000-0000-0000-0000-0000000000a4/90',
    -- …a9 fires ONCE even though its patient has BOTH an account and an active proxy.
    '7e000000-0000-0000-0000-0000000000a9/180'
  ],
  '(1) reminders_tick writes EXACTLY ONE ledger row per (appointment, lead) — and exactly the five due pairs');

-- 2. [W0 row 1b] Every claim produced a notification, and the pairing cannot disagree:
--    the notification is written ONLY for a claim that took a row, and the claim then
--    records its id. A tick returning 3 with 2 notifications would fail here.
--
--    ⚠ AMENDED BY 07-11 (2026-07-28) — TWICE, and the first amendment was also wrong,
--      which is the part worth reading.
--
--      As shipped this row asserted the literal `rem_tick1 = 3`. `reminders_tick()`
--      returns a DATABASE-WIDE count, so that literal silently encoded "no appointment
--      outside this cohort is ever due" — true only while `seed.sql` held no
--      appointment rows at all. 07-11 fills in the dev appointment fixtures the 07-01
--      scaffold reserved, one of which is a real booked future visit for the dev
--      patient, so the tick legitimately reported 4 and this row went RED for a
--      CORRECT function. The fixture warning above diagnosed exactly this shape and
--      pinned the PROVIDER cohort to "reminders off"; that dodge cannot cover a cohort
--      that did not exist yet, and pinning the dev patient off instead would have
--      deleted 07-15's own custom-lead UAT subject in order to protect a test.
--
--      The FIRST fix compared the tick against a bare `count(*)` of the whole ledger.
--      It failed too — and the failure is the useful bit: `…0120` schedules a LIVE
--      pg_cron tick every five minutes, so by the time the suite ran, cron had already
--      claimed the seeded appointment's reminder and COMMITTED it. The in-test tick
--      then reported 3 while the table held 3 + cron's rows. A bare count is coupled
--      to a background job; measured, not theorised (`set_config` returned 3 with the
--      table non-empty).
--
--      What is asserted now is the DELTA this transaction caused: the tick's
--      self-report must equal the rows the ledger GAINED across it. That keeps the
--      whole point of the row — "a tick that claims more than it wrote" — while being
--      immune to both the seed and any prior cron run. The cohort limbs still pin the
--      exact three pairs (row 1) and their notifications.
--
--      Residual, stated rather than hidden: a cron tick committing in the millisecond
--      window BETWEEN the before-count and the tick would inflate the delta and turn
--      this row RED. It cannot turn it falsely GREEN, and cron can never touch the
--      cohort itself (`7e…a*` is created inside this transaction and is invisible
--      outside it). A flaky RED on a 5-minute period is the right side of that trade.
SELECT ok(
  current_setting('wumi.rem_tick1')::int
    = (SELECT count(*)::int FROM public.appointment_reminders)
      - current_setting('wumi.rem_before')::int
  AND (SELECT count(*)::int FROM public.appointment_reminders r
        WHERE r.appointment_id::text LIKE '7e000000-0000-0000-0000-0000000000a%'
          AND r.notification_id IS NULL) = 0
  AND (SELECT count(*)::int FROM public.notifications n
        WHERE n.kind = 'appointment_reminder'
          AND n.resource_id::text LIKE '7e000000-0000-0000-0000-0000000000a%') = 5,
  '(2) the tick''s self-reported count equals the rows the ledger GAINED across it, every cohort row carries its notification_id, and the cohort has exactly 5 notifications — claim and notify cannot disagree');

-- 3. [W0 row 1c] THE IDEMPOTENCY PROOF — RUN, not asserted. A second tick over the
--    same due window must write NOTHING: same ledger count, same notification count,
--    and the function itself must report 0.
SELECT set_config('wumi.rem_tick2', public.reminders_tick()::text, true);

SELECT ok(
  current_setting('wumi.rem_tick2')::int = 0
  AND (SELECT count(*)::int FROM public.appointment_reminders r
        WHERE r.appointment_id::text LIKE '7e000000-0000-0000-0000-0000000000a%') = 5
  AND (SELECT count(*)::int FROM public.notifications n
        WHERE n.kind = 'appointment_reminder'
          AND n.resource_id::text LIKE '7e000000-0000-0000-0000-0000000000a%') = 5,
  '(3) IDEMPOTENT: a SECOND reminders_tick over the same window returns 0 and adds no ledger row and no notification');

-- 4. The dedup key is a real UNIQUE constraint in the catalog, not a convention the
--    function happens to honour — so a future writer bypassing the tick cannot
--    double-notify either.
SELECT ok(EXISTS (
  SELECT 1 FROM pg_constraint c
  WHERE c.conrelid = 'public.appointment_reminders'::regclass
    AND c.contype  = 'u'
    AND pg_get_constraintdef(c.oid) = 'UNIQUE (appointment_id, lead_minutes)'
), '(4) public.appointment_reminders carries UNIQUE (appointment_id, lead_minutes) — the dedup key is structural');

-- ════════════════════════════════════════════════════════════════════════════
-- SECTION B — lead times (W0 row 2): the D7-23 defaults and a CUSTOM choice.
-- ════════════════════════════════════════════════════════════════════════════

-- 5. [W0 row 2a, FLIPPED] THE DEFAULTS ARE 24h AND 3h, proven BEHAVIOURALLY on two
--    patients who have no preferences row at all: the one 2 hours out was reminded at
--    the 180 lead, the one 20 hours out at the 1440 lead. Reading the column default
--    would not prove the tick actually falls back to it.
SELECT is(
  ARRAY[
    (SELECT r.lead_minutes FROM public.appointment_reminders r
      WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000a1'),
    (SELECT r.lead_minutes FROM public.appointment_reminders r
      WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000a2')
  ],
  ARRAY[180, 1440],
  '(5) D7-23 DEFAULTS honoured for a patient with NO preferences row: 3h fires at +2h, 24h fires at +20h');

-- 6. …and the stored default matches what the tick falls back to, so the two can never
--    drift apart silently.
SELECT is(
  (SELECT column_default FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'reminder_preferences'
      AND column_name = 'lead_minutes'),
  $$ARRAY[1440, 180]$$,
  '(6) reminder_preferences.lead_minutes DEFAULTs to {1440,180} — the same D7-23 pair the tick falls back to');

-- 7. [W0 row 2b] A CUSTOM lead is honoured and the defaults are NOT silently added:
--    exactly one row for this appointment, at 90 minutes, with no 180 and no 1440.
SELECT is(
  (SELECT COALESCE(array_agg(r.lead_minutes ORDER BY r.lead_minutes), ARRAY[]::int[])
     FROM public.appointment_reminders r
    WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000a4'),
  ARRAY[90],
  '(7) a CUSTOM lead ({90}) is honoured EXACTLY — the D7-23 defaults are not added alongside it');

-- ════════════════════════════════════════════════════════════════════════════
-- SECTION C — the negative cases (W0 row 3). Each is blocked by ONE guard, with
-- the other two TRUE, so a green row identifies WHICH guard held.
-- ════════════════════════════════════════════════════════════════════════════

-- 8. [W0 row 3a, FLIPPED] A CANCELLED appointment produces nothing — and its lead was
--    otherwise fully due (same +2h window as 7e…a1, which DID fire).
SELECT ok(
  (SELECT count(*)::int FROM public.appointment_reminders r
    WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000a5') = 0
  AND (SELECT count(*)::int FROM public.notifications n
        WHERE n.resource_id = '7e000000-0000-0000-0000-0000000000a5') = 0,
  '(8) a CANCELLED appointment produces NO reminder and NO notification — though its 3h lead was due (7e…a1 at the same instant DID fire)');

-- 9. [W0 row 3b] A PAST appointment produces nothing. Its lead is due and within the
--    staleness cap; ONLY the `now() < start_time` guard stops it.
SELECT ok(
  (SELECT count(*)::int FROM public.appointment_reminders r
    WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000a6') = 0
  AND (SELECT count(*)::int FROM public.notifications n
        WHERE n.resource_id = '7e000000-0000-0000-0000-0000000000a6') = 0,
  '(9) a PAST appointment produces NO reminder — blocked by the never-remind-about-the-past guard alone');

-- 10. THE GAP, NOW CLOSED — FLIPPED by 07-17 (`…0123`), NOT deleted. As shipped by 07-10
--     this row PINNED DF-110: a dependent booked by proxy (D7-08) has no auth account, so
--     `…0121` resolved no recipient and wrote nothing at any lead. The founder directed the
--     fix into Phase 7, so it now asserts the OPPOSITE — with the ORIGINAL PREMISE INTACT.
--
--     Five limbs, and each is load-bearing:
--       * exactly ONE ledger row, at the 3h default lead (not two, not none);
--       * the notification's recipient is the GUARDIAN's account — the whole point;
--       * `patients.user_id` is STILL NULL, so this is the proxy path firing rather
--         than the fixture quietly growing an account and passing for the wrong reason;
--       * the resolver itself names the guardian, so the row identifies WHICH mechanism
--         delivered the reminder rather than merely observing that one arrived.
SELECT is(
  ARRAY[
    (SELECT count(*)::text FROM public.appointment_reminders r
      WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000a3'),
    (SELECT r.lead_minutes::text FROM public.appointment_reminders r
      WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000a3'),
    (SELECT n.recipient_uid::text
       FROM public.notifications n
       JOIN public.appointment_reminders r ON r.notification_id = n.id
      WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000a3'),
    (SELECT COALESCE(user_id::text, 'NULL') FROM public.patients
      WHERE id = '7b000000-0000-0000-0000-000000000003'),
    (SELECT authz.patient_notice_recipient('7b000000-0000-0000-0000-000000000003')::text)
  ],
  ARRAY['1', '180', '7a000000-0000-0000-0000-000000000009', 'NULL',
        '7a000000-0000-0000-0000-000000000009'],
  '(10) DF-110 CLOSED: an ACCOUNT-LESS dependent booked by proxy now gets EXACTLY ONE reminder at the 3h default, delivered to the ACTIVE PROXY''s account — while patients.user_id is STILL NULL, so it is the relationship and not a new account that delivered it');

-- 11. "REMINDERS OFF" IS A REAL STATE, not an unhandled empty array. 7e…a8 is fully
--     due at the 3h lead; the only thing stopping it is an EMPTY preference list.
SELECT ok(
  (SELECT count(*)::int FROM public.appointment_reminders r
    WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000a8') = 0
  AND (SELECT lead_minutes FROM public.reminder_preferences
        WHERE user_id = '7a000000-0000-0000-0000-000000000008') = ARRAY[]::int[],
  '(11) an EMPTY lead list means reminders OFF (07-UI-SPEC:512): a fully-due appointment produces nothing');

-- ════════════════════════════════════════════════════════════════════════════
-- SECTION D — D7-24 SERVER HALF (W0 row 4): the title carries nothing.
-- ════════════════════════════════════════════════════════════════════════════

-- 12. [W0 row 4a, FLIPPED] Every title the tick wrote is EXACTLY the one literal
--     07-UI-SPEC:955 specifies. An exact-set assertion, so a future edit that appends
--     "with Dr X" is caught, not merely a substring check that would still pass.
SELECT is(
  (SELECT COALESCE(array_agg(DISTINCT n.title ORDER BY n.title), ARRAY[]::text[])
     FROM public.notifications n
    WHERE n.kind = 'appointment_reminder'
      AND n.resource_id::text LIKE '7e000000-0000-0000-0000-0000000000a%'),
  ARRAY['Appointment reminder'],
  '(12) D7-24 SERVER half: every reminder title is EXACTLY "Appointment reminder" — no time, no name, no reason');

-- 13. [W0 row 4b] …and the needle is aimed at the real seeded values rather than at
--     remembered strings: no title contains this practitioner's given or family name,
--     any of the three patients' names, any of the three facility names, or ANY of the
--     seeded specialty DISPLAY values (see the header on why not `aliases`).
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM public.notifications n
    WHERE n.resource_id::text LIKE '7e000000-0000-0000-0000-0000000000%'
      AND (
        EXISTS (SELECT 1 FROM public.practitioners p
                 WHERE p.id::text LIKE '7c000000-%'
                   AND (n.title ILIKE '%' || p.given_name || '%'
                     OR n.title ILIKE '%' || p.family_name || '%'))
        OR EXISTS (SELECT 1 FROM public.patients pt
                    WHERE pt.id::text LIKE '7b000000-%'
                      AND (n.title ILIKE '%' || pt.given_name || '%'
                        OR n.title ILIKE '%' || pt.family_name || '%'))
        OR EXISTS (SELECT 1 FROM public.facilities f
                    WHERE f.id::text LIKE '7f000000-%'
                      AND n.title ILIKE '%' || f.name || '%')
        OR EXISTS (SELECT 1 FROM public.specialties s
                    WHERE n.title ILIKE '%' || s.display || '%')
      )
  ),
  '(13) D7-24 SERVER half: no notification title contains any seeded provider, patient or facility name, or any specialty display');

-- ════════════════════════════════════════════════════════════════════════════
-- SECTION E — the scheduler itself (W0 row 5). Spike G1 made durable.
-- ════════════════════════════════════════════════════════════════════════════

-- 14. [W0 row 5, FLIPPED] cron.job CONTAINS the reminder job and it is ACTIVE, running
--     the real function on the real database. A migration that "applied" without
--     creating this row would be a silent no-op — reminders nobody ever receives.
SELECT is(
  (SELECT j.schedule || '|' || j.command || '|' || j.database || '|' || j.active::text
     FROM cron.job j WHERE j.jobname = 'wumi-appointment-reminders'),
  '*/5 * * * *|SELECT public.reminders_tick()|postgres|true',
  '(14) cron.job contains wumi-appointment-reminders: */5, calling reminders_tick, on database postgres, ACTIVE');

-- 15. …and so are the digest and the retention sweep, and pg_cron really is installed
--     in pg_catalog (LBF-1 trap 1 — the house `extensions` schema form is silently
--     rewritten by supautils, so this is the only place it can land).
--     ⚠ THIS ROW MUST ALSO PASS ON CLOUD. `supabase test db --linked` runs it against
--       wumi-health-dev at the 07-16 close; a local-only enablement is not a
--       cloud-portable fix (ENGINEERING.md §2). If it fails there, escalate to the founder
--       with the dashboard path — do not stub it.
SELECT ok(
  (SELECT count(*)::int FROM cron.job j
    WHERE j.jobname IN ('wumi-appointment-reminders','wumi-provider-digest',
                        'wumi-cron-run-details-retention')
      AND j.active) = 3
  AND EXISTS (SELECT 1 FROM pg_extension e JOIN pg_namespace ns ON ns.oid = e.extnamespace
               WHERE e.extname = 'pg_cron' AND ns.nspname = 'pg_catalog'),
  '(15) all THREE named cron jobs exist and are active, and pg_cron is installed in pg_catalog (LBF-1 trap 1)');

-- ════════════════════════════════════════════════════════════════════════════
-- SECTION F — the provider digest and alerts (W0 row 6, D7-25).
-- ════════════════════════════════════════════════════════════════════════════

-- THE HOUR GATE, probed deterministically: a digest hour of 24:00 is later than every
-- possible facility-local time-of-day, so this tick must produce NO digest — on any
-- clock. Alerts are deliberately NOT hour-gated, so they DO land here.
SELECT set_config('wumi.dig_tick0', public.provider_digest_tick(time '24:00:00')::text, true);

-- 16. The hour gate is REAL: zero digests, though every other digest precondition
--     (a practitioner with live appointments today at this facility) is satisfied.
SELECT is(
  (SELECT count(*)::int FROM public.provider_notification_ledger l
    WHERE l.kind = 'provider_daily_digest'
      AND l.facility_id IN ('7f000000-0000-0000-0000-000000000001',
                            '7f000000-0000-0000-0000-000000000002')),
  0,
  '(16) THE HOUR GATE HOLDS: with the digest hour set past every possible local time, ZERO digests are written');

-- 17. …but the ALERTS are not hour-gated, and exactly the four expected ones landed:
--     three bookings made today for today (two for one provider, one at the other
--     facility) and one cancellation made today.
SELECT is(
  (SELECT COALESCE(array_agg(l.kind || '/' || l.source_appointment_id::text
                             ORDER BY l.kind, l.source_appointment_id::text), ARRAY[]::text[])
     FROM public.provider_notification_ledger l
    WHERE l.source_appointment_id IS NOT NULL
      AND l.facility_id IN ('7f000000-0000-0000-0000-000000000001',
                            '7f000000-0000-0000-0000-000000000002')),
  ARRAY[
    'provider_appointment_booked/7e000000-0000-0000-0000-0000000000b1',
    'provider_appointment_booked/7e000000-0000-0000-0000-0000000000b2',
    'provider_appointment_booked/7e000000-0000-0000-0000-0000000000b3',
    'provider_appointment_cancelled/7e000000-0000-0000-0000-0000000000b4'
  ],
  '(17) alerts are NOT hour-gated — a change to today''s schedule is news whenever it happens: exactly 3 bookings + 1 cancellation');

-- 18. THE DISCRIMINATING ROW. Two DISTINCT appointments for the SAME provider at the
--     SAME facility on the SAME day produce TWO alerts. If the alert key were bound by
--     the digest's facility_day, the second patient would be silently swallowed and
--     this count would be 1. This is the exact bug the two disjoint keys exist to
--     prevent, and it can only be caught by counting, never by reading the DDL.
SELECT is(
  (SELECT count(DISTINCT l.source_appointment_id)::int
     FROM public.provider_notification_ledger l
    WHERE l.recipient_uid = '7a000000-0000-0000-0000-000000000011'
      AND l.kind          = 'provider_appointment_booked'
      AND l.facility_id   = '7f000000-0000-0000-0000-000000000001'),
  2,
  '(18) TWO DISTINCT appointments, SAME provider, SAME day -> TWO alerts (a facility_day-bound alert key would swallow the second)');

-- 19. AN APPOINTMENT BOOKED BEFORE TODAY IS NOT AN ALERT. 7e…b5 starts today but was
--     created two days ago: "affecting today" means the CHANGE happened today too,
--     otherwise every appointment on the calendar would alert every morning.
SELECT is(
  (SELECT count(*)::int FROM public.provider_notification_ledger l
    WHERE l.source_appointment_id = '7e000000-0000-0000-0000-0000000000b5'),
  0,
  '(19) an appointment BOOKED BEFORE TODAY for today produces NO alert — that is the digest''s job, not an alert''s');

-- THE REAL DIGEST TICK. A digest hour of 00:00 is at or before every possible local
-- time-of-day, so this fires on any clock.
SELECT set_config('wumi.dig_tick1', public.provider_digest_tick(time '00:00:00')::text, true);

-- 20. [W0 row 6a, FLIPPED] Exactly three digests: one per (practitioner, facility) that
--     actually has a live appointment today. 7e…b5 is what earns 7c…02 its digest, so
--     an appointment booked earlier still counts for the digest even though it did not
--     alert (19) — the two rules are genuinely independent.
SELECT is(
  (SELECT COALESCE(array_agg(l.recipient_uid::text || '@' || l.facility_id::text
                             ORDER BY l.recipient_uid::text, l.facility_id::text), ARRAY[]::text[])
     FROM public.provider_notification_ledger l
    WHERE l.kind = 'provider_daily_digest'
      AND l.facility_id IN ('7f000000-0000-0000-0000-000000000001',
                            '7f000000-0000-0000-0000-000000000002')),
  ARRAY[
    '7a000000-0000-0000-0000-000000000011@7f000000-0000-0000-0000-000000000001',
    '7a000000-0000-0000-0000-000000000011@7f000000-0000-0000-0000-000000000002',
    '7a000000-0000-0000-0000-000000000012@7f000000-0000-0000-0000-000000000001'
  ],
  '(20) exactly THREE digests: one per (practitioner, facility) with a live schedule today');

-- 21. THE SECOND DISCRIMINATING ROW. A provider working at TWO facilities receives TWO
--     digests. Without facility_id in the digest key this collapses to 1 and the second
--     facility's whole day silently disappears.
SELECT is(
  (SELECT count(DISTINCT l.facility_id)::int
     FROM public.provider_notification_ledger l
    WHERE l.kind = 'provider_daily_digest'
      AND l.recipient_uid = '7a000000-0000-0000-0000-000000000011'),
  2,
  '(21) a provider with memberships at TWO facilities gets TWO digests (a facility-blind digest key would collapse them to one)');

-- 22. [W0 row 6b] THE PROVIDER IDEMPOTENCY PROOF — RUN, not asserted. A second tick adds
--     ZERO digests AND ZERO alerts. Without this the */5 job would re-notify every
--     provider every five minutes, all day (T-07-30b).
SELECT set_config('wumi.dig_tick2', public.provider_digest_tick(time '00:00:00')::text, true);

SELECT ok(
  current_setting('wumi.dig_tick2')::int = 0
  AND (SELECT count(*)::int FROM public.provider_notification_ledger l
        WHERE l.kind = 'provider_daily_digest'
          AND l.facility_id IN ('7f000000-0000-0000-0000-000000000001',
                                '7f000000-0000-0000-0000-000000000002')) = 3
  AND (SELECT count(*)::int FROM public.provider_notification_ledger l
        WHERE l.source_appointment_id IS NOT NULL
          AND l.facility_id IN ('7f000000-0000-0000-0000-000000000001',
                                '7f000000-0000-0000-0000-000000000002')) = 4,
  '(22) IDEMPOTENT: a SECOND provider_digest_tick returns 0 and adds ZERO digests and ZERO alerts — no 5-minute re-notify spam');

-- 23. The provider titles are the exact literals 07-UI-SPEC:956-958 specifies, and a
--     CANCELLATION deliberately shares the booking's generic title — the difference
--     lives inside the app, not on the lock screen.
SELECT is(
  (SELECT COALESCE(array_agg(DISTINCT n.kind || '=' || n.title ORDER BY n.kind || '=' || n.title), ARRAY[]::text[])
     FROM public.notifications n
     JOIN public.provider_notification_ledger l ON l.notification_id = n.id
    WHERE l.facility_id IN ('7f000000-0000-0000-0000-000000000001',
                            '7f000000-0000-0000-0000-000000000002')),
  ARRAY[
    'provider_appointment_booked=Schedule updated',
    'provider_appointment_cancelled=Schedule updated',
    'provider_daily_digest=Today''s schedule'
  ],
  '(23) provider titles are exactly "Today''s schedule" / "Schedule updated", and a cancellation shares the booking''s title (07-UI-SPEC:958)');

-- 24. The two dedup keys are DISJOINT BY CONSTRUCTION in the catalog: two UNIQUE
--     indexes, each carrying an explicit predicate, on complementary conditions. The
--     predicates are read from the catalog's own rendering, so removing one turns this
--     RED rather than leaving the disjointness a comment.
SELECT ok(
  (SELECT pg_get_indexdef(i.indexrelid) FROM pg_index i
    WHERE i.indexrelid = 'public.provider_notification_ledger_digest_uniq'::regclass
      AND i.indisunique)
    LIKE '%(recipient_uid, kind, facility_id, facility_day) WHERE (source_appointment_id IS NULL)'
  AND (SELECT pg_get_indexdef(i.indexrelid) FROM pg_index i
        WHERE i.indexrelid = 'public.provider_notification_ledger_alert_uniq'::regclass
          AND i.indisunique)
    LIKE '%(recipient_uid, kind, source_appointment_id, event_day) WHERE (source_appointment_id IS NOT NULL)',
  '(24) the digest and alert dedup keys are TWO explicitly-PREDICATED, DISJOINT unique indexes — the alert key is free of facility_day');

-- 25. …and the two ROW SHAPES are mutually exclusive too, so a malformed row cannot slip
--     between the predicates and escape BOTH keys. Proven by attempting one.
SELECT throws_ok(
  $$INSERT INTO public.provider_notification_ledger
      (recipient_uid, kind, facility_id, facility_day, source_appointment_id, event_day)
    VALUES ('7a000000-0000-0000-0000-000000000011','provider_daily_digest',
            '7f000000-0000-0000-0000-000000000001', current_date,
            '7e000000-0000-0000-0000-0000000000b1', current_date)$$,
  '23514', NULL,
  '(25) a row carrying BOTH a facility_day and a source_appointment_id is REFUSED — it would escape both dedup keys');

-- ════════════════════════════════════════════════════════════════════════════
-- SECTION G — the write boundary (W0 row 7). M-003: test what ELSE can touch
-- these rows, not that the happy path works. Model: dispense_write_boundary_test.
-- ════════════════════════════════════════════════════════════════════════════

-- 26. [W0 row 7, FLIPPED] NEITHER client role holds ANY write verb on ANY of the three
--     tables. `anon` is NOT a tautology: locally it was never granted anything, but on
--     hosted Supabase the platform bootstrap (ALTER DEFAULT PRIVILEGES … TO anon,
--     authenticated) fires on CREATE TABLE, so this is the line that holds on cloud.
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM (VALUES ('public.reminder_preferences'),
                 ('public.appointment_reminders'),
                 ('public.provider_notification_ledger')) AS t(tbl)
    CROSS JOIN (VALUES ('anon'), ('authenticated')) AS r(role_name)
    CROSS JOIN (VALUES ('INSERT'), ('UPDATE'), ('DELETE')) AS v(verb)
    WHERE has_table_privilege(r.role_name, t.tbl, v.verb)
  ),
  '(26) neither anon NOR authenticated holds INSERT/UPDATE/DELETE on reminder_preferences, appointment_reminders or provider_notification_ledger');

-- 27. SELECT is granted exactly where a client genuinely reads and nowhere else: the
--     account reads its own lead times (07-15's preferences screen); the two dedup
--     ledgers are server-internal and are readable by no client role at all.
SELECT ok(
  has_table_privilege('authenticated', 'public.reminder_preferences', 'SELECT')
  AND NOT has_table_privilege('anon',          'public.reminder_preferences', 'SELECT')
  AND NOT has_table_privilege('authenticated', 'public.appointment_reminders', 'SELECT')
  AND NOT has_table_privilege('authenticated', 'public.provider_notification_ledger', 'SELECT')
  AND NOT has_table_privilege('anon',          'public.appointment_reminders', 'SELECT')
  AND NOT has_table_privilege('anon',          'public.provider_notification_ledger', 'SELECT'),
  '(27) authenticated RETAINS SELECT on reminder_preferences ONLY; both dedup ledgers are unreadable by every client role');

-- 28. RLS is enabled on all three (ENGINEERING.md §5), and the two ledgers carry ZERO
--     policies — so even if a GRANT were ever restored by accident, a client would
--     still see zero rows. Defence that does not depend on the GRANT staying revoked.
SELECT ok(
  (SELECT count(*)::int FROM pg_class c JOIN pg_namespace ns ON ns.oid = c.relnamespace
    WHERE ns.nspname = 'public'
      AND c.relname IN ('reminder_preferences','appointment_reminders','provider_notification_ledger')
      AND c.relrowsecurity) = 3
  AND (SELECT count(*)::int FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename IN ('appointment_reminders','provider_notification_ledger')) = 0,
  '(28) RLS is ENABLED on all three tables, and the two ledgers have NO policy at all — zero rows for every client role');

-- 29. The recipient boundary on reminder_preferences, proven BEHAVIOURALLY in BOTH
--     directions as the real actors (the DF-49 shape): each account sees its own row
--     and zero of the other's.
SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claims',
  '{"sub":"7a000000-0000-0000-0000-000000000004","role":"authenticated"}', true);
SELECT set_config('wumi.pref_as4',
  (SELECT count(*)::text FROM public.reminder_preferences), true);
SELECT set_config('wumi.pref_as4_other',
  (SELECT count(*)::text FROM public.reminder_preferences
    WHERE user_id = '7a000000-0000-0000-0000-000000000008'), true);

SELECT set_config('request.jwt.claims',
  '{"sub":"7a000000-0000-0000-0000-000000000008","role":"authenticated"}', true);
SELECT set_config('wumi.pref_as8',
  (SELECT count(*)::text FROM public.reminder_preferences), true);
SELECT set_config('wumi.pref_as8_other',
  (SELECT count(*)::text FROM public.reminder_preferences
    WHERE user_id = '7a000000-0000-0000-0000-000000000004'), true);

RESET ROLE;

SELECT ok(
  current_setting('wumi.pref_as4')::int       = 1
  AND current_setting('wumi.pref_as4_other')::int = 0
  AND current_setting('wumi.pref_as8')::int       = 1
  AND current_setting('wumi.pref_as8_other')::int = 0,
  '(29) reminder_preferences is recipient-scoped BOTH WAYS: each account sees its own single row and ZERO of the other''s');

-- ════════════════════════════════════════════════════════════════════════════
-- SECTION H — api_set_reminder_preferences, the only client write path.
-- ════════════════════════════════════════════════════════════════════════════

-- 30. The stored value is the NORMALISED one — deduplicated and ascending — never the
--     raw parameter. This is not cosmetic: the tick CROSS JOINs the array, so a stored
--     {180,180} would claim one ledger row and be a permanent silent no-op on the
--     second. One audit row is filed naming the actor.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.set_ok',
  public.api_set_reminder_preferences(ARRAY[180, 60, 180, 1440])::text, true);
RESET ROLE;

SELECT ok(
  (current_setting('wumi.set_ok')::jsonb ->> 'saved') = 'true'
  AND (SELECT lead_minutes FROM public.reminder_preferences
        WHERE user_id = '7a000000-0000-0000-0000-000000000001') = ARRAY[60, 180, 1440]
  AND (SELECT count(*)::int FROM authz.audit_log a
        WHERE a.table_name = 'reminder_preferences'
          AND a.row_pk     = '7a000000-0000-0000-0000-000000000001'
          AND a.new_data ->> 'op' = 'set_reminder_preferences') = 1,
  '(30) api_set_reminder_preferences stores the NORMALISED array ({180,60,180,1440} -> {60,180,1440}) and files exactly one audit row');

-- 31. An out-of-range list is REFUSED with a typed reason and the stored value is
--     UNCHANGED — the refusal does not half-apply. A 1-minute lead is below the floor.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"7a000000-0000-0000-0000-000000000001","role":"authenticated"}', true);
SELECT set_config('wumi.set_bad',
  public.api_set_reminder_preferences(ARRAY[1])::text, true);
RESET ROLE;

SELECT ok(
  (current_setting('wumi.set_bad')::jsonb ->> 'saved')  = 'false'
  AND (current_setting('wumi.set_bad')::jsonb ->> 'reason') = 'invalid_lead_minutes'
  AND (SELECT lead_minutes FROM public.reminder_preferences
        WHERE user_id = '7a000000-0000-0000-0000-000000000001') = ARRAY[60, 180, 1440],
  '(31) an out-of-range lead list is refused with a typed invalid_lead_minutes and leaves the stored value UNCHANGED');

-- ════════════════════════════════════════════════════════════════════════════
-- SECTION I — 07-17 APPENDED (32)-(33): the two halves row (10) cannot express.
-- plan(31) → plan(33).
--
-- Row (10) proves the proxy path FIRES. These two prove it fires EXACTLY ONCE
-- and ONLY for an ACTIVE relationship — the two ways a recipient resolver goes
-- wrong that a single positive case is structurally blind to.
-- ════════════════════════════════════════════════════════════════════════════

-- 32. NEVER TWO. 7b…09 has BOTH their own account AND a live ACTIVE proxy row, so a
--     resolver written as a UNION rather than a fallback would produce two recipients,
--     the dedup key would swallow whichever lost, and the survivor would be arbitrary.
--     The relationship's EXISTENCE is asserted in the same row: without that limb this
--     could pass against a resolver that simply never looks at relationships at all.
SELECT is(
  ARRAY[
    (SELECT count(*)::text FROM public.appointment_reminders r
      WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000a9'),
    (SELECT count(*)::text FROM public.notifications n
      WHERE n.kind = 'appointment_reminder'
        AND n.resource_id = '7e000000-0000-0000-0000-0000000000a9'),
    (SELECT n.recipient_uid::text FROM public.notifications n
      WHERE n.kind = 'appointment_reminder'
        AND n.resource_id = '7e000000-0000-0000-0000-0000000000a9'),
    (SELECT count(*)::text FROM public.patient_relationships
      WHERE patient_id    = '7b000000-0000-0000-0000-000000000009'
        AND proxy_user_id = '7a000000-0000-0000-0000-000000000009'
        AND status        = 'active'),
    (SELECT authz.patient_notice_recipient('7b000000-0000-0000-0000-000000000009')::text)
  ],
  ARRAY['1', '1', '7a000000-0000-0000-0000-000000000010', '1',
        '7a000000-0000-0000-0000-000000000010'],
  '(32) NEVER TWO: a dependent who has SINCE CLAIMED an account while an ACTIVE proxy row still exists gets EXACTLY ONE ledger row and ONE notification, and it goes to their OWN account — the proxy is a fallback, not a second recipient');

-- 33. THE DENY, with the timing premise PROVEN TRUE in the same row so it cannot pass
--     vacuously. 7b…10 is account-less and its ONLY relationship is `inactive`; every
--     other guard is satisfied (the row asserts the due + not-past predicates directly
--     against the fixture's own start_time), so the sole thing refusing it is the
--     relationship's status. An "active-only" filter never shown refusing an inactive
--     row is indistinguishable from no filter at all.
SELECT is(
  ARRAY[
    (SELECT count(*)::text FROM public.appointment_reminders r
      WHERE r.appointment_id = '7e000000-0000-0000-0000-0000000000aa'),
    -- SCOPED TO THE REMINDER KIND, and that is not pedantry (M-038): this row runs AFTER the
    -- three provider ticks, and `provider_digest_tick` writes its `Schedule updated` alert with
    -- `resource_id` = the appointment id too. An unscoped count here reported 1 for an
    -- appointment that has no reminder at all — a FALSE RED, caught by running it.
    (SELECT count(*)::text FROM public.notifications n
      WHERE n.kind = 'appointment_reminder'
        AND n.resource_id = '7e000000-0000-0000-0000-0000000000aa'),
    (SELECT count(*)::text FROM public.patient_relationships
      WHERE patient_id = '7b000000-0000-0000-0000-000000000010'
        AND status     = 'inactive'),
    (SELECT COALESCE(
              authz.patient_notice_recipient('7b000000-0000-0000-0000-000000000010')::text,
              'NULL')),
    (SELECT (now() >= a.start_time - interval '180 minutes'
             AND now() < a.start_time
             AND now() < a.start_time - interval '180 minutes' + interval '6 hours')::text
       FROM public.appointments a
      WHERE a.id = '7e000000-0000-0000-0000-0000000000aa')
  ],
  ARRAY['0', '0', '1', 'NULL', 'true'],
  '(33) an INACTIVE relationship grants NOTHING: the account-less dependent whose only proxy row is inactive gets ZERO reminders and ZERO notifications, the resolver returns NULL, and the row PROVES all three timing guards were TRUE — so status is the only thing that refused it');

SELECT * FROM finish();

ROLLBACK;
