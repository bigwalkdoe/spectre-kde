#!/usr/bin/env bash
# Tests for scripts/manage-ssh.sh.
#
# Stubs sshd config tools so no live SSH config is touched.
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
cp "$ROOT/scripts/manage-ssh.sh" "$TESTROOT/scripts/"

# Applied config
cat > "$TESTROOT/config/applied-ssh.conf" <<'EOF'
[sshd]
Port=22
PermitRootLogin=no
PasswordAuthentication=no
PubkeyAuthentication=yes
X11Forwarding=no
MaxAuthTries=3
ClientAliveInterval=300
ClientAliveCountMax=2
EOF

# --- stub: simulate sshd_config state ---------------------------------------
SSHD_CONF="$WORK/sshd_config"
cat > "$SSHD_CONF" <<'STATE'
Port 22
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
X11Forwarding no
MaxAuthTries 3
ClientAliveInterval 300
ClientAliveCountMax 2
STATE

SSH_LOG="$WORK/ssh.log"
: > "$SSH_LOG"

mkdir -p "$WORK/bin"

cat > "$WORK/bin/sshd" <<'STUB'
#!/bin/sh
printf '%s\n' "$0 $*" >> "${SSH_STUB_LOG:?}"
cmd="$1"; shift
case "$cmd" in
  -t)
    # config test
    exit 0
    ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$WORK/bin/sshd"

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
  restart|start|stop)
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
STUB
chmod +x "$WORK/bin/systemctl"

run_ssh(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" ROOT="$TESTROOT" SSH_STUB_LOG="$SSH_LOG" SSHD_CONF="$SSHD_CONF" bash "$TESTROOT/scripts/manage-ssh.sh" "$@"
}

echo "=== test-manage-ssh: status ==="
OUT="$(run_ssh status)"
case "$OUT" in
  *"SSH Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-ssh: apply (dry-run) ==="
OUT="$(DRY_RUN=1 run_ssh apply)"
case "$OUT" in
  *"would"* ) ok "dry-run apply reports actions" ;;
  *) no "dry-run apply missing expected output: $OUT" ;;
esac
# Dry-run must NOT call sshd
if grep -q 'sshd' "$SSH_LOG"; then
  no "dry-run called sshd"
else
  ok "dry-run does not call sshd"
fi

echo "=== test-manage-ssh: apply (live) ==="
OUT="$(run_ssh apply)"
case "$OUT" in
  *"SSH applied"* ) ok "live apply reports success" ;;
  *) no "live apply missing success: $OUT" ;;
esac

echo "=== test-manage-ssh: check (matches) ==="
OUT="$(run_ssh check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-ssh: check (drift) ==="
# Change applied conf so Port differs from stub state
sed -i 's/Port=22/Port=2222/' "$TESTROOT/config/applied-ssh.conf"
OUT="$(run_ssh check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac
# Restore
sed -i 's/Port=2222/Port=22/' "$TESTROOT/config/applied-ssh.conf"

echo "=== test-manage-ssh: missing sshd (not installed) ==="
cat > "$WORK/bin/sshd" <<'STUB'
#!/bin/sh
echo "sshd: command not found" >&2
exit 127
STUB
chmod +x "$WORK/bin/sshd"
OUT="$(run_ssh apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when sshd absent" || no "apply exited $RC when sshd absent"
case "$OUT" in
  *"not installed"*|*"absent"*|*"skip"*|*"warn"*|*"note:"* ) ok "apply warns when sshd absent" ;;
  *) no "apply missing warning when sshd absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-ssh: ALL PASS"
  exit 0
fi
echo "test-manage-ssh: $fails FAILURE(S)"
exit 1
