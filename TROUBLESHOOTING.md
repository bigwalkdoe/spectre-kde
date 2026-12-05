# Troubleshooting

This guide covers common issues when using **spectre-desktop** on KDE Plasma 6 systems.

## Quick checks

Start with these tools (they are safe to run and provide useful diagnostics):

```bash
./doctor.sh
./system-check.sh
./verify.sh
```

Useful variants:

```bash
./scripts/preflight-check.sh --light
./scripts/preflight-check.sh --dark
./verify.sh --no-health
./fix-issues.sh
```

- `doctor.sh`: checks environment, required tools, theme assets, and config directory permissions.
- `system-check.sh`: runs doctor, preflight checks (light/dark), and verification in one pass.
- `verify.sh`: compares applied state/config expectations and reports health/status issues.
- `fix-issues.sh`: attempts automated fixes for common problems (review output before continuing).

## Before applying changes

If you plan to run `apply.sh`, validate first:

```bash
./scripts/preflight-check.sh --light
# or
./scripts/preflight-check.sh --dark
```

You can also preview apply behavior without making changes:

```bash
./apply.sh --light --dry-run
./apply.sh --dark --dry-run
```

## Common issues

### 1. Not running in a KDE Plasma session

**Symptoms**
- `doctor.sh` reports Plasma session/display issues.
- Apply/verify commands fail early or behave unexpectedly.

**What to do**
- Run spectre-desktop from a KDE Plasma 6 session (Wayland or X11).
- Ensure required Plasma tooling is installed (e.g. `plasmashell`, `kwriteconfig6`, Plasma apply tools).

### 2. Missing dependencies or KDE tools

**Symptoms**
- `doctor.sh` or preflight checks report missing commands/tools.
- Menu actions or component managers fail with “command not found”.

**What to do**
- Install dependencies using the project helper:

```bash
./install-deps.sh
```

- Re-run:

```bash
./doctor.sh
```

### 3. Missing theme assets (Orchis, icons, cursor)

**Symptoms**
- `doctor.sh` warns about missing Orchis/FairyWren/Bibata assets.
- Theme does not fully apply (colors/icons/cursor/look-and-feel mismatch).

**What to do**
- Install the required themes/assets for your distro.
- Re-run `./doctor.sh` and `./scripts/preflight-check.sh --light` or `--dark`.
- Apply again once assets are present.

### 4. Apply failed or desktop looks wrong after changes

**Symptoms**
- Partial theme/layout changes, unexpected panel behavior, or verification failures.

**What to do**
1. Run diagnostics:
   ```bash
   ./doctor.sh
   ./verify.sh
   ```
2. Try automated fixes (if appropriate):
   ```bash
   ./fix-issues.sh
   ```
3. Restore a known-good state using backups/rollback:
   ```bash
   ./rollback.sh
   ```

`apply.sh` is designed to use timestamped backups and rollback on failure paths, but a manual rollback is useful if the session is in a bad state.

### 5. Panels/widgets/layout issues

**Symptoms**
- Dock/top bar widgets missing, tray items not pinned as expected, layout inconsistencies, or dock not centered/fit-to-content after monitor/screen changes.

**What to do**
- Use the targeted managers instead of reapplying everything:
  ```bash
  ./scripts/manage-dock.sh list|config|set DOCK_CENTERED true
  ./scripts/manage-topbar.sh status|netspeed-mode dual|netspeed-labels off
  ./scripts/manage-tray.sh
  ./scripts/manage-wallpaper.sh
  ```
- `./scripts/manage-topbar.sh` controls netspeed visibility (`toggle netspeed`) and behavior (`TOPBAR_NETSPEED_MODE=dual|download|upload`, `TOPBAR_NETSPEED_LABELS=true|false`) via `netspeed-mode` / `netspeed-labels` or `set`.
- `./scripts/manage-dock.sh set <key> <value>` updates `scripts/dock-config`; `./scripts/enforce-dock-view-settings.sh` can normalize live dock panel view settings across existing Plasma screen-specific subgroups when geometry/lengthMode drifts.
- For a quick targeted refresh (depending on what changed), use:
  ```bash
  ./quick-update.sh
  ```
- Re-run `./verify.sh` to confirm the current state. You can also use `./menu.sh` for guided dock/top-bar/profile actions.

### 6. Permission or config path issues

**Symptoms**
- `doctor.sh` reports `~/.config` or `~/.local/share` not writable.
- Scripts cannot write backups/config files.

**What to do**
- Fix ownership/permissions for your user on the affected directories.
- Re-run `./doctor.sh` before applying changes again.

### 7. GNOME window shake every ~5 seconds

**Symptoms**
- The whole GNOME desktop visibly shakes/jitters at a steady ~5s cadence, with `meta_window_set_stack_position_no_sync` assertions in the journal.
- Disabling every gnome-shell extension does not stop it.

**What to do**
- The cause is an external process polling the clipboard every 5s — commonly the third-party `ctxpane` MCP context daemon spawning `wl-paste`. It is not a shell extension, so extension toggles never help.
- Confirm the spawner:
  ```bash
  ps -eo pid,ppid,comm,args | grep -E 'wl-paste|wl-copy|ctxpane' | grep -v grep
  ```
  A `wl-paste` process whose parent is `ctxpane` (or any non-shell daemon) is the culprit.
- Remove or stop the offending daemon (e.g. `systemctl --user disable --now ctxpane`, remove its unit/binary, and drop its MCP entry from your client config). `scripts/diagnose-gnome-shake.sh` automates the attribution.

## Profiles and configuration helpers

- **Profiles:** use `./scripts/manage-profile.sh list|show <name>|import <name>|export <name>|apply <name>` (profile names allow letters, digits, dot, underscore, hyphen). `./menu.sh` includes profile list/show-before-import and export flows.
- **Top bar:** edit `scripts/topbar-config` or use `./scripts/manage-topbar.sh` (`status`, `toggle`, `netspeed-mode`, `netspeed-labels`, `reset`) then run `./quick-update.sh` or `./apply.sh`.
- **Dock:** edit `scripts/dock-config` or use `./scripts/manage-dock.sh config|set ...`; apply with `./quick-update.sh` or `./apply.sh`. Use `./scripts/enforce-dock-view-settings.sh` if existing screen-specific dock view settings need normalization.

## Backups and recovery

- **Create a backup**: `./backup.sh`
- **Rollback to previous backup**: `./rollback.sh`
- **Restore/reset options**: `./reset.sh`

Backups are stored under `~/.config/kde-backups/` (timestamped directories). If you are experimenting, create a backup before major changes.

## Getting more detail

- Check script output carefully; many scripts print actionable hints.
- Run specific checks related to the area you changed (e.g. preflight for apply issues, verify for state mismatches).
- If you are developing or modifying scripts, run:
  ```bash
  ./scripts/run-tests.sh
  ```
  to confirm repository behavior remains consistent.
