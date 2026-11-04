#!/usr/bin/env bash
# Run the FULL Dart suite in per-directory batches, and PROVE the batches cover
# the tree before believing the total.
#
# WHY THIS EXISTS (ledger M-038, count 11): "the test suite" was twice batched as
# `test/core` + `test/features` and reported as complete. `test/` also holds
# auth/ consent/ health_card/ identity/ patient/ and widget_test.dart -- 15 of 99
# files were silently unrun, including a directory whose screen had just changed.
# Both times the miss was caught only because a TOTAL failed to reconcile.
#
# So the batch list is DERIVED from the tree, never typed, and the script ABORTS
# if the batches do not account for every `*_test.dart` file. A suite total whose
# denominator was never checked is not a measurement.
#
# A cold all-at-once `flutter test` stalls on OneDrive build/ I/O (DF-07), which
# is why this batches at all. Pause OneDrive first for build-heavy work.
#
# Usage:  bash scripts/run_dart_suite.sh
# Exits non-zero if any batch fails OR if batch coverage != file count.
cd "$(dirname "$0")/.." || exit 1
SP="${DART_SUITE_LOGS:-$(mktemp -d)}"
rm -rf "$SP"; mkdir -p "$SP"

TOTAL_FILES=$(find test -name '*_test.dart' | wc -l | tr -d ' ')
echo "TOTAL_TEST_FILES=$TOTAL_FILES"

# Every second-level dir under test/, plus every *_test.dart sitting at test/ root.
BATCHES=()
while IFS= read -r d; do BATCHES+=("$d"); done < <(find test -mindepth 1 -maxdepth 1 -type d | sort)
ROOT_FILES=$(find test -maxdepth 1 -name '*_test.dart' | sort)
if [ -n "$ROOT_FILES" ]; then
  while IFS= read -r f; do BATCHES+=("$f"); done < <(echo "$ROOT_FILES")
fi

echo "BATCH_COUNT=${#BATCHES[@]}"
COVERED=0
for b in "${BATCHES[@]}"; do
  n=$(find "$b" -name '*_test.dart' 2>/dev/null | wc -l | tr -d ' ')
  if [ -f "$b" ]; then n=1; fi
  COVERED=$((COVERED + n))
  echo "  $b -> $n files"
done
echo "COVERED_FILES=$COVERED"
if [ "$COVERED" != "$TOTAL_FILES" ]; then
  echo "!! COVERAGE MISMATCH: batches cover $COVERED of $TOTAL_FILES -- ABORT"
  exit 2
fi

FAIL=0
PASS_SUM=0
SKIP_SUM=0
i=0
for b in "${BATCHES[@]}"; do
  i=$((i + 1))
  safe=$(echo "$b" | tr '/\\' '__')
  log="$SP/b_${i}_${safe}.log"
  flutter test "$b" > "$log" 2>&1
  code=$?
  line=$(grep -Eo '\+[0-9]+( ~[0-9]+)?(: All tests passed!| -[0-9]+)' "$log" | tail -1)
  p=$(echo "$line" | grep -Eo '\+[0-9]+' | tr -d '+')
  s=$(echo "$line" | grep -Eo '~[0-9]+' | tr -d '~')
  [ -z "$p" ] && p=0
  [ -z "$s" ] && s=0
  PASS_SUM=$((PASS_SUM + p))
  SKIP_SUM=$((SKIP_SUM + s))
  echo "BATCH $i $b EXIT=$code pass=$p skip=$s"
  [ "$code" != "0" ] && FAIL=1
done

echo "----"
echo "LOG_FILE_COUNT=$(find "$SP" -name 'b_*.log' | wc -l | tr -d ' ')"
echo "TOTAL_PASSED=$PASS_SUM"
echo "TOTAL_SKIPPED=$SKIP_SUM"
echo "ANY_BATCH_FAILED=$FAIL"
exit $FAIL
