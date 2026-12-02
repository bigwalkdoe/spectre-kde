#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-flatpak.sh
# Manage Flatpak sandbox permissions per application.
#
# Each [app-id] section in config/applied-flatpak-permissions.conf lists
# sandbox permissions applied via `flatpak override --user --<type>=<value> <app-id>`.
#
# Warns and skips if flatpak is not installed or an app is not installed.
# Usage: ./scripts/manage-flatpak.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-flatpak-permissions.conf"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# --- Helpers -----------------------------------------------------------------

# section_keys <section>: list all keys under [section] in the applied conf
section_keys() {
    local section="$1"
    awk -v sec="[$section]" '
        $0 == sec { insec=1; next }
        /^\[/     { insec=0 }
        insec && /=/ { sub("=.*", ""); print }
    ' "$APPLIED" 2>/dev/null
}

# section_value <section> <key>: return the value of <key> under [section]
section_value() {
    local section="$1" key="$2"
    awk -v sec="[$section]" -v k="^${key}=" '
        $0 == sec { insec=1; next }
        /^\[/     { insec=0 }
        insec && $0 ~ k { sub(k, ""); print; exit }
    ' "$APPLIED" 2>/dev/null
}

# app_sections: list all [app-id] sections in the applied conf
app_sections() {
    awk '/^\[/ { gsub(/[\[\]]/, ""); print }' "$APPLIED" 2>/dev/null
}

# flatpak_permissions <app-id>: output current permissions as "type=value" lines,
# one per line, using flatpak info --show-permissions
flatpak_permissions() {
    local app="$1"
    flatpak info --show-permissions "$app" 2>/dev/null | tr ',' '\n' | sed 's/^,//' | grep '=' || true
}

# --- Commands ----------------------------------------------------------------

show_status() {
    echo -e "${BLUE}Flatpak Permissions Status${NC}"
    echo "=========================="
    if ! command -v flatpak >/dev/null 2>&1; then
        echo -e "${YELLOW}note: flatpak not installed, skipping${NC}"
        echo "=========================="
        return 0
    fi
    local app key val perms
    for app in $(app_sections); do
        echo -e "  ${BLUE}$app${NC}"
        perms="$(flatpak_permissions "$app" || true)"
        if [ -z "$perms" ]; then
            echo -e "    (no permissions reported - app may not be installed)"
        else
            while IFS= read -r perm; do
                [ -z "$perm" ] && continue
                key="${perm%%=*}"
                val="${perm#*=}"
                echo -e "    $key: $val"
            done <<< "$perms"
        fi
    done
    echo "=========================="
}

apply_flatpak() {
    if ! command -v flatpak >/dev/null 2>&1; then
        echo -e "${YELLOW}note: flatpak not installed, skipping${NC}"
        return 0
    fi

    echo -e "${YELLOW}Applying Flatpak sandbox permissions...${NC}"
    local app key val
    for app in $(app_sections); do
        for key in $(section_keys "$app"); do
            val="$(section_value "$app" "$key")"
            [ -z "$val" ] && continue
            if [ "$DRY_RUN" = 1 ]; then
                echo "would override --user --$key=$val $app"
                continue
            fi
            flatpak override --user --"$key"="$val" "$app" 2>/dev/null || \
                echo -e "${YELLOW}note:${NC} skipped $app --$key=$val (app or permission unavailable)"
        done
    done
    echo -e "${GREEN}Flatpak applied${NC}"
}

check_flatpak() {
    if ! command -v flatpak >/dev/null 2>&1; then
        echo -e "${YELLOW}note: flatpak not installed, skipping check${NC}"
        return 0
    fi

    local app key want live drifted=0
    for app in $(app_sections); do
        # Check if app is installed
        if ! flatpak list --app --columns=application 2>/dev/null | grep -qx "$app"; then
            echo -e "${YELLOW}note:${NC} $app not installed, skipping check"
            continue
        fi
        for key in $(section_keys "$app"); do
            want="$(section_value "$app" "$key")"
            [ -z "$want" ] && continue
            live="$(flatpak info --show-permissions "$app" 2>/dev/null | tr ',' '\n' | grep "^${key}=" | head -1 | cut -d= -f2- || true)"
            if [ -z "$live" ]; then
                echo -e "${RED}drift${NC}: $app $key not set (applied: $want)"
                drifted=1
            elif [ "$live" != "$want" ]; then
                echo -e "${RED}drift${NC}: $app $key=$live (applied: $want)"
                drifted=1
            fi
        done
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Flatpak matches baseline${NC}"
    else
        echo -e "${RED}Flatpak drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_flatpak
        ;;
    check)
        check_flatpak
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Flatpak Permissions Manager${NC}"
        echo "============================================="
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current Flatpak sandbox permissions per app"
        echo "  apply   - Apply Flatpak permissions from config/applied-flatpak-permissions.conf"
        echo "  check   - Report drift between live permissions and baseline"
        ;;
esac
