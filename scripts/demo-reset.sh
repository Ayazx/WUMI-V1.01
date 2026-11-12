#!/usr/bin/env bash
# Put the local database back into the seeded demo state and print what a demo needs.
#
#   scripts/demo-reset.sh
#
# Why this exists: the Playwright write-path tests are REAL writes — they order a
# test, result it, and dispense a script. Run them against the demo database and a
# demo shows "CBC panel E2E-1794487919602" in the patient's record. Reset before
# showing the product to anyone.
set -euo pipefail

cd "$(dirname "$0")/.."

echo "Resetting the local database (this takes a few minutes)…"
npx supabase db reset

echo
echo "Seeded logins — password Wumi@DevTest2026, then the TOTP code below"
echo "(codes rotate every 30s; re-run scripts/dev_totp_codes.sh for fresh ones)"
echo
scripts/dev_totp_codes.sh

cat <<'EOF'

Known gaps in the seed, so nobody is surprised mid-demo:
  lab.admin@ and patient@ have no verified TOTP factor — their logins fail.
  Use doctor@ for the clinician, pharmacist@ for the pharmacy, clinic.admin@ for money.

Then start the workstation:
  cd ../wumi-platform/apps/hospital-web && npm run build && npm run start -- -p 3100
EOF
