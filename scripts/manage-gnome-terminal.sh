#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-gnome-terminal.sh
# Manage GNOME Terminal settings via gsettings.
#
# Profile settings are applied to the user's default terminal profile, whose
# UUID is read from org.gnome.Terminal.ProfilesList. If no profile exists the
# profile entries are warned and skipped; literal-schema entries still apply.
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

# schema|key|value. `profile` resolves to the relocatable default-profile
# schema at runtime; a literal schema name is used as-is. Sourced from the
# applied config so the repo file is the single source of truth; falls back to
# the built-in defaults if absent.
SETTINGS=()
if [ -f "$CONF" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in
            ''|'#'*) continue ;;
        esac
        SETTINGS+=("$line")
    done < "$CONF"
else
    SETTINGS=(
        "profile|font|Monospace 12"
        "profile|use-system-font|false"
        "profile|use-theme-colors|false"
        "profile|foreground-color|#FFFFFF"
        "profile|background-color|#000000"
        "profile|scrollback-lines|10000"
        "profile|cursor-shape|block"
        "profile|audible-bell|false"
        "org.gnome.Terminal.Legacy.Settings|tab-policy|automatic"
    )
fi

gget()  { gsettings get "$1" "$2" 2>/dev/null || true; }
# Normalize a gsettings value for comparison. Quoted strings are unwrapped
# without touching their contents; unquoted scalars lose a leading type token
# (e.g. "uint32 0" -> "0"). A quoted lowercase multi-word string survives.
gnorm() {
    local v="$1"
    case "$v" in
        \'*\') v="${v#\'}"; v="${v%\'}" ;;
        uint32\ *|int32\ *|uint64\ *|int64\ *|uint16\ *|int16\ *|byte\ *|handle\ *|double\ *)
            v="${v#* }" ;;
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
    printf 'org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:%s/\n' "$1"
}

# Resolve a config schema token. `profile` needs a profile UUID; literal
# schemas are returned unchanged. Returns 1 when a profile entry is requested
# but no default profile exists.
resolve_schema() {
    local token="$1" profile="${2:-}"
    case "$token" in
        profile)
            [ -n "$profile" ] || return 1
            profile_schema "$profile" ;;
        *) printf '%s\n' "$token" ;;
    esac
}

apply_gnome_terminal() {
    local profile schema spec stoken key want
    profile="$(get_default_profile || true)"
    for spec in "${SETTINGS[@]}"; do
        IFS='|' read -r stoken key want <<< "$spec"
        if ! schema="$(resolve_schema "$stoken" "$profile")"; then
            log_warn "no default GNOME Terminal profile; skipping ${key}"
            continue
        fi
        if [ "$DRY_RUN" = 1 ]; then
            echo "would set ${schema} ${key} = ${want}"
            continue
        fi
        if gsettings set "$schema" "$key" "$want" 2>/dev/null; then
            log_ok "${key} = ${want}"
        else
            log_warn "skipped ${schema} ${key} (schema or key unavailable)"
        fi
    done
}

status_gnome_terminal() {
    local profile schema spec stoken key want have drift=0 missing=0
    profile="$(get_default_profile || true)"
    echo -e "${BLUE}GNOME Terminal settings:${NC}"
    for spec in "${SETTINGS[@]}"; do
        IFS='|' read -r stoken key want <<< "$spec"
        if ! schema="$(resolve_schema "$stoken" "$profile")"; then
            printf '  %-25s %s\n' "$key" "(no profile)"
            missing=$((missing + 1))
            continue
        fi
        have="$(gnorm "$(gget "$schema" "$key")")"
        if [ -z "$have" ]; then
            printf '  %-25s %s\n' "$key" "(unavailable)"
            missing=$((missing + 1))
        elif [ "$have" = "$want" ]; then
            printf '  %-25s %s\n' "$key" "$have"
        else
            printf '  %-25s %s (want %s)\n' "$key" "$have" "$want"
            drift=$((drift + 1))
        fi
    done
    if [ "$drift" -eq 0 ] && [ "$missing" -eq 0 ]; then
        log_ok "GNOME Terminal matches baseline (0 drift)"
    elif [ "$drift" -eq 0 ]; then
        log_warn "${missing} item(s) unavailable"
    elif [ "$missing" -gt 0 ]; then
        log_warn "${drift} item(s) differ from baseline, ${missing} unavailable"
    else
        log_warn "${drift} item(s) differ from baseline"
    fi
}

check_gnome_terminal() {
    local profile schema spec stoken key want have drift=0 checked=0
    profile="$(get_default_profile || true)"
    for spec in "${SETTINGS[@]}"; do
        IFS='|' read -r stoken key want <<< "$spec"
        if ! schema="$(resolve_schema "$stoken" "$profile")"; then
            log_warn "unavailable: ${key} (no default profile), skipping"
            continue
        fi
        have="$(gnorm "$(gget "$schema" "$key")")"
        if [ -z "$have" ]; then
            log_warn "unavailable: ${key} (schema or key not present), skipping"
            continue
        fi
        checked=$((checked + 1))
        if [ "$have" != "$want" ]; then
            log_err "drift: ${key} = '${have}' (want '${want}')"
            drift=$((drift + 1))
        fi
    done
    if [ "$checked" -eq 0 ]; then
        log_warn "nothing verified (GNOME Terminal schema or profile unavailable)"
        return 0
    fi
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
