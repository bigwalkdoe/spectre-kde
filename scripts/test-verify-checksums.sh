#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# Good case
mkdir -p "$WORK/scratchpad"
if bash "$ROOT/scripts/verify-checksums.sh" >"$WORK/scratchpad/vc.out" 2>&1; then ok "checksums pass on clean tree"; else no "clean tree failed: $(cat "$WORK/scratchpad/vc.out")"; fi

# Tamper case
cp "$ROOT/assets/wallpapers/wavy_lines_v02_5120x2880.png" "$WORK/backup.png" 2>/dev/null || true
if [ -f "$ROOT/assets/wallpapers/wavy_lines_v02_5120x2880.png" ]; then
  echo tamper >> "$ROOT/assets/wallpapers/wavy_lines_v02_5120x2880.png"
  if bash "$ROOT/scripts/verify-checksums.sh" >"$WORK/scratchpad/vc.out" 2>&1; then
    no "tampered asset not detected: $(cat "$WORK/scratchpad/vc.out")"
  else
    ok "tampered asset detected"
  fi
  # restore
  git -C "$ROOT" checkout -- assets/wallpapers/wavy_lines_v02_5120x2880.png
fi

echo "--- result ---"
if [ "$fails" -eq 0 ]; then echo "test-verify-checksums: ALL PASS"; exit 0; fi
echo "test-verify-checksums: $fails FAILURE(S)"
exit 1
EOF
chmod +x /home/deon/dev/github/spectre-desktop/scripts/test-verify-checksums.sh