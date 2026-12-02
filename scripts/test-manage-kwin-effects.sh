#!/usr/bin/env bash
# Tests for scripts/manage-kwin-effects.sh.
#
# Stubs kreadconfig6/kwriteconfig6/qdbus6 so kwinrc is never mutated.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# --- stub config tools ---
mkdir -p "$WORK/bin"
KWINRC="$WORK/.config/kwinrc"
mkdir -p "$(dirname "$KWINRC")"
touch "$KWINRC"

cat > "$WORK/bin/kreadconfig6" <<'STUB'
#!/bin/sh
file=""; key=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) shift; [ "$1" = "kwinrc" ] && file="$HOME/.config/kwinrc" || file="$1" ;;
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

printf '#!/bin/sh\n# stub kwriteconfig6: --file <file> --group <group> --key <key> <value>\nfile=""; key=""; val=""; group=""\nwhile [ $# -gt 0 ]; do\n  case "$1" in\n    --file) shift; [ "$1" = "kwinrc" ] && file=\"$HOME/.config/kwinrc\" || file=\"$1\" ;;\n    --group) shift; group="$1" ;;\n    --key) shift; key="$1" ;;\n    *) val="$1" ;;\n  esac; shift\ndone\ntmp=\"$(mktemp)\"\n[ -f \"$file\" ] && grep -v \"^${key}=\" \"$file\" > \"$tmp\"\necho \"${key}=${val}\" >> \"$tmp\"\nmv \"$tmp\" \"$file\"\n' > "$WORK/bin/kwriteconfig6"
chmod +x "$WORK/bin/kwriteconfig6"

printf '#!/bin/sh\n# stub qdbus6 - no-op success\nexit 0\n' > "$WORK/bin/qdbus6"
chmod +x "$WORK/bin/qdbus6"

run_effects(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" bash "$ROOT/scripts/manage-kwin-effects.sh" "$@"
}

echo "=== test-manage-kwin-effects: status ==="
OUT="$(run_effects status)"
case "$OUT" in
  *"KWin Effects Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-kwin-effects: apply ==="
OUT="$(run_effects apply)"
case "$OUT" in
  *"Effects applied"* ) ok "apply reports success" ;;
  *) no "apply missing success: $OUT" ;;
esac
A="$(grep '^blurEnabled=' "$KWINRC" || true)"
[ "$A" = "blurEnabled=true" ] && ok "apply writes blurEnabled=true" || no "apply did not write blurEnabled (got: $A)"
B="$(grep '^fadeEnabled=' "$KWINRC" || true)"
[ "$B" = "fadeEnabled=true" ] && ok "apply writes fadeEnabled=true" || no "apply did not write fadeEnabled (got: $B)"
C="$(grep '^dimEnabled=' "$KWINRC" || true)"
[ "$C" = "dimEnabled=false" ] && ok "apply writes dimEnabled=false" || no "apply did not write dimEnabled (got: $C)"
D="$(grep '^zoomEnabled=' "$KWINRC" || true)"
[ "$D" = "zoomEnabled=false" ] && ok "apply writes zoomEnabled=false" || no "apply did not write zoomEnabled (got: $D)"

echo "=== test-manage-kwin-effects: check (matches) ==="
OUT="$(run_effects check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-kwin-effects: check (drift) ==="
echo "blurEnabled=false" >> "$KWINRC"
OUT="$(run_effects check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac

echo "=== test-manage-kwin-effects: missing kwinrc (not installed) ==="
rm -f "$KWINRC"
OUT="$(run_effects apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when kwinrc absent" || no "apply exited $RC when kwinrc absent"
case "$OUT" in
  *"not installed"*|*"kwinrc absent"*|*"note"* ) ok "apply prints note when kwinrc absent" ;;
  *) no "apply missing note when kwinrc absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-kwin-effects: ALL PASS"
  exit 0
fi
echo "test-manage-kwin-effects: $fails FAILURE(S)"
exit 1
