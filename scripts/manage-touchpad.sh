#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-touchpad.sh
# Manage touchpad / libinput pointer settings.
#
# Warns and skips if kcm_touchpadrc is absent (touchpad not configured).
# Usage: ./scripts/manage-touchpad.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-inputdevices.conf"
TOUCHPADRC="$HOME/.config/kcm_touchpadrc"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# read_applied <key>: return the value of <key> from config/applied-inputdevices.conf [Touchpad]
read_applied() {
    local key="$1"
    grep "^${key}=" "$APPLIED" 2>/dev/null | head -1 | cut -d= -f2-
}

show_status() {
    echo -e "${BLUE}Touchpad Status${NC}"
    echo "=================="
    local key val
    for key in TapToClick NaturalScroll MiddleClickPaste DisableWhileTyping; do
        val="$(kreadconfig6 --file kcm_touchpadrc --group Touchpad --key "$key" 2>/dev/null || echo "unset")"
        echo -e "  $key: $val"
    done
    echo "=================="
}

apply_touchpad() {
    if [ ! -f "$TOUCHPADRC" ]; then
        echo -e "${YELLOW}note: $TOUCHPADRC absent - touchpad not configured, skipping${NC}"
        return 0
    fi

    echo -e "${YELLOW}Applying touchpad settings...${NC}"
    local key val
    for key in TapToClick NaturalScroll MiddleClickPaste DisableWhileTyping; do
        val="$(read_applied "$key")"
        if [ -n "$val" ]; then
            if [ "$DRY_RUN" = 1 ]; then
                echo "would set kcm_touchpadrc Touchpad $key = $val"
                continue
            fi
            kwriteconfig6 --file kcm_touchpadrc --group Touchpad --key "$key" "$val"
        fi
    done
    echo -e "${GREEN}Touchpad applied${NC}"
}

check_touchpad() {
    if [ ! -f "$TOUCHPADRC" ]; then
        echo -e "${YELLOW}note: $TOUCHPADRC absent - touchpad not configured, skipping${NC}"
        return 0
    fi

    local key live want drifted=0
    for key in TapToClick NaturalScroll MiddleClickPaste DisableWhileTyping; do
        live="$(kreadconfig6 --file kcm_touchpadrc --group Touchpad --key "$key" 2>/dev/null || echo "unset")"
        want="$(read_applied "$key")"
        if [ "$live" != "$want" ]; then
            echo -e "${RED}drift${NC}: $key=$live (applied: $want)"
            drifted=1
        fi
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Touchpad matches baseline${NC}"
    else
        echo -e "${RED}Touchpad drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_touchpad
        ;;
    check)
        check_touchpad
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Touchpad Manager${NC}"
        echo "================================"
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current touchpad settings"
        echo "  apply   - Apply touchpad settings from config/applied-inputdevices.conf"
        echo "  check   - Report drift between live config and baseline"
        ;;
esac
