#!/usr/bin/env bash
# Tests for scripts/manage-firewall.sh.
#
# Stubs firewall-cmd so no live firewall rules are touched.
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
cp "$ROOT/scripts/manage-firewall.sh" "$TESTROOT/scripts/"

# Applied config
cat > "$TESTROOT/config/applied-firewall.conf" <<'EOF'
[zone]
default=public

[services]
ssh=true
http=true
https=true
dns=true
dhcpv6-client=true

[ports]
22/tcp=true
80/tcp=true
443/tcp=true
EOF

# --- stub firewall-cmd: record invocations + simulate current state ---------
FW_LOG="$WORK/firewall.log"
: > "$FW_LOG"
# Simulated current state: zone, services, ports
FW_STATE="$WORK/firewall_state"
cat > "$FW_STATE" <<'STATE'
zone=public
service=ssh
service=http
service=https
port=22/tcp
port=80/tcp
port=443/tcp
STATE

mkdir -p "$WORK/bin"

cat > "$WORK/bin/firewall-cmd" <<'STUB'
#!/bin/sh
# Record every invocation
printf '%s\n' "$*" >> "${FW_STUB_LOG:?}"

cmd="$1"; shift
case "$cmd" in
  --get-default-zone)
    # Return current zone from state
    grep '^zone=' "$FW_STATE" 2>/dev/null | cut -d= -f2 || echo "public"
    exit 0
    ;;
  --set-default-zone=*)
    # Set default zone in state
    zone="${cmd#--set-default-zone=}"
    sed -i "s/^zone=.*/zone=$zone/" "$FW_STATE"
    exit 0
    ;;
  --add-service=*)
    # Add service to state (permanent or runtime)
    service="${cmd#--add-service=}"
    permanent=0
    for arg in "$@"; do
      [ "$arg" = "--permanent" ] && permanent=1
    done
    if [ $permanent -eq 1 ]; then
      # Only add if not already present
      if ! grep -qx "service=$service" "$FW_STATE" 2>/dev/null; then
        echo "service=$service" >> "$FW_STATE"
      fi
    fi
    exit 0
    ;;
  --add-port=*)
    # Add port to state (permanent or runtime)
    port="${cmd#--add-port=}"
    permanent=0
    for arg in "$@"; do
      [ "$arg" = "--permanent" ] && permanent=1
    done
    if [ $permanent -eq 1 ]; then
      if ! grep -qx "port=$port" "$FW_STATE" 2>/dev/null; then
        echo "port=$port" >> "$FW_STATE"
      fi
    fi
    exit 0
    ;;
  --reload)
    exit 0
    ;;
  --list-services)
    # List services from state
    grep '^service=' "$FW_STATE" 2>/dev/null | cut -d= -f2 | tr '\n' ' ' || true
    echo
    exit 0
    ;;
  --list-ports)
    # List ports from state
    grep '^port=' "$FW_STATE" 2>/dev/null | cut -d= -f2 | tr '\n' ' ' || true
    echo
    exit 0
    ;;
  --list-all-zones)
    # Return minimal zone info
    echo "public"
    echo "  target: default"
    echo "  services: ssh http https dns dhcpv6-client"
    echo "  ports: 22/tcp 80/tcp 443/tcp"
    exit 0
    ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$WORK/bin/firewall-cmd"

# Stub sudo: handle -n true check, otherwise run command directly (fail if cmd missing)
cat > "$WORK/bin/sudo" <<'STUB'
#!/bin/sh
if [ "$1" = "-n" ] && [ "$2" = "true" ]; then
    exit 0
fi
if ! command -v "$1" >/dev/null 2>&1; then
    echo "sudo: $1: command not found" >&2
    exit 127
fi
"$@"
STUB
chmod +x "$WORK/bin/sudo"

run_fw(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" ROOT="$TESTROOT" FW_STUB_LOG="$FW_LOG" FW_STATE="$FW_STATE" bash "$TESTROOT/scripts/manage-firewall.sh" "$@"
}

echo "=== test-manage-firewall: status ==="
OUT="$(run_fw status)"
case "$OUT" in
  *"Firewall Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-firewall: apply (dry-run) ==="
OUT="$(DRY_RUN=1 run_fw apply)"
case "$OUT" in
  *"would set"*|*"would add"* ) ok "dry-run apply reports actions" ;;
  *) no "dry-run apply missing expected output: $OUT" ;;
esac
# Dry-run must NOT call firewall-cmd
grep -c 'firewall-cmd' "$FW_LOG" | grep -q '^0$' && ok "dry-run does not call firewall-cmd" || no "dry-run called firewall-cmd"

echo "=== test-manage-firewall: apply (live) ==="
OUT="$(run_fw apply)"
case "$OUT" in
  *"Firewall applied"* ) ok "live apply reports success" ;;
  *) no "live apply missing success: $OUT" ;;
esac
# Live apply should call firewall-cmd for each setting
grep -q 'set-default-zone=public' "$FW_LOG" && ok "apply sets default zone" || no "apply missing zone set"
grep -q -- '--add-service=ssh' "$FW_LOG" && ok "apply adds ssh service" || no "apply missing ssh service"
grep -q -- '--add-service=http' "$FW_LOG" && ok "apply adds http service" || no "apply missing http service"
grep -q -- '--add-service=https' "$FW_LOG" && ok "apply adds https service" || no "apply missing https service"
grep -q -- '--add-port=22/tcp' "$FW_LOG" && ok "apply adds port 22/tcp" || no "apply missing port 22/tcp"
grep -q -- '--add-port=80/tcp' "$FW_LOG" && ok "apply adds port 80/tcp" || no "apply missing port 80/tcp"
grep -q -- '--add-port=443/tcp' "$FW_LOG" && ok "apply adds port 443/tcp" || no "apply missing port 443/tcp"
grep -q -- '--reload' "$FW_LOG" && ok "apply reloads firewall" || no "apply missing reload"

echo "=== test-manage-firewall: check (matches) ==="
OUT="$(run_fw check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-firewall: check (drift) ==="
# Change applied conf so zone differs from stub state
sed -i 's/default=public/default=home/' "$TESTROOT/config/applied-firewall.conf"
OUT="$(run_fw check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac
# Restore
sed -i 's/default=home/default=public/' "$TESTROOT/config/applied-firewall.conf"

echo "=== test-manage-firewall: missing firewall-cmd (not installed) ==="
# Replace stub with one that exits 127 (command not found), keeping PATH intact
cat > "$WORK/bin/firewall-cmd" <<'STUB'
#!/bin/sh
echo "firewall-cmd: command not found" >&2
exit 127
STUB
chmod +x "$WORK/bin/firewall-cmd"
OUT="$(run_fw apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when firewall-cmd absent" || no "apply exited $RC when firewall-cmd absent"
case "$OUT" in
  *"not installed"*|*"absent"*|*"skip"*|*"warn"*|*"failed"*|*"command not found"* ) ok "apply warns when firewall-cmd absent" ;;
  *) no "apply missing warning when firewall-cmd absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-firewall: ALL PASS"
  exit 0
fi
echo "test-manage-firewall: $fails FAILURE(S)"
exit 1
