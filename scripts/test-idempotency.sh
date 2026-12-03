#!/usr/bin/env bash
# Idempotency: applying twice must succeed both times and not drift.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok(){ printf 'ok   %s\n' "$1"; }
no(){ printf 'FAIL %s\n       %s\n' "$1" "${2:-}"; fails=$((fails + 1)); }

mkdir -p "$WORK/bin" "$WORK/home/.config" "$WORK/home/.local/share/wallpapers/kde-setup-02"
# fake theme assets for preflight
mkdir -p "$WORK/home/.local/share/plasma/look-and-feel/com.github.vinceliuice.Orchis-dark"
mkdir -p "$WORK/home/.local/share/color-schemes" "$WORK/home/.local/share/icons"
touch "$WORK/home/.local/share/color-schemes/OrchisDark.colors"
mkdir -p "$WORK/home/.local/share/icons/FairyWren_Dark" "$WORK/home/.local/share/icons/Bibata-Modern-Ice"
# stub external tools as no-ops
for t in kwriteconfig6 kreadconfig6 qdbus6 qdbus plasmashell plasma-apply-wallpaperimage kpackagetool6 kapplymousetheme fc-cache gsettings flatpak busctl timeshift sudo firewall-cmd sshd systemctl unattended-upgrade dnf-automatic fail2ban-client; do
  printf '#!/usr/bin/env bash\nexit 0\n' > "$WORK/bin/$t"
  chmod +x "$WORK/bin/$t"
done
# plasmashell reports a 6.x version
cat > "$WORK/bin/plasmashell" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then echo "plasmashell 6.0.0"; fi
exit 0
EOF
chmod +x "$WORK/bin/plasmashell"
cat > "$WORK/bin/busctl" <<'EOF'
#!/usr/bin/env bash
echo "org.kde.plasmashell"
exit 0
EOF
chmod +x "$WORK/bin/busctl"
# kreadconfig6 returns empty-ish
cat > "$WORK/bin/kreadconfig6" <<'EOF'
#!/usr/bin/env bash
echo ""
exit 0
EOF
chmod +x "$WORK/bin/kreadconfig6"

cp -a "$ROOT" "$WORK/repo" 2>/dev/null || true

run_apply() {
  mkdir -p "$WORK/scratchpad"
  HOME="$WORK/home" PATH="$WORK/bin:$PATH" bash "$ROOT/apply.sh" --dark >"$WORK/scratchpad/apply.out" 2>&1
  echo $?
}

mkdir -p /tmp/scratchpad
hash_config() { find "$WORK/home/.config" -type f -print0 | sort -z | xargs -0 sha256sum 2>/dev/null | sha256sum | awk '{print $1}'; }

echo "=== test-idempotency: first apply ==="
rc1="$(run_apply)"
h1="$(hash_config)"
if [ "$rc1" -eq 0 ]; then ok "first apply exits 0"; else no "first apply failed: $(cat "$WORK/scratchpad/apply.out")"; fi

echo "=== test-idempotency: second apply ==="
rc2="$(run_apply)"
h2="$(hash_config)"
if [ "$rc2" -eq 0 ]; then ok "second apply exits 0 (idempotent)"; else no "second apply failed: $(cat "$WORK/scratchpad/apply.out")"; fi

if [ "$h1" = "$h2" ]; then ok "config tree identical across applies ($h1)"; else no "config drift: $h1 vs $h2"; fi

echo "--- result ---"
if [ "$fails" -eq 0 ]; then echo "test-idempotency: ALL PASS"; exit 0; fi
echo "test-idempotency: $fails FAILURE(S)"
exit 1
EOF
chmod +x /home/deon/dev/github/spectre-desktop/scripts/test-idempotency.sh