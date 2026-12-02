#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-krunner.sh
# Manage KRunner application launcher / search settings.
#
# Warns and skips if krunnerrc is absent (KRunner not installed).
# Usage: ./scripts/manage-krunner.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-krunnerrc.conf"
KRUNNERRC="$HOME/.config/krunnerrc"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# "group|key" pairs managed by this script
MANAGED_KEYS="
Plugins|plasma_runner_services
Plugins|plasma_runner_shell
Plugins|plasma_runner_kickoff
Plugins|plasma_runner_wiki
General|web_shortcuts_enabled
General|launch_history
"

# read_applied <group> <key>: return the value from config/applied-krunnerrc.conf
read_applied() {
    local group="$1" key="$2"
    # match inside [group] section until next [section]
    awk -v g="[$group]" -v k="^${key}=" '
        $0 == g { insec=1; next }
        /^\[/   { insec=0 }
        insec && $0 ~ k { sub(k, ""); print; exit }
    ' "$APPLIED" 2>/dev/null
}

show_status() {
    echo -e "${BLUE}KRunner Status${NC}"
    echo "================"
    local entry group key val
    while IFS='|' read -r group key; do
        [ -z "$group" ] && continue
        val="$(kreadconfig6 --file krunnerrc --group "$group" --key "$key" 2>/dev/null || echo "unset")"
        echo -e "  [$group] $key: $val"
    done <<< "$MANAGED_KEYS"
    echo "================"
}

apply_krunner() {
    if [ ! -f "$KRUNNERRC" ]; then
        echo -e "${YELLOW}note: $KRUNNERRC absent - KRunner may not be installed, skipping${NC}"
        return 0
    fi

    echo -e "${YELLOW}Applying KRunner settings...${NC}"
    local group key val
    while IFS='|' read -r group key; do
        [ -z "$group" ] && continue
        val="$(read_applied "$group" "$key")"
        if [ -n "$val" ]; then
            if [ "$DRY_RUN" = 1 ]; then
                echo "would set krunnerrc [$group] $key = $val"
                continue
            fi
            kwriteconfig6 --file krunnerrc --group "$group" --key "$key" "$val"
        fi
    done <<< "$MANAGED_KEYS"
    echo -e "${GREEN}KRunner applied${NC}"
}

check_krunner() {
    if [ ! -f "$KRUNNERRC" ]; then
        echo -e "${YELLOW}note: $KRUNNERRC absent - KRunner may not be installed, skipping${NC}"
        return 0
    fi

    local entry group key live want drifted=0
    while IFS='|' read -r group key; do
        [ -z "$group" ] && continue
        live="$(kreadconfig6 --file krunnerrc --group "$group" --key "$key" 2>/dev/null || echo "unset")"
        want="$(read_applied "$group" "$key")"
        if [ "$live" != "$want" ]; then
            echo -e "${RED}drift${NC}: [$group] $key=$live (applied: $want)"
            drifted=1
        fi
    done <<< "$MANAGED_KEYS"

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}KRunner matches baseline${NC}"
    else
        echo -e "${RED}KRunner drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_krunner
        ;;
    check)
        check_krunner
        ;;
    *)
        echo -e "${BLUE}spectre-desktop KRunner Manager${NC}"
        echo "================================"
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current KRunner settings"
        echo "  apply   - Apply KRunner settings from config/applied-krunnerrc.conf"
        echo "  check   - Report drift between live config and baseline"
        ;;
esac
