#!/usr/bin/env bash
# Tests for scripts/manage-gnome-text-editor.sh.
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

# --- stub gsettings: typed output, unknown keys rejected, enums validated ---
cat > "$WORK/bin/gsettings" <<'STUB'
#!/bin/sh
db="${GSETTINGS_STUB_DB:?}"
cmd="$1"; shift
schema="$1"; key="$2"

[ "$schema" = org.gnome.TextEditor ] || exit 1
case "$key" in
  custom-font|style-scheme|indent-style) kind=str ;;
  use-system-font|show-line-numbers|highlight-current-line|wrap-text) kind=bool ;;
  tab-width) kind=uint32 ;;
  *) exit 1 ;;
esac

case "$cmd" in
  get)
    val="$(awk -v p="$schema|$key=" 'index($0,p)==1 {print substr($0, length(p)+1); exit}' "$db")"
    [ -n "$val" ] || exit 1
    case "$kind" in
      str)    printf "'%s'\n" "$val" ;;
      uint32) printf 'uint32 %s\n' "$val" ;;
      *)      printf '%s\n' "$val" ;;
    esac
    ;;
  set)
    val="$3"
    case "$key" in
      indent-style)
        case "$val" in tab|space) ;; *) exit 1 ;; esac ;;
    esac
    case "$kind" in
      bool)   case "$val" in true|false) ;; *) exit 1 ;; esac ;;
      uint32) case "$val" in ''|*[!0-9]*) exit 1 ;; esac ;;
    esac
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
  bash "$ROOT/scripts/manage-gnome-text-editor.sh" "$@"
}

echo "=== test-manage-gnome-text-editor: apply ==="
run apply >/dev/null 2>&1
for want in \
  'org.gnome.TextEditor|custom-font=Monospace 12' \
  'org.gnome.TextEditor|indent-style=space' \
  'org.gnome.TextEditor|tab-width=4'; do
  if grep -qF "$want" "$DB"; then
    ok "$(printf '%s' "$want" | sed 's/.*|//') applied"
  else
    no "$want not applied"
  fi
done

echo "=== test-manage-gnome-text-editor: stub rejects invalid indent-style ==="
if PATH="$WORK/bin:$PATH" GSETTINGS_STUB_DB="$DB" \
   gsettings set org.gnome.TextEditor indent-style spaces >/dev/null 2>&1; then
  no "stub accepted the invalid enum value 'spaces'"
else
  ok "stub rejects the invalid enum value 'spaces'"
fi

echo "=== test-manage-gnome-text-editor: check passes after apply ==="
if run check >/dev/null 2>&1; then
  ok "check passes after apply (quoted string + uint32 normalized)"
else
  no "check fails after apply"
fi

echo "=== test-manage-gnome-text-editor: check detects drift ==="
sed -i 's/|custom-font=Monospace 12/|custom-font=Monospace 14/' "$DB"
if run check >/dev/null 2>&1; then
  no "check does not detect drift"
else
  ok "check detects drift"
fi
run apply >/dev/null 2>&1

echo "=== test-manage-gnome-text-editor: dry run ==="
cp "$DB" "$DB.bak"
DRY_RUN=1 run apply >/dev/null 2>&1
if cmp -s "$DB" "$DB.bak"; then
  ok "dry run leaves DB untouched"
else
  no "dry run modifies DB"
fi

echo "=== test-manage-gnome-text-editor: missing schema is skipped ==="
mkdir -p "$WORK/noschema"
printf '#!/bin/sh\nexit 1\n' > "$WORK/noschema/gsettings"
chmod +x "$WORK/noschema/gsettings"
if PATH="$WORK/noschema:$WORK/bin:$PATH" HOME="$WORK" GSETTINGS_STUB_DB="$DB" \
   bash "$ROOT/scripts/manage-gnome-text-editor.sh" apply >/dev/null 2>&1; then
  ok "missing schema apply exits 0"
else
  no "missing schema apply is not a graceful skip"
fi
out="$(PATH="$WORK/noschema:$WORK/bin:$PATH" HOME="$WORK" GSETTINGS_STUB_DB="$DB" \
       bash "$ROOT/scripts/manage-gnome-text-editor.sh" check 2>&1)" && rc=0 || rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'nothing verified'; then
  ok "missing schema check reports nothing verified"
else
  no "missing schema check did not skip cleanly" "$out"
fi

echo "=== test-manage-gnome-text-editor: empty config is a no-op ==="
mkdir -p "$WORK/emptyrepo/scripts" "$WORK/emptyrepo/config"
cp "$ROOT/scripts/manage-gnome-text-editor.sh" "$WORK/emptyrepo/scripts/"
: > "$WORK/emptyrepo/config/applied-gnome-text-editor.conf"
if PATH="$WORK/bin:$PATH" HOME="$WORK" GSETTINGS_STUB_DB="$DB" \
   bash "$WORK/emptyrepo/scripts/manage-gnome-text-editor.sh" apply >/dev/null 2>&1; then
  ok "empty config apply exits 0"
else
  no "empty config apply fails"
fi
out="$(PATH="$WORK/bin:$PATH" HOME="$WORK" GSETTINGS_STUB_DB="$DB" \
       bash "$WORK/emptyrepo/scripts/manage-gnome-text-editor.sh" check 2>&1)" && rc=0 || rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'nothing verified'; then
  ok "empty config check reports nothing verified"
else
  no "empty config check did not skip cleanly" "$out"
fi

echo "--- result ---"
if [ "$fails" -eq 0 ]; then
  echo "test-manage-gnome-text-editor: ALL PASS"
  exit 0
else
  echo "test-manage-gnome-text-editor: $fails FAILURE(S)"
  exit 1
fi
