#!/usr/bin/env bash
# Tests for scripts/manage-cross-desktop.sh.
#
# Stubs gsettings/kwriteconfig6/kreadconfig6 so live config is never mutated.
# Everything runs under a temp $HOME and a temp repo root.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# --- temp repo root with script + config + vendored wallpaper ----------------
TESTROOT="$WORK/root"
mkdir -p "$TESTROOT/scripts" "$TESTROOT/config" "$TESTROOT/assets/wallpapers"
cp "$ROOT/scripts/manage-cross-desktop.sh" "$TESTROOT/scripts/"
cp "$ROOT/config/applied-cross-desktop.conf" "$TESTROOT/config/"
# Create a fake vendored wallpaper (just needs to exist, content doesn't matter)
printf 'fake-wallpaper' > "$TESTROOT/assets/wallpapers/wavy_lines_v02_5120x2880.png"

# --- temp home dirs ---
GN_BG="$WORK/.local/share/backgrounds/spectre-desktop"
PLASMA_WP="$WORK/.local/share/wallpapers/kde-setup-02"
mkdir -p "$GN_BG" "$PLASMA_WP"

# --- stub config tools ---
mkdir -p "$WORK/bin"

cat > "$WORK/bin/gsettings" <<'STUB'
#!/bin/sh
cmd="$1"; shift
schema="$1"; shift
key="$1"; shift
if [ "$cmd" = "get" ]; then
  case "$schema|$key" in
    "org.gnome.desktop.interface|color-scheme") echo "'prefer-dark'" ;;
    "org.gnome.desktop.interface|gtk-theme")    echo "'Orchis-Dark'" ;;
    "org.gnome.desktop.background|picture-uri") echo "'file://$WORK/.local/share/backgrounds/spectre-desktop/wavy_lines_v02_5120x2880.png'" ;;
    *) exit 1 ;;
  esac
elif [ "$cmd" = "set" ]; then
  exit 0
fi
STUB
chmod +x "$WORK/bin/gsettings"

cat > "$WORK/bin/kwriteconfig6" <<'STUB'
#!/bin/sh
exit 0
STUB
chmod +x "$WORK/bin/kwriteconfig6"

cat > "$WORK/bin/kreadconfig6" <<'STUB'
#!/bin/sh
file=""; key=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) shift; file="$1" ;;
    --group) shift ;;
    --key) shift; key="$1" ;;
    *) ;;
  esac
  shift
done
case "$file|$key" in
  "kdeglobals|DefaultDarkLookAndFeel") echo "com.github.vinceliuice.Orchis-dark" ;;
  *) echo "(unset)" ;;
esac
STUB
chmod +x "$WORK/bin/kreadconfig6"

cat > "$WORK/bin/plasma-apply-wallpaperimage" <<'STUB'
#!/bin/sh
exit 0
STUB
chmod +x "$WORK/bin/plasma-apply-wallpaperimage"

run_cd(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" ROOT="$TESTROOT" bash "$TESTROOT/scripts/manage-cross-desktop.sh" "$@"
}

echo "=== test-manage-cross-desktop: status ==="
OUT="$(run_cd status)"
case "$OUT" in
  *"Cross-Desktop Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-cross-desktop: apply (dry-run) ==="
OUT="$(DRY_RUN=1 run_cd apply)"
case "$OUT" in
  *"would install"* ) ok "dry-run apply reports actions" ;;
  *) no "dry-run apply missing expected output: $OUT" ;;
esac

echo "=== test-manage-cross-desktop: apply (live) ==="
OUT="$(run_cd apply)"
case "$OUT" in
  *"Cross-desktop applied"* ) ok "live apply reports success" ;;
  *) no "live apply missing success: $OUT" ;;
esac

echo "=== test-manage-cross-desktop: canonical wallpaper exists ==="
CANON="$WORK/.local/share/backgrounds/spectre-desktop/wavy_lines_v02_5120x2880.png"
[ -f "$CANON" ] && ok "canonical wallpaper installed at GNOME location" || no "canonical wallpaper missing: $CANON"

echo "=== test-manage-cross-desktop: plasma wallpaper synced ==="
PLASMA_CANON="$PLASMA_WP/wavy_lines_v02_5120x2880.png"
[ -f "$PLASMA_CANON" ] && ok "Plasma wallpaper synced from canonical" || no "Plasma wallpaper missing: $PLASMA_CANON"

echo "=== test-manage-cross-desktop: plasma symlink points to canonical ==="
LINKTARGET="$(readlink "$PLASMA_CANON" 2>/dev/null || echo "")"
[ "$LINKTARGET" = "$CANON" ] && ok "Plasma wallpaper is symlink to canonical" || no "Plasma wallpaper symlink target: $LINKTARGET (want $CANON)"

echo "=== test-manage-cross-desktop: check (matches) ==="
OUT="$(run_cd check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-cross-desktop: missing vendored wallpaper ==="
# Remove vendored wallpaper from temp root only (not the real repo)
rm -f "$TESTROOT/assets/wallpapers/wavy_lines_v02_5120x2880.png"
OUT="$(DRY_RUN=1 HOME="$WORK" ROOT="$TESTROOT" bash "$TESTROOT/scripts/manage-cross-desktop.sh" apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when vendored wallpaper missing" || no "apply exited $RC when vendored wallpaper missing"
case "$OUT" in
  *"missing"*|*"skip"*|*"warn"* ) ok "apply warns when vendored wallpaper missing" ;;
  *) no "apply missing warning when vendored wallpaper missing: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-cross-desktop: ALL PASS"
  exit 0
fi
echo "test-manage-cross-desktop: $fails FAILURE(S)"
exit 1
