#!/usr/bin/env bash
# Prints the current TOTP code for every seeded staff account by reading the
# secret straight out of the local GoTrue MFA table. Dev-stack only.
#
#   scripts/dev_totp_codes.sh              # all accounts that have a factor
#   scripts/dev_totp_codes.sh doctor@...   # one account
set -euo pipefail

DB=supabase_db_wumi-health
SQL="select u.email || '|' || f.secret
     from auth.mfa_factors f join auth.users u on u.id = f.user_id
     where f.status = 'verified' and f.factor_type = 'totp'"
[ $# -ge 1 ] && SQL="$SQL and u.email = '$1'"
SQL="$SQL order by u.email"

here=$(cd "$(dirname "$0")" && pwd)
docker exec "$DB" psql -U postgres -tAc "$SQL" |
  while IFS='|' read -r email secret; do
    [ -z "$email" ] && continue
    code=$(python3 "$here/uat_totp.py" "$secret" | grep -oE '[0-9]{6}' | head -1)
    printf '%-30s %s\n' "$email" "$code"
  done
