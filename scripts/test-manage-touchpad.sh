#!/usr/bin/env bash
# Tests for scripts/manage-touchpad.sh.
#
# Stubs kreadconfig6/kwriteconfig6 so touchpad config is never mutated.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# --- stub config tools ---
mkdir -p "$WORK/bin"
TOUCHPADRC="$WORK/.config/kcm_touchpadrc"
mkdir -p "$(dirname "$TOUCHPADRC")"
touch "$TOUCHPADRC"

cat > "$WORK/bin/kreadconfig6" <<'STUB'
#!/bin/sh
file=""; key=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) shift; [ "$1" = "kcm_touchpadrc" ] && file="$HOME/.config/kcm_touchpadrc" || file="$1" ;;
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

printf '#!/bin/sh\n# stub kwriteconfig6: --file <file> --group <group> --key <key> <value>\nfile=""; key=""; val=""; group=""\nwhile [ $# -gt 0 ]; do\n  case "$1" in\n    --file) shift; [ "$1" = "kcm_touchpadrc" ] && file=\"$HOME/.config/kcm_touchpadrc\" || file=\"$1\" ;;\n    --group) shift; group="$1" ;;\n    --key) shift; key="$1" ;;\n    *) val="$1" ;;\n  esac; shift\ndone\ntmp=\"$(mktemp)\"\n[ -f \"$file\" ] && grep -v \"^${key}=\" \"$file\" > \"$tmp\"\necho \"${key}=${val}\" >> \"$tmp\"\nmv \"$tmp\" \"$file\"\n' > "$WORK/bin/kwriteconfig6"
chmod +x "$WORK/bin/kwriteconfig6"

run_touchpad(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" bash "$ROOT/scripts/manage-touchpad.sh" "$@"
}

echo "=== test-manage-touchpad: status ==="
OUT="$(run_touchpad status)"
case "$OUT" in
  *"Touchpad Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-touchpad: apply ==="
OUT="$(run_touchpad apply)"
case "$OUT" in
  *"Touchpad applied"* ) ok "apply reports success" ;;
  *) no "apply missing success: $OUT" ;;
esac
A="$(grep '^TapToClick=' "$TOUCHPADRC" || true)"
[ "$A" = "TapToClick=true" ] && ok "apply writes TapToClick=true" || no "apply did not write TapToClick (got: $A)"
B="$(grep '^NaturalScroll=' "$TOUCHPADRC" || true)"
[ "$B" = "NaturalScroll=true" ] && ok "apply writes NaturalScroll=true" || no "apply did not write NaturalScroll (got: $B)"
C="$(grep '^MiddleClickPaste=' "$TOUCHPADRC" || true)"
[ "$C" = "MiddleClickPaste=false" ] && ok "apply writes MiddleClickPaste=false" || no "apply did not write MiddleClickPaste (got: $C)"
D="$(grep '^DisableWhileTyping=' "$TOUCHPADRC" || true)"
[ "$D" = "DisableWhileTyping=true" ] && ok "apply writes DisableWhileTyping=true" || no "apply did not write DisableWhileTyping (got: $D)"

echo "=== test-manage-touchpad: check (matches) ==="
OUT="$(run_touchpad check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-touchpad: check (drift) ==="
echo "TapToClick=false" >> "$TOUCHPADRC"
OUT="$(run_touchpad check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac

echo "=== test-manage-touchpad: missing config (not installed) ==="
rm -f "$TOUCHPADRC"
OUT="$(run_touchpad apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when config absent" || no "apply exited $RC when config absent"
case "$OUT" in
  *"not installed"*|*"absent"*|*"note"* ) ok "apply prints note when touchpad config absent" ;;
  *) no "apply missing note when config absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-touchpad: ALL PASS"
  exit 0
fi
echo "test-manage-touchpad: $fails FAILURE(S)"
exit 1
