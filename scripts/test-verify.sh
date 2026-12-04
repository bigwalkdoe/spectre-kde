#!/usr/bin/env bash
# Tests for the health checks in verify.sh that count events in a log.
#
# These three read their data through a pipe, so they share one failure mode: a
# verdict derived from a counter cannot tell "nothing happened" from "nothing
# could be read", and both states used to print PASS. Replaying the log is the
# only way to test that, and it needs no Plasma session -- putting stub
# journalctl / fc-cache executables ahead of PATH decides what verify.sh sees.
# That is what lets this run in CI, which cannot run verify.sh itself.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "$2"; fails=$((fails + 1)); }

# A stub set is a directory of fake executables, named so it can go on PATH.
set_new(){ mkdir -p "$WORK/$1"; }
stub(){ printf '#!/bin/sh\n%s\n' "$3" > "$WORK/$1/$2"; chmod +x "$WORK/$1/$2"; }

# flatpak stub: realistic `info --show-permissions` output for the apps in
# config/applied-flatpak-permissions.conf. verify.sh must match the CLI names
# (filesystem, device, talk-name, env) against the info format's plural list
# keys and INI sections, not compare them as strings.
stub_flatpak(){
  cat > "$WORK/$1/flatpak" <<'FP'
#!/bin/sh
case "$1" in
  list)
    if [ "$2" = "--app" ] && [ "$3" = "--columns=application" ]; then
      cat <<'APPS'
org.gnome.TextEditor
org.mozilla.firefox
org.gnome.Calculator
com.github.tchx84.Flatseal
APPS
    fi
    ;;
  info)
    app=""
    shift
    while [ $# -gt 0 ]; do
      case "$1" in
        --show-permissions) shift; app="$1" ;;
        *) shift ;;
      esac
    done
    case "$app" in
      org.gnome.TextEditor)
        cat <<'TXT'
[Context]
shared=ipc;
devices=camera;dri;
filesystems=/home:ro;~/.config/gtk-3.0;

[Session Bus Policy]
org.freedesktop.Notifications=talk

[Environment]
GTK_THEME=Orchis-Dark
TXT
        ;;
      org.mozilla.firefox)
        cat <<'TXT'
[Context]
shared=network;ipc;
devices=audio;dri;
filesystems=/home:ro;
TXT
        ;;
      org.gnome.Calculator)
        cat <<'TXT'
[Context]
devices=audio;dri;
TXT
        ;;
      com.github.tchx84.Flatseal)
        cat <<'TXT'
[Context]
devices=all;dri;
filesystems=/home;
TXT
        ;;
    esac
    ;;
esac
exit 0
FP
  chmod +x "$WORK/$1/flatpak"
}

# Run verify.sh once under a stub set and keep the whole output. Once per set, not
# once per assertion: a run costs ~20s even with the log tools stubbed
# (plasmashell --version, the panel probe, one desktop-file lookup per pinned
# launcher), and a single run is a single coherent state, so every needle is
# asserted against that one capture.
OUT=''
run(){ OUT="$(PATH="$WORK/$1:$PATH" bash "$ROOT/verify.sh" 2>&1)" || true; }
# Only the health lines are asserted on: the rest of verify.sh legitimately fails
# without a live Plasma session, which is why its result line is ignored here.
has(){
  case "$OUT" in
    *"$1"*) ok "$2" ;;
    *) no "$2" "no line matching: $1" ;;
  esac
}
lacks(){
  case "$OUT" in
    *"$1"*) no "$2" "unexpected line: $1" ;;
    *) ok "$2" ;;
  esac
}

echo "=== test-verify: topbar corner check runs without dash-to-dock ==="
NODOCK_HOME="$WORK/home-nodock"
mkdir -p "$NODOCK_HOME/.config" "$NODOCK_HOME/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib" "$WORK/nodock"
cp "$WORK/cfgok/"* "$WORK/nodock/" 2>/dev/null || true
# The topbar corner check reads the Just Perfection API.js, not gsettings. The
# dock keys are absent because the dash-to-dock schema dir is not created.
printf '// spectre-desktop: top-gap\npanelBox.set_position(topX, topY + 3);\n' \
  > "$NODOCK_HOME/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib/API.js"
OUT="$(PATH="$WORK/nodock:$PATH" HOME="$NODOCK_HOME" bash "$ROOT/verify.sh" --no-health 2>&1)" || true
has "PASS  gnome topbar: rounded corners (top-gap patch present)" \
  "topbar corner reports PASS without dash-to-dock"
lacks "FAIL  gnome topbar: rounded corners" \
  "topbar corner not failed without dash-to-dock"

echo "=== test-verify: health checks that read a log ==="

# A journal that reads fine and has nothing wrong with it. The crash-line count
# has to be 0 for the PASS branch, and the 24h readability probe has to be
# non-empty, so the stub prints one ordinary line.
set_new quiet
stub quiet journalctl 'echo "systemd: Started Session 12 of user deon."'
stub quiet fc-cache 'exit 0'
run quiet
has "PASS  no plasmashell crash-loop in last 10 min" \
  "readable journal with no crash still reports PASS"
has "PASS  no fs-verity digest mismatch in last 24h" \
  "readable kernel log with no mismatch still reports PASS"
has "PASS  no invalid fontconfig caches" \
  "fc-cache that ran cleanly still reports PASS"

# A journal that reads fine and contains a real crash. This is the positive
# control: without it a test that only ever saw UNVERIFIED would pass while the
# detection it is protecting had silently stopped working.
set_new crash
stub crash journalctl 'echo "plasma-plasmashell.service: Main process exited, code=dumped, status=11/SEGV"'
stub crash fc-cache 'exit 0'
run crash
has "FAIL  no plasmashell crash-loop in last 10 min" \
  "a crash in a readable journal is still detected"
lacks "UNVERIFIED  no plasmashell crash-loop" \
  "a readable journal is never reported as unread"

# A journal that is readable over 24h but has nothing in the last 10 minutes --
# the ordinary state of a session that has not restarted plasmashell recently.
# The verdict has to be PASS, and it can only be if the readability probe asks
# for a wider window than the crash detection does. Probing readability over the
# same 10 minutes would report UNVERIFIED here, i.e. turn the check's blind spot
# into a false alarm on a healthy machine.
set_new quietwindow
stub quietwindow journalctl 'case "$*" in *"24 hours ago"*) echo "systemd: Started Session 12 of user deon." ;; esac'
stub quietwindow fc-cache 'exit 0'
run quietwindow
has "PASS  no plasmashell crash-loop in last 10 min" \
  "a quiet 10-minute window in a readable journal is PASS, not UNVERIFIED"
has "PASS  no fs-verity digest mismatch in last 24h" \
  "a readable kernel log is PASS even when it holds no fs-verity lines"

# The regression this exists for: journalctl prints nothing and exits 0 when it
# cannot open the journal, and fc-cache may not run at all. Every verdict that
# used to come out of these as PASS must now be UNVERIFIED.
set_new dead
stub dead journalctl 'exit 1'
stub dead fc-cache 'echo "fc-cache: cannot open cache" >&2; exit 1'
run dead
has "UNVERIFIED  no plasmashell crash-loop in last 10 min" \
  "an unreadable journal is UNVERIFIED, not PASS"
has "UNVERIFIED  no fs-verity digest mismatch in last 24h" \
  "an unreadable kernel log is UNVERIFIED, not PASS"
has "UNVERIFIED  no invalid fontconfig caches" \
  "an fc-cache that could not run is UNVERIFIED, not PASS"
lacks "PASS  no plasmashell crash-loop" \
  "an unreadable journal never prints PASS"
lacks "PASS  no fs-verity digest mismatch" \
  "an unreadable kernel log never prints PASS"

# --no-health is what apply.sh uses for its non-authoritative pass 1: it must
# drop the whole health block (journal read + forced fontconfig rebuild +
# fs-verity count) rather than silently passing it, so a skipped check can never
# be mistaken for a healthy one. Assert the SKIP marker and the absence of the
# per-check verdicts.
OUT="$(PATH="$WORK/dead:$PATH" bash "$ROOT/verify.sh" --no-health 2>&1)" || true
has "SKIP  health checks (--no-health)" \
  "--no-health reports that health checks were skipped"
lacks "no plasmashell crash-loop" \
  "--no-health does not print a crash-loop verdict"
lacks "no invalid fontconfig caches" \
  "--no-health does not claim the fontconfig caches are clean"
lacks "no fs-verity digest mismatch" \
  "--no-health does not print an fs-verity verdict"

echo "=== test-verify: dock lengthMode and netspeed config checks ==="
set_new cfgok
stub cfgok journalctl 'echo "systemd: Started Session 12 of user deon."'
stub cfgok fc-cache 'exit 0'
# minimal stubs for commands verify.sh may call
for cmd in plasmashell systemctl busctl kscreen-doctor plasma-apply-colorscheme plasma-apply-desktoptheme plasma-apply-lookandfeel plasma-apply-wallpaperimage kwriteconfig6 uuidgen flock cmp timeout sddm-greeter-qt6; do
  case "$cmd" in
    plasmashell) stub cfgok "$cmd" 'if [ "$1" = "--version" ]; then echo "plasmashell 6.3.4"; fi; exit 0' ;;
    systemctl) stub cfgok "$cmd" 'if [ "$1" = "--user" ] && [ "$2" = "is-active" ]; then echo "active"; fi; exit 0' ;;
    *) stub cfgok "$cmd" 'exit 0' ;;
  esac
done
stub_flatpak cfgok
# Fake display-manager symlink pointing to gdm.service for the GDM lock check.
mkdir -p "$WORK/cfgok/etc/systemd/system"
ln -sf /usr/lib/systemd/system/gdm.service "$WORK/cfgok/etc/systemd/system/display-manager.service"
# kreadconfig6 stub: read simple key from ini-like plasmashellrc or other files
cat > "$WORK/cfgok/kreadconfig6" <<'KRC'
#!/usr/bin/env bash
file="$HOME/.config/plasmashellrc"; g1=""; g2=""; g3=""; key=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --file) file="$HOME/.config/$2"; shift 2 ;;
    --group)
      if [ -z "$g1" ]; then g1="$2"; elif [ -z "$g2" ]; then g2="$2"; else g3="$2"; fi
      shift 2 ;;
    --key) key="$2"; shift 2 ;;
    *) shift ;;
  esac
done
python3 - "$file" "$g1" "$g2" "$g3" "$key" <<'PY'
import sys, os, re
path,g1,g2,g3,key=sys.argv[1:6]
if not os.path.exists(path): sys.exit(0)
# try deepest matching section first
secs=[]
if g3: secs.append(f"[{g1}][{g2}][{g3}]")
if g2: secs.append(f"[{g1}][{g2}]")
secs.append(f"[{g1}]")
text=open(path).read()
for sec in secs:
    if sec in text:
        rest=text.split(sec,1)[1]
        m=re.search(r'\n\[', rest)
        body=rest[:m.start()+1] if m else rest
        mm=re.search(rf'^{re.escape(key)}=(.*)$', body, re.M)
        if mm:
            print(mm.group(1))
            sys.exit(0)
PY
exit 0
KRC
chmod +x "$WORK/cfgok/kreadconfig6"
# gdbus stub returns probe with dock pid 20, fit lenMode, netspeed in top panel
cat > "$WORK/cfgok/gdbus" <<'GDBUS'
#!/usr/bin/env bash
if printf '%s ' "$@" | grep -q 'evaluateScript'; then
  echo "('count=2|panelids=10,20|top;h=30;float=false;align=132;screen=0;lenMode=fill;widgets=org.kde.plasma.appmenu,org.kde.plasma.systemmonitor.net,org.kde.plasma.systemtray,org.kde.plasma.digitalclock;pid=10|bottom;h=52;float=true;align=132;screen=0;lenMode=fit;widgets=org.kde.plasma.kickoff,org.kde.plasma.icontasks,org.kde.plasma.trash;pid=20',)"
  exit 0
fi
exit 0
GDBUS
chmod +x "$WORK/cfgok/gdbus"

# gsettings stub: return baseline values for the GNOME hardening keys so the
# verify.sh GNOME section reports PASS (not SKIP) in this fixture run.
stub cfgok gsettings 'case "$3" in
  high-contrast) echo "false" ;;
  lock-enabled) echo "true" ;;
  lock-delay) echo "uint32 0" ;;
  idle-activation-enabled) echo "true" ;;
  disable-lock-screen) echo "false" ;;
  enable) echo "false" ;;
  remember-recent-files) echo "false" ;;
  idle-delay) echo "uint32 300" ;;
  panel-corner-size) echo "12" ;;
  multi-monitor) echo "true" ;;
  dock-fixed) echo "false" ;;
  autohide) echo "true" ;;
  intellihide) echo "false" ;;
  *) echo "(unset)" ;;
esac'

# fixture HOME/config
CFGOK_HOME="$WORK/home-cfgok"
mkdir -p "$CFGOK_HOME/.config" "$CFGOK_HOME/.local/share/plasma/look-and-feel" "$CFGOK_HOME/.local/share/gnome-shell/extensions/dash-to-dock@micxgx.gmail.com/schemas" "$CFGOK_HOME/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib"
printf '// spectre-desktop: top-gap\npanelBox.set_position(topX, topY + 3);\n' \
  > "$CFGOK_HOME/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib/API.js"
cat > "$CFGOK_HOME/.config/plasmashellrc" <<'RC'
[PlasmaViews][Panel 10]
alignment=132
panelVisibility=1

[PlasmaViews][Panel 20]
alignment=132
panelVisibility=1

[PlasmaViews][Panel 20][Defaults]
minLength=-1
maxLength=-1
RC
cat > "$CFGOK_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" <<'RC'
[Containments][100]
plugin=org.kde.panel

[Containments][100][Applets][105]
plugin=org.kde.plasma.systemmonitor.net

[Containments][100][Applets][105][Configuration][Sensors]
highPrioritySensorIds=["network/all/download","network/all/upload"]
sensorLabels={"network/all/download":" ","network/all/upload":" "}

[Containments][200]
plugin=org.kde.panel

[Containments][200][Applets][205]
plugin=org.kde.plasma.icontasks

[Containments][200][Applets][205][Configuration][General]
launchers=applications:org.kde.dolphin.desktop
RC
mkdir -p "$WORK/repo-cfgok/scripts"
# minimal root files/dirs referenced by verify paths when run from ROOT? we'll run with real ROOT but HOME overridden
# run verify in fixture context (many other checks may fail, but our target lines should appear)
OUT="$(PATH="$WORK/cfgok:$PATH" HOME="$CFGOK_HOME" SPECTRE_DM_SERVICE="$WORK/cfgok/etc/systemd/system/display-manager.service" bash "$ROOT/verify.sh" --no-health 2>&1)" || true
has "PASS  dock lengthMode = fit (live)" \
  "verify reports PASS for dock lengthMode fit from live probe"
has "PASS  netspeed widget configured (mode=dual labels=false)" \
  "verify reports PASS for compact netspeed config"

has "PASS  gnome dock: multi-monitor = true" \
  "gnome dock multi-monitor reports PASS"
has "PASS  gnome dock: dock fixed = false" \
  "gnome dock fixed reports PASS"
has "PASS  gnome dock: dock autohide on" \
  "gnome dock autohide reports PASS"
has "PASS  gnome dock: dock intellihide off" \
  "gnome dock intellihide reports PASS"
has "PASS  gnome topbar: rounded corners (top-gap patch present)" \
  "gnome topbar corner reports PASS"

has "PASS  gnome: screen lock enabled" \
  "gnome: screen lock enabled reports PASS"
has "PASS  gnome: screen lock delay = 0" \
  "gnome: screen lock delay reports PASS (type-prefixed uint32 normalized)"
has "PASS  gnome: lock screen not disabled" \
  "gnome: lock screen not disabled reports PASS"
has "PASS  gnome: remote desktop RDP off" \
  "gnome: remote desktop RDP off reports PASS"
has "PASS  gnome: remote desktop VNC off" \
  "gnome: remote desktop VNC off reports PASS"
has "PASS  gnome: do not remember recent files" \
  "gnome: do not remember recent files reports PASS"
has "PASS  gnome: screen lock on idle" \
  "gnome: screen lock on idle reports PASS"
has "PASS  gnome: session idle delay = 300s" \
  "gnome: session idle delay reports PASS (type-prefixed uint32 normalized)"
has "PASS  gnome: display manager is GDM" \
  "gnome: display manager GDM reports PASS (screen lock available)"
has "PASS  accessibility: GNOME high-contrast" \
  "verify checks high-contrast on the GNOME 51 a11y schema"
has "PASS  Flatpak matches baseline" \
  "flatpak baseline matches semantically (rw normalization, list membership)"

# bad netspeed config case
set_new cfgbad
stub cfgbad journalctl 'echo "systemd: Started Session 12 of user deon."'
stub cfgbad fc-cache 'exit 0'
for cmd in plasmashell systemctl busctl kscreen-doctor plasma-apply-colorscheme plasma-apply-desktoptheme plasma-apply-lookandfeel plasma-apply-wallpaperimage kwriteconfig6 uuidgen flock cmp timeout sddm-greeter-qt6; do
  case "$cmd" in
    plasmashell) stub cfgbad "$cmd" 'if [ "$1" = "--version" ]; then echo "plasmashell 6.3.4"; fi; exit 0' ;;
    systemctl) stub cfgbad "$cmd" 'if [ "$1" = "--user" ] && [ "$2" = "is-active" ]; then echo "active"; fi; exit 0' ;;
    *) stub cfgbad "$cmd" 'exit 0' ;;
  esac
done
stub_flatpak cfgbad
cp "$WORK/cfgok/kreadconfig6" "$WORK/cfgbad/kreadconfig6"
cp "$WORK/cfgok/gdbus" "$WORK/cfgbad/gdbus"
CFGBAD_HOME="$WORK/home-cfgbad"
mkdir -p "$CFGBAD_HOME/.config"
cp "$CFGOK_HOME/.config/plasmashellrc" "$CFGBAD_HOME/.config/plasmashellrc"
cat > "$CFGBAD_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" <<'RC'
[Containments][100][Applets][105]
plugin=org.kde.plasma.systemmonitor.net

[Containments][100][Applets][105][Configuration][Sensors]
highPrioritySensorIds=["network/all/download"]
sensorLabels={"network/all/download":"Download"}
RC
OUT="$(PATH="$WORK/cfgbad:$PATH" HOME="$CFGBAD_HOME" bash "$ROOT/verify.sh" --no-health 2>&1)" || true
has "FAIL  netspeed widget config mismatch for mode=dual labels=false" \
  "verify reports FAIL for non-compact netspeed config"

# drift case: gsettings returns a non-baseline value for lock-enabled, so the
# GNOME section must report FAIL (drift detected), not PASS.
set_new cfgdrift
stub cfgdrift journalctl 'echo "systemd: Started Session 12 of user deon."'
stub cfgdrift fc-cache 'exit 0'
for cmd in plasmashell systemctl busctl kscreen-doctor plasma-apply-colorscheme plasma-apply-desktoptheme plasma-apply-lookandfeel plasma-apply-wallpaperimage kwriteconfig6 uuidgen flock cmp timeout sddm-greeter-qt6; do
  case "$cmd" in
    plasmashell) stub cfgdrift "$cmd" 'if [ "$1" = "--version" ]; then echo "plasmashell 6.3.4"; fi; exit 0' ;;
    systemctl) stub cfgdrift "$cmd" 'if [ "$1" = "--user" ] && [ "$2" = "is-active" ]; then echo "active"; fi; exit 0' ;;
    *) stub cfgdrift "$cmd" 'exit 0' ;;
  esac
done
stub_flatpak cfgdrift
cp "$WORK/cfgok/kreadconfig6" "$WORK/cfgdrift/kreadconfig6"
cp "$WORK/cfgok/gdbus" "$WORK/cfgdrift/gdbus"
# gsettings stub: lock-enabled is false (drifted from baseline true); the other
# keys return baseline values so only screen-lock drift is asserted here.
stub cfgdrift gsettings 'case "$3" in
  high-contrast) echo "false" ;;
  lock-enabled) echo "false" ;;
  lock-delay) echo "uint32 0" ;;
  idle-activation-enabled) echo "true" ;;
  disable-lock-screen) echo "false" ;;
  enable) echo "false" ;;
  remember-recent-files) echo "false" ;;
  idle-delay) echo "uint32 300" ;;
  *) echo "(unset)" ;;
esac'
CFGDRIFT_HOME="$WORK/home-cfgdrift"
mkdir -p "$CFGDRIFT_HOME/.config"
cp "$CFGOK_HOME/.config/plasmashellrc" "$CFGDRIFT_HOME/.config/plasmashellrc"
cp "$CFGOK_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" "$CFGDRIFT_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
OUT="$(PATH="$WORK/cfgdrift:$PATH" HOME="$CFGDRIFT_HOME" bash "$ROOT/verify.sh" --no-health 2>&1)" || true
has "FAIL  gnome: screen lock enabled  (expected 'true', got 'false')" \
  "gnome: drifted screen lock reports FAIL"
has "FAIL  gnome apps: nautilus drifted from baseline" \
  "gnome app drift reports FAIL"

# SDDM display manager must FAIL the GDM lock check.
mkdir -p "$WORK/cfgdrift/etc/systemd/system"
ln -sf /usr/lib/systemd/system/sddm.service "$WORK/cfgdrift/etc/systemd/system/display-manager.service"
OUT="$(PATH="$WORK/cfgdrift:$PATH" HOME="$CFGDRIFT_HOME" SPECTRE_DM_SERVICE="$WORK/cfgdrift/etc/systemd/system/display-manager.service" bash "$ROOT/verify.sh" --no-health 2>&1)" || true
has "FAIL  gnome: display manager is 'sddm.service'" \
  "gnome: SDDM display manager reports FAIL (screen lock unavailable)"

# Unavailable apps must SKIP, not PASS: the manager exits 0 after verifying
# nothing, so verify.sh has to read the "nothing verified" marker.
set_new appskip
stub appskip journalctl 'echo "systemd: Started Session 12 of user deon."'
stub appskip fc-cache 'exit 0'
for cmd in plasmashell systemctl busctl kscreen-doctor plasma-apply-colorscheme plasma-apply-desktoptheme plasma-apply-lookandfeel plasma-apply-wallpaperimage kwriteconfig6 uuidgen flock cmp timeout sddm-greeter-qt6; do
  case "$cmd" in
    plasmashell) stub appskip "$cmd" 'if [ "$1" = "--version" ]; then echo "plasmashell 6.3.4"; fi; exit 0' ;;
    systemctl) stub appskip "$cmd" 'if [ "$1" = "--user" ] && [ "$2" = "is-active" ]; then echo "active"; fi; exit 0' ;;
    *) stub appskip "$cmd" 'exit 0' ;;
  esac
done
stub_flatpak appskip
cp "$WORK/cfgok/kreadconfig6" "$WORK/appskip/kreadconfig6"
cp "$WORK/cfgok/gdbus" "$WORK/appskip/gdbus"
# gsettings: GNOME hardening keys return baseline; app schemas are absent.
stub appskip gsettings 'case "$2" in
  org.gnome.desktop.*) case "$3" in
    high-contrast) echo "false" ;;
    lock-enabled) echo "true" ;;
    lock-delay) echo "uint32 0" ;;
    idle-activation-enabled) echo "true" ;;
    disable-lock-screen) echo "false" ;;
    enable) echo "false" ;;
    remember-recent-files) echo "false" ;;
    idle-delay) echo "uint32 300" ;;
    *) echo "(unset)" ;;
  esac ;;
  *) exit 1 ;;
esac'
OUT="$(PATH="$WORK/appskip:$PATH" HOME="$CFGOK_HOME" bash "$ROOT/verify.sh" --no-health 2>&1)" || true
has "SKIP  gnome apps: nautilus unavailable in this session" \
  "gnome app with no readable schema reports SKIP"
lacks "PASS  gnome apps: nautilus" \
  "gnome app with no readable schema never reports PASS"

# A GNOME version where high-contrast is absent (or was moved again) must
# SKIP, not FAIL: absence of the key is not drift.
set_new a11yskip
stub a11yskip journalctl 'echo "systemd: Started Session 12 of user deon."'
stub a11yskip fc-cache 'exit 0'
for cmd in plasmashell systemctl busctl kscreen-doctor plasma-apply-colorscheme plasma-apply-desktoptheme plasma-apply-lookandfeel plasma-apply-wallpaperimage kwriteconfig6 uuidgen flock cmp timeout sddm-greeter-qt6; do
  case "$cmd" in
    plasmashell) stub a11yskip "$cmd" 'if [ "$1" = "--version" ]; then echo "plasmashell 6.3.4"; fi; exit 0' ;;
    systemctl) stub a11yskip "$cmd" 'if [ "$1" = "--user" ] && [ "$2" = "is-active" ]; then echo "active"; fi; exit 0' ;;
    *) stub a11yskip "$cmd" 'exit 0' ;;
  esac
done
stub_flatpak a11yskip
cp "$WORK/cfgok/kreadconfig6" "$WORK/a11yskip/kreadconfig6"
cp "$WORK/cfgok/gdbus" "$WORK/a11yskip/gdbus"
stub a11yskip gsettings 'case "$2|$3" in
  "org.gnome.desktop.a11y.interface|high-contrast") exit 1 ;;
esac
case "$3" in
  lock-enabled) echo "true" ;;
  lock-delay) echo "uint32 0" ;;
  idle-activation-enabled) echo "true" ;;
  disable-lock-screen) echo "false" ;;
  enable) echo "false" ;;
  remember-recent-files) echo "false" ;;
  idle-delay) echo "uint32 300" ;;
  *) echo "(unset)" ;;
esac'
OUT="$(PATH="$WORK/a11yskip:$PATH" HOME="$CFGOK_HOME" bash "$ROOT/verify.sh" --no-health 2>&1)" || true
has "SKIP  accessibility: some GNOME schemas unavailable" \
  "an unavailable high-contrast key reports SKIP, not FAIL"
lacks "FAIL  accessibility: GNOME high-contrast" \
  "an unavailable high-contrast key is never reported as drift"

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-verify: ALL PASS"
  exit 0
fi
echo "test-verify: $fails FAILURE(S)"
exit 1

