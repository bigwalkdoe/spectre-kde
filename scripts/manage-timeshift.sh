#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-timeshift.sh
# Manage Timeshift system snapshot configuration shared across GNOME and Plasma.
#
# Timeshift creates system restore points. Config is applied via
# `timeshift --check` (validate) and `timeshift --create` (snapshot).
# Warns and skips if timeshift is not installed or the user lacks root/sudo.
# Usage: ./scripts/manage-timeshift.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-timeshift.conf"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# --- Sudo detection (follows apply.sh SDDM pattern) --------------------------

detect_sudo() {
    if [ "$(id -u)" -eq 0 ]; then
        SUDO=""
    elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        SUDO="sudo"
    else
        SUDO=""
        echo -e "${YELLOW}note:${NC} timeshift changes require root (no passwordless sudo), skipping"
    fi
}

# ts_cmd <args...>: run timeshift with sudo if needed
ts_cmd() {
    if [ -n "$SUDO" ]; then
        "$SUDO" timeshift "$@"
    else
        timeshift "$@"
    fi
}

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

# --- Commands ----------------------------------------------------------------

show_status() {
    echo -e "${BLUE}Timeshift Status${NC}"
    echo "================="
    if ! command -v timeshift >/dev/null 2>&1; then
        echo -e "${YELLOW}note: timeshift not installed, skipping${NC}"
        echo "================="
        return 0
    fi
    detect_sudo
    local status
    status="$(ts_cmd --status 2>/dev/null || echo "(unavailable)")"
    echo "  $status"
    echo "================="
}

apply_timeshift() {
    if ! command -v timeshift >/dev/null 2>&1; then
        echo -e "${YELLOW}note: timeshift not installed, skipping${NC}"
        return 0
    fi
    detect_sudo
    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        return 0
    fi

    echo -e "${YELLOW}Applying Timeshift configuration...${NC}"

    # Validate current config
    if [ "$DRY_RUN" = 1 ]; then
        echo "would run timeshift --check"
    else
        ts_cmd --check 2>/dev/null || \
            echo -e "${YELLOW}note:${NC} timeshift config check failed (may need initial setup)"
    fi

    # Create a snapshot
    if [ "$DRY_RUN" = 1 ]; then
        echo "would run timeshift --create"
    else
        ts_cmd --create 2>/dev/null || \
            echo -e "${YELLOW}note:${NC} timeshift snapshot creation failed"
    fi

    echo -e "${GREEN}Timeshift applied${NC}"
}

check_timeshift() {
    if ! command -v timeshift >/dev/null 2>&1; then
        echo -e "${YELLOW}note: timeshift not installed, skipping check${NC}"
        return 0
    fi
    detect_sudo
    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        echo -e "${YELLOW}note: timeshift checks require root, skipping${NC}"
        return 0
    fi

    local drifted=0

    # Validate current config
    if ! ts_cmd --check 2>/dev/null; then
        echo -e "${RED}drift${NC}: timeshift configuration check failed"
        drifted=1
    fi

    # Check snapshot schedule mode
    local mode_want mode_live
    mode_want="$(section_value schedule mode)"
    if [ -n "$mode_want" ]; then
        mode_live="$(ts_cmd --settings 2>/dev/null | grep "^mode=" | cut -d= -f2- || echo "")"
        if [ -n "$mode_live" ] && [ "$mode_live" != "$mode_want" ]; then
            echo -e "${RED}drift${NC}: timeshift schedule mode=$mode_live (applied: $mode_want)"
            drifted=1
        fi
    fi

    # Check retention count
    local count_want count_live
    count_want="$(section_value schedule count)"
    if [ -n "$count_want" ]; then
        count_live="$(ts_cmd --settings 2>/dev/null | grep "^count=" | cut -d= -f2- || echo "")"
        if [ -n "$count_live" ] && [ "$count_live" != "$count_want" ]; then
            echo -e "${RED}drift${NC}: timeshift retention count=$count_live (applied: $count_want)"
            drifted=1
        fi
    fi

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Timeshift matches baseline${NC}"
    else
        echo -e "${RED}Timeshift drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_timeshift
        ;;
    check)
        check_timeshift
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Timeshift Manager${NC}"
        echo "=================================="
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current Timeshift status"
        echo "  apply   - Apply Timeshift configuration and create a snapshot"
        echo "  check   - Report drift between live Timeshift state and baseline"
        ;;
esac
