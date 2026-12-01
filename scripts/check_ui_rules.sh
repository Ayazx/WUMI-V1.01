#!/usr/bin/env bash
# WUMI UI, Brand & Privacy Guardrail (Constitution 07-UI-UX-BRAND-MOTION-AND-PARITY-RULES.md)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

FAIL=0

echo "Checking Flutter UI, brand, and privacy rules..."

# 1. Zero raw hex Color(0x...) literals inside lib/features/
if grep -rn "Color(0x" lib/features/ 2>/dev/null; then
  echo "FAIL [T-02]: Raw Color(0x...) literal found in lib/features/. Use Theme.of(context) or WumiColors."
  FAIL=1
fi

# 2. Zero .vercel.app URLs inside lib/
if grep -rn "\.vercel\.app" lib/ 2>/dev/null; then
  echo "FAIL [B-02]: .vercel.app URL found in lib/. Use wumihealth.com or app.wumihealth.com."
  FAIL=1
fi

# 3. Zero bare print( calls inside lib/ (prevent PHI console leakage)
if grep -rnE "(^|[^A-Za-z0-9_])print\(" lib/ 2>/dev/null; then
  echo "FAIL [A-02]: Bare print() call found in lib/. Never log potential PHI."
  FAIL=1
fi

# 4. Official brand assets must exist and be declared in pubspec.yaml
for asset in "assets/brand/wumi-health-primary.png" "assets/brand/wumi-health-corporate.png" "assets/brand/wumi-mark.png"; do
  if [ ! -f "$asset" ]; then
    echo "FAIL [B-01]: Missing official brand asset: $asset"
    FAIL=1
  fi
done

if ! grep -q "assets/brand/" pubspec.yaml; then
  echo "FAIL [B-01]: assets/brand/ not declared in pubspec.yaml"
  FAIL=1
fi

if [ "$FAIL" -ne 0 ]; then
  echo "check_ui_rules: FAILED"
  exit 1
fi

echo "check_ui_rules: PASS (0 hex literals in features, 0 .vercel.app URLs, 0 print() calls, brand assets verified)"
