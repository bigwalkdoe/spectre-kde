#!/usr/bin/env bash
# spectre-desktop -- import-profile.sh
# Import configuration from a profile

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROFILE_NAME="${1:-}"

if [ -z "$PROFILE_NAME" ]; then
    echo "Usage: $0 <profile-name>"
    echo ""
    echo "Available profiles:"
    ls -1 "$ROOT/profiles/" 2>/dev/null || echo "  (none)"
    exit 1
fi

case "$PROFILE_NAME" in
    ''|*[!A-Za-z0-9._-]*)
        echo "Error: invalid profile name '$PROFILE_NAME' (allowed: letters, digits, dot, underscore, hyphen)" >&2
        exit 1
        ;;
esac

PROFILE_DIR="$ROOT/profiles/$PROFILE_NAME"

if [ ! -d "$PROFILE_DIR" ]; then
    echo "Error: Profile not found: $PROFILE_DIR"
    echo ""
    echo "Available profiles:"
    ls -1 "$ROOT/profiles/" 2>/dev/null || echo "  (none)"
    exit 1
fi

echo "Importing profile: $PROFILE_NAME"
echo ""

# Import dock configuration
[ -f "$PROFILE_DIR/dock-launchers.list" ] && cp "$PROFILE_DIR/dock-launchers.list" "$ROOT/scripts/" && echo "✓ Imported dock launchers"
[ -f "$PROFILE_DIR/dock-config" ] && cp "$PROFILE_DIR/dock-config" "$ROOT/scripts/" && echo "✓ Imported dock config"

# Import top bar and tray configuration
[ -f "$PROFILE_DIR/topbar-config" ] && cp "$PROFILE_DIR/topbar-config" "$ROOT/scripts/" && echo "✓ Imported top bar config"
[ -f "$PROFILE_DIR/tray-config.js" ] && cp "$PROFILE_DIR/tray-config.js" "$ROOT/scripts/" && echo "✓ Imported tray config"

# Import autostart
[ -f "$PROFILE_DIR/autostart.list" ] && cp "$PROFILE_DIR/autostart.list" "$ROOT/scripts/" && echo "✓ Imported autostart list"

# Resolve ${HOME}/${USER} templates in imported files
for f in "$ROOT/scripts/dock-launchers.list" "$ROOT/scripts/dock-config" "$ROOT/scripts/topbar-config" "$ROOT/scripts/tray-config.js" "$ROOT/scripts/autostart.list"; do
  [ -f "$f" ] || continue
  sed -i 's|${HOME}|'"$HOME"'|g; s|${USER}|'"$USER"'|g' "$f"
done

# Show profile info
[ -f "$PROFILE_DIR/profile-info.txt" ] && cat "$PROFILE_DIR/profile-info.txt"

echo ""
echo "Profile imported. Run './apply.sh --light' or './apply.sh --dark' to apply."
