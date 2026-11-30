set -u
U=supabase_db_wumi-health; D=postgres
PSQL="docker exec -i $U psql -U postgres -d $D -v ON_ERROR_STOP=0 -tA"
ADMIN=d0000000-0000-0000-0000-000000000007
CLAIMS="{\"sub\":\"$ADMIN\",\"role\":\"authenticated\"}"
common="SET role authenticated; SELECT set_config('request.jwt.claims','$CLAIMS',false);"
OUT=/tmp/p12c; mkdir -p "$OUT"
R=$(date +%s%N)
CNIC=999000$(printf '%06d' $((R % 1000000)))3
KA=conc-cnic-a-$R; KB=conc-cnic-b-$R

cleanup() {
  $PSQL -c "
    DELETE FROM public.patient_claim_codes
     WHERE patient_id IN (SELECT patient_id FROM public.patient_registration_requests WHERE request_key IN ('$KA','$KB') AND patient_id IS NOT NULL);
    DELETE FROM public.patient_identifiers
     WHERE patient_id IN (SELECT patient_id FROM public.patient_registration_requests WHERE request_key IN ('$KA','$KB') AND patient_id IS NOT NULL);
    DELETE FROM public.patients
     WHERE id IN (SELECT patient_id FROM public.patient_registration_requests WHERE request_key IN ('$KA','$KB') AND patient_id IS NOT NULL);
    DELETE FROM public.patient_registration_requests WHERE request_key IN ('$KA','$KB');
  " >/dev/null 2>&1 || true
  rm -rf "$OUT"
}
trap cleanup EXIT

$PSQL -c "$common SELECT public.api_register_patient('$CNIC','X','Y','1991-01-01','male','03001112298',NULL,'$KA');" > "$OUT/a.out" 2>&1 & P1=$!
$PSQL -c "$common SELECT public.api_register_patient('$CNIC','X','Y','1991-01-01','male','03001112298',NULL,'$KB');" > "$OUT/b.out" 2>&1 & P2=$!
wait $P1; wait $P2
echo "CNIC=$CNIC"
echo "conn1:"; grep -v '^SET\|claims' "$OUT/a.out" | tail -2
echo "conn2:"; grep -v '^SET\|claims' "$OUT/b.out" | tail -2
