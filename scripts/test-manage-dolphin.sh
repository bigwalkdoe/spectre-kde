#!/usr/bin/env bash
# Tests for scripts/manage-dolphin.sh.
#
# Stubs kreadconfig6/kwriteconfig6 so dolphinrc is never mutated.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# --- stub config tools ---
mkdir -p "$WORK/bin"
DOLPHINRC="$WORK/.config/dolphinrc"
mkdir -p "$(dirname "$DOLPHINRC")"
touch "$DOLPHINRC"

cat > "$WORK/bin/kreadconfig6" <<'STUB'
#!/bin/sh
# stub kreadconfig6: --file <file> --group <group> --key <key>
file=""; key=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) shift; [ "$1" = "dolphinrc" ] && file="$HOME/.config/dolphinrc" || file="$1" ;;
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

printf '#!/bin/sh\n# stub kwriteconfig6: --file <file> --group <group> --key <key> <value>\nfile=""; key=""; val=""; group=""\nwhile [ $# -gt 0 ]; do\n  case "$1" in\n    --file) shift; [ "$1" = "dolphinrc" ] && file=\"$HOME/.config/dolphinrc\" || file=\"$1\" ;;\n    --group) shift; group="$1" ;;\n    --key) shift; key="$1" ;;\n    *) val="$1" ;;\n  esac; shift\ndone\ntmp=\"$(mktemp)\"\n[ -f \"$file\" ] && grep -v \"^${key}=\" \"$file\" > \"$tmp\"\necho \"${key}=${val}\" >> \"$tmp\"\nmv \"$tmp\" \"$file\"\n' > "$WORK/bin/kwriteconfig6"
chmod +x "$WORK/bin/kwriteconfig6"

run_dolphin(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" bash "$ROOT/scripts/manage-dolphin.sh" "$@"
}

echo "=== test-manage-dolphin: status ==="
OUT="$(run_dolphin status)"
case "$OUT" in
  *"Dolphin Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-dolphin: apply ==="
OUT="$(run_dolphin apply)"
case "$OUT" in
  *"Dolphin applied"* ) ok "apply reports success" ;;
  *) no "apply missing success: $OUT" ;;
esac
VM="$(grep '^ViewMode=' "$DOLPHINRC" || true)"
[ "$VM" = "ViewMode=DetailsView" ] && ok "apply writes ViewMode=DetailsView" || no "apply did not write ViewMode=DetailsView (got: $VM)"
SHF="$(grep '^ShowHiddenFiles=' "$DOLPHINRC" || true)"
[ "$SHF" = "ShowHiddenFiles=false" ] && ok "apply writes ShowHiddenFiles=false" || no "apply did not write ShowHiddenFiles=false (got: $SHF)"
SB="$(grep '^SortBy=' "$DOLPHINRC" || true)"
[ "$SB" = "SortBy=name" ] && ok "apply writes SortBy=name" || no "apply did not write SortBy=name (got: $SB)"
LB="$(grep '^LocationBar=' "$DOLPHINRC" || true)"
[ "$LB" = "LocationBar=true" ] && ok "apply writes LocationBar=true" || no "apply did not write LocationBar=true (got: $LB)"

echo "=== test-manage-dolphin: check (matches) ==="
OUT="$(run_dolphin check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-dolphin: check (drift) ==="
echo "ViewMode=IconsView" >> "$DOLPHINRC"
OUT="$(run_dolphin check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac

echo "=== test-manage-dolphin: missing dolphinrc (not installed) ==="
rm -f "$DOLPHINRC"
OUT="$(run_dolphin apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when dolphinrc absent" || no "apply exited $RC when dolphinrc absent"
case "$OUT" in
  *"not installed"*|*"dolphinrc absent"*|*"note"* ) ok "apply prints note when dolphin absent" ;;
  *) no "apply missing note when dolphin absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-dolphin: ALL PASS"
  exit 0
fi
echo "test-manage-dolphin: $fails FAILURE(S)"
exit 1
