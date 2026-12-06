#!/usr/bin/env bash
# Run on a quiescent synthetic local Supabase stack. Always use a new scratch database.
set -euo pipefail
container=${SUPABASE_DB_CONTAINER:-supabase_db_wumi-health}
scratch=${1:-wumi_restore_$(date +%s)_$$}
[[ "$scratch" =~ ^[a-z][a-z0-9_]{0,60}$ ]] || { echo "Invalid scratch database name"; exit 2; }
db=(docker exec -i "$container" psql -XAtq -v ON_ERROR_STOP=1 -U postgres)
umask 077
local_dir=$(mktemp -d)
created=false
cleanup() {
  rm -rf -- "$local_dir"
  if "$created"; then docker exec "$container" dropdb -U postgres -- "$scratch"; fi
}
trap cleanup EXIT
# createdb refuses an existing name; cleanup only touches a database we created.
docker exec "$container" createdb -U postgres -- "$scratch"
created=true
started=$SECONDS
docker exec "$container" pg_dump -U postgres -d postgres -Fc >"$local_dir/backup"
restore_ok=true
docker exec -i "$container" pg_restore -U postgres -d "$scratch" <"$local_dir/backup" >"$local_dir/restore.log" 2>&1 || restore_ok=false
failed=0
if ! "$restore_ok"; then
  echo "INCOMPLETE: pg_restore reported restore errors. Validate the deployment's extension and owner prerequisites."
  failed=1
fi
# Keep secrets in the pipe. PostgreSQL quotes values and names, including embedded delimiters.
# The local Vault install may already contain restored values. Only supply missing named keys.
if ! "${db[@]}" -d postgres -c "select format('select vault.create_secret(%L,%L) where not exists (select from vault.decrypted_secrets where name=%L);',decrypted_secret,name,name) from vault.decrypted_secrets where name is not null" 2>"$local_dir/key-read.log" |
  "${db[@]}" -d "$scratch" > /dev/null 2>"$local_dir/key-write.log"; then
  echo "FAIL: Vault recovery"; failed=1
fi
compare() {
  local label=$1 statement=$2 before after
  if before=$("${db[@]}" -d postgres -c "$statement" 2>"$local_dir/check.log") &&
     after=$("${db[@]}" -d "$scratch" -c "$statement" 2>>"$local_dir/check.log") &&
     [[ "$before" == "$after" ]]; then
    echo "MATCH: $label"
  else
    echo "FAIL: $label"; failed=1
  fi
}
for relation in public.patients public.patient_identifiers public.consents public.encounters public.invoices public.identity_verifications auth.users storage.objects; do
  compare "$relation count" "select count(*) from $relation"
done
# Compare recovered plaintext to source by digest, without printing identifiers or key material.
compare "decrypted identifiers" "select md5(coalesce(string_agg(id::text || ':' || coalesce(authz.decrypt_phi(value_cipher),'~'), '|' order by id),'')) from public.patient_identifiers"
compare "relation ownership, ACL and RLS flags" "select n.nspname,c.relname,c.relowner::regrole,c.relacl,c.relrowsecurity,c.relforcerowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname in ('public','authz','auth','storage') and relkind in ('r','v','m','p','S') order by 1,2"
compare "routine ownership, ACL and security context" "select n.nspname,p.proname,pg_get_function_identity_arguments(p.oid),p.proowner::regrole,p.proacl,p.prosecdef,p.proconfig from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','authz','auth','storage') order by 1,2,3"
compare "row policies" "select schemaname,tablename,policyname,permissive,roles,cmd,qual,with_check from pg_policies where schemaname in ('public','authz','auth','storage') order by 1,2,3"
compare "scheduled operations" "select jobname,schedule,command,active from cron.job order by 1"
echo "Rehearsal elapsed: $((SECONDS-started)) seconds"
if ((failed)); then echo "RESULT: INCOMPLETE"; exit 1; fi
echo "RESULT: LOCAL PARITY PASSED. Hosted recovery and object bytes require separate verification."
