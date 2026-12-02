#!/usr/bin/env bash
# Tests for scripts/manage-krunner.sh.
#
# Stubs kreadconfig6/kwriteconfig6 so krunnerrc is never mutated.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# --- stub config tools ---
mkdir -p "$WORK/bin"
KRUNNERRC="$WORK/.config/krunnerrc"
mkdir -p "$(dirname "$KRUNNERRC")"
touch "$KRUNNERRC"

cat > "$WORK/bin/kreadconfig6" <<'STUB'
#!/bin/sh
file=""; key=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) shift; [ "$1" = "krunnerrc" ] && file="$HOME/.config/krunnerrc" || file="$1" ;;
    --group) shift ;; # ignored by stub
    --key) shift; key="$1" ;;
    *) ;;
  esac
  shift
done
val="$(grep "^${key}=" "$file" 2>/dev/null | tail -1 | cut -d= -f2-)"
[ -n "$val" ] || exit 1
printf '%s\n' "$val"
STUB
chmod +x "$WORK/bin/kreadconfig6"

printf '#!/bin/sh\n# stub kwriteconfig6: --file <file> --group <group> --key <key> <value>\nfile=""; key=""; val=""; group=""\nwhile [ $# -gt 0 ]; do\n  case "$1" in\n    --file) shift; [ "$1" = "krunnerrc" ] && file=\"$HOME/.config/krunnerrc\" || file=\"$1\" ;;\n    --group) shift; group="$1" ;;\n    --key) shift; key="$1" ;;\n    *) val="$1" ;;\n  esac; shift\ndone\ntmp=\"$(mktemp)\"\n[ -f \"$file\" ] && grep -v \"^${key}=\" \"$file\" > \"$tmp\"\necho \"${key}=${val}\" >> \"$tmp\"\nmv \"$tmp\" \"$file\"\n' > "$WORK/bin/kwriteconfig6"
chmod +x "$WORK/bin/kwriteconfig6"

run_krunner(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" bash "$ROOT/scripts/manage-krunner.sh" "$@"
}

echo "=== test-manage-krunner: status ==="
OUT="$(run_krunner status)"
case "$OUT" in
  *"KRunner Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-krunner: apply ==="
OUT="$(run_krunner apply)"
case "$OUT" in
  *"KRunner applied"* ) ok "apply reports success" ;;
  *) no "apply missing success: $OUT" ;;
esac
A="$(grep '^plasma_runner_services=' "$KRUNNERRC" || true)"
[ "$A" = "plasma_runner_services=true" ] && ok "apply writes plasma_runner_services=true" || no "apply did not write plasma_runner_services (got: $A)"
B="$(grep '^plasma_runner_shell=' "$KRUNNERRC" || true)"
[ "$B" = "plasma_runner_shell=true" ] && ok "apply writes plasma_runner_shell=true" || no "apply did not write plasma_runner_shell (got: $B)"
C="$(grep '^plasma_runner_kickoff=' "$KRUNNERRC" || true)"
[ "$C" = "plasma_runner_kickoff=false" ] && ok "apply writes plasma_runner_kickoff=false" || no "apply did not write plasma_runner_kickoff (got: $C)"
D="$(grep '^web_shortcuts_enabled=' "$KRUNNERRC" || true)"
[ "$D" = "web_shortcuts_enabled=true" ] && ok "apply writes web_shortcuts_enabled=true" || no "apply did not write web_shortcuts_enabled (got: $D)"

echo "=== test-manage-krunner: check (matches) ==="
OUT="$(run_krunner check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-krunner: check (drift) ==="
echo "plasma_runner_shell=false" >> "$KRUNNERRC"
OUT="$(run_krunner check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac

echo "=== test-manage-krunner: missing krunnerrc (not installed) ==="
rm -f "$KRUNNERRC"
OUT="$(run_krunner apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when krunnerrc absent" || no "apply exited $RC when krunnerrc absent"
case "$OUT" in
  *"not installed"*|*"krunnerrc absent"*|*"note"* ) ok "apply prints note when krunner absent" ;;
  *) no "apply missing note when krunner absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-krunner: ALL PASS"
  exit 0
fi
echo "test-manage-krunner: $fails FAILURE(S)"
exit 1
