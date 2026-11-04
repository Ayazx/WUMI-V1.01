-- ════════════════════════════════════════════════════════════════════════════════════════════
-- Migration 113 (Phase 7 · plan 07-04) — public.facilities gains a TIMEZONE and a BOOKING MODE,
-- plus authz.facility_day_start() — the per-facility "today" boundary.
--
-- ── WHY A PER-FACILITY ZONE (D7-27) ─────────────────────────────────────────────────────────
-- `…0072` already fixed the worst version of this bug: `api_get_clinician_worklist` bounded
-- "Today's patients" by day-truncating a BARE now() — i.e. the SERVER (UTC) day — so a Pakistani
-- clinic's "today" flipped at 05:00 PKT and a patient seen at 02:00 PKT vanished from the list.
-- (That anti-pattern is described here in WORDS and never written out literally anywhere in this
-- file — not even to name the gate that forbids it — so 07-04's grep gate for it stays
-- DISCRIMINATING: it can only match real code, never a comment quoting the bug.)
-- That migration isolated the boundary into `authz.clinic_day_start()` with a FIXED
-- 'Asia/Karachi', and said in its own header: *"A future multi-timezone (non-PK) deployment swaps
-- the fixed zone for a per-facility zone — the boundary is now isolated in one helper so that
-- change is one place, not scattered inline."* This migration is that swap's first half: the
-- facility now OWNS its zone, and scheduling reads it.
--
-- the footguns checklist, storage rules: **"Today" is a timezone question — whose today?** For a booking
-- calendar the answer is unambiguous: the FACILITY's. The patient may be travelling; the server is
-- in UTC; neither defines when the clinic's Tuesday starts.
--
-- `authz.clinic_day_start()` is deliberately LEFT IN PLACE and untouched — `…0072`'s worklist RPC
-- still calls it and this plan does not rewrite Phase-4 behaviour (append-only, D-02). The two
-- helpers agree for every Pakistani facility, because the default below IS 'Asia/Karachi'.
--
-- ── WHY booking_mode (the DF-92 seam) ───────────────────────────────────────────────────────
-- Founder Q-06: *"Doctors/hospitals can choose whether they want the token system, the appointment
-- system, or both."* Phase 7 ships TIMED APPOINTMENTS ONLY; the OPD token/queue modality is its own
-- slice (DF-92). The deferred-work registry entry DF-92 says explicitly: **"Do NOT drop the mode column from
-- the Phase-7 schema — it is the seam this depends on."** So the column lands now, defaulted to
-- 'appointments', and nothing in Phase 7 branches on it yet.
--
-- ── Zone validation: why an expression and not pg_timezone_names ────────────────────────────
-- MEASURED, not assumed: `pg_timezone_names` is a set-returning function with `provolatile='s'`
-- (STABLE), and a CHECK constraint may not contain a subquery at all — so "CHECK that it resolves
-- against pg_timezone_names" is not directly expressible. The validation expression below uses only
-- IMMUTABLE parts: a constant timestamptz and `timezone(text, timestamptz)` (`pg_proc` oid 1159,
-- `provolatile='i'`). OBSERVED behaviour on this stack: 'Asia/Karachi' / 'Europe/London' / 'UTC'
-- are accepted; 'Not/AZone' is REJECTED with SQLSTATE **22023 "time zone … not recognized"**. The
-- rejection is a raise rather than a false CHECK — which is louder and names the offending value.
--
-- Depends on: migration 004 (public.facilities), 019 (its FHIR-Organization graduation),
-- 072 (authz.clinic_day_start — the analog this mirrors). Portable standard SQL (D-02): idempotent
-- (ADD COLUMN IF NOT EXISTS / DROP CONSTRAINT IF EXISTS then ADD / CREATE OR REPLACE FUNCTION);
-- no secrets; no local-only settings; no PHI.
-- ════════════════════════════════════════════════════════════════════════════════════════════

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (1) The columns. Both NOT NULL with a default, so every existing facility row is valid
--     immediately and no backfill is needed.
-- ════════════════════════════════════════════════════════════════════════════════════════════
ALTER TABLE public.facilities
  ADD COLUMN IF NOT EXISTS timezone     text NOT NULL DEFAULT 'Asia/Karachi',
  ADD COLUMN IF NOT EXISTS booking_mode text NOT NULL DEFAULT 'appointments';

-- DROP-then-ADD (the `…0100` idiom): a bare ADD against an already-present constraint silently
-- fails to re-scope it, so a re-run could leave a stale definition in place.
ALTER TABLE public.facilities
  DROP CONSTRAINT IF EXISTS facilities_timezone_valid_chk;
ALTER TABLE public.facilities
  ADD CONSTRAINT facilities_timezone_valid_chk
  CHECK ((timestamptz '2000-01-01 00:00:00+00' AT TIME ZONE timezone) IS NOT NULL);

ALTER TABLE public.facilities
  DROP CONSTRAINT IF EXISTS facilities_booking_mode_chk;
ALTER TABLE public.facilities
  ADD CONSTRAINT facilities_booking_mode_chk
  CHECK (booking_mode IN ('token', 'appointments', 'both'));

COMMENT ON COLUMN public.facilities.timezone IS
  'D7-27: the facility''s IANA timezone (default Asia/Karachi — Pakistan is one zone with no DST). '
  'Defines the facility-local calendar day for availability, free-slot projection and the '
  'scheduling day boundary (authz.facility_day_start), and is copied onto every appointment row as '
  'appointments.timezone (D7-26). Validated by facilities_timezone_valid_chk: an unrecognised zone '
  'raises 22023.';

COMMENT ON COLUMN public.facilities.booking_mode IS
  'DF-92 SEAM — DO NOT DROP. Which booking modality this facility offers: token (OPD arrival-order '
  'queue) | appointments (timed slots) | both. Phase 7 builds ONLY the timed-appointment modality '
  'and nothing branches on this column yet; the token/queue flow is a deferred slice. The column '
  'exists now so that slice is additive rather than a re-architecture ("no v2").';

-- ════════════════════════════════════════════════════════════════════════════════════════════
-- (2) authz.facility_day_start(uuid) — the FACILITY-LOCAL "today" boundary, single source of
--     truth for Phase-7 scheduling. Mirrors authz.clinic_day_start() (…0072) but keyed to the
--     facility's own zone.
--
--     SECURITY DEFINER — and this is a DELIBERATE difference from clinic_day_start(), which is
--     LANGUAGE sql and NOT definer. clinic_day_start() reads NO table; this one reads
--     public.facilities, whose only SELECT policy (`…0010:69` facilities_select) gates on
--     `authz.has_facility_access(id)`. A PATIENT is not a member of the clinic they are booking at,
--     so an invoker-rights version would see zero rows for the most common caller and silently
--     return the WRONG DAY. Returning a facility-local midnight leaks nothing (it is derived from a
--     non-PHI configuration column for a facility id the caller already named).
--
--     plpgsql, not LANGUAGE sql: the house rule (ENGINEERING.md "What NOT to Use") is that a DEFINER
--     helper must be plpgsql, because the planner INLINES a LANGUAGE sql function and re-triggers
--     RLS evaluation in the caller's context. This helper is not used in any RLS policy today, but
--     writing it definer-and-inlinable would leave that trap armed for whoever adds one.
--
--     COALESCE to 'Asia/Karachi' keeps the function TOTAL: an unknown facility id (or NULL) yields
--     the national default rather than NULL, so a caller can never silently compare against a NULL
--     boundary and match zero rows.
-- ════════════════════════════════════════════════════════════════════════════════════════════
CREATE OR REPLACE FUNCTION authz.facility_day_start(p_facility_id uuid)
RETURNS timestamptz
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_zone text;
BEGIN
  SELECT f.timezone INTO v_zone
  FROM public.facilities f
  WHERE f.id = p_facility_id;

  v_zone := COALESCE(v_zone, 'Asia/Karachi');

  -- Truncate in the FACILITY's wall clock, then re-anchor to an instant. Never
  -- date_trunc over a bare now() (that is the …0072 bug), and never offset arithmetic
  -- (an offset is one frame of the film; the zone carries the rules).
  RETURN date_trunc('day', now() AT TIME ZONE v_zone) AT TIME ZONE v_zone;
END;
$$;

COMMENT ON FUNCTION authz.facility_day_start(uuid) IS
  'D7-27: the start (as timestamptz) of the current calendar day in the FACILITY''s own timezone. '
  'The single source of truth for the Phase-7 scheduling day boundary — never date_trunc over a '
  'bare now(), which is the UTC server day and flips at 05:00 PKT (the …0072 bug). Falls back to '
  'Asia/Karachi for an unknown/NULL facility so the result is never NULL.';

REVOKE ALL ON FUNCTION authz.facility_day_start(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION authz.facility_day_start(uuid) TO authenticated;
