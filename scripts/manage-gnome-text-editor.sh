#!/usr/bin/env bash
# spectre-desktop -- scripts/manage-gnome-text-editor.sh
# Manage GNOME Text Editor settings via gsettings.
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
CONF="$ROOT/config/applied-gnome-text-editor.conf"

# schema|key|value. Sourced from the applied config so the repo file is the
# single source of truth; falls back to the built-in defaults if absent.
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
        "org.gnome.TextEditor|custom-font|Monospace 12"
        "org.gnome.TextEditor|use-system-font|false"
        "org.gnome.TextEditor|show-line-numbers|true"
        "org.gnome.TextEditor|highlight-current-line|true"
        "org.gnome.TextEditor|wrap-text|true"
        "org.gnome.TextEditor|style-scheme|Adwaita-dark"
        "org.gnome.TextEditor|tab-width|4"
        "org.gnome.TextEditor|indent-style|space"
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

apply_gnome_text_editor() {
    local spec schema key want
    for spec in "${SETTINGS[@]}"; do
        IFS='|' read -r schema key want <<< "$spec"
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

status_gnome_text_editor() {
    local spec schema key want have drift=0 missing=0
    echo -e "${BLUE}GNOME Text Editor settings:${NC}"
    for spec in "${SETTINGS[@]}"; do
        IFS='|' read -r schema key want <<< "$spec"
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
        log_ok "GNOME Text Editor matches baseline (0 drift)"
    elif [ "$drift" -eq 0 ]; then
        log_warn "${missing} item(s) unavailable"
    elif [ "$missing" -gt 0 ]; then
        log_warn "${drift} item(s) differ from baseline, ${missing} unavailable"
    else
        log_warn "${drift} item(s) differ from baseline"
    fi
}

check_gnome_text_editor() {
    local spec schema key want have drift=0 checked=0
    for spec in "${SETTINGS[@]}"; do
        IFS='|' read -r schema key want <<< "$spec"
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
        log_warn "nothing verified (schema or app unavailable)"
        return 0
    fi
    return "$([ "$drift" -eq 0 ] && echo 0 || echo 1)"
}

cmd="${1:-status}"
case "$cmd" in
    status|st)   status_gnome_text_editor ;;
    apply|ap)    apply_gnome_text_editor ;;
    check|ck)    check_gnome_text_editor ;;
    help|-h|--help)
        echo "Usage: $0 [status|apply|check]"
        ;;
    *)           status_gnome_text_editor ;;
esac
