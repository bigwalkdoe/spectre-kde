#!/usr/bin/env bash
# Tests for scripts/manage-gnome.sh.
#
# Stubs gsettings (file-backed) and flatpak so no live GNOME session or
# dconf database is touched. Everything runs under a temp $HOME.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

DB="$WORK/gsettings.db"
: > "$DB"
FP_LOG="$WORK/flatpak.log"
: > "$FP_LOG"
SYS_AUTOSTART="$WORK/system-autostart"
mkdir -p "$SYS_AUTOSTART" "$WORK/bin"

# --- stub gsettings: schema|key=value store ---
cat > "$WORK/bin/gsettings" <<'STUB'
#!/bin/sh
db="${GSETTINGS_STUB_DB:?}"
cmd="$1"; shift
case "$cmd" in
  get)
    schema="$1"; key="$2"
    val="$(awk -v p="$schema|$key=" 'index($0,p)==1 {print substr($0, length(p)+1); exit}' "$db")"
    [ -n "$val" ] || exit 1
    printf '%s\n' "$val"
    ;;
  set)
    schema="$1"; key="$2"; val="$3"
    tmp="$(mktemp)"
    awk -v p="$schema|$key=" 'index($0,p)==1 {next} {print}' "$db" > "$tmp"
    printf '%s|%s=%s\n' "$schema" "$key" "$val" >> "$tmp"
    mv "$tmp" "$db"
    ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$WORK/bin/gsettings"

# --- stub flatpak: record invocations ---
cat > "$WORK/bin/flatpak" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "${FLATPAK_STUB_LOG:?}"
exit 0
STUB
chmod +x "$WORK/bin/flatpak"

# --- fake theme + cursor sources outside $HOME/.local/share (to exercise mirroring) ---
mkdir -p "$WORK/.themes/Orchis-Dark/gtk-3.0"
: > "$WORK/.themes/Orchis-Dark/gtk-3.0/gtk.css"
mkdir -p "$WORK/.icons/Bibata-Modern-Ice/cursors"
: > "$WORK/.icons/Bibata-Modern-Ice/cursors/left_ptr"
# --- fake Just Perfection API.js so patch_panel_corners actually runs in tests ---
mkdir -p "$WORK/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib"
cat > "$WORK/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib/API.js" <<'API'
    panelBox.set_position(topX, topY);
API

# --- fake dash-to-dock schema dir so apply_dock actually runs in tests ---
mkdir -p "$WORK/.local/share/gnome-shell/extensions/dash-to-dock@micxgx.gmail.com/schemas"

# --- fake .desktop files so resolve-launchers.sh can resolve dock pins ---
# Without these, resolve-launchers.sh skips every entry (no .desktop files
# exist in the temp $HOME), apply_dock_pins never writes GNOME favorites, and
# the dock-pin assertions below fail. VS Code alternatives are deliberately
# excluded so VS Code is NOT pinned (matches dock-launchers.list comment).
mkdir -p "$WORK/.local/share/applications"
for id in org.kde.dolphin.desktop org.kde.konsole.desktop cursor.desktop nvim.desktop virt-manager.desktop md.obsidian.Obsidian.desktop com.google.Chrome.desktop org.mozilla.firefox.desktop org.torproject.torbrowser-launcher.desktop org.telegram.desktop.desktop com.spotify.Client.desktop vlc.desktop com.obsproject.Studio.desktop slack.desktop org.gnome.TextEditor.desktop org.gnome.Nautilus.desktop org.gnome.Calculator.desktop org.gnome.Connections.desktop org.gnome.clocks.desktop; do
  : > "$WORK/.local/share/applications/$id"
done

# --- fake system autostart entries ---
for n in org.kde.kalendarac org.kde.kunifiedpush-distributor org.kde.xwaylandvideobridge; do
  cat > "$SYS_AUTOSTART/$n.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$n
Exec=/usr/bin/$n
X-GNOME-Autostart-enabled=true
EOF
done

run(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" \
  GSETTINGS_STUB_DB="$DB" FLATPAK_STUB_LOG="$FP_LOG" \
  AUTOSTART_DIR="$SYS_AUTOSTART" \
  bash "$ROOT/scripts/manage-gnome.sh" "$@"
}

echo "=== test-manage-gnome: default is status ==="
OUT="$(run 2>&1)"
case "$OUT" in *"GNOME baseline:"*) ok "no-args runs status" ;; *) no "no-args should run status: $OUT" ;; esac

echo "=== test-manage-gnome: check before apply ==="
if run check >/dev/null 2>&1; then no "check passed on an empty baseline"; else ok "check fails before apply"; fi

echo "=== test-manage-gnome: apply ==="
OUT="$(run apply 2>&1)"
case "$OUT" in *"enabled 15 extensions"*) ok "apply enables extension set" ;; *) no "apply missing extension report: $OUT" ;; esac
grep -qx 'org.gnome.desktop.interface|gtk-theme=Orchis-Dark' "$DB" && ok "gtk-theme written" || no "gtk-theme not written"
grep -qx 'org.gnome.desktop.interface|cursor-size=24' "$DB" && ok "cursor-size written" || no "cursor-size not written"
grep -qx 'org.gnome.desktop.interface|font-name=Noto Sans 10' "$DB" && ok "spaced font value written" || no "font value not written"
grep -qx 'org.gnome.shell.extensions.user-theme|name=Orchis-Dark' "$DB" && ok "user-theme written" || no "user-theme not written"

echo "=== test-manage-gnome: security hardening ==="
for spec in 'org.gnome.desktop.screensaver|lock-enabled=true' \
            'org.gnome.desktop.screensaver|lock-delay=0' \
            'org.gnome.desktop.screensaver|idle-activation-enabled=true' \
            'org.gnome.desktop.lockdown|disable-lock-screen=false' \
            'org.gnome.desktop.lockdown|disable-user-switching=true' \
            'org.gnome.desktop.remote-desktop.rdp|enable=false' \
            'org.gnome.desktop.remote-desktop.vnc|enable=false' \
            'org.gnome.desktop.privacy|remember-recent-files=false' \
            'org.gnome.desktop.session|idle-delay=300' \
            'org.gnome.desktop.notifications|show-in-lock-screen=false' \
            'org.gnome.mutter|workspaces-only-on-primary=true' \
            'org.gnome.login-screen|disable-user-list=true' \
            'org.gnome.login-screen|banner-message-enable=true' \
            'org.gnome.login-screen|banner-message-text=Authorized users only. All activity is monitored and logged.' \
            'org.gnome.desktop.screensaver|show-full-name-in-top-bar=false' \
            'org.gnome.desktop.lockdown|mount-removable-storage-devices-as-read-only=true' \
            'org.gnome.desktop.lockdown|user-administration-disabled=true' \
            'org.gnome.desktop.lockdown|disable-log-out=false' \
            'org.gnome.desktop.lockdown|disable-printing=true' \
            'org.gnome.desktop.lockdown|disable-show-password=true'; do
  schema="${spec%%|*}"; rest="${spec#*|}"; key="${rest%%=*}"; val="${rest##*=}"
  grep -qx "${schema}|${key}=${val}" "$DB" && ok "hardening ${key} = ${val}" \
    || no "hardening ${key} = ${val} not written"
done

echo "=== test-manage-gnome: dock multimonitor ==="
grep -qx 'org.gnome.shell.extensions.dash-to-dock|multi-monitor=true' "$DB" && ok "dock multi-monitor = true" || no "dock multi-monitor not written"
grep -qx 'org.gnome.shell.extensions.dash-to-dock|dock-fixed=false' "$DB" && ok "dock dock-fixed = false" || no "dock dock-fixed not written"
grep -qx 'org.gnome.shell.extensions.dash-to-dock|autohide=true' "$DB" && ok "dock autohide = true" || no "dock autohide not written"
grep -qx 'org.gnome.shell.extensions.dash-to-dock|intellihide=false' "$DB" && ok "dock intellihide = false" || no "dock intellihide not written"
grep -qx 'org.gnome.shell.extensions.just-perfection|panel-corner-size=12' "$DB" 2>/dev/null && no "dead panel-corner-size should not be written" || ok "dead panel-corner-size not written"
grep -q 'spectre-desktop: top-gap' "$WORK/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib/API.js" 2>/dev/null && ok "panel top-gap patch applied" || no "panel top-gap patch not applied"

echo "=== test-manage-gnome: dock pins ==="
# Apply syncs dock-launchers.list to GNOME favorites.
run apply >/dev/null 2>&1
# All resolved entries should be written as favorite-apps.
if grep -q "org.gnome.shell|favorite-apps=.*org.kde.dolphin.desktop" "$DB"; then ok "dock pins: dolphin in favorites"; else no "dock pins: dolphin not in favorites"; fi
if grep -q "org.gnome.shell|favorite-apps=.*org.gnome.TextEditor.desktop" "$DB"; then ok "dock pins: gnome text editor in favorites"; else no "dock pins: gnome text editor not in favorites"; fi
if grep -q "org.gnome.shell|favorite-apps=.*com.obsproject.Studio.desktop" "$DB"; then ok "dock pins: OBS Studio in favorites"; else no "dock pins: OBS Studio not in favorites"; fi
# VS Code (not installed) must NOT be in favorites.
if grep -q "org.gnome.shell|favorite-apps=.*com.microsoft.VSCode.desktop" "$DB"; then no "dock pins: VS Code should not be in favorites"; else ok "dock pins: VS Code excluded (not installed)"; fi

echo "=== test-manage-gnome: check detects dock pins drift ==="
# Remove one favorite from the stub DB, then check should fail.
sed -i "/^org.gnome.shell|favorite-apps=/s/'org.kde.dolphin.desktop', //" "$DB"
if run check >/dev/null 2>&1; then no "check passed despite dock pins drift"; else ok "check catches dock pins drift"; fi
# Restore by re-applying.
run apply >/dev/null 2>&1
if run check >/dev/null 2>&1; then ok "check passes after dock pins restore"; else no "check failing after dock pins restore"; fi

echo "=== test-manage-gnome: autostart scoping ==="
for n in org.kde.kalendarac org.kde.kunifiedpush-distributor org.kde.xwaylandvideobridge; do
  f="$WORK/.config/autostart/$n.desktop"
  if [ -f "$f" ] && grep -qx 'NotShowIn=GNOME;' "$f"; then ok "$n scoped to Plasma"; else no "$n not scoped"; fi
  if [ -f "$f" ] && ! grep -q 'X-GNOME-Autostart-enabled=true' "$f"; then ok "$n GNOME autostart disabled"; else no "$n still enabled in GNOME"; fi
done

echo "=== test-manage-gnome: flatpak ==="
if [ -d "$WORK/.local/share/themes/Orchis-Dark" ]; then ok "theme mirrored into home"; else no "theme not mirrored"; fi
if [ -d "$WORK/.local/share/icons/Bibata-Modern-Ice" ]; then ok "cursor mirrored into home"; else no "cursor not mirrored"; fi
grep -q 'filesystem=.*Orchis-Dark:ro' "$FP_LOG" && ok "theme shared with flatpak" || no "theme not shared"
grep -q 'env=GTK_THEME=Orchis-Dark' "$FP_LOG" && ok "GTK_THEME override set" || no "GTK_THEME override missing"
grep -q 'env=XCURSOR_THEME=Bibata-Modern-Ice' "$FP_LOG" && ok "XCURSOR_THEME override set" || no "XCURSOR_THEME override missing"

echo "=== test-manage-gnome: wallpaper ==="
if [ -f "$WORK/.local/share/backgrounds/spectre-desktop/wavy_lines_v02_5120x2880.png" ]; then
  ok "wallpaper installed"
else
  no "wallpaper not installed"
fi
grep -q 'picture-uri=file://.*spectre-desktop' "$DB" && ok "picture-uri written" || no "picture-uri not written"

echo "=== test-manage-gnome: check after apply ==="
if run check >/dev/null 2>&1; then ok "check passes after apply"; else no "check still failing after apply"; fi

echo "=== test-manage-gnome: check detects hardening drift ==="
# Flip a hardening key away from baseline in the stub DB, then check should fail.
sed -i 's/^org.gnome.desktop.screensaver|lock-enabled=.*/org.gnome.desktop.screensaver|lock-enabled=false/' "$DB"
if run check >/dev/null 2>&1; then no "check passed despite hardening drift"; else ok "check catches hardening drift"; fi
# Restore so subsequent checks pass.
sed -i 's/^org.gnome.desktop.screensaver|lock-enabled=.*/org.gnome.desktop.screensaver|lock-enabled=true/' "$DB"

echo "=== test-manage-gnome: check detects multimonitor drift ==="
# Flip the multimonitor key away from baseline, then check should fail.
sed -i 's/^org.gnome.mutter|workspaces-only-on-primary=.*/org.gnome.mutter|workspaces-only-on-primary=false/' "$DB"
if run check >/dev/null 2>&1; then no "check passed despite multimonitor drift"; else ok "check catches multimonitor drift"; fi
# Restore so subsequent checks pass.
sed -i 's/^org.gnome.mutter|workspaces-only-on-primary=.*/org.gnome.mutter|workspaces-only-on-primary=true/' "$DB"
if run check >/dev/null 2>&1; then ok "check passes after multimonitor restore"; else no "check failing after multimonitor restore"; fi

echo "=== test-manage-gnome: check detects dock multimonitor drift ==="
sed -i 's/^org.gnome.shell.extensions.dash-to-dock|multi-monitor=.*/org.gnome.shell.extensions.dash-to-dock|multi-monitor=false/' "$DB"
if run check >/dev/null 2>&1; then no "check passed despite dock multimonitor drift"; else ok "check catches dock multimonitor drift"; fi
sed -i 's/^org.gnome.shell.extensions.dash-to-dock|multi-monitor=.*/org.gnome.shell.extensions.dash-to-dock|multi-monitor=true/' "$DB"
if run check >/dev/null 2>&1; then ok "check passes after dock multimonitor restore"; else no "check failing after dock multimonitor restore"; fi

echo "=== test-manage-gnome: check detects dock-fixed drift ==="
sed -i 's/^org.gnome.shell.extensions.dash-to-dock|dock-fixed=.*/org.gnome.shell.extensions.dash-to-dock|dock-fixed=true/' "$DB"
if run check >/dev/null 2>&1; then no "check passed despite dock-fixed drift"; else ok "check catches dock-fixed drift"; fi
sed -i 's/^org.gnome.shell.extensions.dash-to-dock|dock-fixed=.*/org.gnome.shell.extensions.dash-to-dock|dock-fixed=false/' "$DB"
if run check >/dev/null 2>&1; then ok "check passes after dock-fixed restore"; else no "check failing after dock-fixed restore"; fi

echo "=== test-manage-gnome: check detects dock autohide/intellihide drift ==="
sed -i 's/^org.gnome.shell.extensions.dash-to-dock|autohide=.*/org.gnome.shell.extensions.dash-to-dock|autohide=false/' "$DB"
if run check >/dev/null 2>&1; then no "check passed despite autohide drift"; else ok "check catches autohide drift"; fi
sed -i 's/^org.gnome.shell.extensions.dash-to-dock|autohide=.*/org.gnome.shell.extensions.dash-to-dock|autohide=true/' "$DB"
if run check >/dev/null 2>&1; then ok "check passes after autohide restore"; else no "check failing after autohide restore"; fi
# Revert the top-gap patch, then check should fail.
sed -i 's|panelBox.set_position(topX, topY + 3); // spectre-desktop: top-gap|panelBox.set_position(topX, topY);|' "$WORK/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib/API.js"
if run check >/dev/null 2>&1; then no "check passed despite corner drift"; else ok "check catches corner drift"; fi
# Restore by re-applying.
run apply >/dev/null 2>&1
if run check >/dev/null 2>&1; then ok "check passes after corner restore"; else no "check failing after corner restore"; fi

echo "=== test-manage-gnome: blur panel frosted + rounded ==="
grep -qx 'org.gnome.shell.extensions.blur-my-shell.panel|override-background=true' "$DB" && ok "blur panel override-background = true" || no "blur panel override-background not written"
grep -qx 'org.gnome.shell.extensions.blur-my-shell.panel|corner-radius=9999' "$DB" && ok "blur panel corner-radius = 9999" || no "blur panel corner-radius not written"
# Flip corner-radius to 0 (Blur's square-corner default), check should fail, then restore.
sed -i 's/^org.gnome.shell.extensions.blur-my-shell.panel|corner-radius=.*/org.gnome.shell.extensions.blur-my-shell.panel|corner-radius=0/' "$DB"
if run check >/dev/null 2>&1; then no "check passed despite blur corner-radius drift"; else ok "check catches blur corner-radius drift"; fi
run apply >/dev/null 2>&1
if run check >/dev/null 2>&1; then ok "check passes after blur restore"; else no "check failing after blur restore"; fi

echo "=== test-manage-gnome: dry run changes nothing ==="
BEFORE="$(cksum < "$DB")"
run apply --dry-run >/dev/null 2>&1
AFTER="$(cksum < "$DB")"
[ "$BEFORE" = "$AFTER" ] && ok "dry run left gsettings untouched" || no "dry run mutated gsettings"

echo "=== test-manage-gnome: status reports drift ==="
OUT="$(run status 2>&1)"
case "$OUT" in *"baseline matches"*) ok "status reports a matching baseline" ;; *) no "status should report match: $OUT" ;; esac

echo "=== test-manage-gnome: clipboard hygiene ==="
# seed a dock favorite containing a clipboard utility
printf 'org.gnome.shell|favorite-apps=[\"wl-clipboard.desktop\", \"firefox.desktop\"]\n' >> "$DB"
# seed an autostart entry
mkdir -p "$WORK/.config/autostart"
printf '[Desktop Entry]\nExec=wl-copy\n' > "$WORK/.config/autostart/wl-clipboard.desktop"
run apply >"$WORK/apply2.log" 2>&1; echo '=== favorite-apps in DB ==='; grep 'favorite-apps' "$DB" || echo 'NO favorite-apps'
if ! grep -q 'wl-clipboard' "$DB"; then ok "clipboard utility pruned from favorites"; else no "clipboard utility still in favorites"; fi
if [ ! -f "$WORK/.config/autostart/wl-clipboard.desktop" ]; then ok "clipboard autostart removed"; else no "clipboard autostart not removed"; fi

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-gnome: ALL PASS"
  exit 0
fi
echo "test-manage-gnome: $fails FAILURE(S)"
exit 1
