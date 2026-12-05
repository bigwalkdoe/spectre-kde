#!/usr/bin/env bash
# spectre-desktop -- scripts/diagnose-gnome-shake.sh
# Count gnome-shell's repeated stack-position assertion, optionally with one
# extension disabled, then restore the extension.
#
# Usage: ./scripts/diagnose-gnome-shake.sh [extension-uuid]
#   extension-uuid  if given, disable it for the sample window and re-enable on exit
#
# The assertion is:
#   meta_window_set_stack_position_no_sync: assertion 'window->stack_position >= 0' failed
set -u

EXT="${1:-}"
WINDOW="${WINDOW:-30}"
PATTERN='meta_window_set_stack_position_no_sync'
WAS_DISABLED=0

count_lines() {
  journalctl -b --no-pager 2>/dev/null | grep -c "$PATTERN" || true
}

restore_extension() {
  if [ "$WAS_DISABLED" -eq 1 ]; then
    echo "re-enabling $EXT"
    gnome-extensions enable "$EXT" >/dev/null 2>&1 || true
  fi
}

if [ -n "$EXT" ]; then
  if ! gnome-extensions list 2>/dev/null | grep -qx "$EXT"; then
    echo "extension not installed/enabled: $EXT" >&2
    exit 1
  fi
  echo "disabling $EXT for ${WINDOW}s"
  gnome-extensions disable "$EXT" || { echo "could not disable $EXT" >&2; exit 1; }
  WAS_DISABLED=1
  trap restore_extension EXIT INT TERM
fi

before="$(count_lines)"
echo "before: $before"
sleep "$WINDOW"
after="$(count_lines)"
delta=$((after - before))
echo "after:  $after"
echo "delta:  $delta over ${WINDOW}s"

if [ -n "$EXT" ]; then
  if [ "$delta" -eq 0 ]; then
    echo "RESULT: no new assertions with $EXT disabled"
  else
    echo "RESULT: $delta new assertions with $EXT disabled (not the sole trigger)"
  fi
else
  echo "RESULT: $delta new assertions in ${WINDOW}s (no extension toggled)"
fi

# Always print the current cadence so the operator can compare runs.
echo "cadence: $(journalctl -b --no-pager -o short-precise 2>/dev/null | grep "$PATTERN" | tail -2 | awk '{print $2}' | paste -sd' ' -)"

# Non-extension cause: a clipboard-polling daemon (e.g. ctxpane) spawns
# wl-paste/wl-copy every few seconds, which can drive the same assertion
# cadence even with every extension disabled. Sample for CLIP_SAMPLE seconds
# and name the parent process of each spawn.
CLIP_SAMPLE="${CLIP_SAMPLE:-10}"
echo "sampling clipboard pollers for ${CLIP_SAMPLE}s (wl-paste/wl-copy)..."
clip_log="$(mktemp)"
end=$(( $(date +%s) + CLIP_SAMPLE ))
while [ "$(date +%s)" -lt "$end" ]; do
  ps -eo ppid=,comm=,args= 2>/dev/null \
    | grep -iE 'wl-paste|wl-copy' | grep -v grep \
    | while IFS= read -r line; do
        ppid="$(printf '%s' "$line" | awk '{print $1}')"
        pcomm="$(ps -o comm= -p "$ppid" 2>/dev/null || echo '?')"
        printf '%s\n' "$pcomm" >> "$clip_log"
      done
  sleep 0.2
done
if [ -s "$clip_log" ]; then
  echo "clipboard pollers (parent process -> spawn count):"
  sort "$clip_log" | uniq -c | sort -rn | sed 's/^/  /'
else
  echo "no wl-paste/wl-copy spawns observed"
fi
rm -f "$clip_log"
