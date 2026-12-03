#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-updates.sh
# Manage automatic security updates shared across GNOME and Plasma sessions.
#
# Configured via unattended-upgrade (Debian/Ubuntu) or dnf-automatic
# (RHEL/Fedora). Requires root/sudo; warns and skips if neither tool is
# installed or the user lacks root access.
# Usage: ./scripts/manage-updates.sh [status|apply|check]

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APPLIED="$ROOT/config/applied-updates.conf"
DRY_RUN="${DRY_RUN:-0}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# --- Detect which update tool is available -----------------------------------

detect_update_tool() {
    if command -v unattended-upgrade >/dev/null 2>&1; then
        UPDATE_TOOL="unattended-upgrade"
        UU_CONF="${UU_CONF:-/etc/apt/apt.conf.d/50unattended-upgrades}"
    elif command -v dnf-automatic >/dev/null 2>&1; then
        UPDATE_TOOL="dnf-automatic"
        UU_CONF="${UU_CONF:-/etc/dnf/automatic.conf}"
    else
        UPDATE_TOOL=""
        UU_CONF=""
    fi
}

# --- Sudo detection (follows apply.sh SDDM pattern) --------------------------

detect_sudo() {
    if [ "$(id -u)" -eq 0 ]; then
        SUDO=""
    elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        SUDO="sudo"
    else
        SUDO=""
        echo -e "${YELLOW}note:${NC} automatic updates require root (no passwordless sudo), skipping"
    fi
}

# uu_cmd <args...>: run update tool with sudo if needed
uu_cmd() {
    if [ -n "$SUDO" ]; then
        "$SUDO" "$UPDATE_TOOL" "$@"
    else
        "$UPDATE_TOOL" "$@"
    fi
}

# sysctl_cmd: wrapper for systemctl with sudo if needed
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

# section_values <section> <key>: return ALL values of <key> under [section]
section_values() {
    local section="$1" key="$2"
    awk -v sec="[$section]" -v k="^${key}=" '
        $0 == sec { insec=1; next }
        /^\[/     { insec=0 }
        insec && $0 ~ k { sub(k, ""); print }
    ' "$APPLIED" 2>/dev/null
}

# uu_value <key>: read current value from unattended-upgrades config
uu_value() {
    local key="$1"
    grep -i "^[[:space:]]*Unattended-Upgrade::${key}[[:space:]]" "$UU_CONF" 2>/dev/null | head -1 | sed 's/^[^"]*"//' | sed 's/".*//' || true
}

# --- Commands ----------------------------------------------------------------

show_status() {
    echo -e "${BLUE}Automatic Updates Status${NC}"
    echo "========================"
    detect_update_tool
    if [ -z "$UPDATE_TOOL" ]; then
        echo -e "${YELLOW}note: no automatic update tool installed (unattended-upgrade or dnf-automatic)${NC}"
        echo "========================"
        return 0
    fi
    detect_sudo
    echo -e "  Tool: $UPDATE_TOOL"
    echo -e "  Config: $UU_CONF"
    local key val enabled
    enabled="$(section_value updates enabled)"
    if [ "$enabled" != "true" ]; then
        echo -e "  Automatic updates: disabled (per config)"
    else
        echo -e "  Automatic updates: enabled"
    fi
    for key in origin blacklist auto-fix-interrupted-dpkg unattended-upgrade minimal-steps install-on-shutdown download-only email; do
        val="$(uu_value "$key")"
        [ -z "$val" ] && val="(unset)"
        echo -e "  $key: $val"
    done
    echo "========================"
}

apply_updates() {
    detect_update_tool
    if [ -z "$UPDATE_TOOL" ]; then
        echo -e "${YELLOW}note: no automatic update tool installed, skipping${NC}"
        return 0
    fi
    detect_sudo
    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        return 0
    fi

    echo -e "${YELLOW}Applying automatic updates configuration...${NC}"

    local key want tmpfile
    tmpfile="$(mktemp)"
    cp "$UU_CONF" "$tmpfile" 2>/dev/null || true

    # enabled controls whether automatic updates are on at all
    local enabled_want
    enabled_want="$(section_value updates enabled)"
    if [ "$enabled_want" = "true" ]; then
        if [ "$DRY_RUN" = 1 ]; then
            echo "would enable automatic updates via $UPDATE_TOOL"
        else
            # Enable the timer/service
            if command -v systemctl >/dev/null 2>&1; then
                if [ -n "$SUDO" ]; then sudo systemctl enable --now unattended-upgrades 2>/dev/null || true; fi
            fi
        fi
    fi

    # Write each origin line (multi-value key)
    local origins=""
    for want in $(section_values updates origin); do
        if [ "$DRY_RUN" = 1 ]; then
            echo "would add allowed origin: $want"
        else
            origins="${origins}    \"${want}\";"$'\n'
        fi
    done

    # Process remaining single-value keys
    for key in $(section_keys updates); do
        case "$key" in
            origin)
                # Already handled above as multi-value
                ;;
            blacklist)
                want="$(section_value updates "$key")"
                if [ "$DRY_RUN" = 1 ]; then
                    echo "would set Package-Blacklist"
                else
                    # Replace blacklist block (simple: append if not present)
                    if ! grep -q "Package-Blacklist" "$tmpfile" 2>/dev/null; then
                        echo "Unattended-Upgrade::Package-Blacklist { ${want} };" >> "$tmpfile"
                    fi
                fi
                ;;
            auto-fix-interrupted-dpkg|unattended-upgrade|minimal-steps|install-on-shutdown|download-only)
                want="$(section_value updates "$key")"
                if [ "$DRY_RUN" = 1 ]; then
                    echo "would set Unattended-Upgrade::${key} ${want}"
                else
                    if grep -q "Unattended-Upgrade::${key}" "$tmpfile" 2>/dev/null; then
                        sed -i "s/Unattended-Upgrade::${key}[[:space:]]*.*/Unattended-Upgrade::${key} \"${want}\";/" "$tmpfile"
                    else
                        echo "Unattended-Upgrade::${key} \"${want}\";" >> "$tmpfile"
                    fi
                fi
                ;;
            email)
                want="$(section_value updates "$key")"
                if [ "$DRY_RUN" = 1 ]; then
                    echo "would set Unattended-Upgrade::Mail ${want}"
                else
                    if grep -q "Unattended-Upgrade::Mail" "$tmpfile" 2>/dev/null; then
                        sed -i "s/Unattended-Upgrade::Mail[[:space:]]*.*/Unattended-Upgrade::Mail \"${want}\";/" "$tmpfile"
                    else
                        echo "Unattended-Upgrade::Mail \"${want}\";" >> "$tmpfile"
                    fi
                fi
                ;;
        esac
    done

    # Write origins block to tmpfile
    if [ -n "$origins" ] && [ "$DRY_RUN" != 1 ]; then
        # Replace existing Allowed-Origins block or add new one
        if grep -q "Allowed-Origins" "$tmpfile" 2>/dev/null; then
            # Delete old block, then append new one after the file
            sed -i '/Allowed-Origins/,/};/d' "$tmpfile"
            echo "" >> "$tmpfile"
            echo "Unattended-Upgrade::Allowed-Origins {" >> "$tmpfile"
            printf '%s' "$origins" >> "$tmpfile"
            echo "};" >> "$tmpfile"
        else
            echo "Unattended-Upgrade::Allowed-Origins {" >> "$tmpfile"
            printf '%s' "$origins" >> "$tmpfile"
            echo "};" >> "$tmpfile"
        fi
    fi

    if [ "$DRY_RUN" != 1 ]; then
        # Install the new config
        "$SUDO" cp "$tmpfile" "$UU_CONF" 2>/dev/null || \
            echo -e "${YELLOW}note:${NC} failed to write $UU_CONF"

        # Validate with dry-run
        if command -v unattended-upgrade >/dev/null 2>&1; then
            unattended-upgrade --dry-run 2>/dev/null || \
                echo -e "${YELLOW}note:${NC} unattended-upgrade dry-run validation had warnings"
        fi

        rm -f "$tmpfile"
    fi

    echo -e "${GREEN}Updates applied${NC}"
}

check_updates() {
    detect_update_tool
    if [ -z "$UPDATE_TOOL" ]; then
        echo -e "${YELLOW}note: no automatic update tool installed, skipping check${NC}"
        return 0
    fi
    detect_sudo
    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        echo -e "${YELLOW}note: automatic update checks require root, skipping${NC}"
        return 0
    fi

    local drifted=0
    local key want live

    # Check enabled state via systemd timer
    local enabled_want
    enabled_want="$(section_value updates enabled)"
    if [ "$enabled_want" = "true" ]; then
        if command -v systemctl >/dev/null 2>&1; then
            if ! "$SUDO" systemctl is-enabled unattended-upgrades 2>/dev/null | grep -q enabled; then
                echo -e "${RED}drift${NC}: unattended-upgrades timer not enabled (applied: true)"
                drifted=1
            fi
        fi
    fi

    # Check each config key
    for key in $(section_keys updates); do
        case "$key" in
            origin)
                # Check each origin is present (multi-value)
                for want in $(section_values updates origin); do
                    if ! grep -q "\"${want}\"" "$UU_CONF" 2>/dev/null; then
                        echo -e "${RED}drift${NC}: unattended-upgrade origin missing: $want"
                        drifted=1
                    fi
                done
                ;;
            enabled)
                # Already checked above via systemd timer
                ;;
            *)
                want="$(section_value updates "$key")"
                [ -z "$want" ] && continue
                live="$(uu_value "$key")"
                if [ -z "$live" ]; then
                    echo -e "${RED}drift${NC}: unattended-upgrade $key not set (applied: $want)"
                    drifted=1
                elif [ "$live" != "$want" ]; then
                    echo -e "${RED}drift${NC}: unattended-upgrade $key=$live (applied: $want)"
                    drifted=1
                fi
                ;;
        esac
    done

    if [ "$drifted" -eq 0 ]; then
        echo -e "${GREEN}Automatic updates matches baseline${NC}"
    else
        echo -e "${RED}Automatic updates drifted from baseline${NC}"
        return 1
    fi
}

case "${1:-status}" in
    status)
        show_status
        ;;
    apply)
        apply_updates
        ;;
    check)
        check_updates
        ;;
    *)
        echo -e "${BLUE}spectre-desktop Automatic Updates Manager${NC}"
        echo "========================================="
        echo ""
        echo "Usage: $0 [status|apply|check]"
        echo ""
        echo "  status  - Show current automatic update configuration"
        echo "  apply   - Apply automatic updates from config/applied-updates.conf"
        echo "  check   - Report drift between live update config and baseline"
        ;;
esac
