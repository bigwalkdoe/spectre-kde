#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-dolphin.sh
# Manage Dolphin file manager view settings.
#
# Warns and skips if dolphinrc is absent (Dolphin not installed).
# Usage: ./scripts/manage-dolphin.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-dolphinrc.conf"
DOLPHINRC="$HOME/.config/dolphinrc"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# read_applied <key>: return the value of <key> from config/applied-dolphinrc.conf [General]
read_applied() {
    local key="$1"
    grep "^${key}=" "$APPLIED" 2>/dev/null | head -1 | cut -d= -f2-
}

show_status() {
    echo -e "${BLUE}Dolphin Status${NC}"
    echo "================"
    local key val
    for key in ViewMode ShowHiddenFiles SortBy LocationBar Previews ShowDetailsPanel; do
        val="$(kreadconfig6 --file dolphinrc --group General --key "$key" 2>/dev/null || echo "unset")"
        echo -e "  $key: $val"
    done
    echo "================"
}

apply_dolphin() {
    if [ ! -f "$DOLPHINRC" ]; then
        echo -e "${YELLOW}note: $DOLPHINRC absent - Dolphin may not be installed, skipping${NC}"
        return 0
    fi

    echo -e "${YELLOW}Applying Dolphin settings...${NC}"
    local key val
    for key in ViewMode ShowHiddenFiles SortBy LocationBar Previews ShowDetailsPanel; do
        val="$(read_applied "$key")"
        if [ -n "$val" ]; then
            if [ "$DRY_RUN" = 1 ]; then
                echo "would set dolphinrc General $key = $val"
                continue
            fi
            kwriteconfig6 --file dolphinrc --group General --key "$key" "$val"
        fi
    done
    echo -e "${GREEN}Dolphin applied${NC}"
}

check_dolphin() {
    if [ ! -f "$DOLPHINRC" ]; then
        echo -e "${YELLOW}note: $DOLPHINRC absent - Dolphin may not be installed, skipping${NC}"
        return 0
    fi

    local key live want drifted=0
    for key in ViewMode ShowHiddenFiles SortBy LocationBar Previews ShowDetailsPanel; do
        live="$(kreadconfig6 --file dolphinrc --group General --key "$key" 2>/dev/null || echo "unset")"
        want="$(read_applied "$key")"
        if [ "$live" != "$want" ]; then
            echo -e "${RED}drift${NC}: $key=$live (applied: $want)"
            drifted=1
        fi
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Dolphin matches baseline${NC}"
    else
        echo -e "${RED}Dolphin drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_dolphin
        ;;
    check)
        check_dolphin
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Dolphin Manager${NC}"
        echo "================================"
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current Dolphin settings"
        echo "  apply   - Apply Dolphin settings from config/applied-dolphinrc.conf"
        echo "  check   - Report drift between live config and baseline"
        ;;
esac
