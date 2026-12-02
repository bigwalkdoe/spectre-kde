#!/usr/bin/env bash
# Tests for scripts/manage-accessibility.sh.
#
# Stubs gsettings/kwriteconfig6/kreadconfig6 so live config is never mutated.
# Everything runs under a temp $HOME and a temp repo root.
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
cp "$ROOT/scripts/manage-accessibility.sh" "$TESTROOT/scripts/"

# Applied config matching stub defaults (so check reports "matches")
cat > "$TESTROOT/config/applied-accessibility.conf" <<'EOF'
[GNOME]
high-contrast=false
text-scaling-factor=1.0
screen-reader-enabled=false

[Plasma]
accessibility-enabled=true
contrast=0
EOF

# --- temp home ---
KDEGLOBALS="$WORK/.config/kdeglobals"
KCMINPUTRC="$WORK/.config/kcminputrc"
mkdir -p "$WORK/.config"
touch "$KDEGLOBALS" "$KCMINPUTRC"

# --- stub config tools ---
mkdir -p "$WORK/bin"

cat > "$WORK/bin/gsettings" <<'STUB'
#!/bin/sh
cmd="$1"; shift
schema="$1"; shift
key="$1"; shift
if [ "$cmd" = "get" ]; then
  case "$schema|$key" in
    "org.gnome.desktop.interface|high-contrast") echo "false" ;;
    "org.gnome.desktop.interface|text-scaling-factor") echo "1.0" ;;
    "org.gnome.desktop.interface|screen-reader-enabled") echo "false" ;;
    *) exit 1 ;;
  esac
elif [ "$cmd" = "set" ]; then
  exit 0
fi
STUB
chmod +x "$WORK/bin/gsettings"

cat > "$WORK/bin/kwriteconfig6" <<'STUB'
#!/bin/sh
# stub kwriteconfig6: --file <file> --group <group> --key <key> <value>
file=""; key=""; val=""; group=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) shift; file="$1" ;;
    --group) shift; group="$1" ;;
    --key) shift; key="$1" ;;
    *) val="$1" ;;
  esac
  shift
done
if [ -n "$file" ] && [ -n "$key" ] && [ -n "$val" ]; then
  grep -v "^${key}=" "$file" 2>/dev/null > "${file}.tmp" || true
  echo "${key}=${val}" >> "${file}.tmp"
  mv "${file}.tmp" "$file"
fi
exit 0
STUB
chmod +x "$WORK/bin/kwriteconfig6"

cat > "$WORK/bin/kreadconfig6" <<'STUB'
#!/bin/sh
# stub kreadconfig6: --file <file> --group <group> --key <key>
file=""; key=""
while [ $# -gt 0 ]; do
  case "$1" in
    --file) shift; file="$1" ;;
    --group) shift ;;
    --key) shift; key="$1" ;;
    *) ;;
  esac
  shift
done
grep "^${key}=" "$file" 2>/dev/null | tail -1 | cut -d= -f2- || echo "(unset)"
STUB
chmod +x "$WORK/bin/kreadconfig6"

run_acc(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" ROOT="$TESTROOT" bash "$TESTROOT/scripts/manage-accessibility.sh" "$@"
}

echo "=== test-manage-accessibility: status ==="
OUT="$(run_acc status)"
case "$OUT" in
  *"Accessibility Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac

echo "=== test-manage-accessibility: apply (dry-run) ==="
OUT="$(DRY_RUN=1 run_acc apply)"
case "$OUT" in
  *"would set"* ) ok "dry-run apply reports actions" ;;
  *) no "dry-run apply missing expected output: $OUT" ;;
esac

echo "=== test-manage-accessibility: apply (live) ==="
OUT="$(run_acc apply)"
case "$OUT" in
  *"Accessibility applied"* ) ok "live apply reports success" ;;
  *) no "live apply missing success: $OUT" ;;
esac

echo "=== test-manage-accessibility: check (matches) ==="
OUT="$(run_acc check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-accessibility: check (drift) ==="
# Change applied conf so one value differs from stub default
sed -i 's/high-contrast=false/high-contrast=true/' "$TESTROOT/config/applied-accessibility.conf"
OUT="$(run_acc check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac

echo "=== test-manage-accessibility: missing gsettings (not GNOME) ==="
rm -f "$WORK/bin/gsettings"
OUT="$(run_acc apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when gsettings absent" || no "apply exited $RC when gsettings absent"
case "$OUT" in
  *"not installed"*|*"absent"*|*"skip"*|*"warn"* ) ok "apply warns when gsettings absent" ;;
  *) no "apply missing warning when gsettings absent: $OUT" ;;
esac

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-accessibility: ALL PASS"
  exit 0
fi
echo "test-manage-accessibility: $fails FAILURE(S)"
exit 1
