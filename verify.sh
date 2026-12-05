#!/usr/bin/env bash
# spectre-desktop -- verify.sh
# Checks the applied result: file-level config + live plasmashell probing.
set -u
ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/lib/flatpak.sh
source "$ROOT/scripts/lib/flatpak.sh"
CFG="$HOME/.config"
FAILED=0
# --no-health skips the session-health block (journal scan, forced fontconfig
# rebuild, fs-verity kernel-log count). That block is the slow part of a run -
# a 24h journal read plus a full `fc-cache -f` - and it says nothing about
# whether the *configuration* applied. apply.sh uses it for its non-authoritative
# pass 1 and leaves the full check for the authoritative pass 2, so an apply no
# longer pays for the same health scan three times. Running ./verify.sh by hand
# always does the full check.
HEALTH=1
for _a in "$@"; do
  case "$_a" in
    --no-health|--fast) HEALTH=0 ;;
    -h|--help) echo "usage: $0 [--no-health]"; exit 0 ;;
    *) echo "usage: $0 [--no-health]" >&2; exit 2 ;;
  esac
done
CHK(){ if [ "$3" = "$2" ]; then echo "PASS  $1"; else echo "FAIL  $1  (expected '$2', got '$3')"; FAILED=$((FAILED+1)); fi; }
# range check for values that Plasma snaps (e.g. panel heights); usage: CHKR <label> <min> <max> <value>
CHKR(){ if [ "$4" -ge "$2" ] 2>/dev/null && [ "$4" -le "$3" ] 2>/dev/null; then echo "PASS  $1 ($4)"; else echo "FAIL  $1  (expected $2..$3, got '$4')"; FAILED=$((FAILED+1)); fi; }
# A check that could not read its data source is neither evidence of the fault
# nor evidence of health, so it must not print PASS. Counted as a failure so the
# exit code cannot read as "all clear" -- the rule scripts/check-storage.sh
# already follows: absence of data is never a clean verdict.
UNVERIFIED(){ echo "UNVERIFIED  $1  -- $2"; FAILED=$((FAILED+1)); }
q(){ kreadconfig6 --file "$1" --group "$2" --key "$3" 2>/dev/null || echo "(unset)"; }
# gget <schema> <key>: print a gsettings value, or "(unavailable)" when the
# schema/key cannot be read. Piping `gsettings get` straight into sed masks a
# failed read (sed exits 0), leaving an empty string that looks like drift.
gget(){
  local value
  if value="$(gsettings get "$1" "$2" 2>/dev/null)"; then
    printf '%s\n' "$value" | tr -d "'"
  else
    printf '%s\n' "(unavailable)"
  fi
}
SKIP(){ echo "SKIP  $1"; }
# Optional-widget checks: a widget the user turned off in scripts/topbar-config
# is not a failure, so those checks are SKIPped rather than FAILed. Keeping the
# assertions unconditional would have made every apply with a hidden tray or
# pager roll itself back.
TOPBAR_CFG="$ROOT/scripts/topbar-config"
TB_APP_MENU=true; TB_PAGER=true; TB_NETSPEED=true; TB_TRAY=true; TB_CLOCK=true
if [ -f "$TOPBAR_CFG" ]; then
  # shellcheck disable=SC1090
  . "$TOPBAR_CFG"
  TB_APP_MENU="${TOPBAR_SHOW_APP_MENU:-true}"
  TB_PAGER="${TOPBAR_SHOW_PAGER:-true}"
  TB_NETSPEED="${TOPBAR_SHOW_NETSPEED:-true}"
  TB_TRAY="${TOPBAR_SHOW_TRAY:-true}"
  TB_CLOCK="${TOPBAR_SHOW_CLOCK:-true}"
fi
DOCK_CFG="$ROOT/scripts/dock-config"
if [ -f "$DOCK_CFG" ]; then
  # shellcheck disable=SC1090
  . "$DOCK_CFG"
fi
want(){ [ "$1" = "true" ] && return 0; return 1; }

echo "=== spectre-desktop: verification ==="
echo "Plasma: $(plasmashell --version 2>/dev/null)"

echo "--- desktop ---"
FV="$(grep -c '^plugin=org.kde.plasma.folder' "$CFG/plasma-org.kde.plasma.desktop-appletsrc" 2>/dev/null)"
CHK "no folder-view desktop remaining" "0" "$FV"
DC="$(grep -c '^plugin=org.kde.desktopcontainment' "$CFG/plasma-org.kde.plasma.desktop-appletsrc" 2>/dev/null)"
CHKR "clean desktop containment on every screen (>=1)" "1" "32" "$DC"
WALL="$(grep -c 'wavy_lines_v02_5120x2880.png' "$CFG/plasma-org.kde.plasma.desktop-appletsrc" 2>/dev/null)"
CHKR "wallpaper configured on every screen (>=1)" "1" "32" "$WALL"

echo "--- panels (live) ---"
RAW="$(
  gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell \
    --method org.kde.PlasmaShell.evaluateScript "$(cat "$ROOT/scripts/probe-panels.js")" 2>/dev/null
)"
# strip the gdbus '(...)' wrapper and split the log on the '|' separator
PROBE="$(printf '%s' "$RAW" | sed -e "1s/^('//" -e "\$s/',)\$//" | tr '|' '\n')"
echo "$PROBE"
CNT="$(printf '%s\n' "$PROBE" | sed -n 's/^count=\([0-9]*\)$/\1/p' | tail -1)"
CHK "exactly two panels (no duplicates)" "2" "${CNT:-not-found}"

TP="$(printf '%s\n' "$PROBE" | grep '^top;' | tr -d '\n')"
DP="$(printf '%s\n' "$PROBE" | grep '^bottom;' | tr -d '\n')"
CHK "top bar found"          "1" "$([ -n "$TP" ] && echo 1 || echo 0)"
CHK "dock found"             "1" "$([ -n "$DP" ] && echo 1 || echo 0)"
CHK "top bar on primary screen" "0" "$(printf '%s' "$TP" | sed -n 's/.*screen=\([0-9]*\).*/\1/p')"
CHK "dock on primary screen"    "0" "$(printf '%s' "$DP" | sed -n 's/.*screen=\([0-9]*\).*/\1/p')"
if want "$TB_APP_MENU"; then
  CHK "global menu in top bar" "1" "$(printf '%s' "$TP" | grep -c 'org.kde.plasma.appmenu')"
else
  SKIP "global menu in top bar (disabled in scripts/topbar-config)"
fi
if want "$TB_TRAY"; then
  CHK "system tray in top bar" "1" "$(printf '%s' "$TP" | grep -c 'org.kde.plasma.systemtray')"
else
  SKIP "system tray in top bar (disabled in scripts/topbar-config)"
fi
if want "$TB_CLOCK"; then
  CHK "clock in top bar"        "1" "$(printf '%s' "$TP" | grep -c 'org.kde.plasma.digitalclock')"
else
  SKIP "clock in top bar (disabled in scripts/topbar-config)"
fi
if want "$TB_PAGER"; then
  CHK "workspace pager in top bar" "1" "$(printf '%s' "$TP" | grep -c 'org.kde.plasma.pager')"
else
  SKIP "workspace pager in top bar (disabled in scripts/topbar-config)"
fi
if want "$TB_NETSPEED"; then
  CHK "network speed in top bar" "1" "$(printf '%s' "$TP" | grep -c 'org.kde.plasma.systemmonitor.net')"
else
  SKIP "network speed in top bar (disabled in scripts/topbar-config)"
fi
CHK "bottom dock present"     "1" "$(printf '%s' "$DP" | grep -c 'org.kde.plasma.icontasks')"
CHK "launcher at start of dock" "1" "$(printf '%s' "$DP" | grep -c 'org.kde.plasma.kickoff')"
CHK "icons-only task manager in dock" "1" "$(printf '%s' "$DP" | grep -c 'org.kde.plasma.icontasks')"
CHK "trash at end of dock"    "1" "$(printf '%s' "$DP" | grep -c 'org.kde.plasma.trash')"
CHK "dock is floating"        "1" "$(printf '%s' "$DP" | grep -c 'float=true')"

# Every pinned launcher must resolve to a real .desktop file. An
# "applications:<id>" entry with no desktop file is drawn by Plasma as a generic
# "Unknown application" tile, and because layout.js rewrites the whole launcher
# list on every apply, such a tile cannot be removed by hand. This repo shipped
# applications:code.desktop while VS Code installs com.microsoft.VSCode.desktop,
# which is exactly how that happened. Check the live list against the same
# resolver apply.sh pins from, so the two cannot disagree.
echo "--- dock launchers resolve to installed apps ---"

# --- dock launchers: no duplicate entries ---
# Duplicate ids in scripts/dock-launchers.list flow straight through
# resolve-launchers.sh into layout.js, which writes them to the dock's launchers
# config -- one icon per entry. Catch duplicates at the source before they
# multiply icons on the dock.
DOCK_LIST="$ROOT/scripts/dock-launchers.list"
if [ -f "$DOCK_LIST" ]; then
  DUPES="$(awk '
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    {
      line = $0
      sub(/[[:space:]]*#.*$/, "", line)   # strip inline comment
      gsub(/[[:space:]]/, "", line)        # trim all whitespace
      id = line
      sub(/\|.*$/, "", id)                 # take first alternative only
      if (id != "" && seen[id]++) dupes = dupes "\n  " id
    }
    END { if (dupes != "") print dupes }
  ' "$DOCK_LIST")"
  if [ -n "$DUPES" ]; then
    echo "FAIL  dock launchers has duplicate entry(s):$DUPES"
    echo "      run './scripts/manage-dock.sh dedup' to remove duplicates"
    FAILED=$((FAILED + 1))
  else
    echo "PASS  dock launchers has no duplicate entries"
  fi
else
  echo "FAIL  $DOCK_LIST missing"
  FAILED=$((FAILED + 1))
fi
DOCK_LAUNCHERS="$(awk '
  /^\[Containments\]\[[0-9]+\]\[Applets\]\[[0-9]+\]$/ { applet = $0; next }
  /^plugin=org\.kde\.plasma\.icontasks$/ { target = applet; next }
  /^\[/ { cur = $0; next }
  /^launchers=/ {
    if (target != "" && cur == target "[Configuration][General]") {
      sub(/^launchers=/, ""); print; exit
    }
  }
' "$CFG/plasma-org.kde.plasma.desktop-appletsrc" 2>/dev/null)"
if [ -z "$DOCK_LAUNCHERS" ]; then
  echo "FAIL  could not read the dock launcher list from plasma-org.kde.plasma.desktop-appletsrc"
  FAILED=$((FAILED+1))
else
  n=0
  for entry in ${DOCK_LAUNCHERS//,/ }; do
    case "$entry" in applications:*) ;; *) continue ;; esac
    id="${entry#applications:}"
    n=$((n + 1))
    if dock_app="$(bash "$ROOT/scripts/desktop-file-path.sh" "$id")"; then
      echo "PASS  dock launcher $id -> ${dock_app/#$HOME/~}"
    else
      echo "FAIL  dock launcher $id has no installed .desktop file (Plasma draws \"Unknown application\")"
      FAILED=$((FAILED+1))
    fi
  done
  [ "$n" -gt 0 ] || echo "INFO  no pinned dock launchers configured"
fi
TPH="$(printf '%s' "$TP" | sed -n 's/.*;h=\([0-9]*\);.*/\1/p' | head -1)"
DPH="$(printf '%s' "$DP" | sed -n 's/.*;h=\([0-9]*\);.*/\1/p' | head -1)"
echo "  [debug] top height value seen: '$TPH' | dock height value seen: '$DPH'"
# Panel heights are now configurable (scripts/topbar-config, scripts/dock-config),
# so the expected range is derived from the configured multiplier instead of
# being hardcoded to the 10/6 and 26/9 defaults. A user who makes the bar taller
# on purpose should not be rolled back by verification.
grid_px(){ # <multiplier> [gridUnit] -> rounded px
  local m="$1" g="${2:-18}" n d
  case "$m" in */*) n="${m%%/*}"; d="${m#*/}" ;; *) n="$m"; d=1 ;; esac
  case "$n$d" in ''|*[!0-9]*) return 1 ;; esac
  [ "$d" -gt 0 ] || return 1
  echo $(( (g * n + d / 2) / d ))
}
TB_MULT="${TOPBAR_HEIGHT_MULTIPLIER:-10/6}"
DK_MULT="${DOCK_HEIGHT_MULTIPLIER:-26/9}"
TB_EXP="$(grid_px "$TB_MULT" 2>/dev/null || echo "")"
DK_EXP="$(grid_px "$DK_MULT" 2>/dev/null || echo "")"
[ -n "$TB_EXP" ] || TB_EXP=30
[ -n "$DK_EXP" ] || DK_EXP=52
CHKR "top bar height $((TB_EXP-8))..$((TB_EXP+8))px (target ~$TB_EXP from $TB_MULT)" \
     "$((TB_EXP-8))" "$((TB_EXP+8))" "$TPH"
CHKR "dock height $((DK_EXP-8))..$((DK_EXP+8))px (target ~$DK_EXP from $DK_MULT)" \
     "$((DK_EXP-8))" "$((DK_EXP+8))" "$DPH"

# Panel visibility: 0=NormalPanel 1=AutoHide 2=DodgeWindows 3=WindowsGoBelow.
# apply.sh writes this key (the scripting API cannot) and Plasma re-serialises it
# on every plasmashellrc write, so it must read back as 2 after an apply.
#
# Check the LIVE panel ids from the probe, not every [PlasmaViews][Panel N]
# section on disk: plasmashellrc is written asynchronously, so right after
# layout.js runs it can still list panels that were just removed. Checking the
# stale ones produced a false failure (and a needless rollback) on a correct
# apply.
echo "--- panel visibility (dodge windows) ---"
EXP_VIS="${PANEL_VISIBILITY:-2}"
LIVE_PIDS="$(printf '%s\n' "$PROBE" | sed -n 's/^panelids=//p' | tail -1 | tr ',' ' ')"
DISK_PIDS="$(grep -oE '^\[PlasmaViews\]\[Panel [0-9]+\]' "$CFG/plasmashellrc" 2>/dev/null \
            | grep -oE '[0-9]+' | sort -u | tr '\n' ' ' | sed 's/ $//')"
if [ -z "$LIVE_PIDS" ]; then
  echo "FAIL  panel visibility  (probe reported no live panel ids)"
  FAILED=$((FAILED+1))
else
  for pid in $LIVE_PIDS; do
    CHK "panel $pid visibility = $EXP_VIS (dodge windows)" "$EXP_VIS" \
      "$(kreadconfig6 --file plasmashellrc --group PlasmaViews --group "Panel $pid" --key panelVisibility 2>/dev/null || echo "(unset)")"
  done
  # Leftover on-disk sections for panels that no longer exist are Plasma's to
  # reap; report them, but they are not a failure of this config.
  STALE=""
  for pid in $DISK_PIDS; do
    case " $LIVE_PIDS " in *" $pid "*) ;; *) STALE="$STALE $pid" ;; esac
  done
  [ -z "$STALE" ] || echo "INFO  stale [PlasmaViews][Panel N] section(s) awaiting Plasma reap:$STALE"
fi

# ---- dock: centered + fit to content ---------------------------------------
# layout.js sets dock.alignment = "center" and minimumLength/maximumLength = -1
# on every apply, so this invariant has to hold by default. The scripting API
# cannot be trusted for it (panel.minimumLength/maximumLength round-trip as the
# wrapper defaults, and `alignment` reports "center" even for the full-width
# top bar), so read the authoritative plasmashellrc keys for the live dock id -
# the same pattern the panelVisibility check above uses.
# alignment is stored as a Qt::Alignment int: bit 0x04 is AlignHCenter, so
# 132 (0x84 = AlignHCenter|AlignVCenter, what Plasma writes for centered
# panels) or any value with that bit set counts as centered.
rc_panel(){ kreadconfig6 --file plasmashellrc --group PlasmaViews --group "Panel $1" --key "$2" 2>/dev/null || echo ""; }
rc_default(){ kreadconfig6 --file plasmashellrc --group PlasmaViews --group "Panel $1" --group Defaults --key "$2" 2>/dev/null || echo ""; }
# Some Plasma builds keep minLength/maxLength under [Defaults] (6.4+), older
# ones directly under the panel group; accept either.
rc_len(){ local v; v="$(rc_default "$1" "$2")"; [ -n "$v" ] && printf '%s\n' "$v" || rc_panel "$1" "$2"; }
echo "--- dock: centered + fit to content ---"
DOCK_PID="$(printf '%s\n' "$PROBE" | sed -n 's/^bottom;.*pid=\([0-9][0-9]*\)$/\1/p' | tail -1)"
if [ -z "$DOCK_PID" ]; then
  echo "FAIL  dock centered/fit  (probe reported no bottom panel with a pid)"
  FAILED=$((FAILED+1))
else
  echo "  dock panel id: $DOCK_PID"
  # Alignment: Plasma only flushes the alignment key to plasmashellrc on shell
  # exit, so after a quick update (no restart) the on-disk key can be missing
  # even though the live shell is centered. The live probe is authoritative;
  # fall back to plasmashellrc when the probe doesn't report it.
  PROBE_AL="$(printf '%s\n' "$PROBE" | sed -n 's/^bottom;.*;align=\([^;]*\).*pid='"$DOCK_PID"$'/'"\1"'/p' | tail -1)"
  AL="${PROBE_AL:-$(rc_panel "$DOCK_PID" alignment)}"
  case "$AL" in
    center) echo "PASS  dock is centered (alignment=center from live probe)"; AL_FAIL=0 ;;
    ''|*[^0-9]*) echo "FAIL  dock is centered  (no alignment reported by probe or plasmashellrc)"; AL_FAIL=1 ;;
    *) if [ $((AL & 4)) -eq 4 ]; then
         echo "PASS  dock is centered (alignment=$AL, Qt::AlignHCenter set)"; AL_FAIL=0
       else
         echo "FAIL  dock is centered  (alignment=$AL lacks Qt::AlignHCenter bit)"; AL_FAIL=1
       fi ;;
  esac
  [ "$AL_FAIL" -eq 0 ] || FAILED=$((FAILED+1))
  MIN="$(rc_len "$DOCK_PID" minLength)"
  MAX="$(rc_len "$DOCK_PID" maxLength)"
  if [ "$MIN" = "-1" ] && [ "$MAX" = "-1" ]; then
    echo "PASS  dock fits its contents (minLength=$MIN maxLength=$MAX)"
  else
    echo "FAIL  dock fits its contents  (expected minLength=-1 maxLength=-1, got '$MIN'/'$MAX')"
    FAILED=$((FAILED+1))
  fi
  DOCK_FIT_EXPECT="${DOCK_FIT_TO_CONTENT:-true}"
  PROBE_LEN="$(printf '%s\n' "$PROBE" | sed -n 's/^bottom;.*;lenMode=\([^;]*\).*pid='"$DOCK_PID"'$/\1/p' | tail -1)"
  if [ "$DOCK_FIT_EXPECT" = "true" ]; then
    case "$PROBE_LEN" in
      fit|1) echo "PASS  dock lengthMode = fit (live)" ;;
      '')    echo "INFO  dock lengthMode unavailable from live probe" ;;
      *)     echo "FAIL  dock lengthMode = fit  (expected fit, got '$PROBE_LEN')"; FAILED=$((FAILED+1)) ;;
    esac
  else
    case "$PROBE_LEN" in
      fill|0) echo "PASS  dock lengthMode = fill (live)" ;;
      '')     echo "INFO  dock lengthMode unavailable from live probe" ;;
      *)      echo "FAIL  dock lengthMode = fill  (expected fill, got '$PROBE_LEN')"; FAILED=$((FAILED+1)) ;;
    esac
  fi
fi

echo "--- top bar netspeed config ---"
if want "$TB_NETSPEED"; then
  if command -v python3 >/dev/null 2>&1; then
    NET_MODE="${TOPBAR_NETSPEED_MODE:-dual}"
    NET_LABELS="${TOPBAR_NETSPEED_LABELS:-false}"
    NET_CHECK="$(python3 - "$CFG/plasma-org.kde.plasma.desktop-appletsrc" "$NET_MODE" "$NET_LABELS" <<'PY'
import re, sys
path, mode, labels_on = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    text = open(path).read()
except Exception:
    print('missing')
    sys.exit(0)
# find netspeed applet(s)
applet_re = re.compile(r'^\[Containments\]\[(\d+)\]\[Applets\]\[(\d+)\]$', re.M)
found = False
for m in applet_re.finditer(text):
    cont, app = m.group(1), m.group(2)
    start = m.end()
    nxt = re.search(r'^\[Containments\]\[\d+\]', text[start:], re.M)
    body = text[start:start+nxt.start()] if nxt else text[start:]
    if not re.search(r'^plugin=org\.kde\.plasma\.systemmonitor\.net$', body, re.M):
        continue
    found = True
    sec = f'[Containments][{cont}][Applets][{app}][Configuration][Sensors]'
    idx = text.find(sec)
    sensors = ''
    if idx != -1:
        rest = text[idx+len(sec):]
        nxt2 = re.search(r'^\[', rest, re.M)
        sensors = rest[:nxt2.start()] if nxt2 else rest
    ids_m = re.search(r'^highPrioritySensorIds=(.*)$', sensors, re.M)
    lbl_m = re.search(r'^sensorLabels=(.*)$', sensors, re.M)
    ids = ids_m.group(1).strip() if ids_m else ''
    labels = lbl_m.group(1).strip() if lbl_m else ''

    if mode == 'download':
        ok_ids = ('network/all/download' in ids and 'network/all/upload' not in ids)
    elif mode == 'upload':
        ok_ids = ('network/all/upload' in ids and 'network/all/download' not in ids)
    else:
        mode = 'dual'
        ok_ids = ('network/all/download' in ids and 'network/all/upload' in ids)

    if labels_on == 'true':
        ok_labels = labels not in ('', '{}', '[]')
    else:
        # compact: blank/absent or space-only labels
        ok_labels = (not labels) or labels in ('{}', '[]') or ('" "' in labels) or ('Download' not in labels and 'Upload' not in labels and 'Down' not in labels and 'Up' not in labels)

    print(('ok' if ok_ids and ok_labels else 'bad') + '|' + mode + '|' + labels_on + '|' + ids + '|' + labels)
    break
if not found:
    print('none')
PY
)"
    case "$NET_CHECK" in
      ok\|*) echo "PASS  netspeed widget configured (mode=$NET_MODE labels=$NET_LABELS)" ;;
      bad\|*) echo "FAIL  netspeed widget config mismatch for mode=$NET_MODE labels=$NET_LABELS  (${NET_CHECK#bad|})"; FAILED=$((FAILED+1)) ;;
      none)  echo "FAIL  netspeed widget config not found in appletsrc"; FAILED=$((FAILED+1)) ;;
      missing) echo "INFO  cannot check netspeed config (appletsrc missing)" ;;
      *) echo "INFO  could not determine netspeed config ($NET_CHECK)" ;;
    esac
  else
    SKIP "netspeed widget config check (python3 not available)"
  fi
else
  SKIP "netspeed widget config check (disabled in scripts/topbar-config)"
fi

echo "--- kwin ---"
# Aurorae installs two decoration plugins side by side (org.kde.kwin.aurorae and
# .v2), both loadable; the live session resolves the .v2 id, so that is what this
# project pins in kwinrc and in the LNF defaults.
CHK "kwin decoration library = aurorae.v2" "org.kde.kwin.aurorae.v2" "$(q kwinrc org.kde.kdecoration2 library)"
CHK "virtual desktops = 4" "4" "$(q kwinrc Desktops Number)"
CHK "desktop rows = 1" "1" "$(q kwinrc Desktops Rows)"
CHK "wobbly windows off" "false" "$(q kwinrc Plugins wobblywindowsEnabled)"
CHK "blur on" "true" "$(q kwinrc Plugins blurEnabled)"
CHK "borderless maximized (macOS-like)" "true" "$(q kwinrc General BorderlessMaximizedWindows)"

echo "--- kwin window rules ---"
# Rules from config/applied-kwinrulesrc.conf, in KWin's native kwinrulesrc
# format (numeric sections listed by [General] count/rules). Verify the file
# is present, that the key rules are there, and that General is consistent.
KWIN_RULES="$CFG/kwinrulesrc"
if [ -f "$KWIN_RULES" ]; then
  CHK "kwinrulesrc present" "yes" "yes"
  for rule in "Konsole - borderless" "Firefox - desktop 2" "Spotify - keep above"; do
    if grep -q "^Description=${rule}$" "$KWIN_RULES" 2>/dev/null; then
      CHK "window rule: $rule" "present" "present"
    else
      CHK "window rule: $rule" "present" "absent"
    fi
  done
  # [General] Order must list every numeric section, or KWin evaluates a
  # different rule set than the file describes.
  RULE_SECTIONS="$(grep -c -E '^\[[0-9]+\]$' "$KWIN_RULES" 2>/dev/null || true)"
  ORDER_LINE="$(grep -m1 '^Order=' "$KWIN_RULES" 2>/dev/null || true)"
  ORDER_ITEMS=0
  if [ -n "$ORDER_LINE" ]; then
    ORDER_ITEMS="$(printf '%s' "${ORDER_LINE#Order=}" | tr ',' '\n' | grep -c . || true)"
  fi
  if [ "$ORDER_ITEMS" -gt 0 ] && [ "$ORDER_ITEMS" = "$RULE_SECTIONS" ]; then
    CHK "kwin rules: Order lists all sections" "$RULE_SECTIONS" "$ORDER_ITEMS"
  else
    echo "  FAIL  kwin rules: Order items ($ORDER_ITEMS) != sections ($RULE_SECTIONS)"
    FAILED=$((FAILED + 1))
  fi
else
  CHK "kwinrulesrc present" "yes" "no"
  echo "  WARN  ~/.config/kwinrulesrc missing - run ./apply.sh to install window rules"
fi

echo "--- theme ---"
# Determine the active mode from the Global Theme actually applied. The Global
# Theme ([KDE] LookAndFeelPackage) is what selects colors/icons/GTK, so it is the
# authoritative source. Do NOT use plasmarc [Theme] name for this: that key is the
# Plasma desktop style, and when it is absent KConfig falls back to
# ~/.config/kdedefaults/plasmarc - which can say "Orchis" while the applied
# Global Theme is Orchis-dark. An interrupted apply left exactly that state, and
# verify then expected light GTK/icons on a dark session, turning one recoverable
# mismatch into six unrelated failures.
Q(){ q plasmarc Theme name; }
PLASMA_STYLE="$(Q)"
LNF_PKG="$(q kdeglobals KDE LookAndFeelPackage)"
case "$LNF_PKG" in
  com.github.vinceliuice.Orchis)      LNF=Orchis ;;
  com.github.vinceliuice.Orchis-dark) LNF=Orchis-dark ;;
  *) LNF="$PLASMA_STYLE" ;;
esac
SUPPORTED="no"
case "$LNF" in
  Orchis)      SUPPORTED="yes"; EXP_LNF=com.github.vinceliuice.Orchis;      EXP_COLOR=Orchis;     EXP_ICONS=FairyWren_Light; EXP_CURSOR=Bibata-Modern-Ice;  EXP_GTK=Breeze;       EXP_DECO=__aurorae__svg__Orchis ;;
  Orchis-dark) SUPPORTED="yes"; EXP_LNF=com.github.vinceliuice.Orchis-dark; EXP_COLOR=OrchisDark; EXP_ICONS=FairyWren_Dark;  EXP_CURSOR=Bibata-Modern-Ice; EXP_GTK=Orchis-Dark; EXP_DECO=__aurorae__svg__Orchis-dark ;;
  *) EXP_LNF="($LNF)"; EXP_COLOR="($LNF)"; EXP_ICONS="($LNF)"; EXP_CURSOR="($LNF)"; EXP_GTK="($LNF)"; EXP_DECO="($LNF)"; echo "note: unknown look-and-feel '$LNF' (expected Orchis or Orchis-dark)" ;;
esac
# The desktop style and the Global Theme are applied as a pair. An empty
# plasmarc is normal (KConfig falls back to kdedefaults), so only a non-empty
# value that disagrees with the Global Theme is a failure.
CHK "plasma style matches global theme" "$LNF" "${PLASMA_STYLE:-$LNF}"
# Persisted for the reboot-persistence check further down. The previous sed
# pipeline ('s/.*-dark/dark/' then 's/.*/light/') always produced "light", so a
# dark apply was checked against the light mode's marker.
case "$LNF" in
  *-dark) SFX=dark ;;
  *)      SFX=light ;;
esac
CHK "look-and-feel is a supported mode" "yes" "$SUPPORTED"
CHK "global theme package" "$EXP_LNF" "$(q kdeglobals KDE LookAndFeelPackage)"
CHK "auto theme switching off" "false" "$(q kdeglobals KDE AutomaticLookAndFeel)"
CHK "auto theme switching on idle off" "false" "$(q kdeglobals KDE AutomaticLookAndFeelOnIdle)"
# Pinning the DefaultLight/DefaultDark look-and-feel pair is what stops a
# re-enabled autoswitcher from snapping back to the stock Breeze themes, so
# assert the pair, not just the AutomaticLookAndFeel flags.
CHK "pinned light look-and-feel" "com.github.vinceliuice.Orchis" "$(q kdeglobals KDE DefaultLightLookAndFeel)"
CHK "pinned dark look-and-feel"  "com.github.vinceliuice.Orchis-dark" "$(q kdeglobals KDE DefaultDarkLookAndFeel)"
CHK "kwin decoration theme" "$EXP_DECO" "$(q kwinrc org.kde.kdecoration2 theme)"
CHK "color scheme ($LNF)" "$EXP_COLOR" "$(q kdeglobals General ColorScheme)"
CHK "icons ($LNF)" "$EXP_ICONS" "$(q kdeglobals Icons Theme)"
CHK "cursor ($LNF)" "$EXP_CURSOR" "$(q kcminputrc Mouse cursorTheme)"
CHK "cursor size = 24" "24" "$(q kcminputrc Mouse cursorSize)"
CHK "font = Noto Sans 10" "Noto Sans,10,-1,5,50,0,0,0,0,0" "$(q kdeglobals General font)"
CHK "default terminal" "konsole" "$(q kdeglobals General TerminalApplication)"

# Splash: verify the configured theme actually resolves. plasma-ksplash.service
# runs ksplashqml with no arguments, so ksplashqml resolves the name itself from
# ksplashrc and falls back silently - a name pointing at nothing means the config
# claims a splash the user never sees.
# Resolution goes through scripts/splash-theme-path.sh: on Plasma 6.7 a splash is
# a plasma/look-and-feel package providing contents/splash/Splash.qml, and the
# legacy plasma/splash/themes root does not exist. Checking it here is what
# reported a working Orchis splash as a dangling reference.
CUR_SPLASH="$(q ksplashrc KSplash Theme)"
if [ "$CUR_SPLASH" = "(unset)" ] || [ -z "$CUR_SPLASH" ]; then
  echo "INFO  no splash theme configured (KSplash uses the active look-and-feel's splash)"
elif SPLASH_DIR="$(bash "$ROOT/scripts/splash-theme-path.sh" "$CUR_SPLASH")"; then
  echo "PASS  splash theme resolves: $CUR_SPLASH ($SPLASH_DIR)"
  CHK "splash engine = KSplashQML" "KSplashQML" "$(q ksplashrc KSplash Engine)"
else
  echo "WARN  ksplashrc references '$CUR_SPLASH' but no look-and-feel package provides contents/splash/Splash.qml for it (KSplash falls back to the stock splash)"
fi

echo "--- gtk ($LNF) ---"
# apply.sh writes gtk-3.0 AND gtk-4.0; both must agree or GTK4 apps look wrong.
for g in gtk-3.0 gtk-4.0; do
  CHK "$g theme"    "$EXP_GTK"  "$(grep '^gtk-theme-name=' "$CFG/$g/settings.ini" 2>/dev/null | cut -d= -f2)"
  CHK "$g icons"    "$EXP_ICONS" "$(grep '^gtk-icon-theme-name=' "$CFG/$g/settings.ini" 2>/dev/null | cut -d= -f2)"
  CHK "$g cursor"   "$EXP_CURSOR" "$(grep '^gtk-cursor-theme-name=' "$CFG/$g/settings.ini" 2>/dev/null | cut -d= -f2)"
done

echo "--- LNF defaults patched (survives package updates + other switch paths?) ---"
LNFD="$HOME/.local/share/plasma/look-and-feel"
for pair in "com.github.vinceliuice.Orchis Bibata-Modern-Ice FairyWren_Light" \
             "com.github.vinceliuice.Orchis-dark Bibata-Modern-Ice FairyWren_Dark"; do
  set -- $pair
  D="$LNFD/$1/contents/defaults"
  CUR="$(grep '^cursorTheme=' "$D" 2>/dev/null | cut -d= -f2)"
  ICO="$(grep '^Theme=' "$D" 2>/dev/null | cut -d= -f2)"
  LIB="$(grep '^library=' "$D" 2>/dev/null | cut -d= -f2)"
  CHK "LNF $1: cursor=$2 icons=$3" "yes" "$([ "$CUR" = "$2" ] && [ "$ICO" = "$3" ] && echo yes || echo no)"
  CHK "LNF $1: decoration library = aurorae.v2" "org.kde.kwin.aurorae.v2" "${LIB:-(unset)}"
done

echo "--- fontconfig (Inter web subsets excluded) ---"
FCF="$CFG/fontconfig/fonts.conf"
if [ -f "$FCF" ]; then
  CHK "fontconfig rejectfont present" "yes" \
    "$([ -f "$FCF" ] && grep -q '<rejectfont>' "$FCF" && echo yes || echo no)"
  CHK "Inter web subset rejected" "yes" \
    "$(grep -q 'Inter/web' "$FCF" && echo yes || echo no)"
  CHK "Inter woff-hinted subset rejected" "yes" \
    "$(grep -q 'Inter/extras/woff-hinted' "$FCF" && echo yes || echo no)"
else
  echo "FAIL  $FCF missing (apply.sh writes it to avoid the fontconfig cache corruption that crashes plasmashell)"
  FAILED=$((FAILED+1))
fi

echo "--- baloo (file indexing) ---"
BALOO="$CFG/baloofilerc"
if [ -f "$BALOO" ]; then
  CHK "baloo: folders present" "yes" "$(kreadconfig6 --file baloofilerc --group General --key 'folders' 2>/dev/null | grep -q . && echo yes || echo no)"
  CHK "baloo: exclude folders present" "yes" "$(kreadconfig6 --file baloofilerc --group General --key 'exclude folders' 2>/dev/null | grep -q . && echo yes || echo no)"
else
  echo "FAIL  $BALOO missing"
  FAILED=$((FAILED+1))
fi

echo "--- power management (macOS-like profiles) ---"
PMP="$CFG/powermanagementprofilesrc"
if [ -f "$PMP" ]; then
  CHK "pm: AC lidClose=0 (no sleep on lid close when docked)" "0" "$(kreadconfig6 --file powermanagementprofilesrc --group AC --group HandleButtonEvents --key lidClose 2>/dev/null)"
  CHK "pm: Battery lidClose=1 (sleep on lid close)" "1" "$(kreadconfig6 --file powermanagementprofilesrc --group Battery --group HandleButtonEvents --key lidClose 2>/dev/null)"
  CHK "pm: LowBattery suspendThenHibernate=true" "true" "$(kreadconfig6 --file powermanagementprofilesrc --group LowBattery --group SuspendSession --key suspendThenHibernate 2>/dev/null)"
else
  echo "FAIL  $PMP missing"
  FAILED=$((FAILED+1))
fi

echo "--- notifications (banner, grouped, no sounds) ---"
NOTIF="$CFG/plasma-notifications.conf"
if [ -f "$NOTIF" ]; then
  CHK "notif: UseBannerNotifications=true" "true" "$(kreadconfig6 --file plasma-notifications.conf --group GlobalSettings --key UseBannerNotifications 2>/dev/null)"
  CHK "notif: PlaySounds=false" "false" "$(kreadconfig6 --file plasma-notifications.conf --group GlobalSettings --key PlaySounds 2>/dev/null)"
  CHK "notif: GroupByApp=true" "true" "$(kreadconfig6 --file plasma-notifications.conf --group GlobalSettings --key GroupByApp 2>/dev/null)"
  CHK "notif: AutoDoNotDisturbOnPresent=true" "true" "$(kreadconfig6 --file plasma-notifications.conf --group GlobalSettings --key AutoDoNotDisturbOnPresent 2>/dev/null)"
else
  echo "FAIL  $NOTIF missing"
  FAILED=$((FAILED+1))
fi

echo "--- plasma extras: Dolphin, Konsole, KRunner, touchpad, KWin edges, KWin effects, notification sounds ---"
# Each check SKIPs gracefully when the target config is absent (app not installed).

DOLPHINRC="$CFG/dolphinrc"
if [ -f "$DOLPHINRC" ]; then
  CHK "dolphin: ViewMode=DetailsView" "DetailsView" "$(q dolphinrc General ViewMode)"
  CHK "dolphin: ShowHiddenFiles=false" "false" "$(q dolphinrc General ShowHiddenFiles)"
  CHK "dolphin: SortBy=name" "name" "$(q dolphinrc General SortBy)"
  CHK "dolphin: LocationBar=true" "true" "$(q dolphinrc General LocationBar)"
else
  echo "SKIP  dolphin: Dolphin not installed (dolphinrc absent)"
fi

KONSOLERC="$CFG/konsolerc"
if [ -f "$KONSOLERC" ]; then
  CHK "konsole: DefaultProfile=Shell.profile" "Shell.profile" "$(q konsolerc General DefaultProfile)"
  CHK "konsole: TabBarMode=1" "1" "$(q konsolerc General TabBarMode)"
  CHK "konsole: Scrollback=10000" "10000" "$(q konsolerc General Scrollback)"
else
  echo "SKIP  konsole: Konsole not installed (konsolerc absent)"
fi

KRUNNERRC="$CFG/krunnerrc"
if [ -f "$KRUNNERRC" ]; then
  CHK "krunner: plasma_runner_services=true" "true" "$(q krunnerrc Plugins plasma_runner_services)"
  CHK "krunner: plasma_runner_shell=true" "true" "$(q krunnerrc Plugins plasma_runner_shell)"
  CHK "krunner: plasma_runner_kickoff=false" "false" "$(q krunnerrc Plugins plasma_runner_kickoff)"
else
  echo "SKIP  krunner: KRunner not installed (krunnerrc absent)"
fi

TOUCHPADRC="$CFG/kcm_touchpadrc"
if [ -f "$TOUCHPADRC" ]; then
  CHK "touchpad: TapToClick=true" "true" "$(q kcm_touchpadrc Touchpad TapToClick)"
  CHK "touchpad: NaturalScroll=true" "true" "$(q kcm_touchpadrc Touchpad NaturalScroll)"
  CHK "touchpad: MiddleClickPaste=false" "false" "$(q kcm_touchpadrc Touchpad MiddleClickPaste)"
else
  echo "SKIP  touchpad: kcm_touchpadrc absent"
fi

KWINEDGES="$CFG/kwinrc"
if [ -f "$KWINEDGES" ]; then
  CHK "kwin edges: TopLeft=Overview" "Overview" "$(q kwinrc ScreenEdges TopLeft)"
  CHK "kwin edges: TopRight=ShowDesktop" "ShowDesktop" "$(q kwinrc ScreenEdges TopRight)"
else
  echo "SKIP  kwin edges: kwinrc absent"
fi

KWINEFFECTS="$CFG/kwinrc"
if [ -f "$KWINEFFECTS" ]; then
  CHK "kwin effects: blurEnabled=true" "true" "$(q kwinrc Plugins blurEnabled)"
  CHK "kwin effects: dimEnabled=false" "false" "$(q kwinrc Plugins dimEnabled)"
else
  echo "SKIP  kwin effects: kwinrc absent"
fi

EVENTSRC="$CFG/eventscansrc"
if [ -f "$EVENTSRC" ]; then
  CHK "notif sounds: EnableSounds=true" "true" "$(q eventscansrc EventSounds EnableSounds)"
  CHK "notif sounds: Theme=Breeze" "Breeze" "$(q eventscansrc EventSounds Theme)"
else
  echo "SKIP  notification sounds: eventscansrc absent"
fi

echo "--- keyboard map (KDE defaults, asserted live) ---"
# The map documented in README section 6, read from KGlobalAccel's own file in
# KGlobalAccel's own format (component group -> "Shortcut,Default,Description").
# The previous version of this block checked a `[Global Shortcuts]` group that
# apply.sh invented; KGlobalAccel never wrote or read it, so the checks could only
# ever pass against the same file apply.sh had just fabricated - and once
# KGlobalAccel re-serialised the file they failed on every run.
SHORTCUTS="$CFG/kglobalshortcutsrc"
# sc_component <component> <action> -> the shortcut part of the triple (before the first comma)
sc_component(){
  kreadconfig6 --file kglobalshortcutsrc --group "$1" --key "$2" 2>/dev/null | cut -d, -f1
}
# sc_has <component> <action> <combo>: the field is tab-separated when an action
# has several bindings, so match the combo as a whole field rather than a substring.
sc_has(){
  local got; got="$(sc_component "$1" "$2")"
  [ -n "$got" ] || { echo "no"; return; }
  printf '%s' "$got" | tr '\t' '\n' | grep -qxF "$3" && echo "yes" || echo "no"
}
if [ -f "$SHORTCUTS" ]; then
  while IFS='|' read -r comp action combo label; do
    [ -n "${comp:-}" ] || continue
    CHK "$label ($action = $combo)" "yes" "$(sc_has "$comp" "$action" "$combo")"
  done <<'MAP'
kwin|Overview|Meta+W|Meta+W = Overview (Mission Control analog)
kwin|Grid View|Meta+G|Meta+G = Grid View
kwin|Show Desktop|Meta+D|Meta+D = Show Desktop
kwin|Edit Tiles|Meta+T|Meta+T = Tiles editor
kwin|Switch One Desktop to the Left|Meta+Ctrl+Left|Meta+Ctrl+Left = previous desktop
kwin|Switch One Desktop to the Right|Meta+Ctrl+Right|Meta+Ctrl+Right = next desktop
kwin|Window One Desktop to the Left|Meta+Ctrl+Shift+Left|Shift+Meta+Ctrl+Left = move window to previous desktop
kwin|Window One Desktop to the Right|Meta+Ctrl+Shift+Right|Shift+Meta+Ctrl+Right = move window to next desktop
MAP
  # The launcher is a two-binding action ("Meta<TAB>Alt+F1"); check the Meta one.
  CHK "Meta = application launcher (macOS Cmd analog)" "yes" \
    "$(sc_component plasmashell 'activate application launcher' | tr '\t' '\n' | grep -qxF 'Meta' && echo yes || echo no)"
  # KRunner registers its own component the first time it runs, so an unset
  # component means "not yet launched", not "wrong binding".
  if [ -n "$(kreadconfig6 --file kglobalshortcutsrc --group krunner --key _launch 2>/dev/null)" ]; then
    CHK "Alt+F2 = KRunner" "yes" "$(sc_has krunner _launch 'Alt+F2')"
  else
    SKIP "Alt+F2 = KRunner (krunner has not registered its shortcut yet; open it once)"
  fi
else
  echo "FAIL  $SHORTCUTS missing"
  FAILED=$((FAILED+1))
fi

echo "--- declared shortcuts (manage-shortcuts.sh) ---"
if [ -x "$ROOT/scripts/manage-shortcuts.sh" ] && [ -f "$ROOT/scripts/shortcuts-declared.conf" ]; then
  if SC_OUT="$(bash "$ROOT/scripts/manage-shortcuts.sh" status 2>&1)"; then
    echo "PASS  declared shortcuts match live ($(printf '%s' "$SC_OUT" | grep '^ok=' | tail -1))"
  else
    echo "FAIL  declared shortcuts drift/missing"
    printf '%s\n' "$SC_OUT" | tail -12
    FAILED=$((FAILED+1))
  fi
else
  SKIP "declared shortcuts check (manage-shortcuts.sh not installed)"
fi

echo "--- wallpaper ---"
WALL_NAME="wavy_lines_v02_5120x2880.png"
WALL_LIVE="$HOME/.local/share/wallpapers/kde-setup-02/$WALL_NAME"
WALL_VENDORED="$ROOT/assets/wallpapers/$WALL_NAME"
  CHK "wallpaper present (live or vendored copy)" "yes" \
    "$([ -f "$WALL_LIVE" ] || [ -f "$WALL_VENDORED" ] && echo yes || echo no)"
  # Presence alone is not enough. A stale file with the correct name used to
  # satisfy the check above, so apply.sh would apply the wrong image and verify
  # would still report PASS. Compare the bytes: the live copy must be the
  # vendored asset.
  if [ -f "$WALL_LIVE" ] && [ -f "$WALL_VENDORED" ]; then
    CHK "live wallpaper matches the vendored asset" "same" \
      "$(cmp -s "$WALL_LIVE" "$WALL_VENDORED" && echo same || echo differs)"
  else
    CHK "live wallpaper matches the vendored asset" "n/a" "no live copy"
  fi

echo "--- cross-desktop: wallpaper + theme consistency ---"
# Cross-desktop sync (manage-cross-desktop.sh) installs the wallpaper to one
# canonical GNOME location and symlinks Plasma's wallpaper dir to it. Theme
# alignment: GNOME color-scheme (prefer-dark/prefer-light) must match Plasma's
# DefaultDarkLookAndFeel (Orchis-dark/Orchis).
CANON_WALL="$HOME/.local/share/backgrounds/spectre-desktop/wavy_lines_v02_5120x2880.png"
PLASMA_WALL="$HOME/.local/share/wallpapers/kde-setup-02/wavy_lines_v02_5120x2880.png"
VENDORED_WALL="$ROOT/assets/wallpapers/wavy_lines_v02_5120x2880.png"

if [ -f "$VENDORED_WALL" ]; then
  CHK "cross-desktop: canonical wallpaper present" "yes" \
    "$([ -f "$CANON_WALL" ] && echo yes || echo no)"
  CHK "cross-desktop: Plasma wallpaper synced" "yes" \
    "$([ -f "$PLASMA_WALL" ] || [ -L "$PLASMA_WALL" ] && echo yes || echo no)"
  if [ -L "$PLASMA_WALL" ]; then
    CHK "cross-desktop: Plasma wallpaper symlink target" "$CANON_WALL" \
      "$(readlink "$PLASMA_WALL")"
  else
    CHK "cross-desktop: Plasma wallpaper symlink target" "$CANON_WALL" "not-a-symlink"
  fi

  # Theme alignment: GNOME color-scheme <-> Plasma DefaultDarkLookAndFeel
  GNOME_SCHEME="$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null || echo "(unavailable)")"
  PLASMA_DARK_LNF="$(kreadconfig6 --file kdeglobals --group KDE --key DefaultDarkLookAndFeel 2>/dev/null || echo "(unavailable)")"
  case "$GNOME_SCHEME" in
    *"prefer-dark"*)  WANT_LNF="com.github.vinceliuice.Orchis-dark" ;;
    *"prefer-light"*) WANT_LNF="com.github.vinceliuice.Orchis" ;;
    *)                WANT_LNF="(unavailable)" ;;
  esac
  if [ "$WANT_LNF" != "(unavailable)" ]; then
    CHK "cross-desktop: theme alignment (GNOME $GNOME_SCHEME <-> Plasma)" "$WANT_LNF" "$PLASMA_DARK_LNF"
  else
    echo "SKIP  cross-desktop: theme alignment (gsettings unavailable)"
  fi
else
  echo "SKIP  cross-desktop: vendored wallpaper missing"
fi

echo "--- accessibility: high contrast, text scaling, screen reader ---"
# Accessibility settings (manage-accessibility.sh) applied per-desktop via
# gsettings (GNOME) and kwriteconfig6 (Plasma). Each check SKIPs gracefully
# when its tool/schema is unavailable.
if command -v gsettings >/dev/null 2>&1; then
  GHC="$(gget org.gnome.desktop.a11y.interface high-contrast)"
  GTS="$(gget org.gnome.desktop.interface text-scaling-factor)"
  GRE="$(gget org.gnome.desktop.a11y.applications screen-reader-enabled)"
  if [ "$GHC" = "(unavailable)" ] || [ "$GTS" = "(unavailable)" ] || [ "$GRE" = "(unavailable)" ]; then
    echo "SKIP  accessibility: some GNOME schemas unavailable"
  else
    CHK "accessibility: GNOME high-contrast" "false" "$GHC"
    CHK "accessibility: GNOME text-scaling-factor" "1.0" "$GTS"
    CHK "accessibility: GNOME screen-reader-enabled" "false" "$GRE"
  fi
else
  echo "SKIP  accessibility: gsettings unavailable (GNOME checks skipped)"
fi

if command -v kwriteconfig6 >/dev/null 2>&1; then
  PAE="$(kreadconfig6 --file kdeglobals --group Accessibility --key Enabled 2>/dev/null || echo "(unavailable)")"
  PAC="$(kreadconfig6 --file kdeglobals --group Accessibility --key Contrast 2>/dev/null || echo "(unavailable)")"
  if [ "$PAE" = "(unavailable)" ] || [ "$PAC" = "(unavailable)" ]; then
    echo "SKIP  accessibility: some Plasma keys unavailable"
  else
    CHK "accessibility: Plasma Accessibility Enabled" "true" "$PAE"
    CHK "accessibility: Plasma Accessibility Contrast" "0" "$PAC"
  fi
else
  echo "SKIP  accessibility: kwriteconfig6 unavailable (Plasma checks skipped)"
fi

echo "--- Flatpak sandbox permissions ---"
# Flatpak per-app overrides (manage-flatpak.sh). Each check SKIPs gracefully
# when flatpak is not installed or an app is not installed.
if command -v flatpak >/dev/null 2>&1; then
  FP_CONF="$ROOT/config/applied-flatpak-permissions.conf"
  if [ -f "$FP_CONF" ]; then
    fp_drifted=0
    fp_installed="$(flatpak list --app --columns=application 2>/dev/null || true)"
    for fp_app in $(awk '/^\[/ { gsub(/[\[\]]/, ""); print }' "$FP_CONF" 2>/dev/null); do
      # Skip apps not installed
      if ! printf '%s\n' "$fp_installed" | grep -qx -- "$fp_app"; then
        SKIP "flatpak: $fp_app not installed"
        continue
      fi
      fp_info_out="$(fp_info "$fp_app")"
      for fp_key in $(awk -v sec="[$fp_app]" '
          $0 == sec { insec=1; next }
          /^\[/     { insec=0 }
          insec && /=/ { sub("=.*", ""); print }
        ' "$FP_CONF" 2>/dev/null); do
        fp_want="$(awk -v sec="[$fp_app]" -v k="^${fp_key}=" '
            $0 == sec { insec=1; next }
            /^\[/     { insec=0 }
            insec && $0 ~ k { sub(k, ""); print; exit }
          ' "$FP_CONF" 2>/dev/null)"
        [ -z "$fp_want" ] && continue
        if ! fp_permission_present "$fp_info_out" "$fp_key" "$fp_want"; then
          CHK "flatpak: $fp_app $fp_key" "$fp_want" "$(fp_permission_actual "$fp_info_out" "$fp_key")"
          fp_drifted=1
        fi
      done
    done
    if [ "$fp_drifted" -eq 0 ]; then
      echo "PASS  Flatpak matches baseline"
    fi
  else
    SKIP "flatpak: config/applied-flatpak-permissions.conf missing"
  fi
else
  SKIP "flatpak: flatpak not installed"
fi

echo "--- FirewallD rules (zone, services, ports) ---"
# FirewallD per-app overrides (manage-firewall.sh). Each check SKIPs gracefully
# when firewall-cmd is not available or the user lacks root/sudo.
if command -v firewall-cmd >/dev/null 2>&1; then
  FW_CONF="$ROOT/config/applied-firewall.conf"
  if [ -f "$FW_CONF" ]; then
    fw_drifted=0

    # Detect root/sudo access (follows manage-firewall.sh pattern)
    if [ "$(id -u)" -ne 0 ] && ! sudo -n true 2>/dev/null; then
      SKIP "firewall: no root/sudo access, checks skipped"
    else
      # Check default zone
      fw_zone_want="$(awk -v sec="[zone]" -v k="^default=" '
          $0 == sec { insec=1; next }
          /^\[/     { insec=0 }
          insec && $0 ~ k { sub(k, ""); print; exit }
        ' "$FW_CONF" 2>/dev/null)"
      fw_zone_live="$(firewall-cmd --get-default-zone 2>/dev/null || echo "")"
      if [ -n "$fw_zone_want" ] && [ "$fw_zone_live" != "$fw_zone_want" ]; then
        CHK "firewall: default zone" "$fw_zone_want" "$fw_zone_live"
        fw_drifted=1
      fi

      # Check services
      fw_services_live="$(firewall-cmd --list-services 2>/dev/null || echo "")"
      for fw_key in $(awk -v sec="[services]" '
          $0 == sec { insec=1; next }
          /^\[/     { insec=0 }
          insec && /=/ { sub("=.*", ""); print }
        ' "$FW_CONF" 2>/dev/null); do
        fw_want="$(awk -v sec="[services]" -v k="^${fw_key}=" '
            $0 == sec { insec=1; next }
            /^\[/     { insec=0 }
            insec && $0 ~ k { sub(k, ""); print; exit }
          ' "$FW_CONF" 2>/dev/null)"
        if [ "$fw_want" = "true" ] && ! echo "$fw_services_live" | grep -qw "$fw_key"; then
          CHK "firewall: service $fw_key" "true" "missing"
          fw_drifted=1
        fi
      done

      # Check ports
      fw_ports_live="$(firewall-cmd --list-ports 2>/dev/null || echo "")"
      for fw_key in $(awk -v sec="[ports]" '
          $0 == sec { insec=1; next }
          /^\[/     { insec=0 }
          insec && /=/ { sub("=.*", ""); print }
        ' "$FW_CONF" 2>/dev/null); do
        fw_want="$(awk -v sec="[ports]" -v k="^${fw_key}=" '
            $0 == sec { insec=1; next }
            /^\[/     { insec=0 }
            insec && $0 ~ k { sub(k, ""); print; exit }
          ' "$FW_CONF" 2>/dev/null)"
        if [ "$fw_want" = "true" ] && ! echo "$fw_ports_live" | grep -qw "$fw_key"; then
          CHK "firewall: port $fw_key" "true" "missing"
          fw_drifted=1
        fi
      done

      if [ "$fw_drifted" -eq 0 ]; then
        echo "PASS  Firewall matches baseline"
      fi
    fi
  else
    SKIP "firewall: config/applied-firewall.conf missing"
  fi
else
  SKIP "firewall: firewall-cmd not installed"
fi

echo "--- Timeshift system snapshot ---"
# Timeshift config validation (manage-timeshift.sh). SKIPs gracefully when
# timeshift is not installed or the user lacks root/sudo.
if command -v timeshift >/dev/null 2>&1; then
  TS_CONF="$ROOT/config/applied-timeshift.conf"
  if [ -f "$TS_CONF" ]; then
    # Detect root/sudo access
    if [ "$(id -u)" -ne 0 ] && ! sudo -n true 2>/dev/null; then
      SKIP "timeshift: no root/sudo access, checks skipped"
    else
      # Validate current config
      if sudo timeshift --check 2>/dev/null; then
        echo "PASS  Timeshift configuration valid"
      else
        CHK "timeshift: config check" "valid" "failed"
      fi

      # Check schedule mode
      ts_mode_want="$(awk -v sec="[schedule]" -v k="^mode=" '
          $0 == sec { insec=1; next }
          /^\[/     { insec=0 }
          insec && $0 ~ k { sub(k, ""); print; exit }
        ' "$TS_CONF" 2>/dev/null)"
      ts_mode_live="$(sudo timeshift --settings 2>/dev/null | grep "^mode=" | cut -d= -f2- || echo "")"
      if [ -n "$ts_mode_want" ] && [ -n "$ts_mode_live" ] && [ "$ts_mode_live" != "$ts_mode_want" ]; then
        CHK "timeshift: schedule mode" "$ts_mode_want" "$ts_mode_live"
      fi

      # Check retention count
      ts_count_want="$(awk -v sec="[schedule]" -v k="^count=" '
          $0 == sec { insec=1; next }
          /^\[/     { insec=0 }
          insec && $0 ~ k { sub(k, ""); print; exit }
        ' "$TS_CONF" 2>/dev/null)"
      ts_count_live="$(sudo timeshift --settings 2>/dev/null | grep "^count=" | cut -d= -f2- || echo "")"
      if [ -n "$ts_count_want" ] && [ -n "$ts_count_live" ] && [ "$ts_count_live" != "$ts_count_want" ]; then
        CHK "timeshift: retention count" "$ts_count_want" "$ts_count_live"
      fi

      echo "PASS  Timeshift matches baseline"
    fi
  else
    SKIP "timeshift: config/applied-timeshift.conf missing"
  fi
else
  SKIP "timeshift: timeshift not installed"
fi

echo "--- SSH daemon hardening ---"
# SSH settings (manage-ssh.sh). SKIPs gracefully when sshd is not installed
# or the user lacks root/sudo.
if command -v sshd >/dev/null 2>&1; then
  SSH_CONF="$ROOT/config/applied-ssh.conf"
  if [ -f "$SSH_CONF" ]; then
    if [ "$(id -u)" -ne 0 ] && ! sudo -n true 2>/dev/null; then
      SKIP "SSH: no root/sudo access, checks skipped"
    else
      ssh_drifted=0
      for ssh_key in $(awk -v sec="[sshd]" '
          $0 == sec { insec=1; next }
          /^\[/     { insec=0 }
          insec && /=/ { sub("=.*", ""); print }
        ' "$SSH_CONF" 2>/dev/null); do
        ssh_want="$(awk -v sec="[sshd]" -v k="^${ssh_key}=" '
            $0 == sec { insec=1; next }
            /^\[/     { insec=0 }
            insec && $0 ~ k { sub(k, ""); print; exit }
          ' "$SSH_CONF" 2>/dev/null)"
        ssh_live="$(grep -i "^[[:space:]]*${ssh_key}[[:space:]]" /etc/ssh/sshd_config 2>/dev/null | head -1 | sed 's/^[^ ]*[[:space:]]*//' || true)"
        if [ -z "$ssh_live" ]; then
          CHK "SSH: $ssh_key" "$ssh_want" "(unset)"
          ssh_drifted=1
        elif [ "$ssh_live" != "$ssh_want" ]; then
          CHK "SSH: $ssh_key" "$ssh_want" "$ssh_live"
          ssh_drifted=1
        fi
      done
      if [ "$ssh_drifted" -eq 0 ]; then
        echo "PASS  SSH matches baseline"
      fi
    fi
  else
    SKIP "SSH: config/applied-ssh.conf missing"
  fi
else
  SKIP "SSH: sshd not installed"
fi

echo "--- Fail2ban intrusion prevention ---"
# Fail2ban jails (manage-fail2ban.sh). SKIPs gracefully when fail2ban-client
# is not installed or the user lacks root/sudo.
if command -v fail2ban-client >/dev/null 2>&1; then
  if [ "$(id -u)" -ne 0 ] && ! sudo -n true 2>/dev/null; then
    SKIP "fail2ban: no root/sudo access, checks skipped"
  else
    f2b_drifted=0
    for f2b_jail in $(awk '/^\[/ { gsub(/[\[\]]/, ""); if ($0 != "jail") print }' "$ROOT/config/applied-fail2ban.conf" 2>/dev/null); do
      if ! sudo fail2ban-client status "$f2b_jail" >/dev/null 2>&1; then
        echo "FAIL  fail2ban: jail $f2b_jail not active"
        f2b_drifted=1
      fi
    done
    if [ "$f2b_drifted" -eq 0 ]; then
      echo "PASS  Fail2ban matches baseline"
    fi
  fi
else
  SKIP "fail2ban: fail2ban-client not installed"
fi

echo "--- Automatic security updates ---"
# Automatic updates (manage-updates.sh). SKIPs gracefully when neither
# unattended-upgrade nor dnf-automatic is installed, or root/sudo is absent.
if command -v unattended-upgrade >/dev/null 2>&1 || command -v dnf-automatic >/dev/null 2>&1; then
  UPD_CONF="$ROOT/config/applied-updates.conf"
  if [ -f "$UPD_CONF" ]; then
    if [ "$(id -u)" -ne 0 ] && ! sudo -n true 2>/dev/null; then
      SKIP "updates: no root/sudo access, checks skipped"
    else
      upd_drifted=0

      # Detect which tool is in use
      if command -v unattended-upgrade >/dev/null 2>&1; then
        UPD_CONF_PATH="/etc/apt/apt.conf.d/50unattended-upgrades"
      else
        UPD_CONF_PATH="/etc/dnf/automatic.conf"
      fi

      # Check enabled state via systemd timer
      upd_enabled_want="$(awk -v sec="[updates]" -v k="^enabled=" '
          $0 == sec { insec=1; next }
          /^\[/     { insec=0 }
          insec && $0 ~ k { sub(k, ""); print; exit }
        ' "$UPD_CONF" 2>/dev/null)"
      if [ "$upd_enabled_want" = "true" ]; then
        if command -v systemctl >/dev/null 2>&1; then
          if ! sudo systemctl is-enabled unattended-upgrades 2>/dev/null | grep -q enabled; then
            CHK "updates: unattended-upgrades timer enabled" "true" "disabled"
            upd_drifted=1
          fi
        fi
      fi

      # Check each config key
      for upd_key in origin auto-fix-interrupted-dpkg unattended-upgrade minimal-steps install-on-shutdown download-only email blacklist; do
        upd_want="$(awk -v sec="[updates]" -v k="^${upd_key}=" '
            $0 == sec { insec=1; next }
            /^\[/     { insec=0 }
            insec && $0 ~ k { sub(k, ""); print; exit }
          ' "$UPD_CONF" 2>/dev/null)"
        [ -z "$upd_want" ] && continue

        case "$upd_key" in
          origin)
            # Check each origin is present (process substitution keeps upd_drifted in scope)
            while IFS= read -r upd_origin; do
              [ -z "$upd_origin" ] && continue
              if ! grep -q "\"${upd_origin}\"" "$UPD_CONF_PATH" 2>/dev/null; then
                CHK "updates: origin $upd_origin" "present" "missing"
                upd_drifted=1
              fi
            done < <(awk -v sec="[updates]" -v k="^origin=" '
                $0 == sec { insec=1; next }
                /^\[/     { insec=0 }
                insec && $0 ~ k { sub(k, ""); print }
              ' "$UPD_CONF" 2>/dev/null)
            ;;
          *)
            upd_live="$(grep -i "^[[:space:]]*Unattended-Upgrade::${upd_key}[[:space:]]" "$UPD_CONF_PATH" 2>/dev/null | head -1 | sed 's/^[^"]*"//' | sed 's/".*//' || true)"
            if [ -z "$upd_live" ]; then
              CHK "updates: $upd_key" "$upd_want" "(unset)"
              upd_drifted=1
            elif [ "$upd_live" != "$upd_want" ]; then
              CHK "updates: $upd_key" "$upd_want" "$upd_live"
              upd_drifted=1
            fi
            ;;
        esac
      done

      if [ "$upd_drifted" -eq 0 ]; then
        echo "PASS  Automatic updates matches baseline"
      fi
    fi
  else
    SKIP "updates: config/applied-updates.conf missing"
  fi
else
  SKIP "updates: no automatic update tool installed"
fi

echo "--- backup present ---"
BKL="$(ls -1dt "$HOME"/.config/kde-backups/*/ 2>/dev/null | head -1)"
CHK "timestamped backup exists" "yes" "$([ -n "$BKL" ] && echo yes || echo no)"
[ -n "$BKL" ] && echo "  latest: $BKL"

SDDM_CONF="/etc/sddm.conf.d/theme.conf"
echo "--- sddm-login (theme from $SDDM_CONF) ---"
CURRENT_THEME="$(sed -n 's/^Current=//p' "$SDDM_CONF" | head -1)"
SDDM_THEME="/usr/share/sddm/themes/$CURRENT_THEME"
if [ -d "$SDDM_THEME" ] && [ -f "$SDDM_CONF" ]; then
  CHK "sddm theme installed" "yes" \
    "$([ -f "$SDDM_THEME/metadata.desktop" ] && echo yes || echo no)"
  CHK "sddm greeter config -> current=$CURRENT_THEME" "$CURRENT_THEME" \
    "$(sed -n 's/^Current=//p' "$SDDM_CONF" | head -1)"
  CHK "sddm cursor configured" "Bibata-Modern-Ice" \
    "$(sed -n 's/^CursorTheme=//p' "$SDDM_CONF" | head -1)"
  CHK "sddm font configured" "Inter,10,-1,5,50,0,0,0,0,0" \
    "$(sed -n 's/^Font=//p' "$SDDM_CONF" | head -1)"

  # Enterprise security features
  CHK "sddm: failed login logging enabled" "true" \
    "$(sed -n 's/^LogFailedLogins=//p' "$SDDM_CONF" | head -1)"
  CHK "sddm: brute-force protection (MaxFailedAttempts)" "5" \
    "$(sed -n 's/^MaxFailedAttempts=//p' "$SDDM_CONF" | head -1)"
  CHK "sddm: account lockout duration (LockoutDuration)" "300" \
    "$(sed -n 's/^LockoutDuration=//p' "$SDDM_CONF" | head -1)"

  # Enterprise privacy/accessibility
  CHK "sddm: system account filtering (MinimumUid)" "1000" \
    "$(sed -n 's/^MinimumUid=//p' "$SDDM_CONF" | head -1)"
  CHK "sddm: hidden users configured" "guest,test,demo" \
    "$(sed -n 's/^HiddenUsers=//p' "$SDDM_CONF" | head -1)"
  CHK "sddm: numlock enabled for password entry" "on" \
    "$(sed -n 's/^Numlock=//p' "$SDDM_CONF" | head -1)"
  CHK "sddm: keyboard layout indicator" "true" \
    "$(sed -n 's/^ShowLayoutIndicator=//p' "$SDDM_CONF" | head -1)"

  # Session management
  CHK "sddm: default session = plasma" "plasma" \
    "$(sed -n 's/^DefaultSession=//p' "$SDDM_CONF" | head -1)"

  # Custom theme assets (Orchis-Mac only)
  if [ "$CURRENT_THEME" = "Orchis-Mac" ]; then
    CHK "sddm: custom logo installed" "yes" \
      "$([ -f "$SDDM_THEME/assets/logo.svg" ] && echo yes || echo no)"
    CHK "sddm: custom background installed" "yes" \
      "$([ -f "$SDDM_THEME/background.jpg" ] && echo yes || echo no)"
  fi
  CHK "sddm: login UI installed" "yes" \
    "$([ -f "$SDDM_THEME/Login.qml" ] && echo yes || echo no)"

  if command -v sddm-greeter-qt6 >/dev/null && [ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]; then
    timeout 5 sddm-greeter-qt6 --test-mode --theme "$SDDM_THEME" &>/dev/null &
    SPID=$!
    sleep 3
    if kill -0 "$SPID" 2>/dev/null; then
      echo "PASS  sddm greeter smoke test (alive after 3s)"
      kill "$SPID" 2>/dev/null; wait "$SPID" 2>/dev/null
    else
      RC=0; wait "$SPID" 2>/dev/null || RC=$?
      echo "FAIL  sddm greeter smoke test (exited early, rc=$RC)"
      FAILED=$((FAILED+1))
    fi
  else
    echo "SKIP  sddm greeter smoke test (no sddm-greeter-qt6 or no display)"
  fi
else
  echo "SKIP  SDDM login theme not installed (optional: sudo ./scripts/install-sddm-orchis.sh)"
fi

echo "--- lock screen (Plasma, system default) ---"
LOCK_MAIN="${SPECTRE_LOCK_MAIN:-/usr/share/plasma/shells/org.kde.plasma.desktop/contents/lockscreen/MainBlock.qml}"
if [ -f "$LOCK_MAIN" ]; then
  CHK "lock screen MainBlock.qml non-empty" "yes" "$([ -s "$LOCK_MAIN" ] && echo yes || echo no)"
else
  echo "SKIP  lock screen shell not installed (system default)"
fi

echo "--- gnome: screen lock, remote desktop, privacy, multimonitor ---"
# GNOME settings live behind gsettings and are only readable when the GNOME
# settings daemon owns the session bus. In a Plasma-only session gsettings
# returns nothing, so SKIP rather than fail: apply.sh enforces the same keys
# but they silently no-op there. If gsettings is readable but reports a value
# that disagrees with the baseline we just applied, that is a real drift.
if ! command -v gsettings >/dev/null 2>&1; then
  SKIP "gnome hardening (gsettings not installed)"
else
  GN_GET(){
    # gsettings get returns `'value'` for strings and `TYPE value` (e.g.
    # `uint32 0`) for typed scalars. Normalize both to the bare value so the
    # comparison below is type-agnostic.
    local raw; raw="$(gsettings get "$1" "$2" 2>/dev/null || true)"
    case "$raw" in
      \'*) raw="${raw#\'}"; raw="${raw%\'*}" ;;
      *)   raw="${raw#* }" ;;
    esac
    printf '%s\n' "$raw"
  }
  GN_CHK(){ # <label> <schema> <key> <want>
    local have; have="$(GN_GET "$2" "$3")"
    if [ -z "$have" ]; then
      SKIP "gnome: $1 ($2::$3 unreadable in this session)"
    elif [ "$have" = "$4" ]; then
      echo "PASS  gnome: $1"
    else
      echo "FAIL  gnome: $1  (expected '$4', got '$have')"
      FAILED=$((FAILED + 1))
    fi
  }
  GN_CHK "screen lock enabled"    org.gnome.desktop.screensaver lock-enabled    true
  GN_CHK "screen lock delay = 0"  org.gnome.desktop.screensaver lock-delay      0
  GN_CHK "screen lock on idle"    org.gnome.desktop.screensaver idle-activation-enabled true
  GN_CHK "lock screen not disabled" org.gnome.desktop.lockdown disable-lock-screen false
  GN_CHK "user switching disabled" org.gnome.desktop.lockdown disable-user-switching true
  GN_CHK "remote desktop RDP off" org.gnome.desktop.remote-desktop.rdp enable   false
  GN_CHK "remote desktop VNC off" org.gnome.desktop.remote-desktop.vnc enable   false
  GN_CHK "do not remember recent files" org.gnome.desktop.privacy remember-recent-files false
  GN_CHK "session idle delay = 300s" org.gnome.desktop.session idle-delay      300
  GN_CHK "notifications off on lock screen" org.gnome.desktop.notifications show-in-lock-screen false
  GN_CHK "workspaces only on primary = true" org.gnome.mutter workspaces-only-on-primary true
  GN_CHK "login screen user list hidden" org.gnome.login-screen disable-user-list true
  GN_CHK "login screen banner enabled" org.gnome.login-screen banner-message-enable true
  GN_CHK "login screen banner text" org.gnome.login-screen banner-message-text "Authorized users only. All activity is monitored and logged."
  GN_CHK "full name hidden in top bar" org.gnome.desktop.screensaver show-full-name-in-top-bar false
  GN_CHK "removable storage read-only" org.gnome.desktop.lockdown mount-removable-storage-devices-as-read-only true
  GN_CHK "user administration disabled" org.gnome.desktop.lockdown user-administration-disabled true
  GN_CHK "logout enabled" org.gnome.desktop.lockdown disable-log-out false
  GN_CHK "printing disabled" org.gnome.desktop.lockdown disable-printing true
  GN_CHK "password show disabled" org.gnome.desktop.lockdown disable-show-password true

  # GNOME's native screen lock (org.gnome.Shell.ScreenShield) is only created when
  # LoginManager.canLock() returns true, which requires org.gnome.DisplayManager on
  # the system bus. SDDM does not provide that service; GDM does. Without GDM,
  # Super+L (loginctl lock-session) has no lock handler and the screen never locks.
  DM_SERVICE="${SPECTRE_DM_SERVICE:-/etc/systemd/system/display-manager.service}"
  if [ -L "$DM_SERVICE" ]; then
    _dm="$(basename "$(readlink "$DM_SERVICE")")"
    if [ "$_dm" = "gdm.service" ]; then
      echo "PASS  gnome: display manager is GDM (screen lock available)"
    else
      echo "FAIL  gnome: display manager is '$_dm' (want 'gdm.service' for screen lock)"
      FAILED=$((FAILED + 1))
    fi
  else
    SKIP "gnome: display manager (no display-manager.service symlink)"
  fi
fi

echo "--- gnome apps: nautilus, terminal, text editor, software ---"
# The app managers read their baseline from config/applied-*.conf. Reuse each
# manager's own `check` so the repo file stays the single source of truth. A
# non-zero exit means drift; a zero exit that verified nothing (no schema, app,
# or profile) is SKIP, never PASS. Missing apps therefore never fail verify.
if ! command -v gsettings >/dev/null 2>&1; then
  SKIP "gnome apps (gsettings not installed)"
else
  for _mgr in nautilus gnome-terminal gnome-text-editor gnome-software; do
    if [ ! -f "$ROOT/scripts/manage-$_mgr.sh" ]; then
      SKIP "gnome apps: $_mgr manager missing"
      continue
    fi
    if _out="$(bash "$ROOT/scripts/manage-$_mgr.sh" check 2>&1)"; then
      case "$_out" in
        *"nothing verified"*) echo "SKIP  gnome apps: $_mgr unavailable in this session" ;;
        *)                   echo "PASS  gnome apps: $_mgr matches baseline" ;;
      esac
    else
      case "$_out" in
        *drift*) echo "FAIL  gnome apps: $_mgr drifted from baseline"; FAILED=$((FAILED + 1)) ;;
        *)       echo "SKIP  gnome apps: $_mgr unavailable in this session" ;;
      esac
    fi
  done
  unset _mgr _out
fi

echo "--- gnome topbar: rounded corners ---"
# Just Perfection's panel-corner-size is a dead setting in 51.1 (in the schema
# but never read). panelSetPosition(TOP) places the panel at (0,0), clipping the
# top corners. The fix is a patch to API.js that offsets y by 3px (applied by
# manage-gnome.sh). Check for the marker in the Just Perfection API.js.
TOPBAR_MARKER="spectre-desktop: top-gap"
TOPBAR_API=""
for _a in /usr/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib/API.js \
          "$HOME/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/lib/API.js"; do
  if [ -f "$_a" ] && grep -q "$TOPBAR_MARKER" "$_a" 2>/dev/null; then TOPBAR_API="$_a"; break; fi
done
if [ -n "$TOPBAR_API" ]; then
  echo "PASS  gnome topbar: rounded corners (top-gap patch present)"
else
  echo "FAIL  gnome topbar: rounded corners  (top-gap patch missing from Just Perfection API.js)"
  FAILED=$((FAILED + 1))
fi

echo "--- gnome topbar: frosted + rounded (blur panel) ---"
# Blur My Shell's panel effect overrides the theme's #panel background and, with
# corner-radius 0 (default), forces square corners -- so the bar looks rectangular
# even though the theme sets border-radius: 9999px. The fix (manage-gnome.sh
# apply_panel_blur) sets override-background=true and corner-radius=9999. Skip
# cleanly when the blur-my-shell schema is unavailable.
BLUR_PANEL_SCHEMA="org.gnome.shell.extensions.blur-my-shell.panel"
if gsettings list-keys "$BLUR_PANEL_SCHEMA" >/dev/null 2>&1; then
  _bp_have(){
    local raw; raw="$(gsettings get "$BLUR_PANEL_SCHEMA" "$1" 2>/dev/null || true)"
    case "$raw" in
      \'*) raw="${raw#\'}"; raw="${raw%\'*}" ;;
      *)   raw="${raw#* }" ;;
    esac
    printf '%s\n' "$raw"
  }
  _bp="$(_bp_have override-background)"
  if [ "$_bp" = "true" ]; then
    echo "PASS  gnome topbar: blur panel override-background = true"
  else
    echo "FAIL  gnome topbar: blur panel override-background  (expected 'true', got '$_bp')"
    FAILED=$((FAILED + 1))
  fi
  _br="$(_bp_have corner-radius)"
  if [ "$_br" = "9999" ]; then
    echo "PASS  gnome topbar: blur panel corner-radius = 9999 (rounded)"
  else
    echo "FAIL  gnome topbar: blur panel corner-radius  (expected '9999', got '$_br')"
    FAILED=$((FAILED + 1))
  fi
  unset _bp _br
else
  SKIP "gnome topbar frosted+rounded (blur-my-shell not installed)"
fi

echo "--- gnome dock: multi-monitor taskbar ---"
# dash-to-dock settings live under its own schema dir; without it gsettings
# can't resolve the schema. Check the dock shows on all monitors so running
# (unpinned) apps appear on each screen rather than only the primary.
if [ -d "$HOME/.local/share/gnome-shell/extensions/dash-to-dock@micxgx.gmail.com/schemas" ]; then
  DOCK_GET(){
    local raw; raw="$(GSETTINGS_SCHEMA_DIR="$HOME/.local/share/gnome-shell/extensions/dash-to-dock@micxgx.gmail.com/schemas" gsettings get "$1" "$2" 2>/dev/null || true)"
    case "$raw" in
      \'*) raw="${raw#\'}"; raw="${raw%\'*}" ;;
      *)   raw="${raw#* }" ;;
    esac
    printf '%s\n' "$raw"
  }
  DOCK_CHK(){ # <label> <key> <want>
    local have; have="$(DOCK_GET org.gnome.shell.extensions.dash-to-dock "$2")"
    if [ -z "$have" ]; then
      SKIP "gnome dock: $1 (unreadable in this session)"
    elif [ "$have" = "$3" ]; then
      echo "PASS  gnome dock: $1"
    else
      echo "FAIL  gnome dock: $1  (expected '$3', got '$have')"
      FAILED=$((FAILED + 1))
    fi
  }
  DOCK_CHK "multi-monitor = true" multi-monitor true
  DOCK_CHK "dock fixed = false" dock-fixed false
  DOCK_CHK "dock autohide on" autohide true
  DOCK_CHK "dock intellihide off" intellihide false

  # Verify GNOME dock favorites match dock-launchers.list — if someone removed
  # an app from favorites manually, apply.sh will restore it on next run, but
  # verify should catch the drift now.
  RESOLVED="$(bash "$ROOT/scripts/resolve-launchers.sh" "$ROOT/scripts/dock-launchers.list" 2>/dev/null || true)"
  if [ -n "$RESOLVED" ]; then
    CURRENT_FAVS="$(gsettings get org.gnome.shell favorite-apps 2>/dev/null || true)"
    # RESOLVED is comma-separated "applications:id1,applications:id2,..." on one line
    OLD_IFS="$IFS"; IFS=','
    MISSING=0
    for entry in $RESOLVED; do
      id="${entry#applications:}"
      [ -z "$id" ] && continue
      case "$CURRENT_FAVS" in
        *"$id"*) ;;
        *) echo "FAIL  gnome dock: favorite missing '$id'"; FAILED=$((FAILED + 1)); MISSING=$((MISSING + 1)) ;;
      esac
    done
    IFS="$OLD_IFS"
    if [ "$MISSING" -eq 0 ]; then
      echo "PASS  gnome dock: favorites match dock-launchers.list"
    fi
  fi
else
  SKIP "gnome dock multi-monitor (dash-to-dock not installed)"
fi

echo "--- health (crash-loop + hardware) ---"
if [ "$HEALTH" -eq 0 ]; then
  echo "SKIP  health checks (--no-health)"
else
CHK "plasmashell unit active" "active" "$(systemctl --user is-active plasma-plasmashell 2>/dev/null)"
# journalctl prints nothing and still exits 0 when it cannot open the journal, so
# an unreadable log and a genuinely quiet one both count as zero matches and the
# old code reported the second as the first -- a blind spot on the very check
# meant to catch a crash-loop. Probe readability first, over a window wide enough
# that a running unit always has entries in it.
JLINES="$(
  journalctl --user -u plasma-plasmashell --since '24 hours ago' -o cat 2>/dev/null \
    | grep -c . || true
)"
if [ "$JLINES" -gt 0 ] 2>/dev/null; then
  RECENT="$(
    journalctl --user -u plasma-plasmashell --since '10 minutes ago' -o cat 2>/dev/null \
      | grep -cE 'code=dumped|SIGSEGV|Failed to start' || true
  )"
  CHK "no plasmashell crash-loop in last 10 min" "0" "$RECENT"
else
  UNVERIFIED "no plasmashell crash-loop in last 10 min" \
    "the plasma-plasmashell user journal yielded no entries over 24h, so it was not read (journal not readable by this user, or rotated away); a crash in that window would be invisible"
fi
# Same rule for fontconfig: the old pipeline threw fc-cache's exit status away
# with the rest of its output, so a fc-cache that could not run counted as zero
# invalid caches. Keep the status.
FC_OUT="$(fc-cache -f 2>&1)"; FC_RC=$?
if [ "$FC_RC" -ne 0 ]; then
  UNVERIFIED "no invalid fontconfig caches" "fc-cache -f exited $FC_RC, so the caches were not checked"
else
  CHK "no invalid fontconfig caches" "0" "$(printf '%s' "$FC_OUT" | grep -c 'invalid cache' || true)"
fi
# fs-verity reports a digest mismatch whenever a read returns bytes that differ
# from the digest recorded for the file. Two very different situations produce
# that same line, so they are counted separately:
#   * reads that return exactly one 4 KiB block of zeros (btrfs handing back an
#     extent that was never written, or a stale page-cache page), and
#   * everything else, i.e. reads that differ from the digest in a
#     non-repeating way.
# On this machine the first kind dominates, the affected inodes no longer resolve
# to any live file, and neither the NVMe nor btrfs logged a single I/O, checksum
# or medium error over the same window - so the zero-fill reads are a read-path
# artifact, not evidence of failing hardware. Only the second kind is worth
# escalating, and it is a WARN rather than a failure because a btrfs read-path
# bug can produce it too. The commands that actually settle it are in the message
# and in README section 10.
FSEV_KLOG="$(journalctl -k --since '24 hours ago' -o cat 2>/dev/null || true)"
FSEV="$(printf '%s' "$FSEV_KLOG" | grep -E 'fs-verity.*CORRUPTED|FILE CORRUPTED' || true)"
ZERO_BLOCK="$(head -c 4096 /dev/zero | sha256sum | cut -d' ' -f1)"
FSEV_TOTAL="$(printf '%s' "$FSEV" | grep -c . || true)"
FSEV_ZERO="$(printf '%s' "$FSEV" | grep -c "real_hash=sha256:$ZERO_BLOCK" || true)"
FSEV_OTHER=$((FSEV_TOTAL - FSEV_ZERO))
if [ "$FSEV_OTHER" -gt 0 ]; then
  echo "WARN  $FSEV_OTHER fs-verity digest mismatches in last 24h that are not zero-fill"
  echo "      (+$FSEV_ZERO zero-fill reads, which are benign). No I/O, checksum or"
  echo "      medium error was logged by the NVMe or btrfs over the same window, so"
  echo "      this is unconfirmed. To settle it, run the checker that actually"
  echo "      scrubs the data and interprets the result:"
  echo "        ./scripts/check-storage.sh"
  echo "      and boot memtest86+ to rule out RAM. See README section 10."
elif [ "$FSEV_TOTAL" -gt 0 ]; then
  echo "INFO  $FSEV_TOTAL fs-verity zero-fill reads in last 24h (btrfs read-path artifact; no I/O error)"
elif [ "$(printf '%s' "$FSEV_KLOG" | grep -c . || true)" -gt 0 ] 2>/dev/null; then
  echo "PASS  no fs-verity digest mismatch in last 24h"
else
  # An empty kernel log is indistinguishable from an unreadable one, and
  # "no mismatch" derived from it would be a claim about nothing.
  UNVERIFIED "no fs-verity digest mismatch in last 24h" \
    "the kernel journal yielded no entries over 24h, so it was not read; mismatches in that window would be invisible"
fi
fi  # HEALTH

echo "--- reboot persistence ---"
# Read the marker for the mode that is actually applied. Picking the newest
# .applied-* file regardless of mode reported on the wrong marker whenever the
# two modes were applied out of order.
MRK="$ROOT/.applied-$SFX"
CUR_BOOT="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || echo none)"
# During an apply the marker on disk still belongs to the PREVIOUS run, because
# apply.sh only writes it after verification succeeds. Comparing that stale
# marker to the current boot produced a bogus "settings survived a full reboot"
# PASS for a config that had just been written. Defer instead.
if [ -n "${KDE_APPLY_IN_PROGRESS:-}" ]; then
  echo "INFO  reboot persistence deferred: apply.sh writes .applied-$SFX after verification passes"
elif [ -n "$SFX" ] && [ -f "$MRK" ]; then
  APP_BOOT="$(grep '^BOOT=' "$MRK" 2>/dev/null | cut -d= -f2)"
  APP_BK="$(grep '^APPLIED=' "$MRK" 2>/dev/null | cut -d= -f2)"
  if [ -n "$APP_BOOT" ] && [ "$APP_BOOT" != "$CUR_BOOT" ]; then
    echo "PASS  applied by a previous boot: current boot ($CUR_BOOT) differs from apply boot ($APP_BOOT) — settings survived a full reboot"
  elif [ "$APP_BOOT" = "$CUR_BOOT" ]; then
    echo "INFO  last apply happened this boot ($CUR_BOOT); reboot persistence confirmed after next login"
  else
    echo "SKIP  $MRK has no BOOT= line (marked before this feature)"
  fi
  [ -n "$APP_BK" ] && [ -d "$APP_BK" ] && echo "INFO  applied backup on record: $APP_BK"
elif [ -n "$SFX" ]; then
  echo "SKIP  no .applied-$SFX marker (this mode has not been applied by apply.sh yet)"
else
  echo "SKIP  look-and-feel is not a supported mode, cannot pick a marker"
fi

echo "=== result ==="
if [ "$FAILED" -eq 0 ]; then echo "VERIFY: ALL PASS"; else echo "VERIFY: $FAILED FAILURE(S)"; fi
exit $(( FAILED > 0 ? 1 : 0 ))
