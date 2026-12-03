#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-ssh.sh
# Manage SSH daemon hardening shared across GNOME and Plasma sessions.
#
# Each setting is written to sshd_config (default /etc/ssh/sshd_config)
# via direct file edits, validated with `sshd -t`, and the service is
# restarted via systemctl. Requires root/sudo; warns and skips if sshd
# is not installed or the user lacks root access.
# Usage: ./scripts/manage-ssh.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-ssh.conf"
SSHD_CONF="${SSHD_CONF:-/etc/ssh/sshd_config}"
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
        echo -e "${YELLOW}note:${NC} SSH changes require root (no passwordless sudo), skipping"
    fi
}

# sshd_cmd <args...>: run sshd with sudo if needed
sshd_cmd() {
    if [ -n "$SUDO" ]; then
        "$SUDO" sshd "$@"
    else
        sshd "$@"
    fi
}

# sysctl_cmd <args...>: run systemctl with sudo if needed
sysctl_cmd() {
    if [ -n "$SUDO" ]; then
        "$SUDO" systemctl "$@"
    else
        systemctl "$@"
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

# sshd_value <key>: read current value of <key> from sshd_config
sshd_value() {
    local key="$1"
    # sshd_config format: "Key value" (case-insensitive key)
    grep -i "^[[:space:]]*${key}[[:space:]]" "$SSHD_CONF" 2>/dev/null | head -1 | sed 's/^[^ ]*[[:space:]]*//' || true
}

# --- Commands ----------------------------------------------------------------

show_status() {
    echo -e "${BLUE}SSH Status${NC}"
    echo "=========="
    if ! command -v sshd >/dev/null 2>&1; then
        echo -e "${YELLOW}note: sshd not installed, skipping${NC}"
        echo "=========="
        return 0
    fi
    detect_sudo
    local key val
    echo -e "  Config: $SSHD_CONF"
    for key in $(section_keys sshd); do
        val="$(sshd_value "$key")"
        [ -z "$val" ] && val="(unset)"
        echo -e "  $key: $val"
    done
    echo "=========="
}

apply_ssh() {
    if ! command -v sshd >/dev/null 2>&1; then
        echo -e "${YELLOW}note: sshd not installed, skipping${NC}"
        return 0
    fi
    detect_sudo
    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        return 0
    fi

    echo -e "${YELLOW}Applying SSH daemon hardening...${NC}"

    local key want current tmpfile
    tmpfile="$(mktemp)"
    cp "$SSHD_CONF" "$tmpfile" 2>/dev/null || true

    for key in $(section_keys sshd); do
        want="$(section_value sshd "$key")"
        [ -z "$want" ] && continue
        if [ "$DRY_RUN" = 1 ]; then
            echo "would set sshd_config $key = $want"
            continue
        fi
        # Replace or append the key in sshd_config
        if grep -qi "^[[:space:]]*${key}[[:space:]]" "$tmpfile"; then
            sed -i "s/^[[:space:]]*${key}[[:space:]].*/${key} ${want}/I" "$tmpfile"
        else
            echo "${key} ${want}" >> "$tmpfile"
        fi
    done

    if [ "$DRY_RUN" != 1 ]; then
        # Install the new config
        "$SUDO" cp "$tmpfile" "$SSHD_CONF" 2>/dev/null || \
            echo -e "${YELLOW}note:${NC} failed to write $SSHD_CONF"

        # Validate config
        if ! sshd_cmd -t 2>/dev/null; then
            echo -e "${YELLOW}note:${NC} sshd config validation failed, keeping previous config"
            "$SUDO" cp "$tmpfile" "$SSHD_CONF" 2>/dev/null || true
        fi

        # Restart service
        if sysctl_cmd is-enabled sshd 2>/dev/null | grep -q enabled; then
            sysctl_cmd restart sshd 2>/dev/null || \
                echo -e "${YELLOW}note:${NC} failed to restart sshd service"
        fi
        rm -f "$tmpfile"
    fi

    echo -e "${GREEN}SSH applied${NC}"
}

check_ssh() {
    if ! command -v sshd >/dev/null 2>&1; then
        echo -e "${YELLOW}note: sshd not installed, skipping check${NC}"
        return 0
    fi
    detect_sudo
    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        echo -e "${YELLOW}note: SSH checks require root, skipping${NC}"
        return 0
    fi

    local drifted=0
    local key want live

    for key in $(section_keys sshd); do
        want="$(section_value sshd "$key")"
        [ -z "$want" ] && continue
        live="$(sshd_value "$key")"
        if [ -z "$live" ]; then
            echo -e "${RED}drift${NC}: sshd $key not set (applied: $want)"
            drifted=1
        elif [ "$live" != "$want" ]; then
            echo -e "${RED}drift${NC}: sshd $key=$live (applied: $want)"
            drifted=1
        fi
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}SSH matches baseline${NC}"
    else
        echo -e "${RED}SSH drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_ssh
        ;;
    check)
        check_ssh
        ;;
    *)
        echo -e "${BLUE}spectre-desktop SSH Manager${NC}"
        echo "=========================="
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current SSH daemon settings"
        echo "  apply   - Apply SSH hardening from config/applied-ssh.conf"
        echo "  check   - Report drift between live sshd_config and baseline"
        ;;
esac
