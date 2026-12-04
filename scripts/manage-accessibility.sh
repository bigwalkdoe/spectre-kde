#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-accessibility.sh
# Manage accessibility settings shared across GNOME and Plasma.
#
# GNOME values are written via gsettings; Plasma values via kwriteconfig6.
# Each entry warns and skips if its schema/tool is unavailable on the target.
# Usage: ./scripts/manage-accessibility.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-accessibility.conf"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# --- Helpers -----------------------------------------------------------------

# section_value <section> <key>: return the value of <key> under [section]
# from config/applied-accessibility.conf. <key> is the full identity used in
# the config: "schema|key" for GNOME and "file|group|key" for Plasma. Matching
# only the final key would never find these lines.
section_value() {
    local section="$1" key="$2"
    awk -v sec="[$section]" -v k="$key" '
        $0 == sec { insec=1; next }
        /^\[/     { insec=0 }
        insec && index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }
    ' "$APPLIED" 2>/dev/null
}

# gnorm: normalize a gsettings output read from stdin (strip quotes and type prefix)
gnorm() {
    local v
    v="$(cat)"
    v="$(printf '%s' "$v" | sed -e "s/^'//" -e "s/'$//")"
    case "$v" in
        [a-z]*' '*) v="${v#* }" ;;
    esac
    printf '%s\n' "$v"
}

# have_tool <tool>: 0 if the tool exists
have_tool() { command -v "$1" >/dev/null 2>&1; }

# --- GNOME -------------------------------------------------------------------

# GNOME settings: schema|key pairs managed by this script
GNOME_SETTINGS="
org.gnome.desktop.a11y.interface|high-contrast
org.gnome.desktop.interface|text-scaling-factor
org.gnome.desktop.a11y.applications|screen-reader-enabled
"

gnome_status() {
    local schema key raw val
    while IFS='|' read -r schema key; do
        [ -z "$schema" ] && continue
        raw="$(gsettings get "$schema" "$key" 2>/dev/null || true)"
        val="$(printf '%s' "$raw" | gnorm)"
        [ -z "$val" ] && val="(unavailable)"
        echo -e "  [$schema] $key: $val"
    done <<< "$GNOME_SETTINGS"
}

gnome_apply() {
    local schema key want
    while IFS='|' read -r schema key; do
        [ -z "$schema" ] && continue
        want="$(section_value GNOME "$schema|$key")"
        [ -z "$want" ] && continue
        if [ "$DRY_RUN" = 1 ]; then
            echo "would set gsettings $schema $key = $want"
            continue
        fi
        gsettings set "$schema" "$key" "$want" 2>/dev/null || \
            echo -e "${YELLOW}note:${NC} skipped $schema $key (schema/key unavailable)"
    done <<< "$GNOME_SETTINGS"
}

gnome_check() {
    local schema key live want drifted=0
    while IFS='|' read -r schema key; do
        [ -z "$schema" ] && continue
        raw="$(gsettings get "$schema" "$key" 2>/dev/null || true)"
        live="$(printf '%s' "$raw" | gnorm)"
        [ -z "$live" ] && live="(unavailable)"
        want="$(section_value GNOME "$schema|$key")"
        [ -z "$want" ] && continue
        if [ "$live" = "(unavailable)" ]; then
            echo -e "${YELLOW}note:${NC} $schema $key unavailable, skipping check"
            continue
        fi
        if [ "$live" != "$want" ]; then
            echo -e "${RED}drift${NC}: [$schema] $key=$live (applied: $want)"
            drifted=1
        fi
    done <<< "$GNOME_SETTINGS"
    return "$([ "$drifted" -eq 0 ] && echo 0 || echo 1)"
}

# --- Plasma ------------------------------------------------------------------

# Plasma settings: file|group|key triples managed by this script
PLASMA_SETTINGS="
kdeglobals|Accessibility|Enabled
kdeglobals|Accessibility|Contrast
"

plasma_status() {
    local file group key val
    while IFS='|' read -r file group key; do
        [ -z "$file" ] && continue
        val="$(kreadconfig6 --file "$file" --group "$group" --key "$key" 2>/dev/null || echo "(unavailable)")"
        echo -e "  [$file] [$group] $key: $val"
    done <<< "$PLASMA_SETTINGS"
}

plasma_apply() {
    local file group key want
    while IFS='|' read -r file group key; do
        [ -z "$file" ] && continue
        want="$(section_value Plasma "$file|$group|$key")"
        [ -z "$want" ] && continue
        if [ "$DRY_RUN" = 1 ]; then
            echo "would set kwriteconfig6 $file $group $key = $want"
            continue
        fi
        kwriteconfig6 --file "$file" --group "$group" --key "$key" "$want" 2>/dev/null || \
            echo -e "${YELLOW}note:${NC} skipped $file $group $key (tool unavailable)"
    done <<< "$PLASMA_SETTINGS"
}

plasma_check() {
    local file group key live want drifted=0
    while IFS='|' read -r file group key; do
        [ -z "$file" ] && continue
        live="$(kreadconfig6 --file "$file" --group "$group" --key "$key" 2>/dev/null || echo "(unavailable)")"
        want="$(section_value Plasma "$file|$group|$key")"
        [ -z "$want" ] && continue
        if [ "$live" = "(unavailable)" ]; then
            echo -e "${YELLOW}note:${NC} $file $group $key unavailable, skipping check"
            continue
        fi
        if [ "$live" != "$want" ]; then
            echo -e "${RED}drift${NC}: [$file] [$group] $key=$live (applied: $want)"
            drifted=1
        fi
    done <<< "$PLASMA_SETTINGS"
    return "$([ "$drifted" -eq 0 ] && echo 0 || echo 1)"
}

# --- Commands ----------------------------------------------------------------

show_status() {
    echo -e "${BLUE}Accessibility Status${NC}"
    echo "===================="
    echo "  GNOME:"
    gnome_status
    echo "  Plasma:"
    plasma_status
    echo "===================="
}

apply_accessibility() {
    if have_tool gsettings; then
        echo -e "${YELLOW}Applying GNOME accessibility settings...${NC}"
        gnome_apply || true
    else
        echo -e "${YELLOW}note: gsettings not installed - GNOME accessibility skipped${NC}"
    fi

    if have_tool kwriteconfig6; then
        echo -e "${YELLOW}Applying Plasma accessibility settings...${NC}"
        plasma_apply || true
    else
        echo -e "${YELLOW}note: kwriteconfig6 not installed - Plasma accessibility skipped${NC}"
    fi

    echo -e "${GREEN}Accessibility applied${NC}"
    return 0
}

check_accessibility() {
    local drifted=0

    if have_tool gsettings; then
        gnome_check || drifted=1
    else
        echo -e "${YELLOW}note: gsettings not installed - GNOME accessibility check skipped${NC}"
    fi

    if have_tool kwriteconfig6; then
        plasma_check || drifted=1
    else
        echo -e "${YELLOW}note: kwriteconfig6 not installed - Plasma accessibility check skipped${NC}"
    fi

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Accessibility matches baseline${NC}"
    else
        echo -e "${RED}Accessibility drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_accessibility
        ;;
    check)
        check_accessibility
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Accessibility Manager${NC}"
        echo "====================================="
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current accessibility settings (GNOME + Plasma)"
        echo "  apply   - Apply accessibility settings from config/applied-accessibility.conf"
        echo "  check   - Report drift between live config and baseline"
        ;;
esac
