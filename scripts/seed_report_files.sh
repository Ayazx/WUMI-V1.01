#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════════════
# DEVELOPMENT SEED ONLY — sample report FILE BYTES for the private `reports`
# bucket (Plan 03-06, PAT-04). Never run against production.
# ════════════════════════════════════════════════════════════════════════════
#
# WHY A SCRIPT (not seed.sql): Supabase Storage keeps object BYTES in the storage
# service (the `file` backend on disk locally, S3 on cloud), NOT in Postgres — a
# `storage.objects` row is only metadata, and `supabase db reset` runs SQL, so it
# cannot place the physical bytes. This helper uploads the sample bytes through the
# Storage API (service-role), which writes BOTH the bytes AND the correct
# `storage.objects` metadata row (mime/size/path_tokens) exactly as the service
# expects — so a seeded `public.attachments` row RESOLVES to a real file when the
# Reports list mints a signed URL and opens it. It is the SAME upload API on cloud
# (cloud-portable), but the seed is LOCAL-only by construction (this script is run
# by hand / by the dev loop, never by `db push`).
#
# The object PATHS below MUST match the `attachments.storage_path` rows seeded in
# `supabase/seed.sql` (the dev patient e0…d1's HbA1c PDF + CBC PNG), so an open
# resolves the right file. Idempotent: re-uploading overwrites (upsert), so it is
# safe to re-run after every `supabase db reset`.
#
# Usage (after `supabase db reset`):  bash scripts/seed_report_files.sh
# Requires: curl. Reads the local API URL + service_role key from `supabase status`
# (override with SUPABASE_URL / SERVICE_ROLE_KEY env vars if needed).
set -euo pipefail

BUCKET="reports"
PATIENT="e0000000-0000-0000-0000-0000000000d1"
REPORT="d5000000-0000-0000-0000-0000000000d1"
PDF_PATH="${PATIENT}/${REPORT}/hba1c-report.pdf"
PNG_PATH="${PATIENT}/${REPORT}/cbc-scan.png"

# ── Resolve the local API URL + service_role key (override via env) ──────────
API_URL="${SUPABASE_URL:-}"
SR_KEY="${SERVICE_ROLE_KEY:-}"
if [[ -z "$API_URL" || -z "$SR_KEY" ]]; then
  STATUS="$( (npx --no-install supabase status 2>/dev/null || supabase status 2>/dev/null) || true )"
  [[ -z "$API_URL" ]] && API_URL="$(printf '%s\n' "$STATUS" | sed -nE 's/.*"?API URL"?:?[[:space:]]*"?(http[^" ]+)"?.*/\1/p' | head -1)"
  [[ -z "$API_URL" ]] && API_URL="http://127.0.0.1:64321"
  [[ -z "$SR_KEY" ]] && SR_KEY="$(printf '%s\n' "$STATUS" | sed -nE 's/.*("?SERVICE_ROLE_KEY"?|service_role key):?[[:space:]]*"?([A-Za-z0-9._-]+)"?.*/\2/p' | head -1)"
fi
if [[ -z "$SR_KEY" ]]; then
  echo "ERROR: could not resolve the service_role key. Set SERVICE_ROLE_KEY (and SUPABASE_URL) and re-run." >&2
  exit 1
fi
STORAGE="${API_URL%/}/storage/v1"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# ── A minimal but VALID single-page PDF (a real OS PDF viewer opens it) ───────
cat > "$TMP/hba1c-report.pdf" <<'PDF'
%PDF-1.4
1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj
2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj
3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]/Resources<</Font<</F1 4 0 R>>>>/Contents 5 0 R>>endobj
4 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj
5 0 obj<</Length 78>>stream
BT /F1 18 Tf 72 720 Td (Wumi Health - Sample HbA1c Report) Tj ET
endstream endobj
xref
0 6
0000000000 65535 f
0000000009 00000 n
0000000052 00000 n
0000000101 00000 n
0000000209 00000 n
0000000274 00000 n
trailer<</Size 6/Root 1 0 R>>
startxref
402
%%EOF
PDF

# ── A minimal VALID 1x1 PNG (a real OS image viewer opens it) ─────────────────
# Base64 of a 1x1 transparent PNG — decoded to real bytes.
printf '%s' 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==' \
  | base64 -d > "$TMP/cbc-scan.png"

upload() {
  local file="$1" object="$2" ctype="$3"
  echo "→ uploading ${object} (${ctype})"
  # x-upsert:true → idempotent re-run overwrites the object. The service writes
  # the bytes AND the storage.objects metadata row.
  local code
  code="$(curl -sS -o /dev/null -w '%{http_code}' -X POST \
    "${STORAGE}/object/${BUCKET}/${object}" \
    -H "Authorization: Bearer ${SR_KEY}" \
    -H "Content-Type: ${ctype}" \
    -H "x-upsert: true" \
    --data-binary "@${file}")"
  if [[ "$code" != "200" ]]; then
    echo "ERROR: upload of ${object} failed (HTTP ${code})." >&2
    exit 1
  fi
}

upload "$TMP/hba1c-report.pdf" "$PDF_PATH" "application/pdf"
upload "$TMP/cbc-scan.png"      "$PNG_PATH" "image/png"

echo "✓ Seeded 2 sample report files into the private '${BUCKET}' bucket."
echo "  ${PDF_PATH}"
echo "  ${PNG_PATH}"
echo "  (These match the attachments rows seeded by supabase/seed.sql for the dev patient.)"
