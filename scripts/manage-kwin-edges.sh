#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-kwin-edges.sh
# Manage KWin screen edges / corners (hot corner actions).
#
# Warns and skips if kwinrc is absent (KWin not running).
# Triggers qdbus6 KWin reconfiguration after applying.
# Usage: ./scripts/manage-kwin-edges.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-kwinedges.conf"
KWINRC="$HOME/.config/kwinrc"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# read_applied <key>: return the value of <key> from config/applied-kwinedges.conf [ScreenEdges]
read_applied() {
    local key="$1"
    grep "^${key}=" "$APPLIED" 2>/dev/null | head -1 | cut -d= -f2-
}

show_status() {
    echo -e "${BLUE}KWin Screen Edges Status${NC}"
    echo "========================"
    local key val
    for key in TopLeft TopRight BottomLeft BottomRight; do
        val="$(kreadconfig6 --file kwinrc --group ScreenEdges --key "$key" 2>/dev/null || echo "unset")"
        echo -e "  $key: $val"
    done
    echo "========================"
}

apply_edges() {
    if [ ! -f "$KWINRC" ]; then
        echo -e "${YELLOW}note: $KWINRC absent - KWin not configured, skipping${NC}"
        return 0
    fi

    echo -e "${YELLOW}Applying KWin screen edges...${NC}"
    local key val
    for key in TopLeft TopRight BottomLeft BottomRight; do
        val="$(read_applied "$key")"
        if [ -n "$val" ]; then
            if [ "$DRY_RUN" = 1 ]; then
                echo "would set kwinrc ScreenEdges $key = $val"
                continue
            fi
            kwriteconfig6 --file kwinrc --group ScreenEdges --key "$key" "$val"
        fi
    done
    if [ "$DRY_RUN" != 1 ]; then
        # Reconfigure KWin so edge bindings take effect (non-fatal if unavailable)
        qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure 2>/dev/null || true
    fi
    echo -e "${GREEN}Screen edges applied${NC}"
}

check_edges() {
    if [ ! -f "$KWINRC" ]; then
        echo -e "${YELLOW}note: $KWINRC absent - KWin not configured, skipping${NC}"
        return 0
    fi

    local key live want drifted=0
    for key in TopLeft TopRight BottomLeft BottomRight; do
        live="$(kreadconfig6 --file kwinrc --group ScreenEdges --key "$key" 2>/dev/null || echo "unset")"
        want="$(read_applied "$key")"
        if [ "$live" != "$want" ]; then
            echo -e "${RED}drift${NC}: $key=$live (applied: $want)"
            drifted=1
        fi
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Screen edges matches baseline${NC}"
    else
        echo -e "${RED}Screen edges drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_edges
        ;;
    check)
        check_edges
        ;;
    *)
        echo -e "${BLUE}spectre-desktop KWin Screen Edges Manager${NC}"
        echo "========================================"
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current screen edge assignments"
        echo "  apply   - Apply screen edge settings from config/applied-kwinedges.conf"
        echo "  check   - Report drift between live config and baseline"
        ;;
esac
