#!/usr/bin/env bash
# Tests for scripts/lib/flatpak.sh.
#
# The helper translates between Flatpak's CLI permission names (singular:
# --filesystem, --device) and the INI-ish, semicolon-separated, plural form
# printed by `flatpak info --show-permissions` (filesystems=, devices=). These
# tests pin the semantic matching: /home:rw must match filesystems=/home;
# because rw is the default Flatpak omits, and device=all must match
# devices=all;dri; because info merges the app's own devices in.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIB="$ROOT/scripts/lib/flatpak.sh"
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

if [ ! -f "$LIB" ]; then
  echo "FAIL lib exists: $LIB"
  echo "test-lib-flatpak: 1 FAILURE(S)"
  exit 1
fi

# shellcheck source=lib/flatpak.sh
. "$LIB"

INFO='[Context]
shared=network;ipc;
sockets=fallback-x11;wayland;
devices=all;dri;camera;
filesystems=/home;~/.config/gtk-3.0;/srv/data:ro;/tmp:create;

[Session Bus Policy]
org.freedesktop.Notifications=talk
org.example.Own=own

[Environment]
GTK_THEME=Orchis-Dark
'

present(){
  local desc="$1" key="$2" want="$3"
  if fp_permission_present "$INFO" "$key" "$want"; then
    ok "$desc"
  else
    no "$desc" "expected '$key=$want' to be present"
  fi
}
absent(){
  local desc="$1" key="$2" want="$3"
  if fp_permission_present "$INFO" "$key" "$want"; then
    no "$desc" "expected '$key=$want' to be absent"
  else
    ok "$desc"
  fi
}

echo "=== test-lib-flatpak: filesystem mode normalization ==="
present "filesystem /home:rw matches filesystems=/home (rw suffix omitted)" filesystem /home:rw
present "filesystem /home without a mode matches filesystems=/home" filesystem /home
absent  "filesystem /home:ro does not match a read-write /home" filesystem /home:ro
present "filesystem /srv/data:ro matches filesystems=/srv/data:ro" filesystem /srv/data:ro
absent  "filesystem /srv/data:rw does not match filesystems=/srv/data:ro" filesystem /srv/data:rw
present "filesystem /tmp:create matches filesystems=/tmp:create" filesystem /tmp:create
absent  "filesystem /tmp:rw does not match filesystems=/tmp:create" filesystem /tmp:rw

echo "=== test-lib-flatpak: list-valued permissions ==="
present "device all matches devices=all;dri;camera;" device all
present "device camera matches a list entry" device camera
absent  "device audio is absent from the list" device audio
present "network=true matches shared=network;ipc;" network true
absent  "network=false does not match shared=network;ipc;" network false
present "socket wayland matches sockets=fallback-x11;wayland;" socket wayland
absent  "socket x11 is absent from the list" socket x11

echo "=== test-lib-flatpak: section-valued permissions ==="
present "talk-name matches [Session Bus Policy] name=talk" talk-name org.freedesktop.Notifications
absent  "talk-name does not match a name=own entry" talk-name org.example.Own
present "own-name matches [Session Bus Policy] name=own" own-name org.example.Own
absent  "own-name does not match a name=talk entry" own-name org.freedesktop.Notifications
present "env matches [Environment] VAR=value" env GTK_THEME=Orchis-Dark
absent  "env does not match a different value" env GTK_THEME=Adwaita

echo "=== test-lib-flatpak: actual-value rendering ==="
ACT="$(fp_permission_actual "$INFO" filesystem)"
case "$ACT" in
  *"filesystems="* ) ok "filesystem actual names the info field" ;;
  *) no "filesystem actual missing info field: $ACT" ;;
esac
ACT="$(fp_permission_actual "$INFO" device)"
case "$ACT" in
  *"devices="* ) ok "device actual names the info field" ;;
  *) no "device actual missing info field: $ACT" ;;
esac
ACT="$(fp_permission_actual "$INFO" talk-name)"
case "$ACT" in
  *"Session Bus Policy"* ) ok "talk-name actual names the bus-policy section" ;;
  *) no "talk-name actual missing section: $ACT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-lib-flatpak: ALL PASS"
  exit 0
fi
echo "test-lib-flatpak: $fails FAILURE(S)"
exit 1
