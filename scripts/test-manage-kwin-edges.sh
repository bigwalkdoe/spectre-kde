#!/usr/bin/env bash
# Tests for scripts/manage-kwin-edges.sh.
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

run_edges(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" bash "$ROOT/scripts/manage-kwin-edges.sh" "$@"
}

echo "=== test-manage-kwin-edges: status ==="
OUT="$(run_edges status)"
case "$OUT" in
  *"KWin Screen Edges Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-kwin-edges: apply ==="
OUT="$(run_edges apply)"
case "$OUT" in
  *"Screen edges applied"* ) ok "apply reports success" ;;
  *) no "apply missing success: $OUT" ;;
esac
A="$(grep '^TopLeft=' "$KWINRC" || true)"
[ "$A" = "TopLeft=Overview" ] && ok "apply writes TopLeft=Overview" || no "apply did not write TopLeft (got: $A)"
B="$(grep '^TopRight=' "$KWINRC" || true)"
[ "$B" = "TopRight=ShowDesktop" ] && ok "apply writes TopRight=ShowDesktop" || no "apply did not write TopRight (got: $B)"
C="$(grep '^BottomLeft=' "$KWINRC" || true)"
[ "$C" = "BottomLeft=None" ] && ok "apply writes BottomLeft=None" || no "apply did not write BottomLeft (got: $C)"
D="$(grep '^BottomRight=' "$KWINRC" || true)"
[ "$D" = "BottomRight=None" ] && ok "apply writes BottomRight=None" || no "apply did not write BottomRight (got: $D)"

echo "=== test-manage-kwin-edges: check (matches) ==="
OUT="$(run_edges check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-kwin-edges: check (drift) ==="
echo "TopLeft=None" >> "$KWINRC"
OUT="$(run_edges check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac

echo "=== test-manage-kwin-edges: missing kwinrc (not installed) ==="
rm -f "$KWINRC"
OUT="$(run_edges apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when kwinrc absent" || no "apply exited $RC when kwinrc absent"
case "$OUT" in
  *"not installed"*|*"kwinrc absent"*|*"note"* ) ok "apply prints note when kwinrc absent" ;;
  *) no "apply missing note when kwinrc absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-kwin-edges: ALL PASS"
  exit 0
fi
echo "test-manage-kwin-edges: $fails FAILURE(S)"
exit 1
