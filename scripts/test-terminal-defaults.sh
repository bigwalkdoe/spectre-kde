#!/usr/bin/env bash
# Tests that Konsole stays the KDE default terminal, that apply.sh enforces it,
# and that the managed dock/autostart lists do not reintroduce Terminator.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

GLOB="$ROOT/config/applied-kdeglobals.conf"
APPLY="$ROOT/apply.sh"
AUTOSTART="$ROOT/scripts/autostart.list"
DOCK="$ROOT/scripts/dock-launchers.list"

# Read a key from a KConfig snapshot without needing kreadconfig6 in CI.
kcfg(){
    awk -v g="$2" -v k="$3" '
        /^\[/ { in_group = ($0 == "[" g "]"); next }
        in_group && index($0, k "=") == 1 { sub(/^[^=]*=/, ""); print; exit }
    ' "$1"
}

# Print the desktop ids from a managed list, ignoring comments and blanks.
list_ids(){
    grep -vE '^[[:space:]]*(#|$)' "$1" | awk '{print $1}'
}

echo "=== test-terminal-defaults: kdeglobals snapshot ==="
[ "$(kcfg "$GLOB" General TerminalApplication)" = "konsole" ] \
    && ok "TerminalApplication=konsole" \
    || no "TerminalApplication is not konsole" "got '$(kcfg "$GLOB" General TerminalApplication)'"
[ "$(kcfg "$GLOB" General TerminalService)" = "org.kde.konsole.desktop" ] \
    && ok "TerminalService=org.kde.konsole.desktop" \
    || no "TerminalService is not the Konsole desktop file" "got '$(kcfg "$GLOB" General TerminalService)'"

echo "=== test-terminal-defaults: apply.sh enforces the default ==="
grep -q 'key TerminalApplication konsole' "$APPLY" \
    && ok "apply.sh writes TerminalApplication" \
    || no "apply.sh does not write TerminalApplication"
grep -q 'key TerminalService org.kde.konsole.desktop' "$APPLY" \
    && ok "apply.sh writes TerminalService" \
    || no "apply.sh does not write TerminalService"

echo "=== test-terminal-defaults: managed lists ==="
list_ids "$AUTOSTART" | grep -qx 'org.kde.konsole.desktop' \
    && ok "konsole is in the autostart list" \
    || no "konsole missing from scripts/autostart.list"
list_ids "$DOCK" | grep -qx 'org.kde.konsole.desktop' \
    && ok "konsole is in the dock launchers list" \
    || no "konsole missing from scripts/dock-launchers.list"

for f in "$AUTOSTART" "$DOCK"; do
    if list_ids "$f" | grep -q 'terminator'; then
        no "terminator still listed in $(basename "$f")"
    else
        ok "terminator absent from $(basename "$f")"
    fi
done

echo "--- result ---"
if [ "$fails" -eq 0 ]; then echo "test-terminal-defaults: ALL PASS"; exit 0; fi
echo "test-terminal-defaults: $fails FAILURE(S)"
exit 1
