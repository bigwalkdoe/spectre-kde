#!/usr/bin/env bash
# Tests for scripts/manage-flatpak.sh.
#
# Stubs flatpak so no live Flatpak session or overrides are touched.
# Everything runs under a temp $HOME and temp repo root.
#
# The `info --show-permissions` stub reproduces the real output shape:
# INI sections, plural list keys (filesystems=, devices=, shared=), and
# semicolon-separated values. Flatpak normalizes --filesystem=/home:rw to
# filesystems=/home; and merges the app's own devices into devices=all;dri;.
# A matcher that only looks for the CLI spelling (filesystem=) fails here.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# --- temp repo root with script + config ------------------------------------
TESTROOT="$WORK/root"
mkdir -p "$TESTROOT/scripts/lib" "$TESTROOT/config"
cp "$ROOT/scripts/manage-flatpak.sh" "$TESTROOT/scripts/"
cp "$ROOT/scripts/lib/flatpak.sh" "$TESTROOT/scripts/lib/"

# Applied config: app-id | permission-type | value
cat > "$TESTROOT/config/applied-flatpak-permissions.conf" <<'EOF'
[org.gnome.TextEditor]
filesystem=/home:ro
device=camera
talk-name=org.freedesktop.Notifications
env=GTK_THEME=Orchis-Dark

[org.mozilla.firefox]
filesystem=/home:ro
device=audio
network=true

[com.github.tchx84.Flatseal]
filesystem=/home:rw
device=all
EOF

# --- simulated Flatpak state ------------------------------------------------
INSTALLED_APPS="$WORK/installed_apps"
OVERRIDES="$WORK/overrides"
FP_LOG="$WORK/flatpak.log"
mkdir -p "$OVERRIDES"
: > "$FP_LOG"
cat > "$INSTALLED_APPS" <<'EOF'
org.gnome.TextEditor
org.mozilla.firefox
com.github.tchx84.Flatseal
EOF

cat > "$OVERRIDES/org.gnome.TextEditor" <<'EOF'
[Context]
shared=ipc;
sockets=fallback-x11;wayland;
devices=camera;dri;
filesystems=/home:ro;~/.config/gtk-3.0;

[Session Bus Policy]
org.freedesktop.Notifications=talk

[Environment]
GTK_THEME=Orchis-Dark
EOF

cat > "$OVERRIDES/org.mozilla.firefox" <<'EOF'
[Context]
shared=network;ipc;
devices=audio;dri;
filesystems=/home:ro;
EOF

# The live failure this test pins: --filesystem=/home:rw is stored as
# filesystems=/home; (the default rw suffix is omitted), and --device=all is
# merged with the app's own dri device as devices=all;dri;.
cat > "$OVERRIDES/com.github.tchx84.Flatseal" <<'EOF'
[Context]
shared=ipc;
devices=all;dri;
filesystems=/home;
EOF

mkdir -p "$WORK/bin"

cat > "$WORK/bin/flatpak" <<'STUB'
#!/bin/sh
# Record every invocation
printf '%s\n' "$*" >> "${FLATPAK_STUB_LOG:?}"

cmd="$1"; shift
case "$cmd" in
  override)
    # Record the call; the seeded state already represents the applied result.
    exit 0
    ;;
  info)
    # --show-permissions <app-id>
    app=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --show-permissions) shift; app="$1" ;;
        *) shift ;;
      esac
    done
    if [ -n "$app" ] && [ -f "${OVERRIDES:?}/$app" ]; then
      cat "$OVERRIDES/$app"
    fi
    exit 0
    ;;
  list)
    # --app --columns=application
    if [ "$1" = "--app" ] && [ "$2" = "--columns=application" ]; then
      cat "${INSTALLED_APPS:?}"
    fi
    exit 0
    ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$WORK/bin/flatpak"

run_fp(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" ROOT="$TESTROOT" FLATPAK_STUB_LOG="$FP_LOG" \
    INSTALLED_APPS="$INSTALLED_APPS" OVERRIDES="$OVERRIDES" \
    bash "$TESTROOT/scripts/manage-flatpak.sh" "$@"
}

echo "=== test-manage-flatpak: status ==="
OUT="$(run_fp status)"
case "$OUT" in
  *"Flatpak Permissions Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-flatpak: apply (dry-run) ==="
OUT="$(DRY_RUN=1 run_fp apply)"
case "$OUT" in
  *"would override"* ) ok "dry-run apply reports actions" ;;
  *) no "dry-run apply missing expected output: $OUT" ;;
esac
# Dry-run must NOT call flatpak override
grep -c 'override' "$FP_LOG" | grep -q '^0$' && ok "dry-run does not call flatpak override" || no "dry-run called flatpak override"

echo "=== test-manage-flatpak: apply (live) ==="
OUT="$(run_fp apply)"
case "$OUT" in
  *"Flatpak applied"* ) ok "live apply reports success" ;;
  *) no "live apply missing success: $OUT" ;;
esac
# Live apply should call flatpak override for each permission
grep -q 'override.*--filesystem=/home:ro.*org.gnome.TextEditor' "$FP_LOG" && ok "apply overrides TextEditor filesystem" || no "apply missing TextEditor filesystem override"
grep -q 'override.*--device=camera.*org.gnome.TextEditor' "$FP_LOG" && ok "apply overrides TextEditor device=camera" || no "apply missing TextEditor device=camera"
grep -q 'override.*--talk-name=org.freedesktop.Notifications.*org.gnome.TextEditor' "$FP_LOG" && ok "apply overrides TextEditor talk-name" || no "apply missing TextEditor talk-name"
grep -q 'override.*--env=GTK_THEME=Orchis-Dark.*org.gnome.TextEditor' "$FP_LOG" && ok "apply overrides TextEditor env" || no "apply missing TextEditor env"
grep -q 'override.*--filesystem=/home:ro.*org.mozilla.firefox' "$FP_LOG" && ok "apply overrides Firefox filesystem" || no "apply missing Firefox filesystem"
grep -q 'override.*--device=audio.*org.mozilla.firefox' "$FP_LOG" && ok "apply overrides Firefox device=audio" || no "apply missing Firefox device=audio"
grep -q 'override.*--network=true.*org.mozilla.firefox' "$FP_LOG" && ok "apply overrides Firefox network" || no "apply missing Firefox network override"
grep -q 'override.*--filesystem=/home:rw.*com.github.tchx84.Flatseal' "$FP_LOG" && ok "apply overrides Flatseal filesystem" || no "apply missing Flatseal filesystem override"
grep -q 'override.*--device=all.*com.github.tchx84.Flatseal' "$FP_LOG" && ok "apply overrides Flatseal device" || no "apply missing Flatseal device override"

echo "=== test-manage-flatpak: check (matches) ==="
OUT="$(run_fp check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac
case "$OUT" in
  *"drift"* ) no "check reported drift for semantically equal permissions: $OUT" ;;
  *) ok "check does not report drift for semantically equal permissions" ;;
esac

echo "=== test-manage-flatpak: check (drift) ==="
# Change applied conf so one value differs from stub state
sed -i 's/device=camera/device=audio/' "$TESTROOT/config/applied-flatpak-permissions.conf"
OUT="$(run_fp check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac
# Restore
sed -i 's/device=audio/device=camera/' "$TESTROOT/config/applied-flatpak-permissions.conf"

echo "=== test-manage-flatpak: missing flatpak (not installed) ==="
rm -f "$WORK/bin/flatpak"
OUT="$(run_fp apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when flatpak absent" || no "apply exited $RC when flatpak absent"
case "$OUT" in
  *"not installed"*|*"absent"*|*"skip"*|*"warn"* ) ok "apply warns when flatpak absent" ;;
  *) no "apply missing warning when flatpak absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-flatpak: ALL PASS"
  exit 0
fi
echo "test-manage-flatpak: $fails FAILURE(S)"
exit 1
