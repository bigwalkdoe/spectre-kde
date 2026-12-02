#!/usr/bin/env bash
# Tests for scripts/manage-timeshift.sh.
#
# Stubs timeshift so no live snapshots are created.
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
cp "$ROOT/scripts/manage-timeshift.sh" "$TESTROOT/scripts/"

# Applied config
cat > "$TESTROOT/config/applied-timeshift.conf" <<'EOF'
[schedule]
mode=daily
count=5

[snapshot]
location=/
include=/home

[settings]
target=default
EOF

# --- stub timeshift: record invocations + simulate current config -----------
TS_LOG="$WORK/timeshift.log"
: > "$TS_LOG"
TS_STATE="$WORK/timeshift_state"
cat > "$TS_STATE" <<'STATE'
mode=daily
count=5
location=/
STATE

mkdir -p "$WORK/bin"

cat > "$WORK/bin/timeshift" <<'STUB'
#!/bin/sh
printf '%s\n' "$0 $*" >> "${TS_STUB_LOG:?}"
cmd="$1"; shift
case "$cmd" in
  --list)
    echo "2026-12-01_10-00-01"
    echo "2026-12-02_10-00-02"
    exit 0
    ;;
  --create)
    echo "snapshot created" >> "$TS_STATE"
    exit 0
    ;;
  --check)
    grep -q 'mode=daily' "$TS_STATE" 2>/dev/null && exit 0 || exit 1
    ;;
  --list-schedules)
    echo "daily"
    echo "weekly"
    echo "monthly"
    exit 0
    ;;
  --status)
    echo "Timeshift is configured"
    exit 0
    ;;
  --settings)
    cat "$TS_STATE"
    exit 0
    ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$WORK/bin/timeshift"

# Stub sudo (passwordless)
cat > "$WORK/bin/sudo" <<'STUB'
#!/bin/sh
if [ "$1" = "-n" ] && [ "$2" = "true" ]; then
    exit 0
fi
"$@"
STUB
chmod +x "$WORK/bin/sudo"

run_ts(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" ROOT="$TESTROOT" TS_STUB_LOG="$TS_LOG" TS_STATE="$TS_STATE" bash "$TESTROOT/scripts/manage-timeshift.sh" "$@"
}

echo "=== test-manage-timeshift: status ==="
OUT="$(run_ts status)"
case "$OUT" in
  *"Timeshift Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-timeshift: apply (dry-run) ==="
# Clear log from previous status test
: > "$TS_LOG"
OUT="$(DRY_RUN=1 run_ts apply)"
case "$OUT" in
  *"would"* ) ok "dry-run apply reports actions" ;;
  *) no "dry-run apply missing expected output: $OUT" ;;
esac
# Dry-run must NOT call timeshift
if grep -q 'timeshift' "$TS_LOG"; then
  no "dry-run called timeshift"
else
  ok "dry-run does not call timeshift"
fi

echo "=== test-manage-timeshift: apply (live) ==="
: > "$TS_LOG"
OUT="$(run_ts apply)"
case "$OUT" in
  *"Timeshift applied"* ) ok "live apply reports success" ;;
  *) no "live apply missing success: $OUT" ;;
esac
# Live apply should call timeshift --check and --create
grep -q 'timeshift.*--check' "$TS_LOG" && ok "apply runs config check" || no "apply missing config check"
grep -q 'timeshift.*--create' "$TS_LOG" && ok "apply creates snapshot" || no "apply missing snapshot create"

echo "=== test-manage-timeshift: check (matches) ==="
OUT="$(run_ts check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-timeshift: check (drift) ==="
# Change applied conf so mode differs from stub state
sed -i 's/mode=daily/mode=weekly/' "$TESTROOT/config/applied-timeshift.conf"
OUT="$(run_ts check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac
# Restore
sed -i 's/mode=weekly/mode=daily/' "$TESTROOT/config/applied-timeshift.conf"

echo "=== test-manage-timeshift: missing timeshift (not installed) ==="
cat > "$WORK/bin/timeshift" <<'STUB'
#!/bin/sh
printf '%s\n' "$0 $*" >> "${TS_STUB_LOG:?}"
echo "timeshift: command not found" >&2
exit 127
STUB
chmod +x "$WORK/bin/timeshift"
OUT="$(run_ts apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when timeshift absent" || no "apply exited $RC when timeshift absent"
case "$OUT" in
  *"not installed"*|*"absent"*|*"skip"*|*"warn"*|*"note:"* ) ok "apply warns when timeshift absent" ;;
  *) no "apply missing warning when timeshift absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-timeshift: ALL PASS"
  exit 0
fi
echo "test-manage-timeshift: $fails FAILURE(S)"
exit 1
