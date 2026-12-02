#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-cross-desktop.sh
# Keep GNOME and Plasma consistent: one wallpaper, one theme mode, one set of
# defaults shared across both desktops.
#
# Warns and skips if the vendored wallpaper is absent (never dies).
# Usage: ./scripts/manage-cross-desktop.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-cross-desktop.conf"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# shellcheck source=../config/applied-cross-desktop.conf
. "$APPLIED"

# --- Helpers -----------------------------------------------------------------

# read_applied <key>: return the value of <key> from the applied conf
read_applied() {
    local key="$1"
    grep "^${key}=" "$APPLIED" 2>/dev/null | head -1 | cut -d= -f2-
}

# vendored wallpaper absolute path
vendored_wallpaper() {
    printf '%s/%s' "$ROOT" "$WALLPAPER_SRC"
}

# canonical wallpaper absolute path (GNOME background dir)
canonical_wallpaper() {
    printf '%s/%s' "$WALLPAPER_CANON_DIR" "$WALLPAPER_NAME"
}

# Plasma wallpaper path (symlink target)
plasma_wallpaper() {
    printf '%s/%s' "$WALLPAPER_PLASMA_DIR" "$WALLPAPER_NAME"
}

# --- Commands ----------------------------------------------------------------

show_status() {
    echo -e "${BLUE}Cross-Desktop Status${NC}"
    echo "====================="
    local canon plasma vendored gnome_scheme plasma_lnf
    canon="$(canonical_wallpaper)"
    plasma="$(plasma_wallpaper)"
    vendored="$(vendored_wallpaper)"
    echo -e "  Canonical wallpaper: $canon"
    echo -e "  Plasma wallpaper:    $plasma"
    echo -e "  Vendored source:     $vendored"
    if [ -f "$canon" ]; then
        echo -e "  Canonical present:   ${GREEN}yes${NC}"
    else
        echo -e "  Canonical present:   ${RED}no${NC}"
    fi
    if [ -f "$plasma" ] || [ -L "$plasma" ]; then
        echo -e "  Plasma synced:       ${GREEN}yes${NC}"
    else
        echo -e "  Plasma synced:       ${RED}no${NC}"
    fi
    if [ -f "$vendored" ]; then
        echo -e "  Vendored source:     ${GREEN}present${NC}"
    else
        echo -e "  Vendored source:     ${RED}missing${NC}"
    fi
    gnome_scheme="$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null || echo "(unavailable)")"
    plasma_lnf="$(kreadconfig6 --file kdeglobals --group KDE --key DefaultDarkLookAndFeel 2>/dev/null || echo "(unavailable)")"
    echo -e "  GNOME color-scheme:  $gnome_scheme"
    echo -e "  Plasma dark LNF:     $plasma_lnf"
    echo "====================="
}

apply_wallpaper() {
    local vendored canon plasma
    vendored="$(vendored_wallpaper)"
    canon="$(canonical_wallpaper)"
    plasma="$(plasma_wallpaper)"

    if [ ! -f "$vendored" ]; then
        echo -e "${YELLOW}note: vendored wallpaper missing: $vendored${NC}"
        echo -e "${YELLOW}note: cross-desktop wallpaper sync skipped${NC}"
        return 0
    fi

    if [ "$DRY_RUN" = 1 ]; then
        echo "would install wallpaper to $canon"
        echo "would sync Plasma wallpaper to $plasma"
        return 0
    fi

    echo -e "${YELLOW}Syncing cross-desktop wallpaper...${NC}"

    # Install to canonical GNOME location
    mkdir -p "$WALLPAPER_CANON_DIR"
    cp -f "$vendored" "$canon"

    # Symlink into Plasma's wallpaper dir (one source of truth)
    mkdir -p "$WALLPAPER_PLASMA_DIR"
    if [ -L "$plasma" ] || [ -f "$plasma" ]; then
        rm -f "$plasma"
    fi
    ln -sf "$canon" "$plasma"

    # Set wallpaper on both desktops (non-fatal if a session daemon is absent)
    local uri
    uri="file://$canon"
    gsettings set org.gnome.desktop.background picture-uri "$uri" 2>/dev/null || true
    gsettings set org.gnome.desktop.background picture-uri-dark "$uri" 2>/dev/null || true
    gsettings set org.gnome.desktop.background picture-options zoom 2>/dev/null || true
    gsettings set org.gnome.desktop.screensaver picture-uri "$uri" 2>/dev/null || true
    plasma-apply-wallpaperimage "$plasma" 2>/dev/null || \
        say_note "plasma-apply-wallpaperimage unavailable (set wallpaper via Desktop right-click)"

    echo -e "${GREEN}Cross-desktop applied${NC}"
}

say_note() { echo -e "${YELLOW}note:${NC} $*"; }

check_wallpaper() {
    local vendored canon plasma drifted=0
    vendored="$(vendored_wallpaper)"
    canon="$(canonical_wallpaper)"
    plasma="$(plasma_wallpaper)"

    if [ ! -f "$vendored" ]; then
        echo -e "${YELLOW}note: vendored wallpaper missing, skipping wallpaper check${NC}"
        return 0
    fi

    if [ ! -f "$canon" ]; then
        echo -e "${RED}drift${NC}: canonical wallpaper missing at $canon"
        drifted=1
    fi

    if [ ! -f "$plasma" ] && [ ! -L "$plasma" ]; then
        echo -e "${RED}drift${NC}: Plasma wallpaper not synced at $plasma"
        drifted=1
    elif [ -L "$plasma" ]; then
        local target
        target="$(readlink "$plasma")"
        if [ "$target" != "$canon" ]; then
            echo -e "${RED}drift${NC}: Plasma wallpaper symlink -> $target (want $canon)"
            drifted=1
        fi
    fi

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Wallpaper matches cross-desktop baseline${NC}"
    else
        echo -e "${RED}Wallpaper drifted from cross-desktop baseline${NC}"
        return 1
    fi
}

check_theme() {
    local gnome_scheme plasma_dark_lnf drifted=0
    gnome_scheme="$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null || true)"
    plasma_dark_lnf="$(kreadconfig6 --file kdeglobals --group KDE --key DefaultDarkLookAndFeel 2>/dev/null || true)"

    # GNOME prefer-dark <-> Plasma Orchis-dark; prefer-light <-> Plasma Orchis
    local want_plasma
    case "$gnome_scheme" in
        *"$GNOME_DARK_SCHEMA"*)  want_plasma="$PLASMA_DARK_LNF" ;;
        *"$GNOME_LIGHT_SCHEMA"*) want_plasma="$PLASMA_LIGHT_LNF" ;;
        *)                       want_plasma="(unavailable)" ;;
    esac

    if [ "$want_plasma" = "(unavailable)" ]; then
        echo -e "${YELLOW}note: cannot determine GNOME color-scheme, skipping theme check${NC}"
        return 0
    fi

    if [ "$plasma_dark_lnf" != "$want_plasma" ]; then
        echo -e "${RED}drift${NC}: GNOME color-scheme=$gnome_scheme but Plasma DefaultDarkLookAndFeel=$plasma_dark_lnf (want $want_plasma)"
        drifted=1
    fi

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Theme matches cross-desktop baseline${NC}"
    else
        echo -e "${RED}Theme drifted from cross-desktop baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_wallpaper
        ;;
    check)
        check_wallpaper
        check_theme
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Cross-Desktop Manager${NC}"
        echo "====================================="
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show cross-desktop consistency state"
        echo "  apply   - Sync wallpaper to canonical location for both desktops"
        echo "  check   - Report drift between GNOME and Plasma settings"
        ;;
esac
