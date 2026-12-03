#!/usr/bin/env bash
# Tests for scripts/manage-fail2ban.sh.
#
# Stubs fail2ban-client so no live jails are created/modified.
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
cp "$ROOT/scripts/manage-fail2ban.sh" "$TESTROOT/scripts/"

# Applied config
cat > "$TESTROOT/config/applied-fail2ban.conf" <<'EOF'
[jail]
enabled=true
backend=systemd

[sshd]
enabled=true
port=ssh
filter=sshd
logpath=/var/log/auth.log
maxretry=3
bantime=1h
findtime=10m

[sshd-ddos]
enabled=true
port=ssh
filter=sshd-ddos
logpath=/var/log/auth.log
maxretry=5
bantime=1d
findtime=1h
EOF

# --- stub: simulate fail2ban state ------------------------------------------
F2B_LOG="$WORK/fail2ban.log"
: > "$F2B_LOG"
F2B_STATE="$WORK/fail2ban_state"
cat > "$F2B_STATE" <<'STATE'
sshd maxretry=3
sshd bantime=1h
sshd findtime=10m
sshd enabled=true
sshd port=ssh
sshd filter=sshd
sshd logpath=/var/log/auth.log
sshd-ddos maxretry=5
sshd-ddos bantime=1d
sshd-ddos findtime=1h
sshd-ddos enabled=true
sshd-ddos port=ssh
sshd-ddos filter=sshd-ddos
sshd-ddos logpath=/var/log/auth.log
STATE

mkdir -p "$WORK/bin"

cat > "$WORK/bin/fail2ban-client" <<'STUB'
#!/bin/sh
printf '%s\n' "$0 $*" >> "${F2B_STUB_LOG:?}"
cmd="$1"; shift
case "$cmd" in
  status)
    # If a jail name is given, show its status; otherwise list jails
    if [ $# -gt 0 ]; then
      jail="$1"
      # Return status for the jail (simulate it's active)
      echo "Status for the jail: $jail"
      echo "|- Number of failures: 0"
      echo '`- Number of banned IPs: 0'
    else
      # List active jails from state
      grep -v '^#' "$F2B_STATE" 2>/dev/null | grep . || true
    fi
    exit 0
    ;;
  get)
    # get <jail> <key> - return current value from state
    jail="$1"; key="$2"
    grep "^${jail} ${key}=" "$F2B_STATE" 2>/dev/null | sed "s/^${jail} ${key}=//" || true
    exit 0
    ;;
  reload)
    exit 0
    ;;
  start)
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
STUB
chmod +x "$WORK/bin/fail2ban-client"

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

run_f2b(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" ROOT="$TESTROOT" F2B_STUB_LOG="$F2B_LOG" F2B_STATE="$F2B_STATE" bash "$TESTROOT/scripts/manage-fail2ban.sh" "$@"
}

echo "=== test-manage-fail2ban: status ==="
OUT="$(run_f2b status)"
case "$OUT" in
  *"Fail2ban Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-fail2ban: apply (dry-run) ==="
: > "$F2B_LOG"
OUT="$(DRY_RUN=1 run_f2b apply)"
case "$OUT" in
  *"would"* ) ok "dry-run apply reports actions" ;;
  *) no "dry-run apply missing expected output: $OUT" ;;
esac
# Dry-run must NOT call fail2ban-client
if grep -q 'fail2ban-client' "$F2B_LOG"; then
  no "dry-run called fail2ban-client"
else
  ok "dry-run does not call fail2ban-client"
fi

echo "=== test-manage-fail2ban: apply (live) ==="
: > "$F2B_LOG"
OUT="$(run_f2b apply)"
case "$OUT" in
  *"Fail2ban applied"* ) ok "live apply reports success" ;;
  *) no "live apply missing success: $OUT" ;;
esac

echo "=== test-manage-fail2ban: check (matches) ==="
OUT="$(run_f2b check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-fail2ban: check (drift) ==="
# Change applied conf so maxretry differs from stub state
sed -i 's/maxretry=3/maxretry=5/' "$TESTROOT/config/applied-fail2ban.conf"
OUT="$(run_f2b check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac
# Restore
sed -i 's/maxretry=5/maxretry=3/' "$TESTROOT/config/applied-fail2ban.conf"

echo "=== test-manage-fail2ban: missing fail2ban-client (not installed) ==="
cat > "$WORK/bin/fail2ban-client" <<'STUB'
#!/bin/sh
echo "fail2ban-client: command not found" >&2
exit 127
STUB
chmod +x "$WORK/bin/fail2ban-client"
OUT="$(run_f2b apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when fail2ban-client absent" || no "apply exited $RC when fail2ban-client absent"
case "$OUT" in
  *"not installed"*|*"absent"*|*"skip"*|*"warn"*|*"note:"* ) ok "apply warns when fail2ban-client absent" ;;
  *) no "apply missing warning when fail2ban-client absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-fail2ban: ALL PASS"
  exit 0
fi
echo "test-manage-fail2ban: $fails FAILURE(S)"
exit 1
