#!/usr/bin/env bash
# Tests for scripts/manage-flatpak.sh.
#
# Stubs flatpak so no live Flatpak session or overrides are touched.
# Everything runs under a temp $HOME and temp repo root.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

# --- temp repo root with script + config ------------------------------------
TESTROOT="$WORK/root"
mkdir -p "$TESTROOT/scripts" "$TESTROOT/config"
cp "$ROOT/scripts/manage-flatpak.sh" "$TESTROOT/scripts/"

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
EOF

# --- stub flatpak: record invocations + simulate current permissions --------
FP_LOG="$WORK/flatpak.log"
: > "$FP_LOG"
# Simulated current permissions: app-id -> "perm1=val1|perm2=val2"
PERM_STATE="$WORK/perm_state"
: > "$PERM_STATE"

mkdir -p "$WORK/bin"

cat > "$WORK/bin/flatpak" <<'STUB'
#!/bin/sh
# Record every invocation
printf '%s\n' "$*" >> "${FLATPAK_STUB_LOG:?}"

cmd="$1"; shift
case "$cmd" in
  override)
    # Simulate applying an override: record the permission in state.
    # flatpak override uses --key=value format; the app id is the last
    # non-flag argument.
    app=""
    for arg in "$@"; do
      case "$arg" in
        --*) ;;
        -*) ;;
        *) app="$arg" ;;
      esac
    done
    perm_type=""; perm_val=""
    for arg in "$@"; do
      case "$arg" in
        --filesystem=*) perm_type="filesystem"; perm_val="${arg#--filesystem=}" ;;
        --device=*)     perm_type="device";     perm_val="${arg#--device=}" ;;
        --talk-name=*)  perm_type="talk-name";  perm_val="${arg#--talk-name=}" ;;
        --own-name=*)   perm_type="own-name";   perm_val="${arg#--own-name=}" ;;
        --env=*)        perm_type="env";        perm_val="${arg#--env=}" ;;
        --network=*)    perm_type="network";    perm_val="${arg#--network=}" ;;
      esac
    done
    if [ -n "$app" ] && [ -n "$perm_type" ]; then
      printf '%s|%s=%s\n' "$app" "$perm_type" "$perm_val" >> "$PERM_STATE"
    fi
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
    if [ -n "$app" ]; then
      grep "^${app}|" "$PERM_STATE" 2>/dev/null | sed "s/^${app}|//" | tr '\n' ',' | sed 's/,$//' || true
      echo
    fi
    exit 0
    ;;
  list)
    # --app --columns=application
    if [ "$1" = "--app" ] && [ "$2" = "--columns=application" ]; then
      cut -d'|' -f1 "$PERM_STATE" 2>/dev/null | sort -u || true
    fi
    exit 0
    ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$WORK/bin/flatpak"

run_fp(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" ROOT="$TESTROOT" FLATPAK_STUB_LOG="$FP_LOG" PERM_STATE="$PERM_STATE" bash "$TESTROOT/scripts/manage-flatpak.sh" "$@"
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

echo "=== test-manage-flatpak: check (matches) ==="
OUT="$(run_fp check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-flatpak: check (drift) ==="
# Change applied conf so one value differs from stub state
sed -i 's/device=camera/device=all/' "$TESTROOT/config/applied-flatpak-permissions.conf"
OUT="$(run_fp check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac
# Restore
sed -i 's/device=all/device=camera/' "$TESTROOT/config/applied-flatpak-permissions.conf"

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
