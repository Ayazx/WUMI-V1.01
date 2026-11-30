#!/usr/bin/env bash
# Reset the local demo database and apply the rich 14-day hospital demo seed.
#
#   scripts/demo-prepare.sh
#
# Runs `scripts/demo-reset.sh` (keeping supabase/seed.sql + all 104 pgTAP tests
# untouched) and then layers `scripts/demo-seed-rich.sql` on top so the hospital
# dashboard, vitals sparklines, labs/pharmacy gauges, billing/rails ledger,
# governance metrics, and /platform onboarding queue are richly populated.
set -euo pipefail

cd "$(dirname "$0")/.."

scripts/demo-reset.sh

echo
echo "Applying rich 14-day hospital demo seed (scripts/demo-seed-rich.sql)…"
docker exec -i supabase_db_wumi-health psql -U postgres -d postgres -v ON_ERROR_STOP=1 < scripts/demo-seed-rich.sql

echo "Rich 14-day demo data applied successfully."
