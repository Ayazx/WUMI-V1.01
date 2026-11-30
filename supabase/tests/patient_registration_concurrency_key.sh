set -u
U=supabase_db_wumi-health; D=postgres
PSQL="docker exec -i $U psql -U postgres -d $D -v ON_ERROR_STOP=0 -tA"
ADMIN=d0000000-0000-0000-0000-000000000007
CLAIMS="{\"sub\":\"$ADMIN\",\"role\":\"authenticated\"}"
common="SET role authenticated; SELECT set_config('request.jwt.claims','$CLAIMS',false);"
R=$(date +%s%N); K=conc-diffkey-$R
CA=999000$(printf '%06d' $((R % 1000000)))4
CB=999000$(printf '%06d' $(((R+1) % 1000000)))5
O=/tmp/p12d; mkdir -p "$O"

cleanup() {
  $PSQL -c "
    DELETE FROM public.patient_claim_codes
     WHERE patient_id IN (SELECT patient_id FROM public.patient_registration_requests WHERE request_key = '$K' AND patient_id IS NOT NULL);
    DELETE FROM public.patient_identifiers
     WHERE patient_id IN (SELECT patient_id FROM public.patient_registration_requests WHERE request_key = '$K' AND patient_id IS NOT NULL);
    DELETE FROM public.patients
     WHERE id IN (SELECT patient_id FROM public.patient_registration_requests WHERE request_key = '$K' AND patient_id IS NOT NULL);
    DELETE FROM public.patient_registration_requests WHERE request_key = '$K';
  " >/dev/null 2>&1 || true
  rm -rf "$O"
}
trap cleanup EXIT

$PSQL -c "$common SELECT public.api_register_patient('$CA','Conc','Synthetic','1990-05-05','female','03001112299',NULL,'$K');" > "$O/a" 2>&1 & P1=$!
$PSQL -c "$common SELECT public.api_register_patient('$CB','Conc','Synthetic','1990-05-05','female','03001112299',NULL,'$K');" > "$O/b" 2>&1 & P2=$!
wait $P1; wait $P2
echo conn1:; grep -v '^SET\|claims' "$O/a" | tail -2
echo conn2:; grep -v '^SET\|claims' "$O/b" | tail -2
