#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-kwin-effects.sh
# Manage KWin desktop effects granularity (blur, fade, dim, zoom, etc.).
#
# Warns and skips if kwinrc is absent (KWin not running).
# Triggers qdbus6 KWin reconfiguration after applying.
# Usage: ./scripts/manage-kwin-effects.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-kwineffects.conf"
KWINRC="$HOME/.config/kwinrc"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# read_applied <key>: return the value of <key> from config/applied-kwineffects.conf [Plugins]
read_applied() {
    local key="$1"
    grep "^${key}=" "$APPLIED" 2>/dev/null | head -1 | cut -d= -f2-
}

show_status() {
    echo -e "${BLUE}KWin Effects Status${NC}"
    echo "===================="
    local key val
    for key in blurEnabled fadeEnabled dimEnabled zoomEnabled glideEnabled scaleEnabled; do
        val="$(kreadconfig6 --file kwinrc --group Plugins --key "$key" 2>/dev/null || echo "unset")"
        echo -e "  $key: $val"
    done
    echo "===================="
}

apply_effects() {
    if [ ! -f "$KWINRC" ]; then
        echo -e "${YELLOW}note: $KWINRC absent - KWin not configured, skipping${NC}"
        return 0
    fi

    echo -e "${YELLOW}Applying KWin effects...${NC}"
    local key val
    for key in blurEnabled fadeEnabled dimEnabled zoomEnabled glideEnabled scaleEnabled; do
        val="$(read_applied "$key")"
        if [ -n "$val" ]; then
            if [ "$DRY_RUN" = 1 ]; then
                echo "would set kwinrc Plugins $key = $val"
                continue
            fi
            kwriteconfig6 --file kwinrc --group Plugins --key "$key" "$val"
        fi
    done
    if [ "$DRY_RUN" != 1 ]; then
        # Reconfigure KWin so effect changes take effect (non-fatal if unavailable)
        qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure 2>/dev/null || true
    fi
    echo -e "${GREEN}Effects applied${NC}"
}

check_effects() {
    if [ ! -f "$KWINRC" ]; then
        echo -e "${YELLOW}note: $KWINRC absent - KWin not configured, skipping${NC}"
        return 0
    fi

    local key live want drifted=0
    for key in blurEnabled fadeEnabled dimEnabled zoomEnabled glideEnabled scaleEnabled; do
        live="$(kreadconfig6 --file kwinrc --group Plugins --key "$key" 2>/dev/null || echo "unset")"
        want="$(read_applied "$key")"
        if [ "$live" != "$want" ]; then
            echo -e "${RED}drift${NC}: $key=$live (applied: $want)"
            drifted=1
        fi
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Effects matches baseline${NC}"
    else
        echo -e "${RED}Effects drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_effects
        ;;
    check)
        check_effects
        ;;
    *)
        echo -e "${BLUE}spectre-desktop KWin Effects Manager${NC}"
        echo "===================================="
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current desktop effects"
        echo "  apply   - Apply effect settings from config/applied-kwineffects.conf"
        echo "  check   - Report drift between live config and baseline"
        ;;
esac
