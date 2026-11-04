#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
# Phase-7 Scheduling & Atomic Booking — THE GENUINE TWO-SESSION BOOKING RACE (APPT-02, D7-14).
#
# Proves that public.api_book_appointment is ATOMIC under REAL concurrency: two live sessions book
# the SAME practitioner + the SAME window, the loser is decided by the partial EXCLUDE constraint's
# index lock, and exactly one appointment row survives.
#
# ── Cloned from `race/pharmacy_claim_race.sh` (06-04, review finding M8) ───────────────────────────
# That file is the measured source of truth for WHY this is a shell harness and not a pgTAP
# assertion. Reproduced here because the reasoning is identical and a reader of THIS file must not
# have to go find it:
#   • pgTAP files run inside BEGIN/ROLLBACK, so a second session cannot see the test's uncommitted
#     fixtures — a race needs committed rows and two connections.
#   • dblink (the usual escape hatch) is UNAVAILABLE to the role that runs the suite. Measured on
#     this stack:
#       - `supabase test db` connects as current_user=postgres, is_superuser=off.
#       - postgres cannot reach a superuser role (`SET ROLE supabase_admin` -> permission denied).
#       - dblink_connect() fails "password or GSSAPI delegated credentials required": the local
#         stack uses trust auth, so no password is actually used, and dblink's security check
#         rejects that for a non-superuser — supplying `password=...` does not help, because the
#         check tests whether the password was USED, not whether it was offered.
#       - dblink_connect_u() (which skips that check) is permission-denied: the dblink functions are
#         owned by supabase_admin, so postgres cannot even grant itself EXECUTE.
#   => Two real client connections are the only way to get a genuine race here.
#
# appointment_booking_test.sql still covers the SEQUENTIAL 23P01 case (row 51) — but THIS file is
# the actual proof of the concurrency property. Two sequential calls in one session prove
# idempotency, NOT locking. Concretely: a regression that replaced the unconditional INSERT with
# "SELECT for a conflict, then INSERT" would keep row 51 GREEN (the second call still sees the first
# call's committed row) while double-booking under real concurrency. Only this harness can see that.
#
# ── HOW THE WAIT SHAPE DIFFERS FROM THE PHARMACY CLONE (Wave-0 spike G4 measured it) ───────────────
# The pharmacy harness races a zero-row-UPDATE: B blocks on A's uncommitted ROW lock, then
# re-evaluates its WHERE against A's committed row and updates 0 rows. Here both sessions INSERT,
# and the arbiter is the partial EXCLUDE constraint's GiST index: B blocks on A's uncommitted
# speculative index entry and, once A commits, raises SQLSTATE 23P01 (exclusion_violation).
# Spike G4 (07-01) confirmed EMPIRICALLY, before either the constraint or the RPC existed, that this
# shape ALSO parks session B at wait_event_type='Lock' — i.e. the gate condition below is valid for
# an INSERT/INSERT race and not only for the pharmacy's UPDATE/UPDATE one. The observed output is
# pasted in 07-01-SUMMARY.md. Only wait_event_TYPE is asserted, never wait_event: the latter reads
# `transactionid` here and is an implementation detail that would rot.
#
# ── TWO MODES, because ONE mutation cannot be seen by one of them ──────────────────────────────────
#   RACE_MODE=atomic   (default) two PATIENTS book the same ON-GRID window.
#                      EXPECT: B Lock-waits, exactly ONE booked:true, the loser gets a TYPED
#                      slot_taken with alternatives, exactly ONE live row.
#                      This is what `mutate_and_run.sh drop-exclusion` turns RED (2 winners).
#   RACE_MODE=overbook a patient books the window, then STAFF overbooks the SAME window with the
#                      D7-05 flag + a reason.
#                      EXPECT: BOTH succeed and TWO live rows exist, exactly one of them
#                      is_overbook — because an is_overbook=true row is OUTSIDE the partial
#                      predicate. This is what `mutate_and_run.sh widen-predicate` turns RED: with
#                      the predicate's `NOT is_overbook` limb removed the overbook row is suddenly
#                      INSIDE it and the sanctioned bypass breaks. The atomic mode CANNOT see that mutation
#                      (it stays green — both its rows are non-overbook and still collide), which is
#                      exactly why this second mode exists.
#
# ── THE PUBLISHED GRID IS A HARD PRECONDITION ─────────────────────────────────────────────────────
# 07-05's window gate refuses any window that is not on the practitioner's published availability,
# so a harness that assumed `supabase/seed.sql`'s fixture would refuse BOTH sessions and no race
# would ever happen. It SELF-SEEDS its own practitioner_availability rows (one per weekday, so the
# run is deterministic on any day of the week) and computes an ON-GRID window ONCE, in the FACILITY's
# zone, passing the resolved instants to both sessions as literals — never re-deriving `now()` per
# session, which would race the midnight boundary.
#
# ── The choreography (deterministic — no timing luck; the assertion never depends on a sleep) ──────
#   1. Session A: BEGIN -> book -> hold the transaction open (pg_sleep) -> COMMIT.
#   2. Wait until A is provably parked in pg_sleep, i.e. its insert ran and its index lock is held.
#   3. Session B: book the SAME practitioner + window. In atomic mode it blocks on A's entry.
#   4. ASSERT B is genuinely Lock-waiting (pg_stat_activity.wait_event_type='Lock'). This is what
#      makes the race REAL: B's outcome is decided by the lock, not by call order. If B never
#      blocks, the race did not happen and this harness FAILS LOUDLY rather than passing vacuously.
#   5. A commits. B unblocks, its speculative insert conflicts -> 23P01 -> the RPC returns a TYPED
#      slot_taken (never a raw SQLSTATE to the client).
#   6. ASSERT exactly one booked row exists for that practitioner+window.
#
# ── Residue (honest) ──────────────────────────────────────────────────────────────────────────────
# A race needs COMMITTED rows, so this file cannot be BEGIN/ROLLBACK-wrapped like the pgTAP suite. It
# creates a fixed-UUID `bce…` cohort, cleans it up on exit (including on failure, via the EXIT trap),
# and re-cleans on entry so a killed run self-heals. The one thing it CANNOT remove is the handful of
# authz.audit_log rows its writes generate: audit_log is append-only by design (authz.audit_block()
# RAISEs unconditionally on UPDATE/DELETE — there is no bypass, which is the point). Those rows are
# non-PHI, reference deleted PKs, and are the intended behaviour of an immutable log.
#
# ── Usage ─────────────────────────────────────────────────────────────────────────────────────────
#   bash supabase/tests/race/appointment_booking_race.sh                    # atomic (default)
#   RACE_MODE=overbook bash supabase/tests/race/appointment_booking_race.sh # D7-05 bypass mode
#   PSQL_DSN='postgresql://user:pass@host:5432/postgres' bash …/appointment_booking_race.sh  # cloud
#     (psql still runs inside the local db container — only the target DSN changes. Over a remote
#      pooler each poll costs a fresh TLS connection, so widen HOLD_SECS, e.g. HOLD_SECS=25.)
# Exit 0 = booking is atomic under a real race. Non-zero = it is not (read the failure).
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
set -uo pipefail

DB_CONTAINER="${DB_CONTAINER:-supabase_db_wumi-health}"
HOLD_SECS="${HOLD_SECS:-8}"   # how long session A holds its uncommitted index lock (pg_sleep)
RACE_MODE="${RACE_MODE:-atomic}"
case "$RACE_MODE" in
  atomic|overbook) ;;
  *) echo "usage: RACE_MODE=<atomic|overbook> bash $0" >&2; exit 64 ;;
esac

if [ -n "${PSQL_DSN:-}" ]; then
  PSQL_BASE=(docker exec -i "$DB_CONTAINER" psql "$PSQL_DSN" -v ON_ERROR_STOP=1 -qtAX)
else
  PSQL_BASE=(docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -qtAX)
fi

PAT_A='bce00000-0000-0000-0000-0000000000a1'   # patient A's auth user
PAT_B='bce00000-0000-0000-0000-0000000000a2'   # patient B's auth user
PATIENT_A='bce00000-0000-0000-0000-0000000000b1'
PATIENT_B='bce00000-0000-0000-0000-0000000000b2'
DOC_USER='bce00000-0000-0000-0000-0000000000d1'   # the practitioner's user — also the STAFF actor
PRACT='bce00000-0000-0000-0000-0000000000c1'      # the contested practitioner
FAC='bce00000-0000-0000-0000-0000000000f1'

OUT_DIR="$(mktemp -d 2>/dev/null || echo "${TMPDIR:-/tmp}/apptrace$$")"
mkdir -p "$OUT_DIR"
FAILED=0

sql() { "${PSQL_BASE[@]}" -c "$1"; }

fail() { echo "  FAIL: $*"; FAILED=1; }
pass() { echo "  ok:   $*"; }

echo "=== Phase-7 atomic booking — GENUINE TWO-SESSION RACE (APPT-02 / D7-14) ==="
echo "  mode: $RACE_MODE"

# ── PREFLIGHT: refuse to run — and refuse to PASS — before the substrate exists. ───────────────────
# Without this guard a Wave-0 run would die inside setup with a confusing error, or (worse) a future
# edit could make the outcome checks vacuous. A missing RPC is not a pass; it is a loud refusal.
RPC_PRESENT=$(sql "SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                    WHERE n.nspname='public' AND p.proname='api_book_appointment';" 2>/dev/null | tr -d '[:space:]')
EXCL_PRESENT=$(sql "SELECT count(*) FROM pg_constraint
                     WHERE conrelid='public.appointments'::regclass AND contype='x';" 2>/dev/null | tr -d '[:space:]')
if [ "${RPC_PRESENT:-0}" -lt 1 ]; then
  echo
  echo "  public.api_book_appointment present : ${RPC_PRESENT:-0} (needs 07-05)"
  echo "  RESULT: NOT RUN — refusing to report a pass over an absent RPC (M-025: a gate that"
  echo "          reports 'skipped' is reporting NOTHING, not PASS)."
  exit 2
fi
# NB: the EXCLUDE constraint is deliberately NOT a hard precondition — `mutate_and_run.sh
# drop-exclusion` removes it ON PURPOSE and needs this harness to RUN and then FAIL. Refusing to
# start would turn the mutation proof into a refusal, which is not the same thing as a RED.
echo "  preflight: api_book_appointment=$RPC_PRESENT  exclusion_constraints_on_appointments=$EXCL_PRESENT"

cleanup() {
  "${PSQL_BASE[@]}" >/dev/null 2>&1 <<'CLEAN'
DELETE FROM public.appointments WHERE practitioner_id = 'bce00000-0000-0000-0000-0000000000c1'
   OR patient_id IN ('bce00000-0000-0000-0000-0000000000b1','bce00000-0000-0000-0000-0000000000b2');
DELETE FROM public.practitioner_availability
 WHERE practitioner_id = 'bce00000-0000-0000-0000-0000000000c1';
DELETE FROM public.practitioner_availability_overrides
 WHERE practitioner_id = 'bce00000-0000-0000-0000-0000000000c1';
DELETE FROM public.practitioners        WHERE id = 'bce00000-0000-0000-0000-0000000000c1';
DELETE FROM public.patients             WHERE id IN ('bce00000-0000-0000-0000-0000000000b1',
                                                     'bce00000-0000-0000-0000-0000000000b2');
DELETE FROM public.facility_memberships WHERE user_id IN ('bce00000-0000-0000-0000-0000000000d1');
DELETE FROM public.facilities           WHERE id = 'bce00000-0000-0000-0000-0000000000f1';
DELETE FROM auth.users WHERE id IN (
  'bce00000-0000-0000-0000-0000000000a1','bce00000-0000-0000-0000-0000000000a2',
  'bce00000-0000-0000-0000-0000000000d1');
CLEAN
}
trap cleanup EXIT

# ── Setup: a committed cohort, INCLUDING the published grid the window gate requires. Cleaned
#    first so a previously-killed run self-heals.
cleanup
if ! "${PSQL_BASE[@]}" > "$OUT_DIR/setup.log" 2>&1 <<SETUP
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','$PAT_A','authenticated','authenticated','race_appt_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','$PAT_B','authenticated','authenticated','race_appt_b@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','$DOC_USER','authenticated','authenticated','race_appt_doc@test.wumi');

INSERT INTO public.facilities (id, name, type, timezone) VALUES
  ('$FAC','Race Test — Booking Clinic','clinic','Asia/Karachi');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('$DOC_USER','$FAC','doctor');

INSERT INTO public.practitioners (id, user_id, given_name, family_name, active) VALUES
  ('$PRACT','$DOC_USER','Race','Doctor', true);

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('$PATIENT_A','$PAT_A', authz.issue_app_id(),'Race','PatientA','female','1990-02-15'),
  ('$PATIENT_B','$PAT_B', authz.issue_app_id(),'Race','PatientB','male','1988-11-02');

-- THE PUBLISHED GRID (07-07). Self-seeded rather than assumed from supabase/seed.sql, so this
-- harness is runnable standalone and on cloud through PSQL_DSN. One rule per weekday => whatever
-- day the run happens, tomorrow is on the grid.
INSERT INTO public.practitioner_availability
  (practitioner_id, organization_id, weekday, starts_at_local, ends_at_local, slot_minutes, effective_from)
SELECT '$PRACT','$FAC', g, time '09:00', time '17:00', 30,
       ((now() AT TIME ZONE 'Asia/Karachi')::date - 1)
FROM generate_series(0,6) g;
SETUP
then
  echo "SETUP FAILED:"; cat "$OUT_DIR/setup.log"; exit 1
fi

# The contested window, resolved ONCE through the FACILITY's zone and handed to both sessions as a
# literal. Deriving it independently inside each session would let a midnight rollover between them
# put the two sessions on different days — a silent non-race that the step-2 gate would then report
# as a failure for the wrong reason.
WIN_START=$(sql "SELECT ((((now() AT TIME ZONE authz.facility_zone('$FAC'))::date + 1)
                          + time '09:00') AT TIME ZONE authz.facility_zone('$FAC'))::text;" | tr -d '\r')
WIN_END=$(sql   "SELECT ((((now() AT TIME ZONE authz.facility_zone('$FAC'))::date + 1)
                          + time '09:30') AT TIME ZONE authz.facility_zone('$FAC'))::text;" | tr -d '\r')

if [ -z "${WIN_START// /}" ] || [ -z "${WIN_END// /}" ]; then
  echo "  FAIL: could not resolve the contested window"; exit 1
fi

# Refuse to race a window the RPC would refuse anyway: without this, a broken grid would make BOTH
# sessions return not_bookable, exactly one row would exist (zero), and a careless outcome check
# could read that as "one winner". Prove the window is bookable BEFORE the race.
BOOKABLE=$(sql "SELECT authz.is_bookable_window('$PRACT','$FAC',
                  timestamptz '$WIN_START', timestamptz '$WIN_END');" | tr -d '[:space:]')
if [ "$BOOKABLE" != "t" ]; then
  echo "  FAIL: the contested window $WIN_START is NOT on the published grid (is_bookable_window=$BOOKABLE)"
  echo "        — the race would be two refusals, not a race. Refusing to continue."
  exit 1
fi
echo "  setup: committed cohort + published grid; contested window $WIN_START -> $WIN_END (ON-GRID)"

# ── Session A: book, then HOLD the transaction open so its index lock persists. ────────────────────
#    Argument list read from pg_proc after the migration landed, not transcribed from a plan (M-004):
#    api_book_appointment(p_patient_id, p_practitioner_id, p_organization_id, p_start_time,
#                         p_end_time, p_is_overbook, p_overbook_reason, p_description).
(
  "${PSQL_BASE[@]}" > "$OUT_DIR/a.out" 2>&1 <<A_SQL
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"$PAT_A","role":"authenticated"}', true);
SELECT 'A_RESULT=' || public.api_book_appointment('$PATIENT_A', '$PRACT', '$FAC',
       timestamptz '$WIN_START', timestamptz '$WIN_END')::text;
SELECT pg_sleep($HOLD_SECS);
COMMIT;
A_SQL
) &
A_PID=$!

# Wait until A is provably parked in pg_sleep -> its insert has run and its index lock is HELD.
A_READY=0
for _ in $(seq 1 60); do
  n=$(sql "SELECT count(*) FROM pg_stat_activity WHERE wait_event='PgSleep' AND state='active';" 2>/dev/null | tr -d '[:space:]')
  if [ "${n:-0}" -ge 1 ] && grep -q 'A_RESULT=' "$OUT_DIR/a.out" 2>/dev/null; then A_READY=1; break; fi
  sleep 0.25
done
[ "$A_READY" = 1 ] || { echo "  FAIL: session A never parked holding its lock"; cat "$OUT_DIR/a.out"; exit 1; }
echo "  step 1: session A booked and is holding an UNCOMMITTED index lock"

# ── Session B: book the SAME practitioner + window. ────────────────────────────────────────────────
#    atomic  : same shape as A, a second patient -> MUST block on A's uncommitted entry.
#    overbook: the STAFF actor with the D7-05 flag + a reason -> is OUTSIDE the partial predicate
#              and must sail past.
if [ "$RACE_MODE" = "overbook" ]; then
  B_SUB="$DOC_USER"; B_PATIENT="$PATIENT_B"
  B_ARGS="true, 'walk-in emergency, consultant agreed'"
else
  B_SUB="$PAT_B";    B_PATIENT="$PATIENT_B"
  B_ARGS="false, NULL"
fi

(
  "${PSQL_BASE[@]}" > "$OUT_DIR/b.out" 2>&1 <<B_SQL
SET ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"$B_SUB","role":"authenticated"}', false);
SELECT 'B_RESULT=' || public.api_book_appointment('$B_PATIENT', '$PRACT', '$FAC',
       timestamptz '$WIN_START', timestamptz '$WIN_END', $B_ARGS)::text;
B_SQL
) &
B_PID=$!

# ── THE PROOF THAT THE RACE IS REAL: B must be genuinely Lock-waiting while A still holds. ─────────
B_BLOCKED=0
for _ in $(seq 1 40); do
  n=$(sql "SELECT count(*) FROM pg_stat_activity
             WHERE wait_event_type='Lock' AND query ILIKE '%api_book_appointment%';" 2>/dev/null | tr -d '[:space:]')
  if [ "${n:-0}" -ge 1 ]; then B_BLOCKED=1; break; fi
  sleep 0.25
done

if [ "$RACE_MODE" = "atomic" ]; then
  if [ "$B_BLOCKED" = 1 ]; then
    pass "step 2: session B is BLOCKED on A's index lock (wait_event_type=Lock) — the race is GENUINE"
  else
    fail "step 2: session B never blocked on A's lock — this was NOT a real race (two sequential calls
        would 'pass' the outcome check vacuously; refusing to report a pass on that basis)"
  fi
else
  # In overbook mode NOT blocking is the expected, correct behaviour: the row is outside the partial
  # predicate, so there is no index entry to contend for. Recorded, never asserted — the outcome
  # check below is what discriminates this mode.
  echo "  step 2: session B lock-wait observed = $B_BLOCKED (informational in overbook mode — an"
  echo "          is_overbook row is OUTSIDE the partial predicate, so 0 is the correct reading)"
fi

wait "$A_PID" 2>/dev/null
wait "$B_PID" 2>/dev/null

A_RES=$(grep -o 'A_RESULT=.*' "$OUT_DIR/a.out" | head -1 | sed 's/^A_RESULT=//')
B_RES=$(grep -o 'B_RESULT=.*' "$OUT_DIR/b.out" | head -1 | sed 's/^B_RESULT=//')
echo "  A -> ${A_RES:-<none>}"
echo "  B -> ${B_RES:-<none>}"

# ── Outcome assertions ────────────────────────────────────────────────────────────────────────────
# Read out of the returned payloads AND out of the table, because they are different claims: a
# payload says what the RPC TOLD each caller, the table says what actually exists. A double book
# shows up in either, and a payload/table disagreement (both told they won, one row) is the exact
# shape the 06-04 read-then-update mutation produced.
winners=0
[ -n "$A_RES" ] && [ "$(printf '%s' "$A_RES" | grep -c '"booked": true')" -ge 1 ] && winners=$((winners+1))
[ -n "$B_RES" ] && [ "$(printf '%s' "$B_RES" | grep -c '"booked": true')" -ge 1 ] && winners=$((winners+1))

live=$(sql "SELECT count(*) FROM public.appointments
             WHERE practitioner_id = '$PRACT'
               AND status IN ('booked','arrived','fulfilled')
               AND tstzrange(start_time, end_time, '[)')
                   && tstzrange(timestamptz '$WIN_START', timestamptz '$WIN_END', '[)');" | tr -d '[:space:]')
overbooks=$(sql "SELECT count(*) FROM public.appointments
                  WHERE practitioner_id = '$PRACT' AND is_overbook
                    AND status IN ('booked','arrived','fulfilled');" | tr -d '[:space:]')

if [ "$RACE_MODE" = "atomic" ]; then
  if [ "$winners" = "1" ]; then
    pass "step 3: EXACTLY ONE session was told booked:true (winners=$winners)"
  else
    fail "step 3: winners=$winners — 2 is a DOUBLE BOOK (the partial EXCLUDE lost its predicate or
        the RPC wrote outside it: SC#2, the phase's headline guarantee, is gone); 0 means neither
        session booked at all"
  fi

  loser="$A_RES"
  [ "$(printf '%s' "$A_RES" | grep -c '"booked": true')" -ge 1 ] && loser="$B_RES"
  if [ "$(printf '%s' "$loser" | grep -c 'slot_taken')" -ge 1 ]; then
    pass "step 4: the LOSER got the TYPED slot_taken result, not a raw SQLSTATE and not a RAISE"
  else
    fail "step 4: the loser's payload carries no slot_taken — got: ${loser:-<none>}"
  fi

  if [ "$(printf '%s' "$loser" | grep -c '"next_free"')" -ge 1 ] \
     && [ "$(printf '%s' "$loser" | grep -c '"next_free": \[\]')" -eq 0 ]; then
    pass "step 5: the loser carries a NON-EMPTY next_free recovery payload (D7-13)"
  else
    fail "step 5: the loser has no usable recovery payload — got: ${loser:-<none>}"
  fi

  if [ "$live" = "1" ]; then
    pass "step 6: EXACTLY ONE live row occupies the contested window (live=$live)"
  else
    fail "step 6: live rows over the contested window = $live, expected 1"
  fi

  if [ "$overbooks" = "0" ]; then
    pass "step 7: the surviving row is NOT an overbook (overbooks=$overbooks) — it is inside the predicate"
  else
    fail "step 7: overbooks=$overbooks — a survivor slipped OUTSIDE the partial predicate"
  fi
else
  if [ "$winners" = "2" ]; then
    pass "step 3: BOTH sessions were told booked:true (winners=$winners) — the D7-05 bypass works"
  else
    fail "step 3: winners=$winners, expected 2 — the sanctioned staff overbook was REFUSED, which is
        what removing the predicate's 'NOT is_overbook' limb does: the is_overbook row is no longer outside it"
  fi

  if [ "$live" = "2" ]; then
    pass "step 4: TWO live rows share the contested window (live=$live)"
  else
    fail "step 4: live rows over the contested window = $live, expected 2"
  fi

  if [ "$overbooks" = "1" ]; then
    pass "step 5: exactly ONE of them is flagged is_overbook (overbooks=$overbooks)"
  else
    fail "step 5: overbooks=$overbooks, expected 1"
  fi
fi

echo
if [ "$FAILED" -eq 0 ]; then
  if [ "$RACE_MODE" = "atomic" ]; then
    echo "RESULT: PASS — booking is ATOMIC under a genuine two-session race (APPT-02 / SC#2)."
  else
    echo "RESULT: PASS — the D7-05 overbook bypass survives a genuine two-session race."
  fi
  exit 0
else
  echo "RESULT: FAIL — see above."
  exit 1
fi
