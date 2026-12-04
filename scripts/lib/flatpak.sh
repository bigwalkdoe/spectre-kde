#!/usr/bin/env bash
# spectre-desktop -- scripts/lib/flatpak.sh
# Shared Flatpak permission helpers for manage-flatpak.sh and verify.sh.
#
# Flatpak's CLI permission names are singular (--filesystem, --device,
# --talk-name, --env), while `flatpak info --show-permissions` prints an
# INI-like document with plural list keys (filesystems=, devices=, shared=)
# and separate [Session Bus Policy] / [Environment] sections. Flatpak also
# normalizes values: --filesystem=/home:rw is stored as filesystems=/home;
# because rw is the default, and devices=all;dri; includes the app's own
# devices. Comparing the raw strings therefore reports false drift.
#
# The functions here take the *info output* as an argument so they can be
# tested without a live Flatpak installation.

# fp_info <app-id>: print the app's effective permissions, empty on error.
fp_info() {
    flatpak info --show-permissions "$1" 2>/dev/null || true
}

# fp_section <info> <section>: print the body of [section] without the header.
fp_section() {
    printf '%s\n' "$1" | awk -v sec="[$2]" '
        $0 == sec { insec=1; next }
        /^\[/     { insec=0 }
        insec     { print }
    '
}

# fp_field <info> <section> <key>: print the value of <key> in <section>.
fp_field() {
    fp_section "$1" "$2" | awk -v k="$3" '
        index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }
    '
}

# fp_list_has <semicolon-list> <item>: 0 if <item> is one of the list entries.
fp_list_has() {
    printf '%s\n' "$1" | tr ';' '\n' | grep -Fxq -- "$2"
}

# fp_permission_present <info> <key> <want>: 0 if the permission is satisfied.
# <key> and <want> use the config/CLI spelling (filesystem=/home:ro,
# device=all, talk-name=org.example, env=VAR=value, network=true).
fp_permission_present() {
    local info="$1" key="$2" want="$3"
    local list path mode entry epath emode var val

    case "$key" in
        filesystem)
            path="${want%:*}"
            case "$want" in
                *:*) mode="${want##*:}" ;;
                *)   mode="rw" ;;
            esac
            list="$(fp_field "$info" Context filesystems)"
            while IFS= read -r entry; do
                [ -z "$entry" ] && continue
                epath="${entry%:*}"
                case "$entry" in
                    *:*) emode="${entry##*:}" ;;
                    *)   emode="rw" ;;
                esac
                [ "$epath" = "$path" ] || continue
                if [ "$mode" = "rw" ]; then
                    [ "$emode" = "rw" ] && return 0
                else
                    [ "$emode" = "$mode" ] && return 0
                fi
            done <<< "$(printf '%s\n' "$list" | tr ';' '\n')"
            return 1
            ;;
        device)
            fp_list_has "$(fp_field "$info" Context devices)" "$want"
            ;;
        socket)
            fp_list_has "$(fp_field "$info" Context sockets)" "$want"
            ;;
        share)
            fp_list_has "$(fp_field "$info" Context shared)" "$want"
            ;;
        network)
            if [ "$want" = "true" ]; then
                fp_list_has "$(fp_field "$info" Context shared)" network
            else
                ! fp_list_has "$(fp_field "$info" Context shared)" network
            fi
            ;;
        persist)
            fp_list_has "$(fp_field "$info" Context persistent)" "$want"
            ;;
        unshare)
            fp_list_has "$(fp_field "$info" Context unshared)" "$want"
            ;;
        talk-name)
            [ "$(fp_field "$info" "Session Bus Policy" "$want")" = "talk" ]
            ;;
        own-name)
            [ "$(fp_field "$info" "Session Bus Policy" "$want")" = "own" ]
            ;;
        env)
            var="${want%%=*}"
            val="${want#*=}"
            [ "$(fp_field "$info" Environment "$var")" = "$val" ]
            ;;
        *)
            [ "$(fp_field "$info" Context "$key")" = "$want" ]
            ;;
    esac
}

# fp_permission_actual <info> <key>: print the live field backing <key>, for
# drift messages. Prints "(unset)" when the field is empty.
fp_permission_actual() {
    local info="$1" key="$2" raw label

    case "$key" in
        filesystem)      label="filesystems"; raw="$(fp_field "$info" Context filesystems)" ;;
        device)          label="devices";     raw="$(fp_field "$info" Context devices)" ;;
        socket)          label="sockets";     raw="$(fp_field "$info" Context sockets)" ;;
        share|network)   label="shared";      raw="$(fp_field "$info" Context shared)" ;;
        persist)         label="persistent";  raw="$(fp_field "$info" Context persistent)" ;;
        unshare)         label="unshared";    raw="$(fp_field "$info" Context unshared)" ;;
        talk-name|own-name)
            label="Session Bus Policy"
            raw="$(fp_section "$info" "Session Bus Policy" | tr '\n' ';')"
            ;;
        env)
            label="Environment"
            raw="$(fp_section "$info" Environment | tr '\n' ';')"
            ;;
        *)
            label="$key"
            raw="$(fp_field "$info" Context "$key")"
            ;;
    esac

    if [ -z "$raw" ]; then
        printf '(unset)\n'
    else
        printf '%s=%s\n' "$label" "$raw"
    fi
}
