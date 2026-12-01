#!/usr/bin/env bash
# Push all Supabase migrations to a hosted Supabase project and optionally seed
# the idempotent rich demo dataset (non-prod only, never automatic).
#
# Usage:
#   scripts/cloud-push-and-seed.sh [--project-ref <ref>] [--seed-demo] [--yes]
#
# Examples:
#   scripts/cloud-push-and-seed.sh
#   scripts/cloud-push-and-seed.sh --project-ref gqztkqgqqcboykoimwqv
#   SUPABASE_DB_URL="postgresql://..." scripts/cloud-push-and-seed.sh --seed-demo --yes
set -euo pipefail

PROJECT_REF="gqztkqgqqcboykoimwqv"
SEED_DEMO=false
AUTO_YES=false

usage() {
  cat <<'EOF'
Usage: scripts/cloud-push-and-seed.sh [OPTIONS]

Options:
  --project-ref <ref>   Target Supabase project ref (default: gqztkqgqqcboykoimwqv)
  --seed-demo           Also apply scripts/demo-seed-rich.sql (requires SUPABASE_DB_URL;
                        NEVER runs unless this flag is explicitly passed)
  --yes                 Skip interactive confirmation when --seed-demo is passed
  -h, --help            Show this help message and exit

Authentication:
  Requires either SUPABASE_ACCESS_TOKEN in the environment or an active Supabase
  CLI login (`npx -y supabase login`).

Demo seeding (only when --seed-demo is passed):
  Requires SUPABASE_DB_URL pointing to the target Postgres database and `psql`
  installed locally.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --project-ref)
      if [[ $# -lt 2 || -z "$2" ]]; then
        echo "Error: --project-ref requires a non-empty value." >&2
        exit 1
      fi
      PROJECT_REF="$2"
      shift 2
      ;;
    --project-ref=*)
      PROJECT_REF="${1#*=}"
      if [[ -z "$PROJECT_REF" ]]; then
        echo "Error: --project-ref requires a non-empty value." >&2
        exit 1
      fi
      shift
      ;;
    --seed-demo)
      SEED_DEMO=true
      shift
      ;;
    --yes)
      AUTO_YES=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

# 1. Verify Supabase CLI authentication (SUPABASE_ACCESS_TOKEN or active CLI login)
if [[ -z "${SUPABASE_ACCESS_TOKEN:-}" ]]; then
  if ! npx -y supabase projects list >/dev/null 2>&1; then
    cat >&2 <<'EOF'
Error: Supabase CLI is not authenticated.

Authenticate before pushing migrations by running either:
  npx -y supabase login
or exporting a personal access token:
  export SUPABASE_ACCESS_TOKEN="<your-supabase-access-token>"
EOF
    exit 1
  fi
fi

# 2. Link project and push all migrations
echo "Linking Supabase project: ${PROJECT_REF}..."
npx -y supabase link --project-ref "$PROJECT_REF"

echo "Pushing all migrations to ${PROJECT_REF}..."
npx -y supabase db push --include-all

echo "Migrations pushed cleanly to ${PROJECT_REF}."

# 3. Optional demo seeding (strictly opt-in via --seed-demo)
if [[ "$SEED_DEMO" == "true" ]]; then
  if [[ -z "${SUPABASE_DB_URL:-}" ]]; then
    cat >&2 <<'EOF'
Error: --seed-demo requires the SUPABASE_DB_URL environment variable to be set.

Example:
  export SUPABASE_DB_URL="postgresql://postgres.<ref>:<password>@aws-0-<region>.pooler.supabase.com:5432/postgres"
  scripts/cloud-push-and-seed.sh --project-ref <ref> --seed-demo
EOF
    exit 1
  fi

  if ! command -v psql >/dev/null 2>&1; then
    echo "Error: psql is required for --seed-demo but was not found on PATH." >&2
    exit 1
  fi

  if [[ ! -f "scripts/demo-seed-rich.sql" ]]; then
    echo "Error: scripts/demo-seed-rich.sql not found in ${ROOT_DIR}." >&2
    exit 1
  fi

  LOWER_REF="$(printf '%s' "$PROJECT_REF" | tr '[:upper:]' '[:lower:]')"
  LOWER_URL="$(printf '%s' "$SUPABASE_DB_URL" | tr '[:upper:]' '[:lower:]')"

  if [[ "$AUTO_YES" != "true" ]]; then
    if [[ "$LOWER_REF" == *prod* || "$LOWER_URL" == *prod* ]]; then
      echo "Error: Target appears to be a production environment (${PROJECT_REF})." >&2
      echo "Refusing to seed demo data without explicit --yes confirmation." >&2
      exit 1
    fi

    if [[ ! -t 0 ]]; then
      echo "Error: Non-interactive shell detected. Pass --yes to confirm --seed-demo against non-prod project ${PROJECT_REF}." >&2
      exit 1
    fi

    printf 'Confirm target "%s" is non-production and apply idempotent demo seed (scripts/demo-seed-rich.sql)? [y/N] ' "$PROJECT_REF"
    read -r REPLY
    case "$REPLY" in
      y|Y|yes|YES)
        ;;
      *)
        echo "Aborted demo seeding."
        exit 1
        ;;
    esac
  fi

  echo "Applying idempotent rich demo seed (scripts/demo-seed-rich.sql)..."
  psql "$SUPABASE_DB_URL" -v ON_ERROR_STOP=1 -f scripts/demo-seed-rich.sql
  echo "Rich demo seed applied cleanly to ${PROJECT_REF}."
fi
