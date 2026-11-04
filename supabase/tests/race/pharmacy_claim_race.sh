#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
# Phase-6 Pharmacy Vertical — THE GENUINE TWO-SESSION CLAIM RACE (RX-03, D6-01, review finding M8).
#
# Proves that public.api_accept_medication_request is ATOMIC first-writer-wins under REAL concurrency:
# two live sessions claim the same prescription, the loser is decided by the ROW LOCK, and exactly one
# gets claimed:true.
#
# ── Why this is a shell harness and not a pgTAP assertion ──────────────────────────────────────────
# It belongs in pharmacy_claim_test.sql. It cannot live there. Verified, not assumed:
#   • pgTAP files run inside BEGIN/ROLLBACK, so a second session cannot see the test's uncommitted
#     fixtures — a race needs committed rows and two connections.
#   • dblink (the usual escape hatch, and the one 06-04's plan suggests) is UNAVAILABLE to the role that
#     runs the suite. Measured on this stack:
#       - `supabase test db` connects as current_user=postgres, is_superuser=off.
#       - postgres cannot reach a superuser role (`SET ROLE supabase_admin` → permission denied).
#       - dblink_connect() fails "password or GSSAPI delegated credentials required": the local stack
#         uses trust auth, so no password is actually used, and dblink's security check rejects that for
#         a non-superuser — supplying `password=...` does not help, because the check tests whether the
#         password was USED, not whether it was offered.
#       - dblink_connect_u() (which skips that check) is permission-denied: the dblink functions are
#         owned by supabase_admin, so postgres cannot even grant itself EXECUTE.
#   ⇒ Two real client connections are the only way to get a genuine race here. That is what this does.
#
# pharmacy_claim_test.sql still covers the SEQUENTIAL idempotency case and carries a cheap structural
# sentinel for the read-then-update regression — but THIS file is the actual proof of the concurrency
# property. Two sequential calls in one session prove idempotency, NOT locking (M8's whole point).
#
# ── The choreography (deterministic — no timing luck; the assertion never depends on a sleep) ──────
#   1. Session A: BEGIN → accept → hold the transaction open (pg_sleep) → COMMIT.
#   2. Wait until A is provably parked in pg_sleep, i.e. its accept ran and its row lock is held.
#   3. Session B: accept the SAME script. It blocks on A's uncommitted row lock.
#   4. ASSERT B is genuinely Lock-waiting (pg_stat_activity.wait_event_type='Lock'). This is what makes
#      the race REAL: B's outcome is decided by the lock, not by call order. If B never blocks, the race
#      did not happen and this harness FAILS LOUDLY rather than passing vacuously.
#   5. A commits. B unblocks and re-evaluates its UPDATE's WHERE against A's committed row (READ
#      COMMITTED / EvalPlanQual) → 0 rows → claimed:false.
#   6. ASSERT exactly one claimed:true, and the winner stamped its OWN pharmacy.
#
# ── What this discriminates (why it is not theatre) ────────────────────────────────────────────────
# Against the read-then-update regression
#     SELECT accepted_by INTO v; IF v IS NOT NULL THEN RETURN already_accepted; END IF;
#     UPDATE … WHERE id = p_id RETURNING …;
# B's plain SELECT takes no lock and reads NULL (A is uncommitted), so B proceeds; B's UPDATE blocks,
# then succeeds after A commits because its WHERE no longer re-checks accepted_by → B ALSO returns
# claimed:true → step 6 FAILS. Mutation-proven: see 06-04-SUMMARY.md.
#
# ── Residue (honest) ──────────────────────────────────────────────────────────────────────────────
# A race needs COMMITTED rows, so this file cannot be BEGIN/ROLLBACK-wrapped like the pgTAP suite. It
# creates a fixed-UUID `ace…` cohort, cleans it up on exit (including on failure, via the EXIT trap),
# and re-cleans on entry so a killed run self-heals. The one thing it CANNOT remove is the handful of
# authz.audit_log rows its writes generate: audit_log is append-only by design (authz.audit_block()
# RAISEs unconditionally on UPDATE/DELETE — there is no bypass, which is the point). Those rows are
# non-PHI, reference deleted PKs, and are the intended behaviour of an immutable log.
#
# ── Usage ─────────────────────────────────────────────────────────────────────────────────────────
#   bash supabase/tests/race/pharmacy_claim_race.sh          # local stack (default)
#   PSQL_DSN='postgresql://user:pass@host:5432/postgres' bash …/pharmacy_claim_race.sh   # cloud/remote
#     (psql still runs inside the local db container — only the target DSN changes. Over a remote
#      pooler each poll costs a fresh TLS connection, so widen HOLD_SECS, e.g. HOLD_SECS=25.)
# Exit 0 = the claim is atomic under a real race. Non-zero = it is not (read the failure).
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
set -uo pipefail

DB_CONTAINER="${DB_CONTAINER:-supabase_db_wumi-health}"
HOLD_SECS="${HOLD_SECS:-8}"   # how long session A holds its uncommitted row lock (pg_sleep)
if [ -n "${PSQL_DSN:-}" ]; then
  PSQL_BASE=(docker exec -i "$DB_CONTAINER" psql "$PSQL_DSN" -v ON_ERROR_STOP=1 -qtAX)
else
  PSQL_BASE=(docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -qtAX)
fi

SCRIPT_ID='ace00000-0000-0000-0000-000000000001'
PHA_A='ace00000-0000-0000-0000-0000000000a1'   # pharmacist A @ pharmacy A
PHA_B='ace00000-0000-0000-0000-0000000000a2'   # pharmacist B @ pharmacy B
FAC_A='ace00000-0000-0000-0000-0000000000f1'
FAC_B='ace00000-0000-0000-0000-0000000000f2'

OUT_DIR="$(mktemp -d 2>/dev/null || echo "${TMPDIR:-/tmp}/pharmrace$$")"
mkdir -p "$OUT_DIR"
FAILED=0

sql() { "${PSQL_BASE[@]}" -c "$1"; }

fail() { echo "  FAIL: $*"; FAILED=1; }
pass() { echo "  ok:   $*"; }

cleanup() {
  "${PSQL_BASE[@]}" >/dev/null 2>&1 <<'CLEAN'
DELETE FROM public.notifications
 WHERE resource_id = 'ace00000-0000-0000-0000-000000000001'
    OR recipient_uid IN ('ace00000-0000-0000-0000-0000000000d1');
DELETE FROM public.medication_requests WHERE id = 'ace00000-0000-0000-0000-000000000001';
DELETE FROM public.encounters          WHERE id = 'ace00000-0000-0000-0000-0000000000e1';
DELETE FROM public.patients            WHERE id = 'ace00000-0000-0000-0000-0000000000b1';
DELETE FROM public.facility_memberships WHERE user_id IN (
  'ace00000-0000-0000-0000-0000000000a1','ace00000-0000-0000-0000-0000000000a2',
  'ace00000-0000-0000-0000-0000000000d1');
DELETE FROM public.facilities WHERE id IN (
  'ace00000-0000-0000-0000-0000000000f1','ace00000-0000-0000-0000-0000000000f2',
  'ace00000-0000-0000-0000-0000000000f9');
DELETE FROM auth.users WHERE id IN (
  'ace00000-0000-0000-0000-0000000000a1','ace00000-0000-0000-0000-0000000000a2',
  'ace00000-0000-0000-0000-0000000000d1','ace00000-0000-0000-0000-0000000000c1');
CLEAN
}
trap cleanup EXIT

echo "=== Phase-6 pharmacy claim — GENUINE TWO-SESSION RACE (M8) ==="

# ── Setup: a committed cohort. Cleaned first so a previously-killed run self-heals. ────────────────
cleanup
if ! "${PSQL_BASE[@]}" > "$OUT_DIR/setup.log" 2>&1 <<'SETUP'
INSERT INTO auth.users (instance_id, id, aud, role, email) VALUES
  ('00000000-0000-0000-0000-000000000000','ace00000-0000-0000-0000-0000000000a1','authenticated','authenticated','race_pharm_a@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ace00000-0000-0000-0000-0000000000a2','authenticated','authenticated','race_pharm_b@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ace00000-0000-0000-0000-0000000000d1','authenticated','authenticated','race_doc@test.wumi'),
  ('00000000-0000-0000-0000-000000000000','ace00000-0000-0000-0000-0000000000c1','authenticated','authenticated','race_patient@test.wumi');

INSERT INTO public.facilities (id, name, type) VALUES
  ('ace00000-0000-0000-0000-0000000000f1','Race Test — Pharmacy A','pharmacy'),
  ('ace00000-0000-0000-0000-0000000000f2','Race Test — Pharmacy B','pharmacy'),
  ('ace00000-0000-0000-0000-0000000000f9','Race Test — Clinic','clinic');

INSERT INTO public.facility_memberships (user_id, facility_id, role) VALUES
  ('ace00000-0000-0000-0000-0000000000a1','ace00000-0000-0000-0000-0000000000f1','pharmacist'),
  ('ace00000-0000-0000-0000-0000000000a2','ace00000-0000-0000-0000-0000000000f2','pharmacist'),
  ('ace00000-0000-0000-0000-0000000000d1','ace00000-0000-0000-0000-0000000000f9','doctor');

INSERT INTO public.patients (id, user_id, app_id, given_name, family_name, gender, birth_date) VALUES
  ('ace00000-0000-0000-0000-0000000000b1','ace00000-0000-0000-0000-0000000000c1',
   authz.issue_app_id(),'Race','Patient','female','1990-02-15');

INSERT INTO public.encounters (id, patient_id, organization_id, status, class_code, period_start, recorded_by)
VALUES ('ace00000-0000-0000-0000-0000000000e1','ace00000-0000-0000-0000-0000000000b1',
        'ace00000-0000-0000-0000-0000000000f9','in-progress','AMB', now(),
        'ace00000-0000-0000-0000-0000000000d1');

-- The contested script: UNCLAIMED + global, so BOTH pharmacies can see and claim it.
INSERT INTO public.medication_requests
  (id, patient_id, organization_id, encounter_id, status, intent, medication_code_display,
   visibility_scope, priority, accepted_by, accepted_by_org, authored_on)
VALUES
  ('ace00000-0000-0000-0000-000000000001','ace00000-0000-0000-0000-0000000000b1',
   'ace00000-0000-0000-0000-0000000000f9','ace00000-0000-0000-0000-0000000000e1',
   'active','order','Race Test Drug 10mg tablet','global','routine', NULL, NULL, now());
SETUP
then
  echo "SETUP FAILED:"; cat "$OUT_DIR/setup.log"; exit 1
fi
echo "  setup: committed cohort (2 pharmacies, 1 unclaimed global script)"

# ── Session A: claim, then HOLD the transaction open so its row lock persists. ─────────────────────
(
  "${PSQL_BASE[@]}" > "$OUT_DIR/a.out" 2>&1 <<A_SQL
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"$PHA_A","role":"authenticated"}', true);
SELECT 'A_RESULT=' || public.api_accept_medication_request('$SCRIPT_ID', NULL)::text;
SELECT pg_sleep($HOLD_SECS);
COMMIT;
A_SQL
) &
A_PID=$!

# Wait until A is provably parked in pg_sleep → its accept has run and its row lock is HELD.
A_READY=0
for _ in $(seq 1 60); do
  n=$(sql "SELECT count(*) FROM pg_stat_activity WHERE wait_event='PgSleep' AND state='active';" 2>/dev/null | tr -d '[:space:]')
  if [ "${n:-0}" -ge 1 ] && grep -q 'A_RESULT=' "$OUT_DIR/a.out" 2>/dev/null; then A_READY=1; break; fi
  sleep 0.25
done
[ "$A_READY" = 1 ] || { echo "  FAIL: session A never parked holding its lock"; cat "$OUT_DIR/a.out"; exit 1; }
echo "  step 1: session A claimed and is holding an UNCOMMITTED row lock"

# ── Session B: claim the SAME script. Must BLOCK on A's row lock. ──────────────────────────────────
(
  "${PSQL_BASE[@]}" > "$OUT_DIR/b.out" 2>&1 <<B_SQL
SET ROLE authenticated;
SELECT set_config('request.jwt.claims','{"sub":"$PHA_B","role":"authenticated"}', false);
SELECT 'B_RESULT=' || public.api_accept_medication_request('$SCRIPT_ID', NULL)::text;
B_SQL
) &
B_PID=$!

# ── THE PROOF THAT THE RACE IS REAL: B must be genuinely Lock-waiting while A still holds. ─────────
B_BLOCKED=0
for _ in $(seq 1 40); do
  n=$(sql "SELECT count(*) FROM pg_stat_activity
             WHERE wait_event_type='Lock' AND query ILIKE '%api_accept_medication_request%';" 2>/dev/null | tr -d '[:space:]')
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

A_RES=$(grep -o 'A_RESULT=.*' "$OUT_DIR/a.out" | head -1 | sed 's/^A_RESULT=//')
B_RES=$(grep -o 'B_RESULT=.*' "$OUT_DIR/b.out" | head -1 | sed 's/^B_RESULT=//')
echo "  A -> ${A_RES:-<none>}"
echo "  B -> ${B_RES:-<none>}"

# ── Assertions ────────────────────────────────────────────────────────────────────────────────────
winners=0
case "$A_RES" in *'"claimed": true'*|*'"claimed":true'*) winners=$((winners+1));; esac
case "$B_RES" in *'"claimed": true'*|*'"claimed":true'*) winners=$((winners+1));; esac

if [ "$winners" -eq 1 ]; then
  pass "step 3: EXACTLY ONE winner under a real race (first-writer-wins)"
else
  fail "step 3: expected exactly 1 winner, got $winners  (2 = DOUBLE CLAIM: the atomic UPDATE lost its
        'accepted_by IS NULL' predicate — two pharmacies could each dispense this script)"
fi

# The loser RETURNed a status rather than RAISEing (a RAISE rolls back the audit rows it needs).
loser="$B_RES"; [ "${A_RES:-}" = "" ] && loser="$A_RES"
case "$A_RES$B_RES" in
  *already_accepted*) pass "step 4: the loser RETURNed already_accepted (never RAISEd)";;
  *) fail "step 4: no 'already_accepted' in either result — the loser did not RETURN a status";;
esac

# The winner stamped its OWN pharmacy, never a client-supplied org.
stamped=$(sql "SELECT COALESCE(accepted_by_org::text,'<null>') FROM public.medication_requests WHERE id='$SCRIPT_ID';" | tr -d '[:space:]')
if [ "$stamped" = "$FAC_A" ] || [ "$stamped" = "$FAC_B" ]; then
  pass "step 5: the winner stamped its own pharmacy ($stamped)"
else
  fail "step 5: accepted_by_org is '$stamped' — expected one of the two racing pharmacies"
fi

# Exactly one claim landed in the data, not just in the return values.
claims=$(sql "SELECT count(*) FROM public.medication_requests WHERE id='$SCRIPT_ID' AND accepted_by IS NOT NULL;" | tr -d '[:space:]')
if [ "$claims" = "1" ]; then
  pass "step 6: the row carries exactly one claim"
else
  fail "step 6: expected 1 claimed row, got $claims"
fi

echo
if [ "$FAILED" -eq 0 ]; then
  echo "RESULT: PASS — the claim is atomic under a genuine two-session race (M8)."
  exit 0
else
  echo "RESULT: FAIL — see above."
  exit 1
fi
