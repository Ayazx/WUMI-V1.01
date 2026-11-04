-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 112 (Phase 7 · plan 07-04) — public.appointments HARDENING.
--   (a) WRITES ARE RPC-ONLY (D7-12, mirroring …0109's medication_dispenses fix)
--   (b) organization_id NOT NULL (D7-11 — closes the has_facility_access(NULL) widening)
--   (c) the D7-05 overbook columns, the D7-16 reschedule link, the LBF-9 waitlist column,
--       and D7-26's wall-time trio (timezone + two GENERATED local columns).
--
-- ── HOLE 1: the table-wide client write grant (D7-12) ───────────────────────────────────────
-- `…0037:119` shipped `GRANT SELECT, INSERT, UPDATE, DELETE ON public.appointments TO
-- authenticated` plus three permissive client write policies (`…0037:75-117`). That is the exact
-- grant shape that was the Phase-6 C1 hole, closed there by `…0109`. An atomic booking RPC is not
-- a boundary while a client can `POST /rest/v1/appointments` and write the row itself — including
-- a row deliberately shaped to sit OUTSIDE the partial EXCLUDE predicate added in `…0114`
-- (`is_overbook = true`, or a NULL practitioner), which would defeat APPT-02 entirely.
-- MEASURED before writing this migration (not assumed):
--   information_schema.role_table_grants for public.appointments → `authenticated` holds
--   DELETE, INSERT, SELECT, UPDATE; `anon` holds REFERENCES/TRIGGER/TRUNCATE only (locally).
--
-- ── HOLE 2: has_facility_access(NULL) + a nullable organization_id (D7-11, RESEARCH LBF-5) ──
-- `authz.has_facility_access(p_facility_id)` returns TRUE for ANY facility member when its
-- argument is NULL — that is deliberate and documented ("global check → any membership",
-- `…0008:143`). Combined with a NULLABLE `appointments.organization_id`, the three dropped write
-- policies meant a facility member holding NO appointment permission could create an appointment
-- for ANY patient simply by leaving `organization_id` NULL. Both halves are closed here: the
-- policies/grant go away (hole 1) AND the column becomes NOT NULL so the widening cannot be
-- re-created by a future policy.
--
-- ── M-006 sibling-site enumeration (done in the SAME edit, per the ledger rule) ─────────────
-- `grep -rn "has_facility_access" supabase/migrations/` — every POLICY call site that passes a
-- possibly-NULL column, with its measured nullability:
--   • public.appointments.organization_id      — NULLABLE → **FIXED HERE** (SET NOT NULL below).
--   • public.encounters.organization_id        — NULLABLE, no CHECK  → **NOT fixed here** (out of
--     this plan's table; a NOT NULL on a shipped Phase-3/4/5/6 table is an architectural change
--     that needs its own regression pass). Registered as **DF-104**.
--   • public.consents.grantee_facility_id      — NULLABLE, no CHECK pairing it to
--     `grantee_type='facility'` → **NOT fixed here**; measured mitigation: `public.consents` has
--     NO client INSERT/UPDATE/DELETE policy at all (writes are already RPC-only), so the branch is
--     only reachable through a DEFINER RPC. Registered as **DF-104**.
--   • public.facilities.id (…0010:69 facilities_select) — PRIMARY KEY, never NULL. Safe.
--   • The RPC-internal call sites (`…0064:99`, `…0065:806`, `…0072:67`) all read
--     `IF p_organization_id IS NOT NULL AND has_facility_access(p_organization_id)` — explicitly
--     NULL-guarded. Safe.
--
-- ── DO NOT "RESTORE" THE GRANT ──────────────────────────────────────────────────────────────
-- A `SECURITY DEFINER` function owned by `postgres` (the table owner) executes with the OWNER's
-- privileges and bypasses BOTH RLS and this client-role privilege check. Phase-7's
-- api_book_appointment (07-05) / api_reschedule_appointment (07-06) therefore need NO grant
-- restored here. If some future write appears to need `GRANT INSERT … TO authenticated` on this
-- table, that write is on the WRONG SIDE of the boundary — move it into the DEFINER RPC instead
-- of re-opening the door. Same reasoning, verbatim, as `…0109:25-32`.
--
-- ── Why `anon` is in the REVOKE ─────────────────────────────────────────────────────────────
-- `…0010:133-144` records that hosted Supabase grants the client roles table DML out-of-band via a
-- platform bootstrap (`ALTER DEFAULT PRIVILEGES … GRANT … TO anon, authenticated`). Locally `anon`
-- holds nothing, so `REVOKE … FROM anon` is a harmless NO-OP; on cloud `wumi-health-dev` that
-- bootstrap fired when `…0037` ran CREATE TABLE, so `anon` may hold a REAL residual DML grant
-- there. Revoking from both roles is what makes this fix hold on cloud (ENGINEERING.md §2).
--
-- ── What is deliberately RETAINED (do not over-revoke) ──────────────────────────────────────
--   • `GRANT SELECT … TO authenticated`   — the patient's own read path (`p_appointments_select`)
--                                            and the 07-08 realtime subscription read through it;
--   • policy `p_appointments_select`      — live definition is `…0047:199-208`;
--   • trigger `appointments_audit`        — the immutable audit trail (authz.audit_row);
--   • `service_role`                      — untouched (the `…0046` baseline grants stand).
--
-- ── Blast radius: ZERO rows, MEASURED on both databases ─────────────────────────────────────
--   • LOCAL   `SELECT count(*), count(*) FILTER (WHERE organization_id IS NULL) FROM
--             public.appointments` → `total=0, nullorg=0` (run 2026-07-28, this plan).
--   • CLOUD   `wumi-health-dev`, read-only spike G3 (plan 07-01, `07-01-SUMMARY.md`) →
--             `total=0, nullorg=0, nullpract=0, nullwindow=0`.
--   So the `SET NOT NULL` below cannot fail on data on either database. The guarded `DO` block is
--   kept anyway (RESEARCH LBF-11) so a future re-run fails LOUDLY instead of silently.
--   • NOTHING in `lib/` reads or writes public.appointments (2 l10n string hits only).
--   • `supabase/seed.sql` inserts NO appointment row (the Phase-7 scaffold is fully commented).
--   • The only tests touching the table assert CATALOG facts (`fhir_schema_test.sql` 12/24/36,
--     `audit_trigger_gate_test.sql` 15) — all still true after this migration.
--
-- Depends on: migration 037 (the table, the grant and the 3 policies narrowed here), 004/019
-- (public.facilities), 047 (the live SELECT policy — untouched). Portable standard SQL (D-02):
-- idempotent (REVOKE / DROP POLICY IF EXISTS / ADD COLUMN IF NOT EXISTS / SET NOT NULL are all
-- naturally re-runnable); no secrets; no local-only settings; no PHI.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) Table-level privilege — remove the write verbs from BOTH client roles. SELECT is KEPT.
-- ════════════════════════════════════════════════════════════════════════════════════════════
REVOKE INSERT, UPDATE, DELETE ON public.appointments FROM anon, authenticated;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) Drop the three permissive client write policies. With the privilege revoked these are
--     already unreachable, but they are removed so the catalog states the boundary honestly —
--     nobody should read `\d public.appointments` and believe a client INSERT path exists, and
--     nobody should read `has_facility_access(organization_id)` there and copy the pattern.
-- ════════════════════════════════════════════════════════════════════════════════════════════
DROP POLICY IF EXISTS p_appointments_insert ON public.appointments;
DROP POLICY IF EXISTS p_appointments_update ON public.appointments;
DROP POLICY IF EXISTS p_appointments_delete ON public.appointments;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) The Phase-7 columns. All nullable/defaulted → no rewrite hazard, no data migration.
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.appointments
  ADD COLUMN IF NOT EXISTS is_overbook             boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS overbook_reason         text,
  ADD COLUMN IF NOT EXISTS timezone                text,
  ADD COLUMN IF NOT EXISTS previous_appointment_id uuid REFERENCES public.appointments(id),
  ADD COLUMN IF NOT EXISTS cancellation_reason     text,
  ADD COLUMN IF NOT EXISTS booked_by_uid           uuid REFERENCES auth.users(id),
  ADD COLUMN IF NOT EXISTS desired_date            date;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (4) D7-26 IN FULL — the intended WALL TIME, stored, not merely displayable.
--
-- WHY THIS IS NOT DECORATIVE. A `timestamptz` is an INSTANT. Rendering a future appointment
-- correctly needs the instant + an IANA zone — but the instant was itself computed by applying
-- TODAY's UTC offset to the wall time the patient chose. If the zone's RULES change between now
-- and the appointment (Pakistan observed DST in 2002 and again in 2008-09, so this is a real
-- precedent, not a hypothetical), the instant silently re-renders at a different wall time and the
-- ORIGINAL INTENT — "09:00 at the clinic" — is unrecoverable. the footguns checklist's storage rule for
-- future scheduled events is wall time + IANA zone, not a precomputed instant. The availability
-- RULES (07-07) already store wall time; a booked row now does too, so a future zone-rule change
-- is REPAIRABLE (compare stored wall time against the re-derived instant and correct).
--
-- WHY GENERATED, NOT PLAIN COLUMNS. A second hand-maintained source of truth is exactly how this
-- guarantee rots: some later writer forgets the two columns and the row lies. GENERATED makes it
-- structural — every writer supplies `timezone` ONLY and gets correct wall time for free, and a
-- writer that DOES try to supply them is REFUSED by PostgreSQL.
--
-- MEASURED on this stack before committing to the design (M-001 — read it, do not compose it):
--   • `pg_proc` oid 1159 `timezone(text, timestamptz) → timestamp` is `provolatile='i'`
--     (IMMUTABLE) and `proisstrict='t'` — so the expression is LEGAL in a STORED generated column
--     (a STABLE expression would have been rejected with 42P17), and a NULL `timezone` yields a
--     NULL local value rather than an error (waitlist rows carry neither).
--   • A `CREATE TABLE … GENERATED ALWAYS AS (start_time AT TIME ZONE timezone) STORED` really was
--     created on this database (probe, rolled back).
--   • An INSERT naming the generated column raises **`428C9` "cannot insert a non-DEFAULT value
--     into column"** — OBSERVED with `\set VERBOSITY verbose`, not quoted from memory.
--   • An invalid zone string is rejected at write time with **`22023` "time zone … not
--     recognized"** — so the zone value is validated by the generation expression itself.
--   • `timestamptz '2026-08-01 09:00:00+05' AT TIME ZONE 'Asia/Karachi'` → `2026-08-01 09:00:00`.
--
-- ⚠ WRITERS: name `timezone` in your INSERT/UPDATE column list and NEVER these two.
--   (api_book_appointment — 07-05; api_reschedule_appointment — 07-06.)
-- ⚠ COUPLED FALLBACK (07-04-PLAN): if a generated column ever has to be replaced by plain columns,
--   the SAME change MUST re-add explicit writes of both columns to EVERY writer, plus a CHECK
--   requiring them non-NULL for occupying statuses. Never switch one without the other, and never
--   leave bare nullable columns — that is the rot this design exists to prevent.
--
-- Separate ALTER statements: the generation expressions reference `timezone`, which is added by
-- statement (3) above. (Both statements run in the one implicit transaction of this migration.)
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.appointments
  ADD COLUMN IF NOT EXISTS start_time_local timestamp
    GENERATED ALWAYS AS (start_time AT TIME ZONE timezone) STORED;

ALTER TABLE public.appointments
  ADD COLUMN IF NOT EXISTS end_time_local timestamp
    GENERATED ALWAYS AS (end_time AT TIME ZONE timezone) STORED;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (5) D7-11 — organization_id NOT NULL. Guarded so it fails LOUDLY rather than silently on the
--     cloud pass (RESEARCH LBF-11). Both databases measured at 0 NULL rows (see header).
-- ════════════════════════════════════════════════════════════════════════════════════════════
DO $$
DECLARE
  v_null_orgs bigint;
BEGIN
  SELECT count(*) INTO v_null_orgs
  FROM public.appointments
  WHERE organization_id IS NULL;

  IF v_null_orgs > 0 THEN
    RAISE EXCEPTION
      'migration 112 refuses to continue: % appointment row(s) have a NULL organization_id. '
      'D7-11 requires organization_id NOT NULL to close the has_facility_access(NULL) widening. '
      'Backfill or delete those rows first — do NOT relax this migration.',
      v_null_orgs
      USING ERRCODE = 'P0001';
  END IF;
END $$;

ALTER TABLE public.appointments
  ALTER COLUMN organization_id SET NOT NULL;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (6) Record the boundary + the column semantics in the catalog, so they are visible to anyone
--     introspecting the table (`\d+ public.appointments`) and not only to a reader of this file.
-- ════════════════════════════════════════════════════════════════════════════════════════════
COMMENT ON TABLE public.appointments IS
  'FHIR Appointment (D2-07/08/11). WRITES ARE RPC-ONLY (D7-12, migration 112): anon/authenticated '
  'hold SELECT only, and there is no client INSERT/UPDATE/DELETE policy. Rows are created and '
  'amended EXCLUSIVELY by the SECURITY DEFINER api_book_appointment / api_reschedule_appointment / '
  'api_cancel_appointment / api_arrive_appointment / api_mark_noshow, which run as the table owner '
  'and bypass both RLS and the client-role privilege check — they need no GRANT here, so DO NOT '
  'RESTORE THE GRANT. organization_id is NOT NULL (D7-11) because authz.has_facility_access(NULL) '
  'is TRUE for any facility member. Double-booking is prevented STRUCTURALLY by the partial '
  'EXCLUDE constraint appointments_no_practitioner_overlap (migration 114), not by the RPC — the '
  'RPC is UX over the constraint.';

COMMENT ON COLUMN public.appointments.is_overbook IS
  'D7-05: a deliberate staff overbook. TRUE takes the row OUTSIDE the partial EXCLUDE predicate, '
  'so it is only ever set by an RPC after validating staffhood AND a non-blank reason (the column '
  'stores the VALIDATED value, never the raw client parameter).';
COMMENT ON COLUMN public.appointments.overbook_reason IS
  'D7-05: the audited justification for an overbook. appointments_overbook_reason_chk (migration '
  '114) rejects a blank/whitespace-only reason — the flag alone is not a licence.';
COMMENT ON COLUMN public.appointments.timezone IS
  'D7-26: the IANA zone (e.g. Asia/Karachi) the appointment was booked in, copied from the '
  'facility at booking time. THE ONLY wall-time column a writer supplies — start_time_local and '
  'end_time_local are GENERATED from it. Validated implicitly: an unrecognised zone raises 22023 '
  'when the generation expression evaluates.';
COMMENT ON COLUMN public.appointments.start_time_local IS
  'D7-26 GENERATED (start_time AT TIME ZONE timezone): the INTENDED WALL TIME, zone-free. Do NOT '
  'name this column in any INSERT/UPDATE column list — PostgreSQL raises 428C9. It exists so a '
  'future DST/zone-rule change is REPAIRABLE from stored data rather than unrecoverable.';
COMMENT ON COLUMN public.appointments.end_time_local IS
  'D7-26 GENERATED (end_time AT TIME ZONE timezone): see start_time_local.';
COMMENT ON COLUMN public.appointments.previous_appointment_id IS
  'D7-16 / FHIR R5 Appointment.previousAppointment (0..1): the row this one replaced in a '
  'reschedule. originatingAppointment (recurrence) is deliberately NOT modelled — DF-94.';
COMMENT ON COLUMN public.appointments.cancellation_reason IS
  'D7-18 / D7-16: why the appointment was cancelled; api_reschedule_appointment sets the literal '
  'value ''rescheduled'' on the row it supersedes.';
COMMENT ON COLUMN public.appointments.booked_by_uid IS
  'The auth.users id of whoever performed the booking — the PROXY/STAFF booker, which may differ '
  'from the subject patient (D7-08). The immutable audit_log row remains the authority; this '
  'column is the cheap in-row projection the schedule reads use.';
COMMENT ON COLUMN public.appointments.desired_date IS
  'LBF-9: a waitlist row carries a desired DATE instead of a start/end window, which is why '
  'appointments_timed_bounds_chk (migration 114) exempts status = ''waitlist''. NULL for every '
  'other status. No Phase-7 producer — see DF-100.';
