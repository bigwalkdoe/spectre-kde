#!/usr/bin/env bash
# Tests for scripts/manage-gnome-software.sh.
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

run(){
  PATH="$WORK/bin:$PATH" HOME="$WORK" \
  GSETTINGS_STUB_DB="$DB" \
  bash "$ROOT/scripts/manage-gnome-software.sh" "$@"
}

echo "=== test-manage-gnome-software: apply ==="
run apply >/dev/null 2>&1
if grep -q 'org.gnome.software|allow-updates=true' "$DB"; then
  ok "allow-updates applied"
else
  no "allow-updates not applied"
fi

echo "=== test-manage-gnome-software: check passes after apply ==="
if run check >/dev/null 2>&1; then
  ok "check passes after apply"
else
  no "check fails after apply"
fi

echo "=== test-manage-gnome-software: check detects drift ==="
sed -i 's/|allow-updates=true/|allow-updates=false/' "$DB"
if run check >/dev/null 2>&1; then
  no "check does not detect drift"
else
  ok "check detects drift"
fi
run apply >/dev/null 2>&1

echo "=== test-manage-gnome-software: dry run ==="
cp "$DB" "$DB.bak"
DRY_RUN=1 run apply >/dev/null 2>&1
if cmp -s "$DB" "$DB.bak"; then
  ok "dry run leaves DB untouched"
else
  no "dry run modifies DB"
fi

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-gnome-software: ALL PASS"
  exit 0
else
  echo "test-manage-gnome-software: $fails FAILURE(S)"
  exit 1
fi
