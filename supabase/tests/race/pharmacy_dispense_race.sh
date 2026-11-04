#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
# Phase-6 Pharmacy Vertical — THE GENUINE TWO-SESSION DISPENSE RACE (RX-04, review findings H2/M8).
#
# Proves that public.api_dispense_medication cannot DOUBLE-DISPENSE under REAL concurrency: two live
# sessions dispense the same 30-tablet/0-refill script, the loser is decided by the ROW LOCK, and
# exactly ONE dispense row exists afterwards — 30 tablets handed over, never 60.
#
# ENGINEERING.md §11 names "client-side check-then-insert → race condition = double-booking" as a defect
# from the previous build that must NOT be repeated. This is that defect's dispense-shaped twin, and
# this file is the proof it is closed.
#
# ── Why this is a shell harness and not a pgTAP assertion ──────────────────────────────────────────
# It belongs in dispense_test.sql. It cannot live there. Measured (06-04-SUMMARY, re-confirmed):
#   • pgTAP files run inside BEGIN/ROLLBACK, so a second session cannot see the test's uncommitted
#     fixtures — a race needs committed rows and two connections.
#   • dblink is UNAVAILABLE to the role the suite runs as: `supabase test db` connects as
#     current_user=postgres/is_superuser=off; `SET ROLE supabase_admin` → permission denied;
#     dblink_connect() → "password or GSSAPI delegated credentials required" (the stack uses trust
#     auth, and dblink's check tests whether a password was USED, not offered); dblink_connect_u() →
#     permission denied (the dblink functions are owned by supabase_admin).
#   ⇒ Two real client connections are the only way to get a genuine race here.
#
# dispense_test.sql carries the SEQUENTIAL idempotency case (37/38) and never claims it proves
# atomicity — two sequential calls in ONE session prove idempotency, NOT locking (M8's whole point).
#
# ── The choreography (deterministic — the assertion never depends on a sleep) ──────────────────────
#   1. Session A: BEGIN → dispense 30 → hold the transaction open (pg_sleep) → COMMIT.
#   2. Wait until A is provably parked in pg_sleep, i.e. its dispense ran and its row lock is HELD.
#   3. Session B: dispense 30 against the SAME script. It blocks on A's uncommitted row lock.
#   4. ASSERT B is genuinely Lock-waiting (pg_stat_activity.wait_event_type='Lock'). This is what
#      makes the race REAL: B's outcome is decided by the lock, not by call order. If B never blocks,
#      the race did not happen and this harness FAILS LOUDLY rather than passing vacuously.
#   5. A commits. B unblocks, re-reads the script under the now-granted lock (READ COMMITTED takes a
#      fresh snapshot per statement), sees status='completed', and is refused by the M1 recheck.
#   6. ASSERT exactly ONE dispense row, totalling 30 — never two rows / 60 tablets.
#
# ── What this discriminates (why it is not theatre) ────────────────────────────────────────────────
# Against a regression that drops `FOR UPDATE` from the script read: B's plain SELECT takes no lock
# and reads status='active' (A is uncommitted), so B proceeds; B's fill-episode rollup also sees no
# committed dispense from A, so over_dispense does not fire either → B ALSO dispenses 30 → the patient
# is handed 60 tablets of a 30-tablet script and the record shows two completed fills. Step 6 FAILS.
# Mutation-proven — see 06-07-SUMMARY.md.
#
# ── Residue (honest) ──────────────────────────────────────────────────────────────────────────────
# A race needs COMMITTED rows, so this file cannot be BEGIN/ROLLBACK-wrapped like the pgTAP suite. It
# creates a fixed-UUID `dce…` cohort, cleans up on exit (including on failure, via the EXIT trap), and
# re-cleans on entry so a killed run self-heals. The one thing it CANNOT remove is the handful of
# authz.audit_log rows its writes generate: audit_log is append-only by design (authz.audit_block()
# RAISEs unconditionally on UPDATE/DELETE — there is no bypass, which is the point). Those rows are
# non-PHI, reference deleted PKs, and are the intended behaviour of an immutable log.
#
# ── Usage ─────────────────────────────────────────────────────────────────────────────────────────
#   bash supabase/tests/race/pharmacy_dispense_race.sh          # local stack (default)
#   DB_CONTAINER=… bash …/pharmacy_dispense_race.sh
# Exit 0 = the dispense cannot double under a real race. Non-zero = it can (read the failure).
# ⚠ NOT part of `supabase test db` (the race/ subdirectory is not globbed — `Files` stays 43). Run it
#   explicitly, and again against wumi-health-dev in the 06-13 cloud pass.
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
set -uo pipefail

DB_CONTAINER="${DB_CONTAINER:-supabase_db_wumi-health}"
PSQL_BASE=(docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -qtAX)

SCRIPT_ID='dce00000-0000-0000-0000-000000000001'
PHA_A='dce00000-0000-0000-0000-0000000000a1'   # pharmacist A
PHA_B='dce00000-0000-0000-0000-0000000000a2'   # pharmacist B — the SAME pharmacy (both hold the claim)
FAC_P='dce00000-0000-0000-0000-0000000000f1'

OUT_DIR="$(mktemp -d 2>/dev/null || echo "${TMPDIR:-/tmp}/disprace$$")"
mkdir -p "$OUT_DIR"
FAILED=0

sql() { "${PSQL_BASE[@]}" -c "$1"; }
fail() { echo "  FAIL: $*"; FAILED=1; }
pass() { echo "  ok:   $*"; }

cleanup() {
  "${PSQL_BASE[@]}" >/dev/null 2>&1 <<'CLEAN'
DELETE FROM public.notifications
 WHERE recipient_uid IN ('dce00000-0000-0000-0000-0000000000d1','dce00000-0000-0000-0000-0000000000c1');
DELETE FROM public.medication_dispenses WHERE medication_request_id = 'dce00000-0000-0000-0000-000000000001';
DELETE FROM public.medication_requests  WHERE id = 'dce00000-0000-0000-0000-000000000001';
DELETE FROM public.encounters           WHERE id = 'dce00000-0000-0000-0000-0000000000e1';
DELETE FROM public.patients             WHERE id = 'dce00000-0000-0000-0000-0000000000b1';
DELETE FROM public.facility_memberships WHERE user_id IN (
  'dce00000-0000-0000-0000-0000000000a1','dce00000-0000-0000-0000-0000000000a2',
  'dce00000-0000-0000-0000-0000000000d1');
DELETE FROM public.facilities WHERE id IN (
  'dce00000-0000-0000-0000-0000000000f1','dce00000-0000-0000-0000-0000000000f9');
DELETE FROM auth.users WHERE id IN (
  'dce00000-0000-0000-0000-0000000000a1','dce00000-0000-0000-0000-0000000000a2',
  'dce00000-0000-0000-0000-0000000000d1','dce00000-0000-0000-0000-0000000000c1');
CLEAN
}
trap cleanup EXIT

echo "=== Phase-6 dispense — GENUINE TWO-SESSION RACE (H2/M8) ==="

cleanup
if ! "${PSQL_BASE[@]}" > "$OUT_DIR/setup.log" 2>&1 <<'SETUP'
-- Both pharmacists carry a bcrypt encrypted_password: the dispense SERVER-verifies a step-up.
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password) VALUES
  ('00000000-0000-0000-0000-000000000000','dce00000-0000-0000-0000-0000000000a1','authenticated','authenticated','race_disp_a@test.wumi',
     extensions.crypt('RaceA9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','dce00000-0000-0000-0000-0000000000a2','authenticated','authenticated','race_disp_b@test.wumi',
     extensions.crypt('RaceB9!', extensions.gen_salt('bf'))),
  ('00000000-0000-0000-0000-000000000000','dce00000-0000-0000-0000-0000000000d1','authenticated','authenticated','race_disp_doc@test.wumi', NULL),
  ('00000000-0000-0000-0000-000000000000','dce00000-0000-0000-0000-0000000000c1','authenticated','authenticated','race_disp_patient@test.wumi', NULL);

INSERT INTO public.facilities (id, name, type) VALUES
  ('dce00000-0000-0000-0000-0000000000f1','Dispense Race — Pharmacy','pharmacy'),
  ('dce00000-0000-0000-0000-0000000000f9','Dispense Race — Clinic','clinic');

-- BOTH pharmacists work at the SAME pharmacy — the one holding the claim. This is the realistic
-- shape of the threat: two colleagues at one counter (or one double-tap), both genuinely authorised.
-- A race between two DIFFERENT pharmacies is already impossible upstream (the atomic claim, 06-04).
INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('dce00000-0000-0000-0000-0000000000a1','dce00000-0000-0000-0000-0000000000f1','pharmacist'),
  ('dce00000-0000-0000-0000-0000000000a2','dce00000-0000-0000-0000-0000000000f1','pharmacist'),
  ('dce00000-0000-0000-0000-0000000000d1','dce00000-0000-0000-0000-0000000000f9','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('dce00000-0000-0000-0000-0000000000b1','dce00000-0000-0000-0000-0000000000c1',
   authz.issue_app_id(),'DispRace','Patient','female','1990-02-15');

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('dce00000-0000-0000-0000-0000000000e1','dce00000-0000-0000-0000-0000000000b1',
        'dce00000-0000-0000-0000-0000000000f9','in-progress','AMB', now(),
        'dce00000-0000-0000-0000-0000000000d1');

-- The contested script: CLAIMED by the pharmacy, active, 30 tablets, 0 refills. RxNorm-coded so
-- ingredient resolution is deterministic (an unresolved product would emit a GATING major finding
-- and block BOTH sessions — the race would "pass" for entirely the wrong reason).
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent,
   medication_code_system, medication_code_code, medication_code_display,
   dispense_quantity, refills_allowed, visibility_scope, priority,
   accepted_by, accepted_by_org, accepted_at, authored_on)
VALUES
  ('dce00000-0000-0000-0000-000000000001','dce00000-0000-0000-0000-0000000000b1',
   'dce00000-0000-0000-0000-0000000000f9','dce00000-0000-0000-0000-0000000000e1',
   'active','order',
   'http://www.nlm.nih.gov/research/umls/rxnorm','723','Amoxicillin',
   30, 0, 'global','routine',
   'dce00000-0000-0000-0000-0000000000a1','dce00000-0000-0000-0000-0000000000f1', now(), now());
SETUP
then
  echo "SETUP FAILED:"; cat "$OUT_DIR/setup.log"; exit 1
fi
echo "  setup: committed cohort (1 pharmacy, 2 pharmacists, 1 claimed 30-tablet/0-refill script)"

# ── Session A: dispense the full 30, then HOLD the transaction open so its row lock persists. ──────
(
  "${PSQL_BASE[@]}" > "$OUT_DIR/a.out" 2>&1 <<A_SQL
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"$PHA_A","role":"authenticated"}', true);
SELECT 'A_RESULT=' || public.api_dispense_medication(
  p_medication_request_id := '$SCRIPT_ID',
  p_quantity_value        := 30,
  p_quantity_unit         := 'tablet',
  p_stepup_password       := 'RaceA9!')::text;
SELECT pg_sleep(8);
COMMIT;
A_SQL
) &
A_PID=$!

A_READY=0
for _ in $(seq 1 60); do
  n=$(sql "SELECT count(*) FROM pg_stat_activity WHERE wait_event='PgSleep' AND state='active';" 2>/dev/null | tr -d '[:space:]')
  if [ "${n:-0}" -ge 1 ] && grep -q 'A_RESULT=' "$OUT_DIR/a.out" 2>/dev/null; then A_READY=1; break; fi
  sleep 0.25
done
[ "$A_READY" = 1 ] || { echo "  FAIL: session A never parked holding its lock"; cat "$OUT_DIR/a.out"; exit 1; }
echo "  step 1: session A dispensed 30 and is holding an UNCOMMITTED row lock"

# ── Session B: dispense the SAME script. Must BLOCK on A's row lock. ───────────────────────────────
# Wrapped in a DO/EXCEPTION so a refusal is REPORTED rather than killing the session (B is EXPECTED
# to be refused once it re-reads A's committed row — that refusal is the property under test).
(
  "${PSQL_BASE[@]}" > "$OUT_DIR/b.out" 2>&1 <<B_SQL
SET ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"$PHA_B","role":"authenticated"}', false);
DO \$do\$
DECLARE v jsonb;
BEGIN
  v := public.api_dispense_medication(
         p_medication_request_id := '$SCRIPT_ID',
         p_quantity_value        := 30,
         p_quantity_unit         := 'tablet',
         p_stepup_password       := 'RaceB9!');
  RAISE NOTICE 'B_RESULT=DISPENSED %', v::text;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'B_RESULT=REFUSED %', SQLERRM;
END
\$do\$;
B_SQL
) &
B_PID=$!

# ── THE PROOF THAT THE RACE IS REAL: B must be genuinely Lock-waiting while A still holds. ─────────
B_BLOCKED=0
for _ in $(seq 1 40); do
  n=$(sql "SELECT count(*) FROM pg_stat_activity
             WHERE wait_event_type='Lock' AND query ILIKE '%api_dispense_medication%';" 2>/dev/null | tr -d '[:space:]')
  if [ "${n:-0}" -ge 1 ]; then B_BLOCKED=1; break; fi
  sleep 0.25
done

if [ "$B_BLOCKED" = 1 ]; then
  pass "step 2: session B is BLOCKED on A's row lock (wait_event_type=Lock) — the race is GENUINE"
else
  fail "step 2: session B never blocked on A's lock — this was NOT a real race (two sequential calls
        would 'pass' the outcome check vacuously; refusing to report a pass on that basis)"
fi

wait "$A_PID" 2>/dev/null
wait "$B_PID" 2>/dev/null

A_RES=$(grep -o 'A_RESULT=.*' "$OUT_DIR/a.out" | head -1)
B_RES=$(grep -o 'B_RESULT=.*' "$OUT_DIR/b.out" | head -1)
echo "  A -> ${A_RES:-<none>}"
echo "  B -> ${B_RES:-<none>}"

# ── Assertions ────────────────────────────────────────────────────────────────────────────────────
case "$A_RES" in
  *'"dispensed": true'*|*'"dispensed":true'*) pass "step 3: session A dispensed";;
  *) fail "step 3: session A did not dispense — the race never had a winner (setup problem?)";;
esac

case "$B_RES" in
  *REFUSED*) pass "step 4: session B was REFUSED after re-reading A's committed row under the lock";;
  *DISPENSED*) fail "step 4: session B ALSO DISPENSED — DOUBLE DISPENSE. The row lock did not
        serialize the two sessions: the patient is handed 60 tablets of a 30-tablet script and the
        record shows two completed fills (H2/T-06-43; ENGINEERING.md §11's non-atomic-booking defect)";;
  *) fail "step 4: no B_RESULT — session B produced no outcome";;
esac

# ══ THE LOAD-BEARING ASSERTION: the DATA, not the return values. ══
rows=$(sql "SELECT count(*) FROM public.medication_dispenses
             WHERE medication_request_id='$SCRIPT_ID' AND status='completed';" | tr -d '[:space:]')
if [ "$rows" = "1" ]; then
  pass "step 5: EXACTLY ONE dispense row exists"
else
  fail "step 5: expected 1 dispense row, got $rows (2 = the double-dispense actually landed)"
fi

total=$(sql "SELECT COALESCE(SUM(quantity_value),0)::int FROM public.medication_dispenses
              WHERE medication_request_id='$SCRIPT_ID' AND status='completed';" | tr -d '[:space:]')
if [ "$total" = "30" ]; then
  pass "step 6: exactly 30 tablets were handed over — never 60-of-30"
else
  fail "step 6: expected 30 tablets dispensed in total, got $total"
fi

status=$(sql "SELECT status FROM public.medication_requests WHERE id='$SCRIPT_ID';" | tr -d '[:space:]')
if [ "$status" = "completed" ]; then
  pass "step 7: the script is completed (its single authorised fill is full)"
else
  fail "step 7: expected the script to be 'completed', got '$status'"
fi

echo
if [ "$FAILED" -eq 0 ]; then
  echo "RESULT: PASS — the dispense cannot double under a genuine two-session race (H2/M8)."
  exit 0
else
  echo "RESULT: FAIL — see above."
  exit 1
fi
