#!/usr/bin/env bash
# Tests for scripts/manage-accessibility.sh.
#
# Stubs gsettings/kwriteconfig6/kreadconfig6 so live config is never mutated.
# Everything runs under a temp $HOME and a temp repo root. The applied config
# uses the real on-disk format (schema|key=value and file|group|key=value), so
# the parser is exercised against what apply.sh actually reads.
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

# Real config format: GNOME entries are schema|key, Plasma entries are
# file|group|key. A parser that only looks for "key=" matches none of these.
cat > "$TESTROOT/config/applied-accessibility.conf" <<'EOF'
[GNOME]
org.gnome.desktop.a11y.interface|high-contrast=false
org.gnome.desktop.interface|text-scaling-factor=1.0
org.gnome.desktop.a11y.applications|screen-reader-enabled=false

[Plasma]
kdeglobals|Accessibility|Enabled=true
kdeglobals|Accessibility|Contrast=0
EOF

# --- temp home ---
KDEGLOBALS="$WORK/.config/kdeglobals"
mkdir -p "$WORK/.config"
: > "$KDEGLOBALS"
GSET_LOG="$WORK/gsettings.log"
KWRITE_LOG="$WORK/kwriteconfig.log"
: > "$GSET_LOG"
: > "$KWRITE_LOG"

# --- stub config tools ---
mkdir -p "$WORK/bin"

cat > "$WORK/bin/gsettings" <<'STUB'
#!/bin/sh
cmd="$1"; shift
schema="$1"; shift
key="$1"; shift
case "$cmd" in
  get)
    case "$schema|$key" in
      "org.gnome.desktop.a11y.interface|high-contrast") echo "false" ;;
      "org.gnome.desktop.interface|text-scaling-factor") echo "1.0" ;;
      "org.gnome.desktop.a11y.applications|screen-reader-enabled") echo "false" ;;
      *) exit 1 ;;
    esac
    ;;
  set)
    if [ "${GSET_FAIL_KEY:-}" = "$key" ]; then
      echo "No such key" >&2
      exit 1
    fi
    printf '%s|%s|%s\n' "$schema" "$key" "$1" >> "${GSET_LOG:?}"
    ;;
  *) exit 1 ;;
esac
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
case "$file" in
  /*) : ;;
  *) file="$HOME/.config/$file" ;;
esac
if [ -n "$file" ] && [ -n "$key" ] && [ -n "$val" ]; then
  printf '%s|%s|%s=%s\n' "$file" "$group" "$key" "$val" >> "${KWRITE_LOG:?}"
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
case "$file" in
  /*) : ;;
  *) file="$HOME/.config/$file" ;;
esac
grep "^${key}=" "$file" 2>/dev/null | tail -1 | cut -d= -f2- || echo "(unset)"
STUB
chmod +x "$WORK/bin/kreadconfig6"

run_acc(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" GSET_LOG="$GSET_LOG" KWRITE_LOG="$KWRITE_LOG" \
    bash "$TESTROOT/scripts/manage-accessibility.sh" "$@"
}

echo "=== test-manage-accessibility: status ==="
OUT="$(run_acc status)"
case "$OUT" in
  *"Accessibility Status"* ) ok "status prints header" ;;
  *) no "status missing header: $OUT" ;;
esac
case "$OUT" in
  *"org.gnome.desktop.a11y.interface"* ) ok "status reads the GNOME high-contrast schema" ;;
  *) no "status missing high-contrast schema: $OUT" ;;
esac

echo "=== test-manage-accessibility: apply (dry-run) ==="
: > "$GSET_LOG"; : > "$KWRITE_LOG"
OUT="$(DRY_RUN=1 run_acc apply)"
case "$OUT" in
  *"would set gsettings org.gnome.desktop.a11y.interface high-contrast = false"* )
    ok "dry-run reports the GNOME high-contrast action" ;;
  *) no "dry-run missing high-contrast action: $OUT" ;;
esac
case "$OUT" in
  *"would set gsettings org.gnome.desktop.interface text-scaling-factor = 1.0"* )
    ok "dry-run reports the GNOME text-scaling action" ;;
  *) no "dry-run missing text-scaling action: $OUT" ;;
esac
case "$OUT" in
  *"would set kwriteconfig6 kdeglobals Accessibility Enabled = true"* )
    ok "dry-run reports the Plasma Enabled action" ;;
  *) no "dry-run missing Plasma Enabled action: $OUT" ;;
esac
case "$OUT" in
  *"would set kwriteconfig6 kdeglobals Accessibility Contrast = 0"* )
    ok "dry-run reports the Plasma Contrast action" ;;
  *) no "dry-run missing Plasma Contrast action: $OUT" ;;
esac
[ ! -s "$GSET_LOG" ] && ok "dry-run does not call gsettings set" || no "dry-run called gsettings set"
[ ! -s "$KWRITE_LOG" ] && ok "dry-run does not call kwriteconfig6" || no "dry-run called kwriteconfig6"

echo "=== test-manage-accessibility: apply (live) ==="
: > "$GSET_LOG"; : > "$KWRITE_LOG"
OUT="$(run_acc apply)"
case "$OUT" in
  *"Accessibility applied"* ) ok "live apply reports success" ;;
  *) no "live apply missing success: $OUT" ;;
esac
grep -qx 'org.gnome.desktop.a11y.interface|high-contrast|false' "$GSET_LOG" \
  && ok "apply sets GNOME high-contrast" || no "apply did not set high-contrast: $(cat "$GSET_LOG")"
grep -qx 'org.gnome.desktop.interface|text-scaling-factor|1.0' "$GSET_LOG" \
  && ok "apply sets GNOME text-scaling-factor" || no "apply did not set text-scaling-factor: $(cat "$GSET_LOG")"
grep -qx 'org.gnome.desktop.a11y.applications|screen-reader-enabled|false' "$GSET_LOG" \
  && ok "apply sets GNOME screen-reader-enabled" || no "apply did not set screen-reader-enabled: $(cat "$GSET_LOG")"
grep -q 'kdeglobals|Accessibility|Enabled=true' "$KWRITE_LOG" \
  && ok "apply sets Plasma Accessibility Enabled" || no "apply did not set Plasma Enabled: $(cat "$KWRITE_LOG")"
grep -q 'kdeglobals|Accessibility|Contrast=0' "$KWRITE_LOG" \
  && ok "apply sets Plasma Accessibility Contrast" || no "apply did not set Plasma Contrast: $(cat "$KWRITE_LOG")"

echo "=== test-manage-accessibility: check (matches) ==="
OUT="$(run_acc check)"
case "$OUT" in
  *"matches"* ) ok "check reports matches when in sync" ;;
  *) no "check did not report matches: $OUT" ;;
esac

echo "=== test-manage-accessibility: check (drift) ==="
# Change applied conf so one value differs from stub default
sed -i 's/|high-contrast=false/|high-contrast=true/' "$TESTROOT/config/applied-accessibility.conf"
OUT="$(run_acc check)"
case "$OUT" in
  *"drifted"* ) ok "check reports drifted when out of sync" ;;
  *) no "check did not report drifted: $OUT" ;;
esac
sed -i 's/|high-contrast=true/|high-contrast=false/' "$TESTROOT/config/applied-accessibility.conf"

echo "=== test-manage-accessibility: unavailable key warns and skips ==="
: > "$GSET_LOG"
OUT="$(GSET_FAIL_KEY=high-contrast run_acc apply 2>&1)"; RC=$?
[ $RC -eq 0 ] && ok "apply exits 0 when a GNOME key is unavailable" || no "apply exited $RC when a GNOME key is unavailable"
case "$OUT" in
  *"skipped org.gnome.desktop.a11y.interface high-contrast"* )
    ok "apply warns and skips the unavailable key" ;;
  *) no "apply missing skip warning for unavailable key: $OUT" ;;
esac
grep -q 'high-contrast' "$GSET_LOG" \
  && no "apply recorded a set for the unavailable key" \
  || ok "apply does not record a set for the unavailable key"
grep -qx 'org.gnome.desktop.interface|text-scaling-factor|1.0' "$GSET_LOG" \
  && ok "apply still sets the remaining GNOME keys" \
  || no "apply stopped after the unavailable key: $(cat "$GSET_LOG")"

echo "=== test-manage-accessibility: missing gsettings (not GNOME) ==="
# Hide gsettings without hiding the other tools the script needs. Using the
# real /usr/bin/gsettings would mutate live dconf, so a restricted PATH is the
# only safe way to test the not-installed branch.
NOGS="$WORK/nogsettings-bin"
mkdir -p "$NOGS"
for t in bash awk sed cat grep mv tail cut; do
  ln -s "$(command -v "$t")" "$NOGS/$t"
done
cp "$WORK/bin/kwriteconfig6" "$WORK/bin/kreadconfig6" "$NOGS/"
OUT="$(PATH="$NOGS" HOME="$WORK" GSET_LOG="$GSET_LOG" KWRITE_LOG="$KWRITE_LOG" \
  bash "$TESTROOT/scripts/manage-accessibility.sh" apply 2>&1)"; RC=$?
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
