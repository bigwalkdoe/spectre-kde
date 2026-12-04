#!/usr/bin/env bash
# Tests for scripts/manage-gnome-terminal.sh.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

DB="$WORK/gsettings.db"
: > "$DB"
mkdir -p "$WORK/bin"

# --- stub gsettings: schema|key=value store ---
cat > "$WORK/bin/gsettings" <<'STUB'
#!/bin/sh
db="${GSETTINGS_STUB_DB:?}"
cmd="$1"; shift
case "$cmd" in
  get)
    schema="$1"; key="$2"
    val="$(awk -v p="$schema|$key=" 'index($0,p)==1 {print substr($0, length(p)+1); exit}' "$db")"
    [ -n "$val" ] || exit 1
    printf '%s\n' "$val"
    ;;
  set)
    schema="$1"; key="$2"; val="$3"
    tmp="$(mktemp)"
    awk -v p="$schema|$key=" 'index($0,p)==1 {next} {print}' "$db" > "$tmp"
    printf '%s|%s=%s\n' "$schema" "$key" "$val" >> "$tmp"
    mv "$tmp" "$db"
    ;;
esac
STUB
chmod +x "$WORK/bin/gsettings"

# Seed the default terminal profile UUID (the manager requires one).
printf "org.gnome.Terminal.ProfilesList|default='test-uuid'\n" >> "$DB"

run(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" \
  GSETTINGS_STUB_DB="$DB" \
  bash "$ROOT/scripts/manage-gnome-terminal.sh" "$@"
}

echo "=== test-manage-gnome-terminal: apply ==="
run apply >/dev/null 2>&1
if grep -q '|font=Monospace 12' "$DB"; then
  ok "font applied"
else
  no "font not applied"
fi

echo "=== test-manage-gnome-terminal: check passes after apply ==="
if run check >/dev/null 2>&1; then
  ok "check passes after apply"
else
  no "check fails after apply"
fi

echo "=== test-manage-gnome-terminal: check detects drift ==="
sed -i 's/|font=Monospace 12/|font=Monospace 14/' "$DB"
if run check >/dev/null 2>&1; then
  no "check does not detect drift"
else
  ok "check detects drift"
fi
run apply >/dev/null 2>&1

echo "=== test-manage-gnome-terminal: dry run ==="
cp "$DB" "$DB.bak"
DRY_RUN=1 run apply >/dev/null 2>&1
if cmp -s "$DB" "$DB.bak"; then
  ok "dry run leaves DB untouched"
else
  no "dry run modifies DB"
fi

echo "=== test-manage-gnome-terminal: no profile is skipped ==="
: > "$WORK/empty.db"
if PATH="$WORK/bin:$PATH" HOME="$WORK" GSETTINGS_STUB_DB="$WORK/empty.db" \
   bash "$ROOT/scripts/manage-gnome-terminal.sh" apply >/dev/null 2>&1; then
  ok "missing profile warns and skips (exit 0)"
else
  no "missing profile is not a graceful skip"
fi

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-gnome-terminal: ALL PASS"
  exit 0
else
  echo "test-manage-gnome-terminal: $fails FAILURE(S)"
  exit 1
fi
