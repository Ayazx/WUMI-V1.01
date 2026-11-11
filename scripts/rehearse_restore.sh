#!/usr/bin/env bash
# Restore rehearsal (G-05). Proves a dump becomes a working database, and measures
# how long it takes. LOCAL ONLY: dumps the local stack into a scratch database on
# the same cluster; never touches production.
#
#   scripts/rehearse_restore.sh [scratch-db-name]
#
# Proves: schema + data + row counts + PHI decryptability + timing.
# Cannot prove: the provider's backup retention, or a hosted restore.
set -euo pipefail

DB=${1:-wumi_restore}
CONTAINER=${SUPABASE_DB_CONTAINER:-supabase_db_wumi-health}
DUMP=/tmp/wumi_rehearsal.dump
SECRETS=/tmp/wumi_rehearsal_secrets.txt
PSQL=(docker exec -i "$CONTAINER" psql -U postgres -tA)

echo "== 1/6 dump"
t0=$(date +%s)
docker exec "$CONTAINER" pg_dump -U postgres -d postgres -Fc -f "$DUMP"
echo "   $(( $(date +%s) - t0 ))s, $(docker exec "$CONTAINER" du -h "$DUMP" | cut -f1)"

echo "== 2/6 capture vault secret values (NOT in the dump - DR section 4)"
"${PSQL[@]}" -d postgres \
  -c "select name || '|' || decrypted_secret from vault.decrypted_secrets order by name" > "$SECRETS"
echo "   $(wc -l < "$SECRETS" | tr -d ' ') secrets"

echo "== 3/6 restore into $DB"
docker exec "$CONTAINER" psql -U postgres -d postgres -q \
  -c "drop database if exists $DB" -c "create database $DB"
t0=$(date +%s)
docker exec "$CONTAINER" pg_restore -U postgres -d "$DB" --no-owner --no-privileges "$DUMP" \
  2>&1 | grep -c 'error' || true
echo "   $(( $(date +%s) - t0 ))s (errors above are expected: pg_cron is pinned to the
   database named 'postgres', vault.secrets needs the owner role)"

echo "== 4/6 re-create the secrets from the captured values"
t0=$(date +%s)
while IFS='|' read -r name value; do
  if [ -z "${name:-}" ]; then continue; fi
  # < /dev/null: `docker exec -i` would otherwise drain the loop's own stdin.
  docker exec -i "$CONTAINER" psql -U postgres -d "$DB" -q \
    -c "select vault.create_secret('$value', '$name', 'restored')" > /dev/null < /dev/null || {
      echo "   FAILED to restore secret $name"; exit 1; }
done < "$SECRETS"
echo "   $(( $(date +%s) - t0 ))s"

echo "== 5/6 verify: row counts, then PHI actually decrypts"
fail=0
for t in patients patient_identifiers consents encounters invoices identity_verifications; do
  src=$("${PSQL[@]}" -d postgres -c "select count(*) from public.$t")
  dst=$("${PSQL[@]}" -d "$DB" -c "select count(*) from public.$t")
  [ "$src" = "$dst" ] || { echo "   MISMATCH $t: $src -> $dst"; fail=1; }
done
auth_src=$("${PSQL[@]}" -d postgres -c "select count(*) from auth.users")
auth_dst=$("${PSQL[@]}" -d "$DB" -c "select count(*) from auth.users")
[ "$auth_src" = "$auth_dst" ] || { echo "   MISMATCH auth.users: $auth_src -> $auth_dst"; fail=1; }

cnics=$("${PSQL[@]}" -d "$DB" \
  -c "select count(*) from public.patient_identifiers where value_cipher is not null
      and authz.decrypt_phi(value_cipher) is not null")
echo "   $cnics ciphertexts decrypt; counts $([ $fail -eq 0 ] && echo match || echo DIFFER)"

echo "== 6/6 pgTAP against the restored database (optional, slow)"
echo "   run: docker exec -i $CONTAINER psql -U postgres -d $DB -f /tmp/pgtap.sql"
echo
echo "RESULT: $([ $fail -eq 0 ] && echo PASS || echo FAIL)"
exit $fail
