-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 114 (Phase 7 · plan 07-04) — THE GUARANTEE: double-booking is STRUCTURALLY
-- impossible (APPT-02 / SC#2). A partial `EXCLUDE USING gist` per practitioner, plus the four
-- CHECK constraints that stop a row from slipping AROUND it.
--
-- ── WHY A CONSTRAINT AND NOT THE RPC ────────────────────────────────────────────────────────
-- The success criterion says double-booking is *structurally* impossible. An application-level
-- "is this slot free? … then INSERT" is a race by construction — it is the NAMED defect of the
-- prior build (ENGINEERING.md §11: "RLS hole letting any user hijack booking slots; non-atomic
-- booking"). A constraint is the only thing that survives a bug in every caller, so
-- `api_book_appointment` (07-05) is UX over this constraint, never the enforcement: it INSERTs
-- unconditionally and CATCHES `23P01`, translating it into D7-13's "that slot was just taken".
--
-- ── ONE-DIMENSIONAL BY DESIGN (the DF-93 seam) ──────────────────────────────────────────────
-- The conflict key is PRACTITIONER × TIME (D7-03). Rooms/resources are a second dimension and are
-- deferred to the phase that owns rooms (the deferred-work registry DF-93, target Phase 8: "Booking a room/
-- resource — and widening the exclusion constraint to a second dimension so two doctors cannot be
-- put in the same room — waits for the phase that owns rooms"). Keeping it one-dimensional is what
-- keeps the Phase-7 concurrency proof tractable. The shape below extends by adding a third element
-- (`room_id WITH =`) — additive, no re-architecture.
--
-- ── THE TWO STATUS LISTS DIFFER DELIBERATELY (RESEARCH LBF-9 — read as a PAIR) ──────────────
--   TIMED (bounds required)  : booked · arrived · fulfilled · cancelled · noshow · pending
--   OCCUPYING (blocks a slot): booked · arrived · fulfilled
-- Everything in OCCUPYING is in TIMED; the reverse is false, and each exclusion is deliberate:
--   • `cancelled` leaves OCCUPYING so a cancel FREES the window instantly with no bookkeeping,
--     no sweep and no vacuum delay (D7-18, "cancel any time, no cut-off").
--   • `noshow` leaves OCCUPYING because the time has already passed — a staff member marking a
--     no-show (D7-19) must not leave the practitioner's past hour blocked against a retro fix.
--   • `fulfilled` STAYS in OCCUPYING: a completed visit must still block a retro-booking of the
--     same window, or the calendar's history becomes double-booked after the fact.
--   • `pending` is TIMED but NOT OCCUPYING: a staff-proposed time awaiting patient confirmation
--     must not be able to freeze a provider's calendar without a confirmed patient.
--   • `waitlist` is in NEITHER: it carries a `desired_date`, not a window (FHIR R5
--     Appointment.start/end are 0..1), so requiring bounds would make the status unusable.
--   • `proposed` / `checked-in` / `entered-in-error` are declared unused by D7-17 and are in
--     neither list — they carry no scheduling meaning in Phase 7.
--
-- ── RESERVED-NO-PRODUCER STATUSES (D7-17 honesty — DF-99 / DF-100) ──────────────────────────
-- `pending` and `waitlist` are permitted by `…0037`'s status set and are scoped correctly by the
-- predicates above, but Phase 7 ships **no producer** for either: D7-06 sends self-booking straight
-- to `booked`, and there is no waitlist join/promote flow in scope. They are SCHEMA-RESERVED, the
-- same way `facilities.booking_mode` is (DF-92); the natural producer for both is the deferred OPD
-- token/queue slice. Tracked as **DF-99** (pending) and **DF-100** (waitlist + promotion) so they
-- are named gaps rather than silent placeholders (ENGINEERING.md §2 no-placeholders + §13). Do NOT wire
-- a producer here, and do NOT drop either status from the CHECK — they are the seam.
--
-- ── WHY THE CHECKS EXIST AT ALL: the two ways a row slips AROUND the EXCLUDE (M-003) ────────
-- Testing that overlapping bookings collide is testing the MECHANICS. The M-003 question is
-- "what ELSE can produce a row this constraint does not see?" — there are exactly two, and the
-- second is the opposite of what the decision doc assumed:
--   (1) NULL practitioner_id. `EXCLUDE` conflicts only when every element comparison returns TRUE,
--       and `NULL = NULL` is NULL — never TRUE. A `booked` row with no practitioner therefore
--       conflicts with NOTHING and slips past the entire guarantee.
--       → appointments_live_practitioner_chk.
--   (2) A NULL bound. `tstzrange` is NOT strict (`pg_proc.dat` proisstrict='f'), so
--       `tstzrange(NULL, NULL, '[)')` is `(,)` — the UNIVERSAL range, which overlaps EVERYTHING.
--       So a missing bound does not escape the constraint; it BLOCKS THE PRACTITIONER'S ENTIRE
--       CALENDAR, forever. (RESEARCH LBF-3 corrects D7-15's stated rationale on exactly this
--       point — the decision is right, the reason in CONTEXT.md was backwards.)
--       → appointments_timed_bounds_chk.
-- The predicate below ALSO re-states `practitioner_id IS NOT NULL AND start_time IS NOT NULL AND
-- end_time IS NOT NULL` as belt-and-braces, so the partial index never has to evaluate a universal
-- range even if a CHECK were ever dropped.
--
-- ── WHY btree_gist ──────────────────────────────────────────────────────────────────────────
-- GiST has no built-in equality operator class for `uuid`; btree_gist supplies
-- `gist_uuid_ops DEFAULT FOR TYPE uuid USING gist`, which is what lets `practitioner_id WITH =`
-- sit in the same index as the range's `&&`. It is a PostgreSQL contrib extension shipped with the
-- server and listed in hosted Supabase's `supautils.privileged_extensions`, so `postgres` can
-- create it on cloud too. `pg_available_extensions` on cloud `wumi-health-dev` offers it at 1.7
-- (07-01 spike G3's read-only probe) and on this local stack at 1.7 (measured this plan). No
-- explicit `extensions.gist_uuid_ops` qualification is needed: the default-opclass lookup is a
-- catalog scan over the (type, access-method) pair with no search_path filtering — verified
-- against PG17 source in RESEARCH, and OBSERVED working in 07-01's G4 spike.
--
-- ── OPERATIONAL NOTES ───────────────────────────────────────────────────────────────────────
-- • `CREATE INDEX CONCURRENTLY` is impossible inside a migration (it cannot run in a transaction
--   block and the CLI wraps each file in one), so the EXCLUDE's index builds under ACCESS
--   EXCLUSIVE. That is fine here and ONLY here: the table holds 0 rows on both databases
--   (local measured this plan; cloud measured by 07-01 spike G3). Re-check before any future
--   index change on a populated table.
-- • Violation SQLSTATE is **23P01** (`exclusion_violation`), NOT 23505. The booking RPC's handler
--   is `EXCEPTION WHEN exclusion_violation`.
-- • `tstzrange(timestamptz, timestamptz, text)` is IMMUTABLE, so it is legal as an index
--   expression; `'[)'` (inclusive start, exclusive end) is exactly what makes back-to-back
--   09:00–09:30 and 09:30–10:00 NOT overlap.
-- • Parentheses around the partial `WHERE` predicate are REQUIRED by the grammar.
--
-- Depends on: migration 037 (public.appointments), 112 (is_overbook / overbook_reason / timezone
-- and the NOT NULL org). Portable standard SQL (D-02): idempotent — DROP-then-ADD on every
-- constraint (the `…0100` idiom: a bare ADD against an already-present constraint silently fails
-- to re-scope it, so a re-run could leave a stale definition in place); no secrets; no PHI.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) The extension. Separate statement from the EXCLUDE that consumes it.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA extensions;

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) TIMED statuses must carry BOTH bounds, ordered. Exempts `waitlist` (and the three unused
--     statuses). See the LBF-9 pair in the header — this is the WIDER of the two lists.
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.appointments
  DROP CONSTRAINT IF EXISTS appointments_timed_bounds_chk;
ALTER TABLE public.appointments
  ADD CONSTRAINT appointments_timed_bounds_chk CHECK (
    status NOT IN ('booked', 'arrived', 'fulfilled', 'cancelled', 'noshow', 'pending')
    OR (start_time IS NOT NULL AND end_time IS NOT NULL AND end_time > start_time)
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (3) An OCCUPYING appointment must name a practitioner — the NULL = NULL escape (see header).
--     This is the NARROWER of the two lists, and it is deliberate: a cancelled or no-show row is
--     history and may legitimately have lost its practitioner reference.
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.appointments
  DROP CONSTRAINT IF EXISTS appointments_live_practitioner_chk;
ALTER TABLE public.appointments
  ADD CONSTRAINT appointments_live_practitioner_chk CHECK (
    status NOT IN ('booked', 'arrived', 'fulfilled')
    OR practitioner_id IS NOT NULL
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (4) D7-05: an overbook carries a REAL reason. `is_overbook = true` is the ONE documented way to
--     leave the EXCLUDE predicate, so the reason is the entire accountability story — and a bare
--     `overbook_reason IS NOT NULL` would be satisfied by `''` or `'   '`, buying the bypass with
--     a blank audited justification. btrim(coalesce(...)) is what closes that.
--
--     Deliberately NOT re-stating RESEARCH Code Example 1's reverse limb
--     (`NOT is_overbook AND overbook_reason IS NULL`): a normal booking that happens to carry a
--     stale reason string is INSIDE the EXCLUDE predicate and therefore fully constrained, so the
--     limb buys no safety while making a reschedule that copies fields fail for no reason.
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.appointments
  DROP CONSTRAINT IF EXISTS appointments_overbook_reason_chk;
ALTER TABLE public.appointments
  ADD CONSTRAINT appointments_overbook_reason_chk CHECK (
    NOT is_overbook
    OR btrim(coalesce(overbook_reason, '')) <> ''
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (5) D7-26 made STRUCTURAL: a TIMED row must carry its IANA zone.
--     `timezone` is the only wall-time column a writer supplies (start_time_local / end_time_local
--     are GENERATED from it in `…0112`), so without this CHECK the guarantee is a convention that
--     the first forgetful writer silently breaks — the row would keep a NULL wall time and the
--     patient's intended hour would be unrecoverable after any future zone-rule change.
--
--     Scoped to the TIMED list, not the narrower OCCUPYING one, and that is deliberate: LBF-9
--     keeps bounds on `cancelled` / `noshow` rows *for history*, and a bound whose zone is unknown
--     is un-renderable history. Every writer of those statuses is a flip of an already-booked row,
--     which already carries the zone — so the wider scope costs nothing and closes the gap.
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.appointments
  DROP CONSTRAINT IF EXISTS appointments_wall_time_chk;
ALTER TABLE public.appointments
  ADD CONSTRAINT appointments_wall_time_chk CHECK (
    status NOT IN ('booked', 'arrived', 'fulfilled', 'cancelled', 'noshow', 'pending')
    OR timezone IS NOT NULL
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (6) THE GUARANTEE (APPT-02 / SC#2). Partial: excludes deliberate overbooks (D7-05) and every
--     non-occupying status. Violations raise 23P01.
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.appointments
  DROP CONSTRAINT IF EXISTS appointments_no_practitioner_overlap;
ALTER TABLE public.appointments
  ADD CONSTRAINT appointments_no_practitioner_overlap
  EXCLUDE USING gist (
    practitioner_id                       WITH =,
    tstzrange(start_time, end_time, '[)') WITH &&
  )
  WHERE (
    NOT is_overbook
    AND status IN ('booked', 'arrived', 'fulfilled')
    AND practitioner_id IS NOT NULL
    AND start_time IS NOT NULL
    AND end_time   IS NOT NULL
  );

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (7) Catalog documentation — visible from `\d+ public.appointments`, not only from this file.
-- ════════════════════════════════════════════════════════════════════════════════════════════
COMMENT ON CONSTRAINT appointments_no_practitioner_overlap ON public.appointments IS
  'APPT-02 / SC#2 — THE no-double-book guarantee. Partial EXCLUDE USING gist: one practitioner '
  'cannot hold two overlapping OCCUPYING (booked/arrived/fulfilled) appointments. Half-open [) '
  'bounds, so back-to-back slots do not collide. Violations raise 23P01 (exclusion_violation), '
  'which api_book_appointment catches and returns as a typed slot_taken result. ONE-DIMENSIONAL '
  '(practitioner only) by design — rooms are DF-93, added later as a third element. Do NOT drop '
  'this to "let the RPC handle it": check-then-insert is a race by construction.';

COMMENT ON CONSTRAINT appointments_timed_bounds_chk ON public.appointments IS
  'Every TIMED status (booked/arrived/fulfilled/cancelled/noshow/pending) needs both bounds with '
  'end > start. NOT because a NULL range escapes the EXCLUDE — tstzrange is not strict, so a NULL '
  'bound yields the UNIVERSAL range and would block the practitioner''s entire calendar. waitlist '
  'is exempt (it carries desired_date instead; FHIR start/end are 0..1).';

COMMENT ON CONSTRAINT appointments_live_practitioner_chk ON public.appointments IS
  'An OCCUPYING status (booked/arrived/fulfilled) must name a practitioner: NULL = NULL is never '
  'TRUE, so a NULL practitioner_id would conflict with nothing and slip past the EXCLUDE entirely.';

COMMENT ON CONSTRAINT appointments_overbook_reason_chk ON public.appointments IS
  'D7-05: is_overbook = true is the only sanctioned way out of the EXCLUDE predicate, so it must '
  'carry a non-blank reason. btrim(coalesce(...)) rejects '''' and ''   '', which a bare IS NOT '
  'NULL would have admitted.';

COMMENT ON CONSTRAINT appointments_wall_time_chk ON public.appointments IS
  'D7-26: a TIMED row must carry its IANA zone, because timezone is the only wall-time column a '
  'writer supplies (start_time_local / end_time_local are GENERATED from it). Without this the '
  'intended wall time would be silently unrecoverable after a future zone-rule change.';
