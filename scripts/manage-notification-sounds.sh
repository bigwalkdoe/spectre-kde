#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-notification-sounds.sh
# Manage notification sound theme and enable/disable settings.
#
# Warns and skips if eventscansrc is absent (sound system not configured).
# Usage: ./scripts/manage-notification-sounds.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-notificationsounds.conf"
EVENTSRC="$HOME/.config/eventscansrc"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# read_applied <key>: return the value of <key> from config/applied-notificationsounds.conf [EventSounds]
read_applied() {
    local key="$1"
    grep "^${key}=" "$APPLIED" 2>/dev/null | head -1 | cut -d= -f2-
}

show_status() {
    echo -e "${BLUE}Notification Sounds Status${NC}"
    echo "=========================="
    local key val
    for key in EnableSounds Theme; do
        val="$(kreadconfig6 --file eventscansrc --group EventSounds --key "$key" 2>/dev/null || echo "unset")"
        echo -e "  $key: $val"
    done
    echo "=========================="
}

apply_sounds() {
    if [ ! -f "$EVENTSRC" ]; then
        echo -e "${YELLOW}note: $EVENTSRC absent - event sound system not configured, skipping${NC}"
        return 0
    fi

    echo -e "${YELLOW}Applying notification sounds...${NC}"
    local key val
    for key in EnableSounds Theme; do
        val="$(read_applied "$key")"
        if [ -n "$val" ]; then
            if [ "$DRY_RUN" = 1 ]; then
                echo "would set eventscansrc EventSounds $key = $val"
                continue
            fi
            kwriteconfig6 --file eventscansrc --group EventSounds --key "$key" "$val"
        fi
    done
    echo -e "${GREEN}Notification sounds applied${NC}"
}

check_sounds() {
    if [ ! -f "$EVENTSRC" ]; then
        echo -e "${YELLOW}note: $EVENTSRC absent - event sound system not configured, skipping${NC}"
        return 0
    fi

    local key live want drifted=0
    for key in EnableSounds Theme; do
        live="$(kreadconfig6 --file eventscansrc --group EventSounds --key "$key" 2>/dev/null || echo "unset")"
        want="$(read_applied "$key")"
        if [ "$live" != "$want" ]; then
            echo -e "${RED}drift${NC}: $key=$live (applied: $want)"
            drifted=1
        fi
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Notification sounds matches baseline${NC}"
    else
        echo -e "${RED}Notification sounds drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_sounds
        ;;
    check)
        check_sounds
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Notification Sounds Manager${NC}"
        echo "==========================================="
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current notification sound settings"
        echo "  apply   - Apply notification sound settings from config/applied-notificationsounds.conf"
        echo "  check   - Report drift between live config and baseline"
        ;;
esac
