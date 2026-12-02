#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-konsole.sh
# Manage Konsole terminal profile settings.
#
# Warns and skips if konsolerc is absent (Konsole not installed).
# Usage: ./scripts/manage-konsole.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-konsoleprofile.conf"
KONSOLERC="$HOME/.config/konsolerc"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# read_applied <key>: return the value of <key> from config/applied-konsoleprofile.conf [General]
read_applied() {
    local key="$1"
    grep "^${key}=" "$APPLIED" 2>/dev/null | head -1 | cut -d= -f2-
}

show_status() {
    echo -e "${BLUE}Konsole Status${NC}"
    echo "================"
    local key val
    for key in DefaultProfile TabBarMode Scrollback ColorScheme; do
        val="$(kreadconfig6 --file konsolerc --group General --key "$key" 2>/dev/null || echo "unset")"
        echo -e "  $key: $val"
    done
    echo "================"
}

apply_konsole() {
    if [ ! -f "$KONSOLERC" ]; then
        echo -e "${YELLOW}note: $KONSOLERC absent - Konsole may not be installed, skipping${NC}"
        return 0
    fi

    echo -e "${YELLOW}Applying Konsole settings...${NC}"
    local key val
    for key in DefaultProfile TabBarMode Scrollback ColorScheme; do
        val="$(read_applied "$key")"
        if [ -n "$val" ]; then
            if [ "$DRY_RUN" = 1 ]; then
                echo "would set konsolerc General $key = $val"
                continue
            fi
            kwriteconfig6 --file konsolerc --group General --key "$key" "$val"
        fi
    done
    echo -e "${GREEN}Konsole applied${NC}"
}

check_konsole() {
    if [ ! -f "$KONSOLERC" ]; then
        echo -e "${YELLOW}note: $KONSOLERC absent - Konsole may not be installed, skipping${NC}"
        return 0
    fi

    local key live want drifted=0
    for key in DefaultProfile TabBarMode Scrollback ColorScheme; do
        live="$(kreadconfig6 --file konsolerc --group General --key "$key" 2>/dev/null || echo "unset")"
        want="$(read_applied "$key")"
        if [ "$live" != "$want" ]; then
            echo -e "${RED}drift${NC}: $key=$live (applied: $want)"
            drifted=1
        fi
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Konsole matches baseline${NC}"
    else
        echo -e "${RED}Konsole drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_konsole
        ;;
    check)
        check_konsole
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Konsole Manager${NC}"
        echo "================================"
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current Konsole settings"
        echo "  apply   - Apply Konsole settings from config/applied-konsoleprofile.conf"
        echo "  check   - Report drift between live config and baseline"
        ;;
esac
