#!/usr/bin/env bash
# spectre-desktop -- export-profile.sh
# Export current configuration as a profile

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROFILE_NAME="${1:-default}"
case "$PROFILE_NAME" in
    ''|*[!A-Za-z0-9._-]*)
        echo "Error: invalid profile name '$PROFILE_NAME' (allowed: letters, digits, dot, underscore, hyphen)" >&2
        exit 1
        ;;
esac
PROFILE_DIR="$ROOT/profiles/$PROFILE_NAME"

echo "Exporting profile: $PROFILE_NAME"

mkdir -p "$PROFILE_DIR"

# Export dock configuration
cp "$ROOT/scripts/dock-launchers.list" "$PROFILE_DIR/" 2>/dev/null || true
cp "$ROOT/scripts/dock-config" "$PROFILE_DIR/" 2>/dev/null || true

# Export top bar and tray configuration
cp "$ROOT/scripts/topbar-config" "$PROFILE_DIR/" 2>/dev/null || true
cp "$ROOT/scripts/tray-config.js" "$PROFILE_DIR/" 2>/dev/null || true

# Export autostart
cp "$ROOT/scripts/autostart.list" "$PROFILE_DIR/" 2>/dev/null || true

# Reverse-template: replace actual $HOME/$USER with placeholders for portability
for f in "$PROFILE_DIR/dock-launchers.list" "$PROFILE_DIR/dock-config" \
         "$PROFILE_DIR/topbar-config" "$PROFILE_DIR/tray-config.js" \
         "$PROFILE_DIR/autostart.list"; do
  [ -f "$f" ] || continue
  sed -i "s|$(printf '%s' "$HOME" | sed 's/[&/\]/\\&/g')|${HOME}|g" "$f"
  sed -i "s|$(printf '%s' "$USER" | sed 's/[&/\]/\\&/g')|${USER}|g" "$f"
done

# Export theme markers
[ -f "$ROOT/.applied-light" ] && cp "$ROOT/.applied-light" "$PROFILE_DIR/"
[ -f "$ROOT/.applied-dark" ] && cp "$ROOT/.applied-dark" "$PROFILE_DIR/"

# Export metadata
cat > "$PROFILE_DIR/profile-info.txt" << EOF
Profile: $PROFILE_NAME
Exported: $(date)
Hostname: $(hostname)
User: $USER
EOF

echo "Profile exported to: $PROFILE_DIR"
echo ""
echo "To import: ./scripts/import-profile.sh $PROFILE_NAME"
