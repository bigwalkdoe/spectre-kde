#!/usr/bin/env bash
# Tests for scripts/manage-updates.sh.
#
# Stubs unattended-upgrade/dnf-automatic so no live package updates run.
# Everything runs under a temp $HOME and temp repo root.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# --- temp repo root with script + config ------------------------------------
TESTROOT="$WORK/root"
mkdir -p "$TESTROOT/scripts" "$TESTROOT/config"
cp "$ROOT/scripts/manage-updates.sh" "$TESTROOT/scripts/"

# Applied config
cat > "$TESTROOT/config/applied-updates.conf" <<'EOF'
[updates]
enabled=true
origin=origin=Debian,codename=bookworm
origin=origin=Debian,codename=bookworm-updates
origin=origin=Debian,codename=bookworm-security
blacklist=
auto-fix-interrupted-dpkg=true
unattended-upgrade=true
minimal-steps=true
install-on-shutdown=false
download-only=false
email=
EOF

# --- stub: simulate unattended-upgrade config state -------------------------
UU_CONF="$WORK/unattended-upgrades"
mkdir -p "$(dirname "$UU_CONF")"
cat > "$UU_CONF" <<'STATE'
Unattended-Upgrade::Allowed-Origins {
    "origin=Debian,codename=bookworm";
    "origin=Debian,codename=bookworm-updates";
    "origin=Debian,codename=bookworm-security";
};
Unattended-Upgrade::Package-Blacklist {};
Unattended-Upgrade::Auto-Fix-Interrupted-Dpkg "true";
Unattended-Upgrade::Unattended-Upgrade "true";
Unattended-Upgrade::MinimalSteps "true";
Unattended-Upgrade::InstallOnShutdown "false";
Unattended-Upgrade::Download-Only "false";
Unattended-Upgrade::Mail "";
STATE

UU_LOG="$WORK/updates.log"
: > "$UU_LOG"

mkdir -p "$WORK/bin"

cat > "$WORK/bin/unattended-upgrade" <<'STUB'
#!/bin/sh
printf '%s\n' "$0 $*" >> "${UU_STUB_LOG:?}"
cmd="$1"; shift
case "$cmd" in
  --dry-run|--debug)
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
STUB
chmod +x "$WORK/bin/unattended-upgrade"

cat > "$WORK/bin/dnf-automatic" <<'STUB'
#!/bin/sh
printf '%s\n' "$0 $*" >> "${UU_STUB_LOG:?}"
exit 0
STUB
chmod +x "$WORK/bin/dnf-automatic"

cat > "$WORK/bin/sudo" <<'STUB'
#!/bin/sh
if [ "$1" = "-n" ] && [ "$2" = "true" ]; then
    exit 0
fi
"$@"
STUB
chmod +x "$WORK/bin/sudo"

# Stub systemctl
cat > "$WORK/bin/systemctl" <<'STUB'
#!/bin/sh
case "$1" in
  is-enabled|is-active)
    echo "enabled"
    exit 0
    ;;
  restart|start|stop|enable|disable)
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
STUB
chmod +x "$WORK/bin/systemctl"

run_upd(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" ROOT="$TESTROOT" UU_STUB_LOG="$UU_LOG" UU_CONF="$UU_CONF" bash "$TESTROOT/scripts/manage-updates.sh" "$@"
}

echo "=== test-manage-updates: status ==="
OUT="$(run_upd status)"
case "$OUT" in
  *"Automatic Updates Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-updates: apply (dry-run) ==="
: > "$UU_LOG"
OUT="$(DRY_RUN=1 run_upd apply)"
case "$OUT" in
  *"would"* ) ok "dry-run apply reports actions" ;;
  *) no "dry-run apply missing expected output: $OUT" ;;
esac
# Dry-run must NOT call unattended-upgrade
if grep -q 'unattended-upgrade\|dnf-automatic' "$UU_LOG"; then
  no "dry-run called update tool"
else
  ok "dry-run does not call update tool"
fi

echo "=== test-manage-updates: apply (live) ==="
: > "$UU_LOG"
OUT="$(run_upd apply)"
case "$OUT" in
  *"Updates applied"* ) ok "live apply reports success" ;;
  *) no "live apply missing success: $OUT" ;;
esac

echo "=== test-manage-updates: check (matches) ==="
OUT="$(run_upd check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-updates: check (drift) ==="
# Change applied conf so an origin differs from stub state
sed -i 's/origin=origin=Debian,codename=bookworm-security/origin=origin=Debian,codename=bookworm-backports/' "$TESTROOT/config/applied-updates.conf"
OUT="$(run_upd check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac
# Restore
sed -i 's/origin=origin=Debian,codename=bookworm-backports/origin=origin=Debian,codename=bookworm-security/' "$TESTROOT/config/applied-updates.conf"

echo "=== test-manage-updates: missing unattended-upgrade (not installed) ==="
cat > "$WORK/bin/unattended-upgrade" <<'STUB'
#!/bin/sh
echo "unattended-upgrade: command not found" >&2
exit 127
STUB
chmod +x "$WORK/bin/unattended-upgrade"
# Also remove dnf-automatic to simulate no auto-update tool
rm -f "$WORK/bin/dnf-automatic"
OUT="$(run_upd apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when unattended-upgrade absent" || no "apply exited $RC when unattended-upgrade absent"
case "$OUT" in
  *"not installed"*|*"absent"*|*"skip"*|*"warn"*|*"note:"* ) ok "apply warns when unattended-upgrade absent" ;;
  *) no "apply missing warning when unattended-upgrade absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-updates: ALL PASS"
  exit 0
fi
echo "test-manage-updates: $fails FAILURE(S)"
exit 1
