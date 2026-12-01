#!/usr/bin/env bash
# Verify vendored assets against scripts/checksums.lock
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOCK="$ROOT/scripts/checksums.lock"
cd "$ROOT" || exit 1
fails=0
while read -r sum path; do
  [ -z "${path:-}" ] && continue
  if [ ! -f "$path" ]; then echo "MISSING $path"; fails=$((fails+1)); continue; fi
  actual="$(sha256sum "$path" | awk '{print $1}')"
  if [ "$actual" != "$sum" ]; then echo "MISMATCH $path"; fails=$((fails+1)); fi
done < "$LOCK"
if [ "$fails" -eq 0 ]; then echo "checksums: OK"; exit 0; fi
echo "checksums: $fails failure(s)"
exit 1
EOF
chmod +x /home/deon/dev/github/spectre-desktop/scripts/verify-checksums.sh