#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# Simulate a state file indicating deps done but apply not done
mkdir -p "$WORK/home"
echo "STEP_DEPS=1" > "$WORK/home/.spectre-bootstrap.state"
# bootstrap should not re-run deps if state present; we only check it reads state without error
mkdir -p "$WORK/scratchpad"
HOME="$WORK/home" bash "$ROOT/bootstrap.sh" --resume --dry-run >"$WORK/scratchpad/bs.out" 2>&1
rc=$?
if [ "$rc" -eq 0 ]; then ok "bootstrap --resume --dry-run exits 0"; else no "bootstrap resume failed: $(cat "$WORK/scratchpad/bs.out")"; fi

echo "--- result ---"
if [ "$fails" -eq 0 ]; then echo "test-bootstrap-resume: ALL PASS"; exit 0; fi
echo "test-bootstrap-resume: $fails FAILURE(S)"
exit 1
EOF
chmod +x /home/deon/dev/github/spectre-desktop/scripts/test-bootstrap-resume.sh