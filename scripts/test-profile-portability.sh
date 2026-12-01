#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"; rm -rf "$ROOT/profiles/testprof-"* 2>/dev/null; git -C "$ROOT" checkout -- scripts/dock-launchers.list 2>/dev/null || true' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

mkdir -p "$WORK/profiles/testprof"
printf 'path=${HOME}/foo user=${USER}\n' > "$WORK/profiles/testprof/dock-launchers.list"
cp -a "$ROOT/profiles" "$WORK/profiles_root" 2>/dev/null || true

# Run import with ROOT overridden by copying repo
PNAME="testprof-$$"
mkdir -p "$ROOT/profiles/$PNAME"
printf 'path=${HOME}/foo user=${USER}\n' > "$ROOT/profiles/$PNAME/dock-launchers.list"

HOME=/tmp/fakehome USER=fakeuser bash "$ROOT/scripts/import-profile.sh" "$PNAME" >/dev/null 2>&1 || true
if grep -q "/tmp/fakehome/foo" "$ROOT/scripts/dock-launchers.list" && grep -q "fakeuser" "$ROOT/scripts/dock-launchers.list"; then
  ok "profile templates resolved to HOME/USER"
else
  no "template not resolved: $(cat "$ROOT/scripts/dock-launchers.list" 2>/dev/null)"
fi

echo "--- result ---"
if [ "$fails" -eq 0 ]; then echo "test-profile-portability: ALL PASS"; exit 0; fi
echo "test-profile-portability: $fails FAILURE(S)"
exit 1
EOF
chmod +x /home/deon/dev/github/spectre-desktop/scripts/test-profile-portability.sh