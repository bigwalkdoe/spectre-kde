#!/usr/bin/env bash
# Tests for scripts/manage-notification-sounds.sh.
#
# Stubs kreadconfig6/kwriteconfig6 so eventscansrc is never mutated.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# --- stub config tools ---
mkdir -p "$WORK/bin"
EVENTSRC="$WORK/.config/eventscansrc"
mkdir -p "$(dirname "$EVENTSRC")"
touch "$EVENTSRC"

cat > "$WORK/bin/kreadconfig6" <<'STUB'
#!/bin/sh
file=""; key=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) shift; [ "$1" = "eventscansrc" ] && file="$HOME/.config/eventscansrc" || file="$1" ;;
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

printf '#!/bin/sh\n# stub kwriteconfig6: --file <file> --group <group> --key <key> <value>\nfile=""; key=""; val=""; group=""\nwhile [ $# -gt 0 ]; do\n  case "$1" in\n    --file) shift; [ "$1" = "eventscansrc" ] && file=\"$HOME/.config/eventscansrc\" || file=\"$1\" ;;\n    --group) shift; group="$1" ;;\n    --key) shift; key="$1" ;;\n    *) val="$1" ;;\n  esac; shift\ndone\ntmp=\"$(mktemp)\"\n[ -f \"$file\" ] && grep -v \"^${key}=\" \"$file\" > \"$tmp\"\necho \"${key}=${val}\" >> \"$tmp\"\nmv \"$tmp\" \"$file\"\n' > "$WORK/bin/kwriteconfig6"
chmod +x "$WORK/bin/kwriteconfig6"

run_sounds(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" bash "$ROOT/scripts/manage-notification-sounds.sh" "$@"
}

echo "=== test-manage-notification-sounds: status ==="
OUT="$(run_sounds status)"
case "$OUT" in
  *"Notification Sounds Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-notification-sounds: apply ==="
OUT="$(run_sounds apply)"
case "$OUT" in
  *"Notification sounds applied"* ) ok "apply reports success" ;;
  *) no "apply missing success: $OUT" ;;
esac
A="$(grep '^EnableSounds=' "$EVENTSRC" || true)"
[ "$A" = "EnableSounds=true" ] && ok "apply writes EnableSounds=true" || no "apply did not write EnableSounds (got: $A)"
B="$(grep '^Theme=' "$EVENTSRC" || true)"
[ "$B" = "Theme=Breeze" ] && ok "apply writes Theme=Breeze" || no "apply did not write Theme (got: $B)"

echo "=== test-manage-notification-sounds: check (matches) ==="
OUT="$(run_sounds check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-notification-sounds: check (drift) ==="
echo "EnableSounds=false" >> "$EVENTSRC"
OUT="$(run_sounds check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac

echo "=== test-manage-notification-sounds: missing config (not installed) ==="
rm -f "$EVENTSRC"
OUT="$(run_sounds apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when config absent" || no "apply exited $RC when config absent"
case "$OUT" in
  *"not installed"*|*"absent"*|*"note"* ) ok "apply prints note when config absent" ;;
  *) no "apply missing note when config absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-notification-sounds: ALL PASS"
  exit 0
fi
echo "test-manage-notification-sounds: $fails FAILURE(S)"
exit 1
