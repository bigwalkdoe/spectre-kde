#!/usr/bin/env bash
# Tests for scripts/manage-konsole.sh.
#
# Stubs kreadconfig6/kwriteconfig6 so konsolerc is never mutated.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# --- stub config tools ---
mkdir -p "$WORK/bin"
KONSOLERC="$WORK/.config/konsolerc"
mkdir -p "$(dirname "$KONSOLERC")"
touch "$KONSOLERC"

cat > "$WORK/bin/kreadconfig6" <<'STUB'
#!/bin/sh
file=""; key=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) shift; [ "$1" = "konsolerc" ] && file="$HOME/.config/konsolerc" || file="$1" ;;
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

printf '#!/bin/sh\n# stub kwriteconfig6: --file <file> --group <group> --key <key> <value>\nfile=""; key=""; val=""; group=""\nwhile [ $# -gt 0 ]; do\n  case "$1" in\n    --file) shift; [ "$1" = "konsolerc" ] && file=\"$HOME/.config/konsolerc\" || file=\"$1\" ;;\n    --group) shift; group="$1" ;;\n    --key) shift; key="$1" ;;\n    *) val="$1" ;;\n  esac; shift\ndone\ntmp=\"$(mktemp)\"\n[ -f \"$file\" ] && grep -v \"^${key}=\" \"$file\" > \"$tmp\"\necho \"${key}=${val}\" >> \"$tmp\"\nmv \"$tmp\" \"$file\"\n' > "$WORK/bin/kwriteconfig6"
chmod +x "$WORK/bin/kwriteconfig6"

run_konsole(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" bash "$ROOT/scripts/manage-konsole.sh" "$@"
}

echo "=== test-manage-konsole: status ==="
OUT="$(run_konsole status)"
case "$OUT" in
  *"Konsole Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-konsole: apply ==="
OUT="$(run_konsole apply)"
case "$OUT" in
  *"Konsole applied"* ) ok "apply reports success" ;;
  *) no "apply missing success: $OUT" ;;
esac
DP="$(grep '^DefaultProfile=' "$KONSOLERC" || true)"
[ "$DP" = "DefaultProfile=Shell.profile" ] && ok "apply writes DefaultProfile=Shell.profile" || no "apply did not write DefaultProfile (got: $DP)"
TM="$(grep '^TabBarMode=' "$KONSOLERC" || true)"
[ "$TM" = "TabBarMode=1" ] && ok "apply writes TabBarMode=1" || no "apply did not write TabBarMode (got: $TM)"
SC="$(grep '^Scrollback=' "$KONSOLERC" || true)"
[ "$SC" = "Scrollback=10000" ] && ok "apply writes Scrollback=10000" || no "apply did not write Scrollback (got: $SC)"
CS="$(grep '^ColorScheme=' "$KONSOLERC" || true)"
[ "$CS" = "ColorScheme=Orchis" ] && ok "apply writes ColorScheme=Orchis" || no "apply did not write ColorScheme (got: $CS)"

echo "=== test-manage-konsole: check (matches) ==="
OUT="$(run_konsole check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-konsole: check (drift) ==="
echo "TabBarMode=0" >> "$KONSOLERC"
OUT="$(run_konsole check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac

echo "=== test-manage-konsole: missing konsolerc (not installed) ==="
rm -f "$KONSOLERC"
OUT="$(run_konsole apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when konsolerc absent" || no "apply exited $RC when konsolerc absent"
case "$OUT" in
  *"not installed"*|*"konsolerc absent"*|*"note"* ) ok "apply prints note when konsole absent" ;;
  *) no "apply missing note when konsole absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-konsole: ALL PASS"
  exit 0
fi
echo "test-manage-konsole: $fails FAILURE(S)"
exit 1
