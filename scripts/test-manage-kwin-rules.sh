#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

OUT="$(bash "$ROOT/scripts/manage-kwin-rules.sh" list 2>&1)"
if [ $? -eq 0 ]; then ok "kwin-rules list runs"; else no "kwin-rules list failed: $OUT"; fi

echo "--- result ---"
if [ "$fails" -eq 0 ]; then echo "test-manage-kwin-rules: ALL PASS"; exit 0; fi
echo "test-manage-kwin-rules: $fails FAILURE(S)"
exit 1
EOF
chmod +x /home/deon/dev/github/spectre-desktop/scripts/test-manage-kwin-rules.sh