#!/usr/bin/env bash
# download_drift_web.sh
# Downloads the drift web runtime artifacts (sqlite3.wasm + drift_worker.js)
# for drift 2.33.0 and places them in the web/ directory.
#
# Run this once before `flutter build web` or `flutter run -d chrome`.
# These binary files are NOT tracked in git (see .gitignore).
#
# References:
#   https://drift.simonbinder.eu/platforms/web/
#   https://github.com/simolus3/drift/releases

set -euo pipefail

DRIFT_VERSION="2.33.0"
WEB_DIR="$(cd "$(dirname "$0")/.." && pwd)/web"

echo "Downloading drift web artifacts for drift ${DRIFT_VERSION} into ${WEB_DIR}/"

# sqlite3.wasm — pre-compiled WebAssembly SQLite build
curl -fsSL \
  "https://github.com/simolus3/sqlite3.dart/releases/latest/download/sqlite3.wasm" \
  -o "${WEB_DIR}/sqlite3.wasm"

# drift_worker.js — service worker / shared worker for background DB operations
curl -fsSL \
  "https://github.com/simolus3/drift/releases/download/drift-${DRIFT_VERSION}/drift_worker.js" \
  -o "${WEB_DIR}/drift_worker.js"

echo "Done. Files written:"
ls -lh "${WEB_DIR}/sqlite3.wasm" "${WEB_DIR}/drift_worker.js"
