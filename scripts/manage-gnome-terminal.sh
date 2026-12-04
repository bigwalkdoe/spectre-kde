#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-gnome-terminal.sh
# Manage GNOME Terminal profile settings via gsettings.
#
# The settings are applied to the user's default terminal profile, whose UUID
# is read from org.gnome.Terminal.ProfilesList. If no profile exists the
# manager warns and skips (GNOME Terminal may not be installed).
#
# Commands:
#   status       show current values vs the baseline (default)
#   apply        apply the baseline (idempotent)
#   check        exit non-zero on drift, change nothing
#
# Environment:
#   DRY_RUN=1        print actions without changing anything
set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; RED='\033[0;31m'; NC='\033[0m'
log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()   { echo -e "${GREEN}[OK]${NC}   $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_err()  { echo -e "${RED}[ERR]${NC}  $*" >&2; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DRY_RUN="${DRY_RUN:-0}"
CONF="$ROOT/config/applied-gnome-terminal.conf"

# key|value. Sourced from the applied config so the repo file is the single
# source of truth; falls back to the built-in defaults if absent.
SETTINGS=()
if [ -f "$CONF" ]; then
    while IFS= read -r line; do
        case "$line" in
            ''|'#'*) continue ;;
        esac
        SETTINGS+=("$line")
    done < "$CONF"
else
    SETTINGS=(
        "font|Monospace 12"
        "use-system-font|false"
        "foreground-color|#FFFFFF"
        "background-color|#000000"
        "scrollback-lines|10000"
        "tab-bar-policy|automatic"
        "cursor-shape|block"
        "audible-bell|false"
    )
fi

gget()  { gsettings get "$1" "$2" 2>/dev/null || true; }
gnorm() {
    local v="$1"
    v="$(printf '%s' "$v" | sed -e "s/^'//" -e "s/'$//")"
    case "$v" in
        [a-z]*' '*) v="${v#* }" ;;
    esac
    printf '%s\n' "$v"
}

# Print the default profile UUID, or return 1 when there is none.
get_default_profile() {
    local uuid
    uuid="$(gnorm "$(gget org.gnome.Terminal.ProfilesList default)")"
    [ -n "$uuid" ] && [ "$uuid" != "@as []" ] && { printf '%s\n' "$uuid"; return 0; }
    return 1
}

profile_schema() {
    printf 'org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:%s\n' "$1"
}

apply_gnome_terminal() {
    local profile schema spec key want
    if ! profile="$(get_default_profile)"; then
        log_warn "no default GNOME Terminal profile found; skipping"
        return 0
    fi
    schema="$(profile_schema "$profile")"
    for spec in "${SETTINGS[@]}"; do
        IFS='|' read -r key want <<< "$spec"
        if [ "$DRY_RUN" = 1 ]; then
            echo "would set ${schema} ${key} = ${want}"
            continue
        fi
        if gsettings set "$schema" "$key" "$want" 2>/dev/null; then
            log_ok "${key} = ${want}"
        else
            log_warn "skipped ${key} (schema or key unavailable)"
        fi
    done
}

status_gnome_terminal() {
    local profile schema spec key want have drift=0
    if ! profile="$(get_default_profile)"; then
        log_warn "no default GNOME Terminal profile found"
        return 0
    fi
    schema="$(profile_schema "$profile")"
    echo -e "${BLUE}GNOME Terminal settings:${NC}"
    for spec in "${SETTINGS[@]}"; do
        IFS='|' read -r key want <<< "$spec"
        have="$(gnorm "$(gget "$schema" "$key")")"
        if [ -z "$have" ]; then
            printf '  %-25s %s\n' "$key" "(unavailable)"
            drift=$((drift + 1))
        elif [ "$have" = "$want" ]; then
            printf '  %-25s %s\n' "$key" "$have"
        else
            printf '  %-25s %s (want %s)\n' "$key" "$have" "$want"
            drift=$((drift + 1))
        fi
    done
    if [ "$drift" -eq 0 ]; then
        log_ok "GNOME Terminal matches baseline (0 drift)"
    else
        log_warn "${drift} item(s) differ from baseline"
    fi
}

check_gnome_terminal() {
    local profile schema spec key want have drift=0
    if ! profile="$(get_default_profile)"; then
        log_warn "no default GNOME Terminal profile found; skipping check"
        return 0
    fi
    schema="$(profile_schema "$profile")"
    for spec in "${SETTINGS[@]}"; do
        IFS='|' read -r key want <<< "$spec"
        have="$(gnorm "$(gget "$schema" "$key")")"
        if [ -z "$have" ]; then
            log_warn "unavailable: ${key} (schema or key not present), skipping"
            continue
        fi
        if [ "$have" != "$want" ]; then
            log_err "drift: ${key} = '${have}' (want '${want}')"
            drift=$((drift + 1))
        fi
    done
    return "$([ "$drift" -eq 0 ] && echo 0 || echo 1)"
}

cmd="${1:-status}"
case "$cmd" in
    status|st)   status_gnome_terminal ;;
    apply|ap)    apply_gnome_terminal ;;
    check|ck)    check_gnome_terminal ;;
    help|-h|--help)
        echo "Usage: $0 [status|apply|check]"
        ;;
    *)           status_gnome_terminal ;;
esac
