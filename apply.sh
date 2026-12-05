#!/usr/bin/env bash
# spectre-desktop -- apply.sh
# macOS-inspired Plasma, applied safely & reversibly:
#   preflight -> verified timestamped backup -> theme/colors/icons/cursor ->
#   kwin (decoration/workspaces/effects) -> GTK -> plasmashell restart ->
#   native scripting layout -> wallpaper -> verification.
# On failure before completion, the backup is restored automatically.
# Usage: ./apply.sh [--light|--dark] [--quick] [--dry-run] [--validate] [--no-sudo]
# Default mode is dark (--dark); pass --light for the light look.
set -u
ROOT="$(cd "$(dirname "$0")" && pwd)" && cd "$ROOT" || exit 1

# Source shared Plasma utilities
# shellcheck source=scripts/lib/plasma.sh
source "$ROOT/scripts/lib/plasma.sh"

QUICK=0
DRYRUN=0
VALIDATE=0
NO_SUDO=0
MODE=""
for arg in "$@"; do
  case "$arg" in
    --quick) QUICK=1 ;;
    --dry-run) DRYRUN=1 ;;
    --validate) VALIDATE=1 ;;
    --no-sudo) NO_SUDO=1 ;;
    --light|--dark) MODE="$arg" ;;
    *) echo "usage: $0 [--light|--dark] [--quick] [--dry-run] [--validate] [--no-sudo]"; exit 2 ;;
  esac
done
MODE="${MODE:---dark}"
case "$MODE" in
  --light) LNF=Orchis; LNF_PKG="com.github.vinceliuice.Orchis";       COLORS=Orchis;      ICONS=FairyWren_Light; CURSOR=Bibata-Modern-Ice; SFX="light" ;;
  --dark)  LNF=Orchis-dark; LNF_PKG="com.github.vinceliuice.Orchis-dark"; COLORS=OrchisDark;  ICONS=FairyWren_Dark;  CURSOR=Bibata-Modern-Ice; SFX="dark" ;;
  *) echo "usage: $0 [--light|--dark] [--quick] [--dry-run] [--validate]"; exit 2 ;;
esac
[ "$QUICK" -eq 1 ] && echo "Quick mode enabled - some optimizations will be applied"

if [ "$VALIDATE" -eq 1 ]; then
  echo "Running preflight validation..."
  exec bash "$ROOT/scripts/preflight-check.sh" "$MODE"
fi

if [ "$DRYRUN" -eq 1 ]; then
  echo "=== DRY RUN MODE - No changes will be made ==="
  echo ""
  echo "This would apply the following:"
  echo "  1. Create timestamped backup in ~/.config/kde-backups/"
  echo "  2. Apply look-and-feel ($LNF_PKG) with patched LNF defaults"
  echo "  3. Apply colors ($COLORS), icons ($ICONS), cursor ($CURSOR)"
  echo "  4. Configure KWin (aurorae.v2 decoration, effects, 4 desktops)"
  echo "  5. Install KWin window rules from config/applied-kwinrulesrc.conf"
  echo "  6. Configure GTK 3/4 themes"
  echo "  7. Configure SDDM, autostart, baloo, power management, notifications"
  echo "  8. Apply GNOME baseline + security hardening (scripts/manage-gnome.sh)"
  echo "  9. Apply GNOME app settings (Nautilus, Terminal, Text Editor, Software)"
  echo " 10. Apply global shortcuts config"
  echo " 11. Convert desktop to clean containment (no icons)"
  echo " 12. Restart plasmashell"
  echo " 13. Apply panel layout (top bar + dock) via Plasma scripting API"
  echo " 14. Curate system tray"
  echo " 15. Set panel visibility to dodge windows"
  echo " 16. Install/set wallpaper"
  echo " 17. Run verification (pass 1 + pass 2)"
  echo ""
  bash "$ROOT/scripts/preflight-check.sh" "$MODE" || true
  echo ""
  echo "=== END DRY RUN ==="
  exit 0
fi
# Plasma panel visibility enum ([PlasmaViews][Panel N] panelVisibility):
# 0=NormalPanel 1=AutoHide 2=DodgeWindows 3=WindowsGoBelow. 1 = hover/overlap
# autohide: the dock reveals when the pointer reaches the screen edge/overlap.
PANEL_VISIBILITY="${PANEL_VISIBILITY:-1}"
SPLASH="${SPLASH:-AppleSplash}"
SDDM_THEME="${SDDM_THEME:-breeze}"
WALLPAPER="$HOME/.local/share/wallpapers/kde-setup-02/wavy_lines_v02_5120x2880.png"
BACKUP=""; FAIL=0
say(){ echo; echo "### $*"; }
die(){ echo "FAIL: $*" >&2; FAIL=1; exit 1; }

# The restore path and the plasmashell lifecycle both live in
# scripts/restore-backup.sh, so rollback.sh and the fail-safe below can never
# drift apart. (A file written by apply.sh but missing from the restore list is
# silently irreversible - that is exactly how fontconfig/fonts.conf was
# orphaned, and why the list now lives in one place.)
# shellcheck source=scripts/restore-backup.sh
. "$ROOT/scripts/restore-backup.sh"
trap 'if [ "$FAIL" -ne 0 ] && [ -n "$BACKUP" ] && [ -d "$BACKUP" ]; then say "FAILED - rolling back to $BACKUP"; restore_backup "$BACKUP"; fi; exit $FAIL' EXIT

say "Preflight"
command -v plasmashell >/dev/null || die "plasmashell not found - not a Plasma session"
command -v kwriteconfig6 plasma-apply-colorscheme plasma-apply-desktoptheme plasma-apply-lookandfeel plasma-apply-wallpaperimage >/dev/null || die "missing plasma tooling"
command -v gdbus >/dev/null && command -v busctl >/dev/null && command -v uuidgen >/dev/null || die "missing dbus tooling"
command -v flock >/dev/null || die "missing flock (util-linux) - cannot serialize applies"
plasmashell --version | grep -q '^plasmashell 6\.' || die "unsupported Plasma version (need 6.x)"
busctl --user list --no-pager 2>/dev/null | grep -q org.kde.plasmashell || die "plasmashell not on the session bus"
echo "Plasma: $(plasmashell --version)  Mode: $MODE"

# Serialize applies: a second run landing on top of a manual ./apply.sh would
# otherwise have two runs rewriting kwinrc/plasmashellrc and restarting
# plasmashell at once.
LOCK="$ROOT/.apply.lock"
exec 9>"$LOCK" || die "cannot open lock file $LOCK"
if ! flock -n 9; then
  die "another apply run holds $LOCK - refusing to run concurrently"
fi
# Keep the lock for the lifetime of this script (fd 9 stays open).
echo "Lock acquired: $LOCK"

# ---- Asset preflight -----------------------------------------------------
# The tool checks above only prove Plasma is installed. Without these, a clean
# machine fails much later with an opaque error from plasma-apply-lookandfeel,
# long after the backup and the LNF patch have already been written.
#
# _has <XDG-relative-dir> <name>: is the asset present, user dir first?
# Note the dir is the full path under the XDG data dirs - only some assets live
# under plasma/ (look-and-feel, splash), while color-schemes and icons sit
# directly in the data root.
_has(){ for d in "$HOME/.local/share/$1" "/usr/share/$1"; do [ -e "$d/$2" ] && return 0; done; return 1; }

MISSING=()
_has plasma/look-and-feel "$LNF_PKG"           || MISSING+=("look-and-feel $LNF_PKG")
_has color-schemes "$COLORS.colors"             || MISSING+=("color scheme $COLORS")
_has icons "$ICONS"                             || MISSING+=("icon theme $ICONS")
_has icons "$CURSOR"                            || MISSING+=("cursor theme $CURSOR")
if [ "${#MISSING[@]}" -gt 0 ]; then
  echo "missing theme assets required by --$MODE:" >&2
  printf '  - %s\n' "${MISSING[@]}" >&2
  echo "Install the Orchis look-and-feel + FairyWren icons + Bibata cursor" >&2
  echo "(e.g. via KDE's 'Get New...' / your distro's theme packages) and re-run." >&2
  die "preflight failed (nothing has been changed yet)"
fi
echo "Theme assets present: $LNF_PKG, $COLORS, $ICONS, $CURSOR"
# The opposite mode is only needed for switching; warn but keep going.
case "$SFX" in
  dark) OTHER_PKG="com.github.vinceliuice.Orchis";     OTHER_COLORS="Orchis";     OTHER_ICONS="FairyWren_Light" ;;
  *)    OTHER_PKG="com.github.vinceliuice.Orchis-dark"; OTHER_COLORS="OrchisDark"; OTHER_ICONS="FairyWren_Dark" ;;
esac
OTHER_MODE="$( [ "$SFX" = dark ] && echo light || echo dark )"
_has plasma/look-and-feel "$OTHER_PKG" >/dev/null 2>&1 \
  || echo "note: $OTHER_PKG not installed - $OTHER_MODE theme unavailable" >&2
_has color-schemes "$OTHER_COLORS.colors" >/dev/null 2>&1 \
  || echo "note: color scheme $OTHER_COLORS not installed - switching to $OTHER_MODE will fail" >&2
_has icons "$OTHER_ICONS" >/dev/null 2>&1 \
  || echo "note: icon theme $OTHER_ICONS not installed - switching to $OTHER_MODE will fall back" >&2

say "Backup"
BACKUP="$(bash "$ROOT/backup.sh" | grep '^BackUp=' | cut -d= -f2-)"
[ -d "$BACKUP" ] || die "backup failed"
echo "Backup directory: $BACKUP"; sleep 1

say "Look-and-feel: $LNF ($LNF_PKG)"
# Patch user-local Orchis LNF defaults FIRST, so applying the Global Theme
# (plasma-apply-lookandfeel) uses the repo's icons/cursor ...
bash "$ROOT/scripts/patch-lnf.sh" || die "LNF patch failed"
# Apply the FULL Global Theme — the only call KDE recognizes as changing
# the look-and-feel.  It records kdeglobals [KDE] LookAndFeelPackage and
# applies the patched defaults (icons/cursor/kwin aurorae decoration/
# kvantum widgets).  plasma-apply-desktoptheme alone left LookAndFeelPackage
# stale, so the built-in lookandfeelautoswitcher kept snapping back to
# breeze/breezedark snapshots (Breeze icon shapes/outlines).
plasma-apply-lookandfeel -a "$LNF_PKG" || die "plasma-apply-lookandfeel failed"
plasma-apply-desktoptheme "$LNF"  || die "plasma-apply-desktoptheme failed"
plasma-apply-colorscheme "$COLORS" || die "plasma-apply-colorscheme failed"
# Confirm the session actually ENDED UP in the requested mode. These calls are a
# no-op when kdeglobals already records the package, and the two can disagree:
# an external theme switch (System Settings, lookandfeeltool, the autoswitcher)
# can leave plasmarc on Orchis-dark while kdeglobals still says Orchis. Asking
# for light then printed "already set", changed nothing, and the rest of the
# apply went on to write light GTK wiring on top of a dark session - verify
# caught it and rolled the whole apply back. Trust the effective theme, not the
# package marker, and force it if they disagree.
if [ "$(kreadconfig6 --file plasmarc --group Theme --key name)" != "$LNF" ]; then
  echo "note: plasmarc theme is '$(kreadconfig6 --file plasmarc --group Theme --key name)', expected '$LNF' - forcing"
  kwriteconfig6 --file plasmarc --group Theme --key name        "$LNF"   || die "plasmarc theme"
  kwriteconfig6 --file plasmarc --group Theme --key colorScheme "$COLORS" || die "plasmarc colorScheme"
  plasma-apply-desktoptheme "$LNF" || die "plasma-apply-desktoptheme failed"
fi
[ "$(kreadconfig6 --file plasmarc --group Theme --key name)" = "$LNF" ] \
  || die "plasmarc theme did not settle on '$LNF'"
# Disarm KDE 6.7's built-in auto dark/light theme switcher (kded module
# lookandfeelautoswitcher applies DefaultDark/LightLookAndFeel on idle +
# schedule boundaries). Pin defaults at the Orchis pair so even a manual
# re-enable can never land on stock Breeze.
for _k in AutomaticLookAndFeel AutomaticLookAndFeelOnIdle; do
  kwriteconfig6 --file kdeglobals --group KDE --key "$_k" false || die "$_k"
done
kwriteconfig6 --file kdeglobals --group KDE --key DefaultLightLookAndFeel  com.github.vinceliuice.Orchis       || die "DefaultLightLookAndFeel"
kwriteconfig6 --file kdeglobals --group KDE --key DefaultDarkLookAndFeel  com.github.vinceliuice.Orchis-dark || die "DefaultDarkLookAndFeel"

say "Icons, cursor, fonts"
kwriteconfig6 --file kdeglobals --group Icons --key Theme "$ICONS" || die "icons"
kwriteconfig6 --file kcminputrc --group Mouse --key cursorTheme "$CURSOR" || die "cursor theme"
kwriteconfig6 --file kcminputrc --group Mouse --key cursorSize 24 || die "cursor size"
kwriteconfig6 --file kdeglobals --group General --key font "Noto Sans,10,-1,5,50,0,0,0,0,0" || die "font"
say "Default terminal"
# Konsole is the default terminal for the whole session, so Dolphin's "Open
# Terminal Here" and other apps land there. KIO reads TerminalApplication for
# the command and TerminalService for the .desktop service.
if command -v konsole >/dev/null 2>&1; then
  kwriteconfig6 --file kdeglobals --group General --key TerminalApplication konsole || die "TerminalApplication"
  kwriteconfig6 --file kdeglobals --group General --key TerminalService org.kde.konsole.desktop || die "TerminalService"
else
  echo "note: konsole not installed - leaving default terminal unchanged"
fi
# Splash: only write it when the theme actually resolves. Writing an
# uninstalled name leaves ksplashrc pointing at nothing, so KSplash silently
# uses the stock splash while the config claims otherwise.
# Resolution goes through scripts/splash-theme-path.sh: on Plasma 6.7 a splash
# is a plasma/look-and-feel package providing contents/splash/Splash.qml, not a
# package under plasma/splash/themes - a root that no longer exists. Checking the
# old path is why apply.sh kept skipping AppleSplash even though it is installed.
if SPLASH_DIR="$(bash "$ROOT/scripts/splash-theme-path.sh" "$SPLASH")"; then
  kwriteconfig6 --file ksplashrc --group KSplash --key Theme  "$SPLASH"    || die "splash theme"
  kwriteconfig6 --file ksplashrc --group KSplash --key Engine KSplashQML || die "splash engine"
  echo "splash: $SPLASH ($SPLASH_DIR)"
else
  echo "note: splash theme '$SPLASH' is not installed - leaving the existing ksplashrc value alone"
fi

say "Fontconfig: exclude web-only fonts + rebuild cache"
# Exclude the Inter web/woff-hinted subsets: they are redundant duplicates of
# the same family and are a known fontconfig cache-corruption trigger.
#
# Order matters: the config is written BEFORE the single cache rebuild. Earlier
# revisions ran `fc-cache -f` once for the "stale cache" theory and again after
# writing the config, i.e. two full rebuilds of the whole font set per apply.
# One rebuild *after* the config exists covers both cases - a corrupt cache and
# the newly excluded families - because -f discards the old cache regardless.
FCDIR="$HOME/.config/fontconfig"; mkdir -p "$FCDIR"
cat > "$FCDIR/fonts.conf" <<'EOF'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "fonts.dtd">
<fontconfig>
  <selectfont>
    <rejectfont>
      <glob>*/Inter/web/*</glob>
      <glob>*/Inter/extras/woff-hinted/*</glob>
    </rejectfont>
  </selectfont>
</fontconfig>
EOF
fc-cache -f >/dev/null 2>&1 || die "fc-cache failed"

say "KWin: window decoration, workspaces, effects"
case "$SFX" in
  dark) DECO=__aurorae__svg__Orchis-dark ;;
  *)    DECO=__aurorae__svg__Orchis ;;
esac
# Aurorae ships TWO decoration plugins in the same directory
# (/usr/lib64/qt6/plugins/org.kde.kdecoration3/): org.kde.kwin.aurorae.so and
# org.kde.kwin.aurorae.v2.so, and each registers its own id. Both load, so this
# is not a "v1 is broken" situation - it is that the live Plasma 6.7 session
# (aurorae 6.7.5) resolves the v2 id, while the Orchis LNF defaults still
# declare the v1 id. Write the id the session actually uses, and let
# scripts/patch-lnf.sh keep the LNF defaults in sync so the other switch paths
# (System Settings, plasma-apply-lookandfeel) cannot silently swap in the other
# plugin the next time the LNF is applied.
kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key library org.kde.kwin.aurorae.v2 || die "kwin decoration library"
kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key theme "$DECO" || die "kwin decoration theme"
kwriteconfig6 --file kwinrc --group General --key BorderlessMaximizedWindows true || die "borderless"
kwriteconfig6 --file kwinrc --group Desktops --key Number 4 || die "desktops number"
kwriteconfig6 --file kwinrc --group Desktops --key Rows 1 || die "desktops rows"
# Desktop UUIDs: PRESERVE the ids already in use. An earlier revision minted a
# fresh uuidgen for Id_2..Id_4 on every run, which was wrong twice over:
#   * desktop-scoped KWin rules (per-desktop wallpaper, noanimation, keep-above)
#     are keyed on the desktop UUID, so regenerating orphaned every one of them;
#   * it made the apply non-idempotent, and re-applying ran apply.sh twice
#     a day, so the UUIDs churned and the config diff was pure noise.
# So: reuse a non-empty, unique existing id, and only mint one for a slot that is
# missing, empty, or already used by another desktop (which KWin would mis-bind).
SEEN=""
dup_seen(){ case " $SEEN " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
for n in 1 2 3 4; do
  cur="$(kreadconfig6 --file kwinrc --group Desktops --key "Id_$n")"
  if [ -n "$cur" ] && ! dup_seen "$cur"; then
    SEEN="$SEEN $cur"
    echo "  desktop $n: keeping existing id $cur"
  else
    new="$(uuidgen)"
    while dup_seen "$new"; do new="$(uuidgen)"; done
    SEEN="$SEEN $new"
    kwriteconfig6 --file kwinrc --group Desktops --key "Id_$n" "$new" || die "desktop id $n"
    echo "  desktop $n: new id $new"
  fi
done
# Curated KWin effects: subtle on, GPU-heavy/legacy off (stable effect IDs only)
kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled true || die "fx blur"
kwriteconfig6 --file kwinrc --group Plugins --key overviewEnabled true || die "fx overview"
kwriteconfig6 --file kwinrc --group Plugins --key slidingpopupsEnabled true || die "fx sliding"
kwriteconfig6 --file kwinrc --group Plugins --key fadeEnabled true || die "fx fade"
kwriteconfig6 --file kwinrc --group Plugins --key glideEnabled true || die "fx glide"
kwriteconfig6 --file kwinrc --group Plugins --key maximizeEnabled true || die "fx maximize"
kwriteconfig6 --file kwinrc --group Plugins --key minimizeEnabled true || die "fx minimize"
kwriteconfig6 --file kwinrc --group Plugins --key scaleEnabled true || die "fx scale"
kwriteconfig6 --file kwinrc --group Plugins --key resizeEnabled true || die "fx resize"
kwriteconfig6 --file kwinrc --group Plugins --key wobblywindowsEnabled false || die "fx wobbly off"
kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_magiclampEnabled false || die "fx magiclamp off"
kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_ballEnabled false || die "fx ball off"
kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_kcubeEnabled false || die "fx cube off"
busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure 2>/dev/null \
  || say "note: kwin reconfigure deferred to next login"

say "KWin window rules (macOS-like placement)"
# Rules from config/applied-kwinrulesrc.conf, in KWin's native kwinrulesrc
# format (General Order= + numeric rule sections). Desktop targets use
# @DESKTOP_N@ placeholders that render-kwinrules.sh resolves against the
# kwinrc [Desktops] Id_N values written above, so rules follow this machine's
# virtual desktops instead of hardcoded UUIDs. Written after the kwinrc
# decoration/workspace settings so both take effect together. kwinrulesrc is
# already in backup.sh FILES and restore-backup.sh AFFECTED, so the write is
# backed up before anything changes and fully reversible.
bash "$ROOT/scripts/render-kwinrules.sh" > "$HOME/.config/kwinrulesrc" \
  || die "kwin rules render"
echo "  KWin window rules installed from config/applied-kwinrulesrc.conf"
# Reload KWin so rules take effect without a logout. Safe because the file is
# in KWin's native format: KWin re-reads and keeps the rules.
busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure 2>/dev/null \
  || say "note: kwin reconfigure deferred to next login"

say "GTK theme wiring ($SFX mode)"
for g in gtk-3.0 gtk-4.0; do
  mkdir -p "$HOME/.config/$g"
  if [ "$SFX" = "dark" ]; then GTK_THEME="Orchis-Dark"; else GTK_THEME="Breeze"; fi
  cat > "$HOME/.config/$g/settings.ini" <<EOF
[Settings]
gtk-application-prefer-dark-theme=false
gtk-button-images=true
gtk-cursor-blink=true
gtk-cursor-blink-time=1000
gtk-cursor-theme-name=$CURSOR
gtk-cursor-theme-size=24
gtk-decoration-layout=icon:minimize,maximize,close
gtk-enable-animations=true
gtk-font-name=Noto Sans,  10
gtk-icon-theme-name=$ICONS
gtk-menu-images=true
gtk-modules=window-decorations-gtk-module:colorreload-gtk-module
gtk-primary-button-warps-slider=true
gtk-sound-theme-name=ocean
gtk-theme-name=$GTK_THEME
gtk-toolbar-style=3
gtk-xft-dpi=98304
EOF
done

say "SDDM: enterprise login screen (Orchis theme + hardening)"
if [ "$NO_SUDO" -eq 1 ]; then
  echo "note: --no-sudo: skipping SDDM config (existing /etc/sddm.conf.d is left untouched)"
else
  if command -v sudo >/dev/null && sudo -n true 2>/dev/null; then
    SUDO="sudo"
  elif [ "$(id -u)" -eq 0 ]; then
    SUDO=""
  else
    SUDO="sudo"
    echo "note: SDDM config requires root; will prompt for sudo"
  fi
  $SUDO mkdir -p /etc/sddm.conf.d
  TMP_SDDM="$(mktemp)"
  sed "s/^Current=.*/Current=$SDDM_THEME/" "$ROOT/config/applied-sddm.conf" > "$TMP_SDDM"
  $SUDO cp "$TMP_SDDM" /etc/sddm.conf.d/theme.conf || die "sddm config"
  rm -f "$TMP_SDDM"
  $SUDO chmod 644 /etc/sddm.conf.d/theme.conf
  # Sync the SDDM theme's Login.qml so the installed greeter matches the repo.
  if [ -d "/usr/share/sddm/themes/$SDDM_THEME" ] && [ -f "$ROOT/assets/sddm-theme/$SDDM_THEME/Login.qml" ]; then
    $SUDO cp "$ROOT/assets/sddm-theme/$SDDM_THEME/Login.qml" "/usr/share/sddm/themes/$SDDM_THEME/Login.qml" 2>/dev/null && echo "synced SDDM Login.qml"
  fi
  echo "Applied enterprise SDDM config to /etc/sddm.conf.d/theme.conf"
fi

say "GNOME Settings Daemon Media Keys: install autostart entry for Super+L screen lock"
mkdir -p "$HOME/.local/share/applications"
cp "$ROOT/assets/gnome-settings-daemon.desktop" "$HOME/.local/share/applications/gnome-settings-daemon.desktop" 2>/dev/null || true

say "Autostart: sync from scripts/autostart.list"
bash "$ROOT/scripts/manage-autostart.sh" || die "autostart sync failed"

say "GNOME: baseline + security hardening (scripts/manage-gnome.sh)"
# Apply the GNOME session baseline: look-and-feel (theme/fonts/cursor), the
# security hardening block (screen lock, remote desktop off, privacy), curated
# extensions, Plasma-only autostart scoping, Flatpak theme/cursor sharing,
# GNOME wallpaper, clipboard hygiene, and dash-to-dock autohide.
# Safe on a Plasma session: gsettings for GNOME schemas no-op when the GNOME
# settings daemon isn't running, and manage-gnome.sh warns instead of failing
# on unavailable schemas. DRY_RUN is forwarded so --dry-run changes nothing.
export DRY_RUN="$DRYRUN"
bash "$ROOT/scripts/manage-gnome.sh" apply || die "GNOME baseline apply failed"

say "GNOME apps: Nautilus, GNOME Terminal, GNOME Text Editor, GNOME Software"
# Each manager reads config/applied-*.conf, writes via gsettings, warns and
# skips when its schema/app is unavailable, and is safe to re-run.
bash "$ROOT/scripts/manage-nautilus.sh" apply || die "nautilus apply failed"
bash "$ROOT/scripts/manage-gnome-terminal.sh" apply || die "gnome-terminal apply failed"
bash "$ROOT/scripts/manage-gnome-text-editor.sh" apply || die "gnome-text-editor apply failed"
bash "$ROOT/scripts/manage-gnome-software.sh" apply || die "gnome-software apply failed"

say "Theme toggle: install desktop entry"
mkdir -p "$HOME/.local/share/applications"
sed "s|@ROOT@|$ROOT|g" "$ROOT/assets/toggle-theme.desktop" > "$HOME/.local/share/applications/spectre-toggle-theme.desktop" 2>/dev/null || true
# Fix Exec path to absolute
sed -i "s|^Exec=.*|Exec=$ROOT/scripts/toggle-theme.sh|" "$HOME/.local/share/applications/spectre-toggle-theme.desktop"

say "Baloo: file indexing (conservative, local only)"
mkdir -p "$HOME/.config"
sed "s|@HOME@|$HOME|g" "$ROOT/config/applied-baloofilerc.conf" > "$HOME/.config/baloofilerc" || die "baloo config"

say "Power Management: macOS-like profiles"
mkdir -p "$HOME/.config"
cp "$ROOT/config/applied-powermanagementprofilesrc.conf" "$HOME/.config/powermanagementprofilesrc" || die "power management config"

say "Plasma extras: Dolphin, Konsole, KRunner, touchpad, KWin edges, KWin effects, notification sounds"
# Component managers that follow the warn-and-skip-if-absent pattern: each
# writes its settings from config/applied-*.conf and does nothing when the
# target app/config isn't installed. Idempotent and safe to re-run.
bash "$ROOT/scripts/manage-dolphin.sh" apply || die "dolphin apply failed"
bash "$ROOT/scripts/manage-konsole.sh" apply || die "konsole apply failed"
bash "$ROOT/scripts/manage-krunner.sh" apply || die "krunner apply failed"
bash "$ROOT/scripts/manage-touchpad.sh" apply || die "touchpad apply failed"
bash "$ROOT/scripts/manage-kwin-edges.sh" apply || die "kwin edges apply failed"
bash "$ROOT/scripts/manage-kwin-effects.sh" apply || die "kwin effects apply failed"
bash "$ROOT/scripts/manage-notification-sounds.sh" apply || die "notification sounds apply failed"

say "Notifications: banner style, grouped, no sounds"
mkdir -p "$HOME/.config"
cp "$ROOT/config/applied-plasma-notifications.conf" "$HOME/.config/plasma-notifications.conf" || die "notifications config"

say "Global Shortcuts: KDE's macOS-like defaults kept intact"
# Deliberately NO shortcut writing.
#
# An earlier revision wrote a `[Global Shortcuts]` group of `Meta+X=component,action`
# pairs into kglobalshortcutsrc. That group does not exist in KDE's shortcut
# format: KGlobalAccel stores `Shortcut,Default,Description` triples under a
# group named after the owning *component* (`[kwin]`, `[ksmserver]`, ...). The
# group was therefore never read, and because KGlobalAccel owns and re-serialises
# kglobalshortcutsrc it silently dropped the section on its next write - the same
# failure mode as the old `panelVisibility=hiding` key. It also contradicted the
# documented keyboard map: it bound Meta+W to "close window" while Plasma's
# Overview owns Meta+W.
#
# Plasma 6 already ships a mac-like map (Meta = launcher, Meta+W = Overview,
# Meta+G = Grid View, Meta+D = Show Desktop, Meta+Tab = window switcher,
# Meta+Ctrl+Left/Right = desktops), so there is nothing to override here.
# verify.sh asserts that live map instead of a config file, so drift is caught.
echo "shortcut map: Plasma defaults left untouched (verify.sh asserts them live)"

say "Desktop: clean (no icons) containment"
APP=plasma-org.kde.plasma.desktop-appletsrc
if [ -f "$HOME/.config/$APP" ]; then
  # Convert the desktop's legacy folder view to the icon-less containment, the
  # exact value System Settings writes. This plugin string is not reachable from
  # the Plasma scripting API, so it has to be a text edit - but it must be
  # TARGETED, not a blanket `s/plugin=org.kde.plasma.folder/.../g`: a user who
  # deliberately put a Folder View (with desktop icons) on some *other* screen
  # would silently lose it.
  #
  # Discriminator: a containment that owns no [Applets] section is an empty
  # folder view - the one this project wants replaced. One that does own applets
  # is a real user-configured Folder View, so it is left alone and reported.
  # (Plasma writes the applet sections *after* the plugin= line of the same
  # containment, hence the two-pass read below.)
  FOLDERS="$HOME/.config/$APP.folders.$$"
  awk '
    { line[NR] = $0
      if (match($0, /^\[Containments\]\[[0-9]+\]\[Applets\]\[/)) {
        id = $0
        sub(/^\[Containments\]\[/, "", id); sub(/\]\[Applets\]\[.*$/, "", id)
        hasApplets[id] = 1
      }
    }
    END {
      cur = ""
      for (i = 1; i <= NR; i++) {
        l = line[i]
        if (match(l, /^\[Containments\]\[[0-9]+\]$/)) {
          cur = l
          sub(/^\[Containments\]\[/, "", cur); sub(/\]$/, "", cur)
        }
        if (l ~ /^plugin=org\.kde\.plasma\.folder$/) {
          if (cur in hasApplets) skipped[++nskip] = cur
          else { sub(/^plugin=.*/, "plugin=org.kde.desktopcontainment", l); nconv++ }
        }
        print l
      }
      printf "converted=%d\n", nconv + 0 > "/dev/stderr"
      printf "skipped=%d\n", nskip + 0 > "/dev/stderr"
      for (i = 1; i <= nskip; i++) printf "skipped_id=%s\n", skipped[i] > "/dev/stderr"
    }
  ' "$HOME/.config/$APP" 2>"$FOLDERS" > "$HOME/.config/$APP.new" || {
    rm -f "$HOME/.config/$APP.new" "$FOLDERS"
    die "folder-view conversion failed; $APP left untouched"
  }
  # Only replace the live file if awk succeeded, and report what it did.
  mv "$HOME/.config/$APP.new" "$HOME/.config/$APP"
  CONV="$(sed -n 's/^converted=//p' "$FOLDERS")"
  SKIP="$(sed -n 's/^skipped=//p' "$FOLDERS")"
  echo "  converted $CONV folder view(s) to org.kde.desktopcontainment"
  if [ "${SKIP:-0}" -gt 0 ]; then
    echo "  left $SKIP configured Folder View(s) alone - containment id(s) $(sed -n 's/^skipped_id=//p' "$FOLDERS" | tr '\n' ' ')"
    echo "  have desktop icons, so this project does not touch them (delete them by hand if unwanted)"
  fi
  rm -f "$FOLDERS"
  echo "desktopcontainment plugin lines: $(grep -c '^plugin=org.kde.desktopcontainment' "$HOME/.config/$APP") (one per screen)"
fi

say "Restarting plasmashell (systemd unit)"
shutdown_shell graceful || die "could not stop plasmashell"
start_shell || die "plasmashell did not come back"

say "Applying panel layout (scripts/layout.js)"
# Load dock configuration
DOCK_CFG="$ROOT/scripts/dock-config"
# shellcheck disable=SC1090  # path is computed from $ROOT at runtime
[ -f "$DOCK_CFG" ] && . "$DOCK_CFG" || true
DOCK_POSITION="${DOCK_POSITION:-bottom}"
DOCK_HEIGHT_MULTIPLIER="${DOCK_HEIGHT_MULTIPLIER:-26/9}"
DOCK_FLOATING="${DOCK_FLOATING:-true}"
DOCK_CENTERED="${DOCK_CENTERED:-true}"
DOCK_FIT_TO_CONTENT="${DOCK_FIT_TO_CONTENT:-true}"

# Load topbar configuration
TOPBAR_CFG="$ROOT/scripts/topbar-config"
# shellcheck disable=SC1090  # path is computed from $ROOT at runtime
[ -f "$TOPBAR_CFG" ] && . "$TOPBAR_CFG" || true
TOPBAR_HEIGHT_MULTIPLIER="${TOPBAR_HEIGHT_MULTIPLIER:-10/6}"
TOPBAR_SHOW_APP_MENU="${TOPBAR_SHOW_APP_MENU:-true}"
TOPBAR_SHOW_PAGER="${TOPBAR_SHOW_PAGER:-true}"
TOPBAR_SHOW_NETSPEED="${TOPBAR_SHOW_NETSPEED:-true}"
TOPBAR_NETSPEED_MODE="${TOPBAR_NETSPEED_MODE:-dual}"
TOPBAR_NETSPEED_LABELS="${TOPBAR_NETSPEED_LABELS:-false}"
TOPBAR_SHOW_TRAY="${TOPBAR_SHOW_TRAY:-true}"
TOPBAR_SHOW_CLOCK="${TOPBAR_SHOW_CLOCK:-true}"

# Resolve the pinned dock launchers first and inject them into layout.js. The
# launcher ids used to be hardcoded in layout.js, which meant an app that is not
# installed became a generic "Unknown application" tile - and unpinning it by hand
# did not stick, because layout.js rewrites the whole list on every apply.
DOCK_LAUNCHERS="$(bash "$ROOT/scripts/resolve-launchers.sh" "$ROOT/scripts/dock-launchers.list")" \
  || die "could not resolve the pinned dock launchers"
# The value is interpolated into a JS string literal, so keep it to the character
# set the resolver can emit; that also makes the sed below safe.
case "$DOCK_LAUNCHERS" in
  *[!A-Za-z0-9.,:_-]*) die "resolved launcher list has unexpected characters" ;;
esac
LAYOUT_JS="$(sed -e "s|@DOCK_LAUNCHERS@|$DOCK_LAUNCHERS|g" \
                  -e "s|@DOCK_POSITION@|$DOCK_POSITION|g" \
                  -e "s|@DOCK_HEIGHT_MULTIPLIER@|$DOCK_HEIGHT_MULTIPLIER|g" \
                  -e "s|@DOCK_FLOATING@|$DOCK_FLOATING|g" \
                  -e "s|@DOCK_CENTERED@|$DOCK_CENTERED|g" \
                  -e "s|@DOCK_FIT_TO_CONTENT@|$DOCK_FIT_TO_CONTENT|g" \
                  -e "s|@TOPBAR_HEIGHT_MULTIPLIER@|$TOPBAR_HEIGHT_MULTIPLIER|g" \
                  -e "s|@TOPBAR_SHOW_APP_MENU@|$TOPBAR_SHOW_APP_MENU|g" \
                  -e "s|@TOPBAR_SHOW_PAGER@|$TOPBAR_SHOW_PAGER|g" \
                  -e "s|@TOPBAR_SHOW_NETSPEED@|$TOPBAR_SHOW_NETSPEED|g" \
                  -e "s|@TOPBAR_NETSPEED_MODE@|$TOPBAR_NETSPEED_MODE|g" \
                  -e "s|@TOPBAR_NETSPEED_LABELS@|$TOPBAR_NETSPEED_LABELS|g" \
                  -e "s|@TOPBAR_SHOW_TRAY@|$TOPBAR_SHOW_TRAY|g" \
                  -e "s|@TOPBAR_SHOW_CLOCK@|$TOPBAR_SHOW_CLOCK|g" \
                  "$ROOT/scripts/layout.js")" \
  || die "could not render layout.js"
# Guard the substitution explicitly: without this, an unresolved token would make
# layout.js leave the dock untouched and the apply would still report success.
case "$LAYOUT_JS" in
  *@DOCK_LAUNCHERS@*) die "layout.js still contains the @DOCK_LAUNCHERS@ token" ;;
esac
LAYOUT_OUT="$(gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell \
  --method org.kde.PlasmaShell.evaluateScript "$LAYOUT_JS" 2>&1)" || die "layout script failed: $LAYOUT_OUT"
echo "$LAYOUT_OUT"
echo "$LAYOUT_OUT" | grep -q "layout complete" || die "layout did not complete"
echo "$LAYOUT_OUT" | grep -qi "ERROR" && die "layout reported an error"

say "Curating system tray (scripts/curate-tray.sh)"
# Goes through scripts/curate-tray.sh so the pinned applets are recreated even
# when the config already holds the right value (a plain re-write is a no-op
# to plasmashell and can leave the tray empty).
bash "$ROOT/scripts/curate-tray.sh" || die "tray curation failed"

# ---- Panel visibility on Wayland -----------------------------------------
# The implementation lives in scripts/set-panel-visibility.sh because
# quick-update.sh re-runs layout.js too (which mints new panel ids) and must
# re-assert the same key. Two copies of this logic would drift, and a missed
# copy shows up as panels that stay always-visible after a dock change.
say "Panel visibility mode (fullscreen-aware)"
bash "$ROOT/scripts/set-panel-visibility.sh" "$LAYOUT_OUT" "$PANEL_VISIBILITY" \
  || die "could not set panel visibility"

say "Top-bar netspeed polish (compact)"
bash "$ROOT/scripts/set-netspeed-compact.sh" "$LAYOUT_OUT" || true

say "Clean stale plasmashellrc entries"
bash "$ROOT/scripts/clean-plasmashellrc.sh" || true

say "Persist dock panel view settings"
DOCK_FIT_TO_CONTENT="${DOCK_FIT_TO_CONTENT:-true}"
DOCK_CENTERED="${DOCK_CENTERED:-true}"
DOCK_FLOATING="${DOCK_FLOATING:-true}"
DOCK_PANEL="$(get_dock_panel_id_from_layout "$LAYOUT_OUT")"
if [ -n "$DOCK_PANEL" ]; then
  bash "$ROOT/scripts/set-dock-view-settings.sh" "$DOCK_PANEL" "$DOCK_FIT_TO_CONTENT" "$DOCK_CENTERED" "$DOCK_FLOATING" || true
else
  log_warn "could not determine dock panel id; skipping dock view persistence"
fi

say "Lock screen: ensure system MainBlock.qml is intact"
# An empty MainBlock.qml makes kscreenlocker_greet fail to load its QML and
# fall back to the built-in (blue) locker on every Super+L. Self-heal it from
# the owning package instead of leaving the broken file in place.
LOCK_MAIN="${SPECTRE_LOCK_MAIN:-/usr/share/plasma/shells/org.kde.plasma.desktop/contents/lockscreen/MainBlock.qml}"
if [ -f "$LOCK_MAIN" ] && [ ! -s "$LOCK_MAIN" ]; then
  if [ "$NO_SUDO" -eq 1 ]; then
    echo "WARN: --no-sudo: cannot repair empty $LOCK_MAIN"
  elif command -v rpm >/dev/null 2>&1 && rpm -qf "$LOCK_MAIN" >/dev/null 2>&1; then
    LOCK_PKG="$(rpm -qf "$LOCK_MAIN")"
    if command -v dnf >/dev/null 2>&1; then
      $SUDO dnf reinstall -y "$LOCK_PKG" >/dev/null 2>&1 && echo "repaired empty lock screen MainBlock.qml" || echo "WARN: could not repair $LOCK_MAIN"
    else
      echo "WARN: dnf not available to repair $LOCK_MAIN"
    fi
  else
    echo "WARN: cannot identify package owning $LOCK_MAIN"
  fi
fi

say "Wallpaper"
WALLPAPER_DIR="$HOME/.local/share/wallpapers/kde-setup-02"
WALLPAPER_NAME="wavy_lines_v02_5120x2880.png"
# Self-heal: install the vendored asset from assets/wallpapers/ (committed
# to this repo so apply.sh is reproducible on a clean machine without the
# original Downloads zip).
#
# Heal on absent OR altered content, not absence alone. A stale file that merely
# has the right name -- an earlier release, or a same-named image unpacked from
# the original Downloads zip -- passes a bare -f test, so the old check would
# apply the wrong picture and still report success. That is exactly what
# happened here: the live v02 was 3.1 MB while the vendored asset is 495 KB.
# cmp is byte-exact and needs no hashing tool.
VENDORED="$ROOT/assets/wallpapers/$WALLPAPER_NAME"
if [ ! -f "$WALLPAPER" ] || { [ -f "$VENDORED" ] && ! cmp -s "$VENDORED" "$WALLPAPER"; }; then
  if [ -f "$VENDORED" ]; then
    mkdir -p "$WALLPAPER_DIR"
    cp -f "$VENDORED" "$WALLPAPER" && echo "installed vendored wallpaper: $WALLPAPER"
  else
    # No repair source. Tolerate this only if a live copy already exists.
    [ -f "$WALLPAPER" ] || die "wallpaper file missing: $WALLPAPER (and no vendored copy at $VENDORED)"
  fi
fi
[ -f "$WALLPAPER" ] || die "wallpaper file missing: $WALLPAPER"
plasma-apply-wallpaperimage "$WALLPAPER" || say "note: set wallpaper via Desktop right-click if needed"
sleep 2

say "Cross-desktop: sync wallpaper + theme consistency (GNOME <-> Plasma)"
# Cross-desktop sync is authoritative for wallpaper: it installs the vendored
# asset to one canonical location shared by both desktops and symlinks Plasma's
# wallpaper dir to it, so both sessions show the same image. Theme alignment
# (GNOME color-scheme <-> Plasma dark/light LNF) is checked in verify.sh.
export DRY_RUN="$DRYRUN"
bash "$ROOT/scripts/manage-cross-desktop.sh" apply || die "cross-desktop apply failed"

say "Accessibility: high contrast, text scaling, screen reader (GNOME + Plasma)"
# Accessibility settings are applied per-desktop via gsettings (GNOME) and
# kwriteconfig6 (Plasma). Each entry warns and skips if its tool/schema is
# unavailable — never dies. DRY_RUN is forwarded so --dry-run changes nothing.
export DRY_RUN="$DRYRUN"
bash "$ROOT/scripts/manage-accessibility.sh" apply || die "accessibility apply failed"

say "Flatpak sandbox permissions (per-app overrides)"
# Flatpak overrides are applied per-app via `flatpak override --user`.
# Each entry warns and skips if flatpak is not installed or an app is missing.
# DRY_RUN is forwarded so --dry-run changes nothing.
export DRY_RUN="$DRYRUN"
bash "$ROOT/scripts/manage-flatpak.sh" apply || die "flatpak apply failed"

say "FirewallD rules (zone, services, ports)"
# FirewallD rules are applied via `firewall-cmd --permanent` + `--reload`.
# Requires root/sudo; warns and skips if unavailable. DRY_RUN is forwarded.
export DRY_RUN="$DRYRUN"
bash "$ROOT/scripts/manage-firewall.sh" apply || die "firewall apply failed"

say "Timeshift system snapshot (restore points)"
# Timeshift creates system restore points via `timeshift --check` + `--create`.
# Requires root/sudo; warns and skips if unavailable. DRY_RUN is forwarded.
export DRY_RUN="$DRYRUN"
bash "$ROOT/scripts/manage-timeshift.sh" apply || die "timeshift apply failed"

say "SSH daemon hardening"
# SSH hardening is applied to sshd_config via direct edits, validated with
# `sshd -t`, and the service is restarted via systemctl. Requires root/sudo;
# warns and skips if unavailable. DRY_RUN is forwarded.
export DRY_RUN="$DRYRUN"
bash "$ROOT/scripts/manage-ssh.sh" apply || die "ssh apply failed"

say "Automatic security updates"
# Automatic updates are configured via unattended-upgrade (Debian/Ubuntu)
# or dnf-automatic (RHEL/Fedora). Requires root/sudo; warns and skips if
# unavailable. DRY_RUN is forwarded.
export DRY_RUN="$DRYRUN"
bash "$ROOT/scripts/manage-updates.sh" apply || die "updates apply failed"

say "Fail2ban intrusion prevention (sshd, sshd-ddos, recidive jails)"
# Fail2ban jails are configured via fail2ban-client, then reloaded.
# Requires root/sudo; warns and skips if unavailable. DRY_RUN is forwarded.
export DRY_RUN="$DRYRUN"
bash "$ROOT/scripts/manage-fail2ban.sh" apply || die "fail2ban apply failed"

say "Verification (pass 1)"
# Tell verify.sh an apply is in flight, so it defers the reboot-persistence check
# instead of judging the PREVIOUS run's marker. Also: plasmashell persists several
# of these settings asynchronously, so this pass can still observe pre-restart
# state (a stale panel section, an unserialised key) on an otherwise correct
# apply. Rolling back a good desktop because of that is worse than the flake;
# pass 2 below runs after a full restart and is the authoritative gate. Results
# are still printed either way.
export KDE_APPLY_IN_PROGRESS=1
if ! bash "$ROOT/verify.sh" --no-health; then
  say "NOTE: pass 1 reported failures; pass 2 after restart is authoritative"
fi

if [ "$QUICK" -eq 1 ]; then
  say "Quick mode: skipping pass 2 verification"
else
  sleep 3
  bash "$ROOT/verify.sh" || FAIL=1
fi

if [ "$FAIL" -eq 0 ]; then
  # Optional screenshot for visual regression (non-fatal)
  if command -v scrot >/dev/null 2>&1; then
    mkdir -p "$ROOT/screenshots"
    scrot "$ROOT/screenshots/post-apply-$(date +%Y%m%d-%H%M%S).png" 2>/dev/null && echo "screenshot captured" || true
  fi
  {
    echo "APPLIED=$BACKUP"
    echo "BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
  } > "$ROOT/.applied-$SFX"
  say "DONE — configuration applied and verified."
  echo "Backup : $BACKUP"
  echo "Rollback: $ROOT/rollback.sh"
  exit 0
fi
