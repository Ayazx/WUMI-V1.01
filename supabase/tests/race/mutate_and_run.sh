#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
# Phase-7 Scheduling & Atomic Booking — THE MUTATION DRIVER for the APPT-02 guarantee.
#
#   bash supabase/tests/race/mutate_and_run.sh drop-exclusion
#   bash supabase/tests/race/mutate_and_run.sh widen-predicate
#
# A green race harness over an UNMUTATED constraint proves nothing. This driver is what makes the
# APPT-02 evidence real: it breaks the constraint on purpose, PROVES from the catalog that the break
# actually landed, runs the harness, and requires it to go RED. If the harness stays green with the
# constraint broken, the harness — not the constraint — is what failed, and this driver says so.
#
# ── WHY THE `MUTATION_APPLIED` GATE IS THE WHOLE POINT (ledger M-044, 2026-07-17) ──────────────────
# A Phase-6 mutation run once "passed" against the UNMUTATED function: the patch was handed between
# Git Bash and Python through `/tmp`, which on this machine are TWO DIFFERENT REAL DIRECTORIES that
# BOTH exist — every existence guard passed while the write landed where nobody read. The damage was
# a FALSE PASS, not an error. The only defence that works is mechanical: RE-READ THE CATALOG and
# refuse to continue unless the definition actually changed. That is `assert_mutation_applied` below.
# Corollary rule (M-024): never restore by `git checkout -- <file>` — it destroys uncommitted work
# and can silently revert your own implementation, making the verdict flatter you. Restore here is
# always `supabase db reset`, which rebuilds the schema from the committed migrations.
#
# ── WHAT EACH MUTATION MUST FALSIFY, AND WHICH HARNESS MODE CAN SEE IT ─────────────────────────────
#   drop-exclusion   — drop the partial EXCLUDE on public.appointments entirely.
#                      Harness mode: ATOMIC. EXPECTED: TWO winners (a double book), i.e. RED. If it
#                      stays green, the harness is not actually observing the guarantee it claims to.
#   widen-predicate  — re-ADD the constraint with the `NOT is_overbook` conjunct REMOVED (the rest of
#                      the partial predicate — the status limb and the NULL guards — is preserved
#                      verbatim; see apply_widen_predicate for why this is not `WHERE (true)`).
#                      Harness mode: OVERBOOK — and the mode matters. The ATOMIC race CANNOT see this
#                      mutation at all: both of its rows are is_overbook=false, so they collide
#                      before and after the widening and it stays GREEN. Only the overbook race
#                      discriminates: with the overbook limb gone, an is_overbook=true row is suddenly
#                      INSIDE the predicate, the sanctioned D7-05 bypass is refused, and the run goes
#                      RED. This is what turns "a constraint exists" into "the PREDICATE is correct".
#
# Restore is armed ONLY after a mutation is proven applied — there is nothing to restore otherwise,
# and an unconditional `db reset` on a not-applied path would be pure cost.
# ═══════════════════════════════════════════════════════════════════════════════════════════════════
set -uo pipefail

MODE="${1:-}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DB_CONTAINER="${DB_CONTAINER:-supabase_db_wumi-health}"
HARNESS="$REPO_ROOT/supabase/tests/race/appointment_booking_race.sh"

# The cached 2.109.1 binary, invoked directly. `npx --no-install supabase` resolves the LATEST tag
# (2.110.0), which is not in the npx cache, so it dies before running anything (07-01 deviation 1).
SUPABASE="${SUPABASE_BIN:-supabase}"  # the Supabase CLI on PATH; set SUPABASE_BIN to use another binary

# All scratch stays inside ONE interpreter's world, under an explicit absolute path (M-044 — never
# hand a bare /tmp path between Git Bash and any other interpreter on this machine).
OUT_DIR="$REPO_ROOT/.scratch/appt-mutation"
mkdir -p "$OUT_DIR"

psql_q() { docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -qtAX -c "$1"; }
psql_x() { docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -qtAX; }

usage() {
  echo "usage: bash supabase/tests/race/mutate_and_run.sh <drop-exclusion|widen-predicate>" >&2
  exit 64
}
[ -n "$MODE" ] || usage
case "$MODE" in drop-exclusion|widen-predicate) ;; *) usage ;; esac

# ── The catalog read that every claim in this file is anchored to ──────────────────────────────────
# One line per EXCLUDE constraint on public.appointments: "<name>|<full definition>". An empty
# result means the constraint does not exist — which is a REFUSAL, never a pass.
read_exclusion() {
  psql_q "SELECT conname || '|' || pg_get_constraintdef(oid)
            FROM pg_constraint
           WHERE conrelid = 'public.appointments'::regclass
             AND contype = 'x'
           ORDER BY conname;"
}

count_exclusion() {
  psql_q "SELECT count(*) FROM pg_constraint
           WHERE conrelid = 'public.appointments'::regclass AND contype = 'x';" | tr -d '[:space:]'
}

BASELINE="$(read_exclusion 2>/dev/null)"
BASELINE_COUNT="$(count_exclusion 2>/dev/null)"
if [ -z "${BASELINE//[[:space:]]/}" ]; then
  echo "TODO 07-04 — no EXCLUDE constraint exists on public.appointments yet."
  echo "  read_exclusion() returned nothing, so there is nothing to mutate and nothing to prove."
  echo "RESULT: NOT RUN — refusing to report a pass over an absent constraint (M-025)."
  exit 2
fi

# The name is READ from the catalog, never hand-authored (M-001): a mutation aimed at a constraint
# name that only LOOKS right would silently fail to apply, and the failure mode is a false pass.
EXCL_NAME="${BASELINE%%|*}"

echo "=== APPT-02 mutation driver — mode: $MODE ==="
echo "  baseline (from pg_constraint, count=$BASELINE_COUNT):"
echo "$BASELINE" | sed 's/^/    /'

restore() {
  echo
  echo "  restoring the schema from the committed migrations (db reset) — NEVER git checkout -- (M-024)"
  ( cd "$REPO_ROOT" && "$SUPABASE" db reset ) > "$OUT_DIR/restore.log" 2>&1
  local rc=$?
  echo "  RESTORE_EXIT=$rc  (log: $OUT_DIR/restore.log)"
  if [ "$rc" -ne 0 ]; then
    echo "  ⚠ RESTORE FAILED — the local DB is still MUTATED. Fix before running anything else."
  else
    local after after_count
    after="$(read_exclusion 2>/dev/null)"
    after_count="$(count_exclusion 2>/dev/null)"
    if [ "$after" = "$BASELINE" ] && [ "$after_count" = "$BASELINE_COUNT" ]; then
      echo "  restore verified: pg_constraint matches the baseline again (count=$after_count)"
    else
      echo "  ⚠ RESTORE DID NOT RESTORE — pg_constraint still differs from the baseline (count=$after_count):"
      echo "$after" | sed 's/^/      /'
    fi
  fi
}

# ── Refuse to trust a mutation you have not re-read from the catalog (M-044) ───────────────────────
assert_mutation_applied() {
  local after after_count
  after="$(read_exclusion 2>/dev/null)"
  after_count="$(count_exclusion 2>/dev/null)"
  echo "  post-mutation (from pg_constraint, count=$after_count):"
  if [ -z "${after//[[:space:]]/}" ]; then echo "    <none>"; else echo "$after" | sed 's/^/    /'; fi
  if [ "$after" = "$BASELINE" ]; then
    echo "  MUTATION_APPLIED=0"
    echo "RESULT: ABORT — the catalog is UNCHANGED, so the mutation never landed. Any harness verdict"
    echo "        from here would be a verdict on the UNMUTATED constraint (the M-044 false pass)."
    return 1
  fi

  # Mode-specific SHAPE proof, so "changed somehow" cannot stand in for "changed the way I meant".
  case "$MODE" in
    drop-exclusion)
      if [ "$after_count" != "0" ]; then
        echo "  MUTATION_APPLIED=0  (the constraint is still present, count=$after_count)"
        return 1
      fi ;;
    widen-predicate)
      # Three conditions, and the THIRD is the one the 07-16 close added: the overbook limb must be
      # GONE, and the NULL guards must have SURVIVED. Asserting only "NOT is_overbook is absent"
      # would also be satisfied by the old `WHERE (true)` form, which cannot be created at all once
      # a timeless waitlist row exists — this check makes that regression a loud MUTATION_APPLIED=0
      # instead of a silent change of what is being falsified. The needles are matched against the
      # CATALOG's rendering of the live constraint, never against this file.
      if [ "$after_count" != "1" ] \
         || [ "$(printf '%s' "$after" | grep -c 'NOT is_overbook')" -ne 0 ] \
         || [ "$(printf '%s' "$after" | grep -c 'practitioner_id WITH =')" -ne 1 ] \
         || [ "$(printf '%s' "$after" | grep -c 'start_time IS NOT NULL')" -ne 1 ]; then
        echo "  MUTATION_APPLIED=0  (the overbook limb was not removed, or the key elements /"
        echo "                       NULL guards were lost — see the definition printed above)"
        return 1
      fi ;;
  esac

  echo "  MUTATION_APPLIED=1"
  return 0
}

# ── Mutation bodies. Each (a) emits DDL through psql_x, (b) returns non-zero if psql itself failed.
# Do NOT add a `|| true`: a mutation that silently fails to apply is exactly what
# assert_mutation_applied exists to catch, and it should catch it, not be bypassed.
apply_drop_exclusion() {
  echo "  DDL: ALTER TABLE public.appointments DROP CONSTRAINT $EXCL_NAME;"
  psql_x > "$OUT_DIR/ddl-$MODE.log" 2>&1 <<DDL
ALTER TABLE public.appointments DROP CONSTRAINT "$EXCL_NAME";
DDL
  return $?
}

apply_widen_predicate() {
  # Every element of the baseline definition is preserved; ONLY the `NOT is_overbook` conjunct is
  # removed. The shape check in assert_mutation_applied re-reads the result and refuses if that is
  # not what landed, so this reconstruction cannot quietly become a different mutation.
  #
  # ── WHY THIS IS NOT `WHERE (true)` (a real abort, found at the 07-16 phase close) ────────────────
  # This mutant used to widen the predicate all the way to `WHERE (true)`. That worked when 07-05
  # wrote it and stopped working the moment plan 07-11 seeded the `waitlist` appointment fixture
  # (f7…07), which legitimately carries NULL start_time/end_time: `tstzrange(NULL, NULL, '[)')` is
  # the UNBOUNDED range `(,)`, which `&&` overlaps EVERY other range for the same practitioner. So
  # `WHERE (true)` drags that row inside the constraint and the DDL cannot even be created —
  # `could not create exclusion constraint … conflicts with key … (,)`. The driver correctly
  # ABORTED rather than reporting a pass, but the leg proved nothing while it did.
  #
  # The NULL guards are a DIFFERENT property (D7-15/D7-17: a timeless waitlist row must never block
  # a real booking) and production is right to keep them. The property THIS mutant exists to falsify
  # is the `NOT is_overbook` limb — remove exactly that, and an is_overbook=true row falls INSIDE
  # the predicate, the sanctioned D7-05 bypass is refused, and the overbook race goes RED. Removing
  # only the limb under test is also the stricter mutant: it changes one thing, so a RED run cannot
  # be explained by anything else.
  echo "  DDL: DROP $EXCL_NAME, re-ADD it with the 'NOT is_overbook' conjunct REMOVED"
  psql_x > "$OUT_DIR/ddl-$MODE.log" 2>&1 <<DDL
ALTER TABLE public.appointments DROP CONSTRAINT "$EXCL_NAME";
ALTER TABLE public.appointments
  ADD CONSTRAINT "$EXCL_NAME"
  EXCLUDE USING gist (
    practitioner_id                       WITH =,
    tstzrange(start_time, end_time, '[)') WITH &&
  )
  WHERE (
    status = ANY (ARRAY['booked', 'arrived', 'fulfilled'])
    AND practitioner_id IS NOT NULL
    AND start_time     IS NOT NULL
    AND end_time       IS NOT NULL
  );
DDL
  return $?
}

echo
echo "  applying mutation…"
case "$MODE" in
  drop-exclusion)  apply_drop_exclusion  ;;
  widen-predicate) apply_widen_predicate ;;
esac
MUT_RC=$?

if [ "$MUT_RC" -ne 0 ]; then
  echo "RESULT: ABORT — the mutation DDL itself failed (exit $MUT_RC):"
  sed 's/^/    | /' "$OUT_DIR/ddl-$MODE.log" 2>/dev/null
  restore
  exit 1
fi

# From here the DB is dirty: arm the restore no matter how we leave.
trap restore EXIT

if ! assert_mutation_applied; then
  exit 1
fi

# ── Run the harness in the mode that can SEE this mutation, and capture its REAL exit code ─────────
# Never `bash harness.sh | tee`: a piped exit code is the PIPE's last stage, not the command's
# (ledger M-035). Redirect, capture, then READ the file.
case "$MODE" in
  drop-exclusion)  HARNESS_MODE=atomic   ;;
  widen-predicate) HARNESS_MODE=overbook ;;
esac

echo
echo "  running the race harness (RACE_MODE=$HARNESS_MODE) against the MUTATED schema…"
RACE_MODE="$HARNESS_MODE" bash "$HARNESS" > "$OUT_DIR/harness-$MODE.log" 2>&1
HARNESS_RC=$?
echo "  HARNESS_EXIT=$HARNESS_RC  (log: $OUT_DIR/harness-$MODE.log)"
sed 's/^/    | /' "$OUT_DIR/harness-$MODE.log"

echo
if [ "$HARNESS_RC" -ne 0 ]; then
  echo "RESULT: PASS — the harness went RED under a catalog-proven '$MODE' mutation."
  echo "        The APPT-02 evidence discriminates: it can fail when the guarantee is broken."
  exit 0
else
  echo "RESULT: FAIL — the harness stayed GREEN with the constraint provably mutated."
  echo "        The harness is not observing the guarantee it claims to observe (M-025). Fix the"
  echo "        HARNESS, not the constraint."
  exit 1
fi
