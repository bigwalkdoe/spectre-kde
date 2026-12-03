#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-fail2ban.sh
# Manage Fail2ban intrusion prevention configuration shared across GNOME and Plasma.
#
# Jails are defined in /etc/fail2ban/jail.local via fail2ban-client config,
# then reloaded. Requires root/sudo; warns and skips if fail2ban-client is
# not installed or the user lacks root access.
# Usage: ./scripts/manage-fail2ban.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-fail2ban.conf"
JAIL_CONF="${JAIL_CONF:-/etc/fail2ban/jail.local}"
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
        F2B="fail2ban-client"
    elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        SUDO="sudo"
        F2B="sudo fail2ban-client"
    else
        SUDO=""
        F2B="fail2ban-client"
        echo -e "${YELLOW}note:${NC} Fail2ban changes require root (no passwordless sudo), skipping"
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

# jail_sections: list all [jail-name] sections except [jail] (global defaults)
jail_sections() {
    awk '/^\[/ { gsub(/[\[\]]/, ""); if ($0 != "jail") print }' "$APPLIED" 2>/dev/null
}

# fail2ban_value <jail> <key>: read current value of <key> for <jail>
fail2ban_value() {
    local jail="$1" key="$2"
    if [ -n "$SUDO" ]; then
        sudo fail2ban-client get "$jail" "$key" 2>/dev/null || true
    else
        fail2ban-client get "$jail" "$key" 2>/dev/null || true
    fi
}

# fail2ban_get <jail> <key>: read current value (check_fail2ban context, SUDO already verified)
fail2ban_get() {
    local jail="$1" key="$2"
    if [ -n "$SUDO" ]; then
        sudo fail2ban-client get "$jail" "$key" 2>/dev/null || true
    else
        fail2ban-client get "$jail" "$key" 2>/dev/null || true
    fi
}

# --- Commands ----------------------------------------------------------------

show_status() {
    echo -e "${BLUE}Fail2ban Status${NC}"
    echo "==============="
    if ! command -v fail2ban-client >/dev/null 2>&1; then
        echo -e "${YELLOW}note: fail2ban-client not installed, skipping${NC}"
        echo "==============="
        return 0
    fi
    detect_sudo
    local jails active
    jails="$(jail_sections)"
    if [ -n "$SUDO" ]; then
        active="$(sudo fail2ban-client status 2>/dev/null || true)"
    else
        active="$(fail2ban-client status 2>/dev/null || true)"
    fi
    echo -e "  Configured jails:"
    if [ -z "$jails" ]; then
        echo -e "    (none)"
    else
        for jail in $jails; do
            echo -e "    $jail"
        done
    fi
    echo -e "  Active jails:"
    if [ -z "$active" ]; then
        echo -e "    (none or fail2ban not running)"
    else
        echo "$active" | while IFS= read -r line; do
            echo -e "    $line"
        done
    fi
    echo "==============="
}

apply_fail2ban() {
    if ! command -v fail2ban-client >/dev/null 2>&1; then
        echo -e "${YELLOW}note: fail2ban-client not installed, skipping${NC}"
        return 0
    fi
    detect_sudo
    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        return 0
    fi

    echo -e "${YELLOW}Applying Fail2ban configuration...${NC}"

    local jail key want tmpfile
    tmpfile="$(mktemp)"

    # Global [jail] defaults
    local backend enabled
    backend="$(section_value jail backend)"
    enabled="$(section_value jail enabled)"

    if [ "$DRY_RUN" = 1 ]; then
        [ -n "$backend" ] && echo "would set [jail] backend = $backend"
        [ -n "$enabled" ] && echo "would set [jail] enabled = $enabled"
    else
        [ -n "$backend" ] && echo "backend = $backend" >> "$tmpfile"
        [ -n "$enabled" ] && echo "enabled = $enabled" >> "$tmpfile"
        echo "" >> "$tmpfile"
    fi

    # Each jail section
    for jail in $(jail_sections); do
        if [ "$DRY_RUN" = 1 ]; then
            echo "would create jail [$jail]"
            for key in $(section_keys "$jail"); do
                want="$(section_value "$jail" "$key")"
                [ -z "$want" ] && continue
                echo "would set [$jail] $key = $want"
            done
            continue
        fi

        echo "[${jail}]" >> "$tmpfile"
        for key in $(section_keys "$jail"); do
            want="$(section_value "$jail" "$key")"
            [ -z "$want" ] && continue
            echo "$key = $want" >> "$tmpfile"
        done
        echo "" >> "$tmpfile"
    done

    if [ "$DRY_RUN" != 1 ]; then
        # Install the jail config
        "$SUDO" cp "$tmpfile" "$JAIL_CONF" 2>/dev/null || \
            echo -e "${YELLOW}note:${NC} failed to write $JAIL_CONF"

        # Reload fail2ban
        if [ -n "$SUDO" ]; then
            sudo fail2ban-client reload 2>/dev/null || \
                echo -e "${YELLOW}note:${NC} failed to reload fail2ban (may need initial start)"
        else
            fail2ban-client reload 2>/dev/null || \
                echo -e "${YELLOW}note:${NC} failed to reload fail2ban (may need initial start)"
        fi

        rm -f "$tmpfile"
    fi

    echo -e "${GREEN}Fail2ban applied${NC}"
}

check_fail2ban() {
    if ! command -v fail2ban-client >/dev/null 2>&1; then
        echo -e "${YELLOW}note: fail2ban-client not installed, skipping check${NC}"
        return 0
    fi
    detect_sudo
    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        echo -e "${YELLOW}note: Fail2ban checks require root, skipping${NC}"
        return 0
    fi

    local drifted=0
    local jail key want live

    # Check each configured jail is active
    for jail in $(jail_sections); do
        jail_status="$(fail2ban-client status "$jail" 2>&1)"
        jail_rc=$?
        if [ $jail_rc -ne 0 ]; then
            echo -e "${RED}drift${NC}: Fail2ban jail $jail not active (rc=$jail_rc: $jail_status)"
            drifted=1
            continue
        fi

        # Check key parameters
        for key in $(section_keys "$jail"); do
            want="$(section_value "$jail" "$key")"
            [ -z "$want" ] && continue
            case "$key" in
                enabled|backend|logpath|filter|port)
                    # These can be queried via fail2ban-client get
                    live="$(fail2ban_get "$jail" "$key")"
                    if [ -z "$live" ]; then
                        echo -e "${RED}drift${NC}: Fail2ban [$jail] $key not set (applied: $want)"
                        drifted=1
                    elif [ "$live" != "$want" ]; then
                        echo -e "${RED}drift${NC}: Fail2ban [$jail] $key=$live (applied: $want)"
                        drifted=1
                    fi
                    ;;
                maxretry|bantime|findtime)
                    live="$(fail2ban_get "$jail" "$key")"
                    if [ -z "$live" ]; then
                        echo -e "${RED}drift${NC}: Fail2ban [$jail] $key not set (applied: $want)"
                        drifted=1
                    elif [ "$live" != "$want" ]; then
                        echo -e "${RED}drift${NC}: Fail2ban [$jail] $key=$live (applied: $want)"
                        drifted=1
                    fi
                    ;;
            esac
        done
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Fail2ban matches baseline${NC}"
    else
        echo -e "${RED}Fail2ban drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_fail2ban
        ;;
    check)
        check_fail2ban
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Fail2ban Manager${NC}"
        echo "================================="
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current Fail2ban jails and status"
        echo "  apply   - Apply Fail2ban configuration from config/applied-fail2ban.conf"
        echo "  check   - Report drift between live Fail2ban state and baseline"
        ;;
esac
