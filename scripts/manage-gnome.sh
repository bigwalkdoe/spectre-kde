#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-gnome.sh
# Standardize a GNOME session to the spectre-desktop baseline.
#
# Scope: GNOME only. Plasma configuration is never touched. KDE-only autostart
# entries are merely scoped out of GNOME (NotShowIn=GNOME) so Plasma keeps them.
#
# Commands:
#   status       show current values vs the baseline (default)
#   apply        apply the full baseline (idempotent)
#   check        exit non-zero on drift, change nothing
#   baseline     apply the gsettings baseline only
#   extensions   enable the curated GNOME Shell extension set
#   autostart    scope KDE-only autostart entries to Plasma
#   flatpak      mirror theme/cursor into $HOME and set Flatpak overrides
#   wallpaper    install the vendored wallpaper and set it
#
# Environment:
#   DRY_RUN=1        print actions without changing anything
#   AUTOSTART_DIR=   system autostart dir (default /etc/xdg/autostart)
set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; RED='\033[0;31m'; NC='\033[0m'
log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()   { echo -e "${GREEN}[OK]${NC}   $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_err()  { echo -e "${RED}[ERR]${NC}  $*" >&2; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DRY_RUN="${DRY_RUN:-0}"
AUTOSTART_DIR="${AUTOSTART_DIR:-/etc/xdg/autostart}"

WALLPAPER_NAME="wavy_lines_v02_5120x2880.png"
WALLPAPER_SRC="$ROOT/assets/wallpapers/$WALLPAPER_NAME"
WALLPAPER_DIR="$HOME/.local/share/backgrounds/spectre-desktop"

# --- Baseline ---------------------------------------------------------------
# schema|key|value. Keep in sync with README's GNOME section.
# The first block is the look-and-feel baseline; the block below it is the
# security hardening baseline (screen lock, remote desktop, privacy). Each is
# skipped with a warn if its schema/key is unavailable on the target machine.
BASELINE=(
"org.gnome.desktop.interface|gtk-theme|Orchis-Dark"
"org.gnome.desktop.interface|icon-theme|FairyWren_Dark"
"org.gnome.desktop.interface|cursor-theme|Bibata-Modern-Ice"
"org.gnome.desktop.interface|cursor-size|24"
"org.gnome.desktop.interface|font-name|Noto Sans 10"
"org.gnome.desktop.interface|document-font-name|Noto Sans 10"
"org.gnome.desktop.interface|monospace-font-name|Noto Sans Mono 10"
"org.gnome.desktop.interface|color-scheme|prefer-dark"
"org.gnome.desktop.interface|clock-show-date|true"
"org.gnome.desktop.interface|clock-show-weekday|true"
"org.gnome.desktop.interface|show-battery-percentage|true"
"org.gnome.desktop.interface|enable-hot-corners|false"
"org.gnome.desktop.wm.preferences|button-layout|icon:minimize,maximize,close"
"org.gnome.shell.extensions.user-theme|name|Orchis-Dark"

# --- Security hardening -------------------------------------------------------
# Screen lock (enabled + zero delay + idle activation), remote desktop off,
# privacy (recent files off), session idle timeout. Each entry warns and skips
# if its schema is unavailable on the target machine.
"org.gnome.desktop.screensaver|lock-enabled|true"
"org.gnome.desktop.screensaver|lock-delay|0"
"org.gnome.desktop.screensaver|idle-activation-enabled|true"
"org.gnome.desktop.lockdown|disable-lock-screen|false"
"org.gnome.desktop.lockdown|disable-user-switching|true"
"org.gnome.desktop.remote-desktop.rdp|enable|false"
"org.gnome.desktop.remote-desktop.vnc|enable|false"
"org.gnome.desktop.privacy|remember-recent-files|false"
"org.gnome.desktop.session|idle-delay|300"
"org.gnome.desktop.notifications|show-in-lock-screen|false"

# --- Multimonitor -------------------------------------------------------------
# Multi-monitor workspace behavior. workspaces-only-on-primary=true confines
# workspaces to the primary monitor (default GNOME behavior, most stable for
# production multi-monitor setups where hot-plugging monitors should not
# reshuffle workspaces). Each entry warns and skips if its schema is unavailable
# on the target machine.
"org.gnome.mutter|workspaces-only-on-primary|true"

# --- Login screen (GDM) -------------------------------------------------------
# Production hardening for the GNOME login screen: hide the user list so users
# must type their username, and show a legal notice banner. Each entry warns
# and skips if its schema is unavailable on the target machine.
"org.gnome.login-screen|disable-user-list|true"
"org.gnome.login-screen|banner-message-enable|true"
"org.gnome.login-screen|banner-message-text|Authorized users only. All activity is monitored and logged."

# --- Privacy & administration -------------------------------------------------
# Privacy and administrative lockdown: hide the full username in the top bar,
# mount removable storage as read-only (prevent data exfiltration via USB while
# still allowing reads), disable user administration, logout, printing, and
# password-show to stop unauthorized actions and data exfiltration. Each entry
# warns and skips if its schema is unavailable.
"org.gnome.desktop.screensaver|show-full-name-in-top-bar|false"
"org.gnome.desktop.lockdown|mount-removable-storage-devices-as-read-only|true"
"org.gnome.desktop.lockdown|user-administration-disabled|true"
"org.gnome.desktop.lockdown|disable-log-out|false"
"org.gnome.desktop.lockdown|disable-printing|true"
"org.gnome.desktop.lockdown|disable-show-password|true"
)

# Curated set. Entries that are not installed are still written to the gsettings
# list; gnome-shell ignores unknown UUIDs, and this keeps the baseline exact.
GNOME_EXTENSIONS=(
"appindicatorsupport@rgcjonas.gmail.com"
"arcmenu@arcmenu.com"
"auto-move-windows@gnome-shell-extensions.gcampax.github.com"
"blur-my-shell@aunetx"
"caffeine@patapon.info"
"copyous@boerdereinar.dev"
"dash-to-dock@micxgx.gmail.com"
"docker@stickman_0x00.com"
"gsconnect@andyholmes.github.io"
"just-perfection-desktop@just-perfection"
"launch-new-instance@gnome-shell-extensions.gcampax.github.com"
"logomenu@aryan_k"
"system-monitor@gnome-shell-extensions.gcampax.github.com"
"tiling-assistant@leleat-on-github"
"user-theme@gnome-shell-extensions.gcampax.github.com"
)

# KDE-only helpers that should not start inside a GNOME session.
PLASMA_ONLY_AUTOSTART=(
"org.kde.kalendarac"
"org.kde.kunifiedpush-distributor"
"org.kde.xwaylandvideobridge"
)

# --- Helpers ----------------------------------------------------------------
gget()  { gsettings get "$1" "$2" 2>/dev/null || true; }
# Normalize a gsettings value for comparison. Quoted strings are unwrapped
# without touching their contents; unquoted scalars lose a leading type token
# (e.g. "uint32 0" -> "0"). A quoted lowercase multi-word string survives.
gnorm() {
    local v="$1"
    case "$v" in
        \'*\') v="${v#\'}"; v="${v%\'}" ;;
        uint32\ *|int32\ *|uint64\ *|int64\ *|uint16\ *|int16\ *|byte\ *|handle\ *|double\ *)
            v="${v#* }" ;;
    esac
    printf '%s\n' "$v"
}

find_theme() {
    local name="$1" dir
    for dir in "$HOME/.local/share/themes" "$HOME/.themes" /usr/share/themes; do
        [ -d "$dir/$name" ] && { printf '%s\n' "$dir/$name"; return 0; }
    done
    return 1
}

find_icon() {
    local name="$1" dir
    for dir in "$HOME/.local/share/icons" "$HOME/.icons" /usr/share/icons; do
        [ -d "$dir/$name" ] && { printf '%s\n' "$dir/$name"; return 0; }
    done
    return 1
}

# --- Panel corner rounding ----------------------------------------------------
# Just Perfection's panelSetPosition(TOP) calls panelBox.set_position(0, 0),
# placing the panel flush at the screen top so the top corners are clipped and
# appear sharp (the bottom corners render rounded). panel-corner-size is a dead
# setting in Just Perfection 51.1 (in the schema but never read). The reliable
# fix is to patch API.js so the TOP case offsets y by 3px. Idempotent via a
# marker comment. Needs root (system extension file).
PANEL_GAP_MARKER="spectre-desktop: top-gap"
PANEL_GAP_SED='s/panelBox.set_position(topX, topY);/panelBox.set_position(topX, topY + 3); \/\/ spectre-desktop: top-gap/'

# Find the Just Perfection API.js (user install preferred, then system).
find_jp_api() {
    local f
    for f in "$HOME/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib/API.js" \
             /usr/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib/API.js; do
        [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }
    done
    return 1
}

patch_panel_corners() {
    local api
    api="$(find_jp_api || true)"
    if [ -z "$api" ]; then
        log_warn "Just Perfection API.js not found; cannot patch panel corners"
        return 0
    fi
    if [ "$DRY_RUN" = 1 ]; then
        echo "would ensure panel top-gap patch in $api"
        return 0
    fi
    if grep -q "$PANEL_GAP_MARKER" "$api" 2>/dev/null; then
        log_ok "panel top-gap patch already present"
        return 0
    fi
    if [ -w "$api" ]; then
        sed -i "$PANEL_GAP_SED" "$api" && log_ok "patched panel top-gap in $api" \
            || log_warn "could not patch $api"
    elif command -v sudo >/dev/null 2>&1; then
        sudo sed -i "$PANEL_GAP_SED" "$api" && log_ok "patched panel top-gap in $api (sudo)" \
            || log_warn "could not patch $api (sudo)"
    else
        log_warn "$api not writable and sudo unavailable; cannot patch panel corners"
    fi
}

check_panel_corners() {
    local api
    api="$(find_jp_api || true)"
    if [ -z "$api" ]; then
        log_warn "Just Perfection API.js not found; skipping panel corner check"
        return 0
    fi
    if grep -q "$PANEL_GAP_MARKER" "$api" 2>/dev/null; then
        return 0
    fi
    log_err "panel top-gap patch missing from $api"
    return 1
}

# --- Panel frosted + rounded (Blur My Shell) ----------------------------------
# Blur My Shell's panel effect overrides the theme's #panel background and, with
# corner-radius 0 (its default), forces square corners -- which is why the top
# bar renders rectangular even though the Orchis theme sets border-radius: 9999px.
# To keep the frosted look AND rounded corners, override-background must be true
# and corner-radius a large pill value. The schema lives inside the extension, so
# warn-and-skip when blur-my-shell is not installed.
BLUR_PANEL_SCHEMA="org.gnome.shell.extensions.blur-my-shell.panel"
BLUR_PANEL_RADIUS="9999"

blur_panel_available() {
    gsettings list-keys "$BLUR_PANEL_SCHEMA" >/dev/null 2>&1
}

apply_panel_blur() {
    if ! blur_panel_available; then
        log_warn "blur-my-shell panel schema unavailable; skipping panel blur"
        return 0
    fi
    if [ "$DRY_RUN" = 1 ]; then
        echo "would set blur panel override-background=true corner-radius=$BLUR_PANEL_RADIUS"
        return 0
    fi
    if gsettings set "$BLUR_PANEL_SCHEMA" override-background true 2>/dev/null \
       && gsettings set "$BLUR_PANEL_SCHEMA" corner-radius "$BLUR_PANEL_RADIUS" 2>/dev/null; then
        log_ok "blur panel: frosted + rounded (corner-radius=$BLUR_PANEL_RADIUS)"
    else
        log_warn "could not set blur panel frosted/rounded"
    fi
}

check_panel_blur() {
    blur_panel_available || return 0
    local drift=0 have
    have="$(gnorm "$(gget "$BLUR_PANEL_SCHEMA" override-background)")"
    [ "$have" = "true" ] || { log_err "drift: blur panel override-background = '${have:-unset}' (want 'true')"; drift=$((drift + 1)); }
    have="$(gnorm "$(gget "$BLUR_PANEL_SCHEMA" corner-radius)")"
    [ "$have" = "$BLUR_PANEL_RADIUS" ] || { log_err "drift: blur panel corner-radius = '${have:-unset}' (want '$BLUR_PANEL_RADIUS')"; drift=$((drift + 1)); }
    return "$([ "$drift" -eq 0 ] && echo 0 || echo 1)"
}

# --- Commands ---------------------------------------------------------------
apply_baseline() {
    local spec schema key want
    for spec in "${BASELINE[@]}"; do
        IFS='|' read -r schema key want <<< "$spec"
        if [ "$DRY_RUN" = 1 ]; then
            echo "would set ${schema} ${key} = ${want}"
            continue
        fi
        if gsettings set "$schema" "$key" "$want" 2>/dev/null; then
            log_ok "${key} = ${want}"
        else
            log_warn "skipped ${schema} ${key} (schema or key unavailable)"
        fi
    done
}

status_baseline() {
    local spec schema key want have drift=0
    echo -e "${BLUE}GNOME baseline:${NC}"
    for spec in "${BASELINE[@]}"; do
        IFS='|' read -r schema key want <<< "$spec"
        have="$(gnorm "$(gget "$schema" "$key")")"
        if [ -z "$have" ]; then
            printf '  %-22s %s\n' "$key" "(unavailable)"
            drift=$((drift + 1))
        elif [ "$have" = "$want" ]; then
            printf '  %-22s %s\n' "$key" "$have"
        else
            printf '  %-22s %s (want %s)\n' "$key" "$have" "$want"
            drift=$((drift + 1))
        fi
    done
    echo -e "${BLUE}Extensions:${NC}"
    local cur
    cur="$(gget org.gnome.shell enabled-extensions)"
    for spec in "${GNOME_EXTENSIONS[@]}"; do
        case "$cur" in
            *"'$spec'"*) printf '  %-22s enabled\n' "${spec%%@*}" ;;
            *)           printf '  %-22s missing\n' "${spec%%@*}"; drift=$((drift + 1)) ;;
        esac
    done
    if [ "$drift" -eq 0 ]; then
        log_ok "baseline matches (0 drift)"
    else
        log_warn "${drift} item(s) differ from baseline"
    fi
}

check_baseline() {
    local spec schema key want have drift=0
    for spec in "${BASELINE[@]}"; do
        IFS='|' read -r schema key want <<< "$spec"
        have="$(gnorm "$(gget "$schema" "$key")")"
        if [ "$have" != "$want" ]; then
            log_err "drift: ${key} = '${have:-unset}' (want '${want}')"
            drift=$((drift + 1))
        fi
    done
    return "$([ "$drift" -eq 0 ] && echo 0 || echo 1)"
}

apply_extensions() {
    local list="" e
    for e in "${GNOME_EXTENSIONS[@]}"; do
        list="${list:+$list, }'$e'"
    done
    list="[$list]"
    if [ "$DRY_RUN" = 1 ]; then
        echo "would enable ${#GNOME_EXTENSIONS[@]} extensions"
        return 0
    fi
    if gsettings set org.gnome.shell enabled-extensions "$list" 2>/dev/null; then
        log_ok "enabled ${#GNOME_EXTENSIONS[@]} extensions"
    else
        log_warn "could not write enabled-extensions"
    fi
}

check_extensions() {
    local cur e drift=0
    cur="$(gget org.gnome.shell enabled-extensions)"
    for e in "${GNOME_EXTENSIONS[@]}"; do
        case "$cur" in
            *"'$e'"*) ;;
            *) log_err "extension not enabled: $e"; drift=$((drift + 1)) ;;
        esac
    done
    return "$([ "$drift" -eq 0 ] && echo 0 || echo 1)"
}

check_dock() {
    [ -d "$DASH_TO_DOCK_SCHEMA_DIR" ] || return 0
    local drift=0
    local have want schema key
    for spec in "multi-monitor|true" "dock-fixed|false" "autohide|true" "intellihide|false"; do
        key="${spec%%|*}"; want="${spec#*|}"
        have="$(GSETTINGS_SCHEMA_DIR="$DASH_TO_DOCK_SCHEMA_DIR" gsettings get org.gnome.shell.extensions.dash-to-dock "$key" 2>/dev/null || true)"
        case "$have" in
            \'*) have="${have#\'}"; have="${have%\'}";;
            *)   have="${have#* }";;
        esac
        if [ -z "$have" ]; then
            log_err "dock setting unreadable: $key"
            drift=$((drift + 1))
        elif [ "$have" != "$want" ]; then
            log_err "drift: dock $key = '${have}' (want '${want}')"
            drift=$((drift + 1))
        fi
    done
    return "$([ "$drift" -eq 0 ] && echo 0 || echo 1)"
}

check_dock_pins() {
    [ -d "$DASH_TO_DOCK_SCHEMA_DIR" ] || return 0
    local list="$ROOT/scripts/dock-launchers.list"
    [ -f "$list" ] || return 0
    local resolved current drift=0 id entry
    resolved="$(bash "$ROOT/scripts/resolve-launchers.sh" "$list" 2>/dev/null || true)"
    [ -n "$resolved" ] || return 0
    current="$(gget org.gnome.shell favorite-apps)"
    # Normalize: strip brackets, quotes, spaces
    current="${current#[}"; current="${current%]}"
    current="$(printf '%s' "$current" | tr -d " '")"
    local IFS=','
    for entry in $resolved; do
        id="${entry#applications:}"
        case ",$current," in
            *",$id",*) ;;
            *) log_err "dock favorite missing: $id"; drift=$((drift + 1)) ;;
        esac
    done
    return "$([ "$drift" -eq 0 ] && echo 0 || echo 1)"
}

apply_autostart() {
    local name src dest
    [ "$DRY_RUN" = 1 ] || mkdir -p "$HOME/.config/autostart"
    for name in "${PLASMA_ONLY_AUTOSTART[@]}"; do
        src="$AUTOSTART_DIR/$name.desktop"
        dest="$HOME/.config/autostart/$name.desktop"
        if [ ! -f "$src" ]; then
            log_warn "no system entry: $src"
            continue
        fi
        if [ "$DRY_RUN" = 1 ]; then
            echo "would scope $name out of GNOME"
            continue
        fi
        sed -e '/^NotShowIn=/d' -e '/^X-GNOME-Autostart-enabled=/d' "$src" > "$dest"
        printf 'NotShowIn=GNOME;\nX-GNOME-Autostart-enabled=false\n' >> "$dest"
        log_ok "$name -> Plasma only"
    done
}

check_autostart() {
    local name dest drift=0
    for name in "${PLASMA_ONLY_AUTOSTART[@]}"; do
        dest="$HOME/.config/autostart/$name.desktop"
        if ! grep -qx 'NotShowIn=GNOME;' "$dest" 2>/dev/null; then
            log_err "autostart not scoped: $name"
            drift=$((drift + 1))
        fi
    done
    return "$([ "$drift" -eq 0 ] && echo 0 || echo 1)"
}

apply_flatpak() {
    if ! command -v flatpak >/dev/null 2>&1; then
        log_warn "flatpak not installed; skipping"
        return 0
    fi

    local theme_src cursor_src
    theme_src="$(find_theme Orchis-Dark || true)"
    cursor_src="$(find_icon Bibata-Modern-Ice || true)"

    if [ "$DRY_RUN" = 1 ]; then
        echo "would mirror theme/cursor into \$HOME/.local/share and set Flatpak overrides"
        return 0
    fi

    if [ -n "$theme_src" ]; then
        mkdir -p "$HOME/.local/share/themes"
        [ -d "$HOME/.local/share/themes/Orchis-Dark" ] \
            || cp -a "$theme_src" "$HOME/.local/share/themes/"
        flatpak override --user --filesystem="$HOME/.local/share/themes/Orchis-Dark:ro" || true
        log_ok "flatpak: Orchis-Dark shared"
    else
        log_warn "Orchis-Dark theme not found; Flatpak theme not shared"
    fi

    if [ -n "$cursor_src" ]; then
        mkdir -p "$HOME/.local/share/icons"
        [ -d "$HOME/.local/share/icons/Bibata-Modern-Ice" ] \
            || cp -a "$cursor_src" "$HOME/.local/share/icons/"
        flatpak override --user --filesystem="$HOME/.local/share/icons/Bibata-Modern-Ice:ro" || true
        log_ok "flatpak: Bibata cursor shared"
    else
        log_warn "Bibata-Modern-Ice cursor not found; Flatpak cursor not shared"
    fi

    if [ -d "$HOME/.local/share/icons/FairyWren_Dark" ]; then
        flatpak override --user --filesystem="$HOME/.local/share/icons/FairyWren_Dark:ro" || true
        log_ok "flatpak: FairyWren icons shared"
    fi

    flatpak override --user --env=GTK_THEME=Orchis-Dark || true
    flatpak override --user --env=XCURSOR_THEME=Bibata-Modern-Ice || true
    flatpak override --user --env=XCURSOR_SIZE=24 || true
    flatpak override --user --env="XCURSOR_PATH=$HOME/.local/share/icons:/usr/share/icons" || true
    log_ok "flatpak: environment set"
}

apply_wallpaper() {
    if [ ! -f "$WALLPAPER_SRC" ]; then
        log_warn "vendored wallpaper missing: $WALLPAPER_SRC"
        return 0
    fi
    if [ "$DRY_RUN" = 1 ]; then
        echo "would install wallpaper to $WALLPAPER_DIR/$WALLPAPER_NAME"
        return 0
    fi
    mkdir -p "$WALLPAPER_DIR"
    cp -f "$WALLPAPER_SRC" "$WALLPAPER_DIR/$WALLPAPER_NAME"
    local uri="file://$WALLPAPER_DIR/$WALLPAPER_NAME"
    gsettings set org.gnome.desktop.background picture-uri "$uri" 2>/dev/null || true
    gsettings set org.gnome.desktop.background picture-uri-dark "$uri" 2>/dev/null || true
    gsettings set org.gnome.desktop.background picture-options zoom 2>/dev/null || true
    gsettings set org.gnome.desktop.screensaver picture-uri "$uri" 2>/dev/null || true
    log_ok "wallpaper set"
}

DASH_TO_DOCK_SCHEMA_DIR="$HOME/.local/share/gnome-shell/extensions/dash-to-dock@micxgx.gmail.com/schemas"

apply_clipboard_hygiene() {
    if [ "$DRY_RUN" = 1 ]; then
        echo "would prune clipboard utilities from dock favorites/autostart"
        return 0
    fi
    # Remove wl-clipboard-based entries from GNOME dock favorites
    local favs
    favs="$(gget org.gnome.shell favorite-apps 2>/dev/null || true)"
    if [ -n "$favs" ]; then
        local cleaned="$favs"
        for pat in wl-clipboard wl-copy wl-paste clipman parcellite gpaste; do
            cleaned="$(printf '%s' "$cleaned" | sed -E "s/['\"][^'\"]*${pat}[^'\"]*['\"][, ]*//g")"
        done
        if [ "$cleaned" != "$favs" ]; then
            gsettings set org.gnome.shell favorite-apps "$cleaned" 2>/dev/null || true
            log_ok "pruned clipboard utilities from dock favorites"
        fi
    fi
    # Remove clipboard autostart entries that respawn
    for f in "$HOME/.config/autostart"/*.desktop; do
        [ -f "$f" ] || continue
        if grep -qiE 'wl-clipboard|wl-copy|clipman|parcellite|gpaste' "$f"; then
            rm -f "$f"
            log_ok "removed clipboard autostart: $(basename "$f")"
        fi
    done
}

apply_dock() {
    if [ ! -d "$DASH_TO_DOCK_SCHEMA_DIR" ]; then
        log_warn "dash-to-dock not installed; skipping dock tuning"
        return 0
    fi
    if [ "$DRY_RUN" = 1 ]; then
        echo "would enable dash-to-dock hover autohide + multi-monitor"
        return 0
    fi
    GSETTINGS_SCHEMA_DIR="$DASH_TO_DOCK_SCHEMA_DIR" gsettings set org.gnome.shell.extensions.dash-to-dock autohide true 2>/dev/null || true
    GSETTINGS_SCHEMA_DIR="$DASH_TO_DOCK_SCHEMA_DIR" gsettings set org.gnome.shell.extensions.dash-to-dock intellihide false 2>/dev/null || true
    GSETTINGS_SCHEMA_DIR="$DASH_TO_DOCK_SCHEMA_DIR" gsettings set org.gnome.shell.extensions.dash-to-dock dock-fixed false 2>/dev/null || true
    # Multi-monitor: show the dock (and therefore running/unpinned apps) on
    # every monitor instead of only the primary, so the taskbar is available
    # on each screen rather than split across monitors.
    GSETTINGS_SCHEMA_DIR="$DASH_TO_DOCK_SCHEMA_DIR" gsettings set org.gnome.shell.extensions.dash-to-dock multi-monitor true 2>/dev/null || true
    log_ok "dash-to-dock: hover autohide + multi-monitor enabled"
}

apply_dock_pins() {
    local list="$ROOT/scripts/dock-launchers.list"
    [ -f "$list" ] || { log_warn "no dock-launchers.list; skipping dock pins"; return 0; }
    if [ "$DRY_RUN" = 1 ]; then
        echo "would sync dock-launchers.list to GNOME dock favorites"
        return 0
    fi
    # Resolve the pinned list (dedupes, skips missing .desktop files).
    local resolved
    resolved="$(bash "$ROOT/scripts/resolve-launchers.sh" "$list" 2>/dev/null || true)"
    [ -n "$resolved" ] || { log_warn "no dock launchers resolved; skipping dock favorites"; return 0; }
    # Convert "applications:id1,applications:id2" to gsettings array "['id1','id2']"
    local favs="" id entry first=1
    local IFS=','
    for entry in $resolved; do
        id="${entry#applications:}"
        if [ $first -eq 1 ]; then
            favs="['$id'"
            first=0
        else
            favs="$favs, '$id'"
        fi
    done
    favs="$favs]"
    gsettings set org.gnome.shell favorite-apps "$favs" 2>/dev/null || true
    local count
    count="$(printf '%s' "$resolved" | tr ',' '\n' | wc -l)"
    log_ok "dock favorites synced ($count pinned apps)"
}

apply_lock_shortcut() {
    # GNOME 51's screen lock (org.gnome.Shell.ScreenShield) is only created when
    # LoginManager.canLock() returns true, which requires org.gnome.DisplayManager
    # on the system bus. SDDM does not provide that service, so the native lock
    # is unavailable under SDDM. Switching to GDM (gdm.service) restores it.
    # As a belt-and-suspenders fallback, bind Super+L to loginctl lock-session,
    # which works once GDM is the display manager.
    if [ "$DRY_RUN" = 1 ]; then
        echo "would bind Super+L to 'loginctl lock-session' (custom GNOME shortcut)"
        return 0
    fi
    local path="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/"
    gsettings set org.gnome.settings-daemon.plugins.media-keys screensaver "[]" 2>/dev/null || true
    gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings "['$path']" 2>/dev/null || true
    gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$path" name "Lock Screen" 2>/dev/null || true
    gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$path" binding "<Super>l" 2>/dev/null || true
    gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$path" command "loginctl lock-session" 2>/dev/null || true
    log_ok "Super+L bound to loginctl lock-session (requires GDM as display manager)"
}

check_lock_shortcut() {
    local path="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/"
    local cur binding cmd
    cur="$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings 2>/dev/null || true)"
    case "$cur" in
        *"$path"*) ;;
        *) log_err "lock shortcut not registered"; return 1 ;;
    esac
    binding="$(gsettings get "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$path" binding 2>/dev/null || true)"
    cmd="$(gsettings get "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$path" command 2>/dev/null || true)"
    binding="${binding#\'}"; binding="${binding%\'}"
    cmd="${cmd#\'}"; cmd="${cmd%\'}"
    if [ "$binding" != "<Super>l" ]; then
        log_err "lock shortcut binding drift: '$binding' (want '<Super>l')"
        return 1
    fi
    if [ "$cmd" != "loginctl lock-session" ]; then
        log_err "lock shortcut command drift: '$cmd' (want 'loginctl lock-session')"
        return 1
    fi
    return 0
}

apply_all() {
    apply_baseline
    apply_extensions
    apply_autostart
    apply_flatpak
    patch_panel_corners
    apply_panel_blur
    apply_wallpaper
    apply_clipboard_hygiene
    apply_dock
    apply_dock_pins
    apply_lock_shortcut
}

usage() {
    echo -e "${BLUE}spectre-desktop GNOME Manager${NC}"
    echo "========================="
    echo ""
    echo "Usage: $0 [command] [--dry-run]"
    echo ""
    echo "Commands:"
    echo "  status       - Show current values vs baseline (default)"
    echo "  apply        - Apply the full GNOME baseline"
    echo "  check        - Exit non-zero on drift, change nothing"
    echo "  baseline     - Apply the gsettings baseline only"
    echo "  extensions   - Enable the curated extension set"
    echo "  autostart    - Scope KDE-only autostart entries to Plasma"
    echo "  flatpak      - Mirror theme/cursor into \$HOME, set Flatpak overrides"
    echo "  wallpaper    - Install the vendored wallpaper and set it"
    echo ""
    echo "Environment:"
    echo "  DRY_RUN=1      - Print actions without changing anything"
    echo "  AUTOSTART_DIR= - System autostart dir (default /etc/xdg/autostart)"
    echo ""
    echo "Examples:"
    echo "  $0 status"
    echo "  $0 apply --dry-run"
    echo "  $0 check"
}

# --- Dispatch ---------------------------------------------------------------
ARGS=()
for a in "$@"; do
    case "$a" in
        --dry-run) DRY_RUN=1 ;;
        *) ARGS+=("$a") ;;
    esac
done
cmd="${ARGS[0]:-status}"

case "$cmd" in
    status|st)   status_baseline ;;
    apply|ap)    apply_all ;;
    check|ck)
        rc=0
        check_baseline   || rc=1
        check_extensions || rc=1
        check_autostart  || rc=1
        check_dock       || rc=1
        check_dock_pins  || rc=1
        check_lock_shortcut || rc=1
        check_panel_corners || rc=1
        check_panel_blur || rc=1
        if [ "$rc" -eq 0 ]; then log_ok "GNOME baseline matches"; else log_err "GNOME baseline drift detected"; fi
        exit "$rc"
        ;;
    baseline)    apply_baseline ;;
    extensions)  apply_extensions ;;
    autostart)   apply_autostart ;;
    flatpak)     apply_flatpak ;;
    wallpaper)   apply_wallpaper ;;
    help|-h|--help) usage ;;
    *)           usage ;;
esac
