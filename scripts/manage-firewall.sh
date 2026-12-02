#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-firewall.sh
# Manage FirewallD rules (zone, services, ports) shared across GNOME and Plasma.
#
# Rules are applied via `firewall-cmd --permanent` followed by `firewall-cmd --reload`.
# Warns and skips if firewall-cmd is not available or the user lacks root/sudo.
# Usage: ./scripts/manage-firewall.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-firewall.conf"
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
        echo -e "${YELLOW}note:${NC} firewall changes require root (no passwordless sudo), skipping"
    fi
}

# fw_cmd <args...>: run firewall-cmd with sudo if needed
fw_cmd() {
    if [ -n "$SUDO" ]; then
        "$SUDO" firewall-cmd "$@"
    else
        firewall-cmd "$@"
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
    echo -e "${BLUE}Firewall Status${NC}"
    echo "================"
    if ! command -v firewall-cmd >/dev/null 2>&1; then
        echo -e "${YELLOW}note: firewall-cmd not installed, skipping${NC}"
        echo "================"
        return 0
    fi
    detect_sudo
    local zone services ports
    zone="$(fw_cmd --get-default-zone 2>/dev/null || echo "(unavailable)")"
    services="$(fw_cmd --list-services 2>/dev/null || echo "")"
    ports="$(fw_cmd --list-ports 2>/dev/null || echo "")"
    echo -e "  Default zone: $zone"
    echo -e "  Services: ${services:-none}"
    echo -e "  Ports: ${ports:-none}"
    echo "================"
}

apply_firewall() {
    if ! command -v firewall-cmd >/dev/null 2>&1; then
        echo -e "${YELLOW}note: firewall-cmd not installed, skipping${NC}"
        return 0
    fi
    detect_sudo
    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        return 0
    fi

    echo -e "${YELLOW}Applying FirewallD rules...${NC}"
    local zone want key

    # Set default zone
    zone="$(section_value zone default)"
    if [ -n "$zone" ]; then
        if [ "$DRY_RUN" = 1 ]; then
            echo "would set default zone to $zone"
        else
            fw_cmd --set-default-zone="$zone" 2>/dev/null || \
                echo -e "${YELLOW}note:${NC} failed to set default zone to $zone"
        fi
    fi

    # Add services
    for key in $(section_keys services); do
        want="$(section_value services "$key")"
        if [ "$want" = "true" ]; then
            if [ "$DRY_RUN" = 1 ]; then
                echo "would add service $key (permanent)"
            else
                fw_cmd --add-service="$key" --permanent 2>/dev/null || \
                    echo -e "${YELLOW}note:${NC} failed to add service $key"
            fi
        fi
    done

    # Add ports
    for key in $(section_keys ports); do
        want="$(section_value ports "$key")"
        if [ "$want" = "true" ]; then
            if [ "$DRY_RUN" = 1 ]; then
                echo "would add port $key (permanent)"
            else
                fw_cmd --add-port="$key" --permanent 2>/dev/null || \
                    echo -e "${YELLOW}note:${NC} failed to add port $key"
            fi
        fi
    done

    # Reload
    if [ "$DRY_RUN" != 1 ]; then
        fw_cmd --reload 2>/dev/null || \
            echo -e "${YELLOW}note:${NC} failed to reload firewall"
    fi

    echo -e "${GREEN}Firewall applied${NC}"
}

check_firewall() {
    if ! command -v firewall-cmd >/dev/null 2>&1; then
        echo -e "${YELLOW}note: firewall-cmd not installed, skipping check${NC}"
        return 0
    fi
    detect_sudo
    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        echo -e "${YELLOW}note: firewall checks require root, skipping${NC}"
        return 0
    fi

    local drifted=0
    local zone want live key

    # Check default zone
    zone="$(section_value zone default)"
    if [ -n "$zone" ]; then
        live="$(fw_cmd --get-default-zone 2>/dev/null || echo "")"
        if [ "$live" != "$zone" ]; then
            echo -e "${RED}drift${NC}: default zone=$live (applied: $zone)"
            drifted=1
        fi
    fi

    # Check services
    local live_services
    live_services="$(fw_cmd --list-services 2>/dev/null || echo "")"
    for key in $(section_keys services); do
        want="$(section_value services "$key")"
        if [ "$want" = "true" ]; then
            if ! echo "$live_services" | grep -qw "$key"; then
                echo -e "${RED}drift${NC}: service $key not enabled (applied: true)"
                drifted=1
            fi
        fi
    done

    # Check ports
    local live_ports
    live_ports="$(fw_cmd --list-ports 2>/dev/null || echo "")"
    for key in $(section_keys ports); do
        want="$(section_value ports "$key")"
        if [ "$want" = "true" ]; then
            if ! echo "$live_ports" | grep -qw "$key"; then
                echo -e "${RED}drift${NC}: port $key not enabled (applied: true)"
                drifted=1
            fi
        fi
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Firewall matches baseline${NC}"
    else
        echo -e "${RED}Firewall drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_firewall
        ;;
    check)
        check_firewall
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Firewall Manager${NC}"
        echo "================================="
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current FirewallD state (zone, services, ports)"
        echo "  apply   - Apply FirewallD rules from config/applied-firewall.conf"
        echo "  check   - Report drift between live firewall state and baseline"
        ;;
esac
