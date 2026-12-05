# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Combined shell pass: GNOME top bar is a frosted, rounded pill (see Fixed); Dash to Dock uses hover/overlap autohide (`autohide=true`, `intellihide=false`, `dock-fixed=false`, `multi-monitor=true`); KDE dock uses `panelVisibility=1` (AutoHide). `scripts/diagnose-gnome-shake.sh` added to attribute the 5-second `meta_window_set_stack_position_no_sync` cadence to a named process before any fix.
- GNOME screen lock requires GDM as the display manager (`gdm.service`). SDDM does not provide `org.gnome.DisplayManager` on the system bus, so `LoginManager.canLock()` returns false and `org.gnome.Shell.ScreenShield` is never created — Super+L (`loginctl lock-session`) has no lock handler. `verify.sh` now checks that `display-manager.service` points to `gdm.service`.
- `manage-gnome.sh` `apply_panel_blur`/`check_panel_blur` set the Blur My Shell panel to `override-background=true` and `corner-radius=9999` (frosted + rounded), warn-and-skip when the schema is absent; `verify.sh` checks both keys.

### Fixed
- GNOME top bar rendered rectangular: the real cause was Blur My Shell's panel effect (`override-background=true`, `corner-radius=0`), which overrode the Orchis theme's `border-radius: 9999px` and forced square corners — not the (dead) Just Perfection `panel-corner-size` or the `API.js` top-gap. Fixed by `apply_panel_blur` (see Added).
- GNOME violent window shake: the invisible 5-second process was the third-party `ctxpane` MCP context daemon polling the clipboard via `wl-paste` every 5s (not a gnome-shell extension, so disabling extensions never helped). Resolution is documented in TROUBLESHOOTING.md; the daemon is removed from the system.
- KDE cursor showed the bare X11 root crosshair (`+`) everywhere because `kcminputrc` `[Mouse]` had no `cursorTheme` (only `kdeglobals` did, which is not the authoritative mouse config). `scripts/manage-cursor.sh bibata` now writes `cursorTheme=Bibata-Modern-Ice`/`cursorSize=24` to `kcminputrc`.
- Disable the KWin "Kill Window" shortcut by default (`scripts/shortcuts-declared.conf` now declares `Kill Window=none`). Its interactive selection uses the `pirate` cursor, which Bibata maps to `X_cursor` (a large X/plus); pressing `Meta+Ctrl+Esc` and then clicking the lock screen killed `kscreenlocker_greet` and made KDE unusable. `scripts/manage-shortcuts.sh status/apply` now enforces the disabled binding, with test coverage in `scripts/test-manage-shortcuts.sh`.

## [1.2.0] - 2026-12-03

### Added
- Shared Plasma utilities library (`scripts/lib/plasma.sh`) with common functions for:
  - Panel detection (dock panel via icontasks, panel IDs from layout output)
  - Configuration helpers (safe kwriteconfig6/kreadconfig6 wrappers, PlasmaViews panel settings)
  - Plasmashell management (restart, session detection)
  - Logging helpers with colors
- New test suite: `scripts/test-lib-plasma.sh` for the shared library
- `scripts/manage-gnome.sh`: standardize a GNOME session to the spectre-desktop baseline
  - `status` / `apply` / `check` (drift detection) / `baseline` / `extensions` / `autostart` / `flatpak` / `wallpaper`
  - Scopes KDE-only autostart entries (`kalendarac`, `unifiedpush`, `xwaylandvideobridge`) to Plasma via `NotShowIn=GNOME`, so Plasma is untouched
  - Mirrors the theme and cursor into `$HOME` and sets Flatpak overrides (Flatpak refuses to share paths under `/usr`)
  - `--dry-run` support; idempotent
- `scripts/test-manage-gnome.sh`: stubs `gsettings` and `flatpak`, runs entirely in a temp `$HOME`
- GNOME security hardening added to the `manage-gnome.sh` baseline: screen lock enabled with zero delay and idle activation, lock screen not disabled, user switching disabled, RDP/VNC remote desktop off, "remember recent files" off, session idle timeout (300s), notifications off on lock screen; each entry warns and skips if its schema is unavailable
- GNOME privacy & administration hardening added to the baseline: full username hidden in top bar, removable storage mounted read-only, user administration disabled, printing/password-show disabled, logout enabled (logout button visible on top panel); each entry warns and skips if its schema is unavailable
- GNOME login screen (GDM) hardening added to the baseline: `disable-user-list=true` hides the user list so users must type their username; `banner-message-enable=true` with a legal notice banner text; each entry warns and skips if its schema is unavailable
- GNOME multimonitor workspace behavior added to the baseline: `org.gnome.mutter.workspaces-only-on-primary=true` confines workspaces to the primary monitor for production stability (no reshuffling when monitors are hot-plugged); dash-to-dock `multi-monitor=true`, `dock-fixed=true`, `autohide=false`, `intellihide=false` keep a stable taskbar dock on every monitor; each entry warns and skips if its schema is unavailable
- `verify.sh` now checks the GNOME hardening block (screen lock incl. idle activation/delay, user switching off, remote desktop, privacy, session idle delay, notifications off on lock screen, multimonitor workspaces-only-on-primary), login screen hardening (user list hidden, banner enabled + text), privacy & administration hardening (full name hidden, removable storage read-only, user administration disabled, logout enabled, printing/password-show disabled), dash-to-dock multi-monitor + fixed-dock + no-autohide settings, SKIPs cleanly when `gsettings` cannot reach a session daemon or dash-to-dock is not installed
- `scripts/manage-gnome.sh check` now checks dock multimonitor/fixed-dock/no-autohide settings via `check_dock`; `preflight-check.sh` drift detection covers the full baseline including multimonitor
- `scripts/preflight-check.sh` gains a "[GNOME session baseline]" drift-detection section that runs `manage-gnome.sh check` before apply; drift is reported as a warning (apply remediates it) and never blocks a Plasma apply, and the section is skipped when `manage-gnome.sh` is absent
- Dock duplicate-icon defense: `scripts/resolve-launchers.sh` now deduplicates emitted launcher ids so a duplicated `dock-launchers.list` can never create multiple dock icons; `scripts/verify.sh` checks for duplicate entries in `dock-launchers.list` and FAILs if found; `scripts/manage-dock.sh` gains a `dedup` command to clean existing duplicates from the list file
- Plasma component managers (each `status`/`apply`/`check`, warn-and-skip-if-absent, idempotent):
  - `scripts/manage-dolphin.sh` + `config/applied-dolphinrc.conf`: Dolphin view settings (ViewMode, ShowHiddenFiles, SortBy, LocationBar, Previews, ShowDetailsPanel)
  - `scripts/manage-konsole.sh` + `config/applied-konsoleprofile.conf`: Konsole profile (DefaultProfile, TabBarMode, Scrollback, ColorScheme)
  - `scripts/manage-krunner.sh` + `config/applied-krunnerrc.conf`: KRunner launcher (plugin enable/disable, web shortcuts, launch history)
  - `scripts/manage-touchpad.sh` + `config/applied-inputdevices.conf`: touchpad/libinput (TapToClick, NaturalScroll, MiddleClickPaste, DisableWhileTyping)
  - `scripts/manage-kwin-edges.sh` + `config/applied-kwinedges.conf`: KWin hot corners/edges (TopLeft, TopRight, BottomLeft, BottomRight)
  - `scripts/manage-kwin-effects.sh` + `config/applied-kwineffects.conf`: KWin desktop effects granularity (blur, fade, dim, zoom, glide, scale)
  - `scripts/manage-notification-sounds.sh` + `config/applied-notificationsounds.conf`: notification sounds (EnableSounds, Theme)
  - Each has a `scripts/test-manage-*.sh` suite running with stubbed tools in temp `$HOME`
- Cross-desktop consistency layer (`scripts/manage-cross-desktop.sh` + `config/applied-cross-desktop.conf`):
  - One canonical wallpaper installed to GNOME's background dir and symlinked into Plasma's wallpaper dir, so both sessions show the same image
  - Theme alignment verified: GNOME color-schema (prefer-dark/prefer-light) matches Plasma's DefaultDarkLookAndFeel (Orchis-dark/Orchis)
  - Warns and skips if vendored wallpaper absent; respects DRY_RUN; idempotent
- Cross-desktop accessibility layer (`scripts/manage-accessibility.sh` + `config/applied-accessibility.conf`):
  - GNOME (via gsettings): high-contrast, text-scaling-factor, screen-reader-enabled
  - Plasma (via kwriteconfig6): Accessibility Enabled, Contrast
  - Each entry warns and skips if its tool/schema is unavailable; respects DRY_RUN; idempotent
- Cross-desktop Flatpak sandbox permissions (`scripts/manage-flatpak.sh` + `config/applied-flatpak-permissions.conf`):
  - Per-app sandbox overrides: filesystem, device, talk-name, own-name, env, network
  - Each entry warns and skips if flatpak is not installed or an app is missing
  - Respects DRY_RUN; idempotent
- Cross-desktop FirewallD rules (`scripts/manage-firewall.sh` + `config/applied-firewall.conf`):
  - Default zone, services (ssh/http/https/dns/dhcpv6-client), ports (22/80/443/tcp)
  - Applied via firewall-cmd --permanent + --reload; requires root/sudo
  - Warns and skips if firewall-cmd unavailable or no root access
  - Respects DRY_RUN; idempotent
- Cross-desktop Timeshift system snapshots (`scripts/manage-timeshift.sh` + `config/applied-timeshift.conf`):
  - Validates config via timeshift --check, creates restore points via timeshift --create
  - Checks schedule mode and retention count for drift
  - Requires root/sudo; warns and skips if unavailable
  - Respects DRY_RUN; idempotent
- Cross-desktop SSH daemon hardening (`scripts/manage-ssh.sh` + `config/applied-ssh.conf`):
  - sshd_config settings: Port, PermitRootLogin, PasswordAuthentication, PubkeyAuthentication,
    X11Forwarding, MaxAuthTries, ClientAliveInterval, ClientAliveCountMax, forwarding options
  - Validated with sshd -t, service restarted via systemctl
  - Requires root/sudo; warns and skips if unavailable
  - Respects DRY_RUN; idempotent
- Cross-desktop automatic security updates (`scripts/manage-updates.sh` + `config/applied-updates.conf`):
  - Configures unattended-upgrade (Debian/Ubuntu) or dnf-automatic (RHEL/Fedora)
  - Sets allowed origins, blacklist, auto-fix-dpkg, minimal steps, email
  - Enables unattended-upgrades systemd timer
  - Requires root/sudo; warns and skips if neither tool is installed
  - Respects DRY_RUN; idempotent
- Cross-desktop Fail2ban intrusion prevention (`scripts/manage-fail2ban.sh` + `config/applied-fail2ban.conf`):
  - Configures sshd, sshd-ddos, and recidive jails via fail2ban-client
  - Applied to /etc/fail2ban/jail.local then reloaded; requires root/sudo
  - Warns and skips if fail2ban-client unavailable or no root access
  - Respects DRY_RUN; idempotent

### Changed
- `apply.sh` now invokes `scripts/manage-gnome.sh apply` after the autostart sync, forwarding `DRY_RUN`, so the GNOME baseline + security hardening are enforced by the main apply flow (previously manage-gnome.sh was standalone)
- **Refactored**: `scripts/enforce-dock-view-settings.sh` now uses shared library for dock panel detection
- **Refactored**: `scripts/set-dock-view-settings.sh` now uses shared library for PlasmaViews config operations
- **Refactored**: `apply.sh` now uses shared library for dock panel ID extraction from layout output
- **Refactored**: `quick-update.sh` now uses shared library for dock panel ID extraction and logging
- **Tests**: Updated `test-enforce-dock-view-settings.sh` and `test-set-dock-view-settings.sh` to include shared library
- **Terminal**: Konsole is now the default terminal (`TerminalApplication`/`TerminalService`) enforced by `apply.sh`, and Terminator is no longer pinned in the dock snapshot or autostart list
- `apply.sh` gains a "Plasma extras" section that invokes all seven new component managers after Power Management and before Notifications; `backup.sh`/`restore-backup.sh` AFFECTED lists cover the new `~/.config` files (`konsolerc`, `krunnerrc`, `kcm_touchpadrc`, `eventscansrc`) so rollback is exact; `verify.sh` gains drift checks for each subsystem, SKIPping gracefully when the target config is absent
- `apply.sh` gains a "Cross-desktop" section after Plasma wallpaper that runs `manage-cross-desktop.sh apply` (forwarding DRY_RUN); `verify.sh` gains cross-desktop drift checks for wallpaper sync (canonical present, Plasma symlinked, symlink target correct) and theme alignment (GNOME color-schema <-> Plasma DefaultDarkLookAndFeel)
- `apply.sh` gains an "Accessibility" section that runs `manage-accessibility.sh apply` (forwarding DRY_RUN); `verify.sh` gains accessibility drift checks for GNOME (high-contrast, text-scaling-factor, screen-reader-enabled) and Plasma (Accessibility Enabled, Contrast), SKIPping gracefully when tools/schemas are unavailable
- `apply.sh` gains a "Flatpak sandbox permissions" section that runs `manage-flatpak.sh apply` (forwarding DRY_RUN); `verify.sh` gains Flatpak drift checks per app/permission, SKIPping gracefully when flatpak or apps are absent
- `apply.sh` gains a "FirewallD rules" section that runs `manage-firewall.sh apply` (forwarding DRY_RUN); `verify.sh` gains firewall drift checks (zone, services, ports), SKIPping gracefully when firewall-cmd or root/sudo access is absent
- `apply.sh` gains a "Timeshift system snapshot" section that runs `manage-timeshift.sh apply` (forwarding DRY_RUN); `verify.sh` gains Timeshift drift checks (config validity, schedule mode, retention count), SKIPping gracefully when timeshift or root/sudo access is absent
- `apply.sh` gains an "SSH daemon hardening" section that runs `manage-ssh.sh apply` (forwarding DRY_RUN); `verify.sh` gains SSH drift checks for all sshd_config settings, SKIPping gracefully when sshd or root/sudo access is absent
- `apply.sh` gains an "Automatic security updates" section that runs `manage-updates.sh apply` (forwarding DRY_RUN); `verify.sh` gains updates drift checks (origins, blacklist, auto-fix-dpkg, minimal steps, timer enabled), SKIPping gracefully when tools or root/sudo access is absent

### Fixed
- Dock panel detection now correctly handles nested Applets sections in appletsrc
- Removed hardcoded path in `scripts/clean-plasmashellrc.sh` that caused CI failure
- All 62 test suites pass

## [Unreleased]

### Added
- GNOME app component managers (each `status`/`apply`/`check`, warn-and-skip-if-absent, idempotent):
  - `scripts/manage-nautilus.sh` + `config/applied-nautilus.conf`: Nautilus view settings (hidden files, thumbnails, location entry, sort order, tree view)
  - `scripts/manage-gnome-terminal.sh` + `config/applied-gnome-terminal.conf`: GNOME Terminal default profile (font, colors, scrollback, tab bar, cursor, bell)
  - `scripts/manage-gnome-text-editor.sh` + `config/applied-gnome-text-editor.conf`: GNOME Text Editor (font, line numbers, wrap, theme, tab width, indent style)
  - `scripts/manage-gnome-software.sh` + `config/applied-gnome-software.conf`: GNOME Software (auto-updates, update notifications, ratings, review karma)
  - Each has a `scripts/test-manage-*.sh` suite running with a stubbed `gsettings` in a temp `$HOME`
- `apply.sh` invokes all 4 GNOME app managers after the GNOME baseline
- `verify.sh` checks GNOME app settings for drift and SKIPs when an app/schema is unavailable
- `backup.sh`/`restore-backup.sh` back up and restore `~/.config/dconf/user` so GNOME app settings roll back with the rest

### Changed
### Fixed

## [1.1.0] - 2026-11-18

### Added
- Configurable top-bar network speed modes (`dual`, `download`, `upload`) via `TOPBAR_NETSPEED_MODE`
- Optional network speed labels via `TOPBAR_NETSPEED_LABELS`
- New manager commands: `manage-topbar.sh netspeed-mode`, `manage-topbar.sh netspeed-labels`
- Centralized dock panel view persistence: `scripts/set-dock-view-settings.sh`
- Runtime dock view normalization: `scripts/enforce-dock-view-settings.sh`
- Interactive menu integration for dock config, top-bar management, and profile workflows
- Profile name validation (letters, digits, dot, underscore, hyphen)
- Profile show/info command in `manage-profile.sh`
- Dock config `set` command in `manage-dock.sh`
- Expanded test suites:
  - `test-clean-plasmashellrc.sh`
  - `test-diff-config.sh`
  - `test-enforce-dock-view-settings.sh`
  - `test-manage-profile.sh`
  - `test-preflight-check.sh`
  - `test-resolve-launchers.sh`
  - `test-restore-backup.sh`
  - `test-set-dock-view-settings.sh`
  - `test-set-panel-visibility.sh`
  - `test-verify.sh` (extended)
  - `test-menu.sh` (updated for new profile flows)

### Changed
- `apply.sh` / `quick-update.sh` now persist dock view settings using centralized script
- `verify.sh` checks live dock `lengthMode` and mode-aware netspeed config
- `scripts/topbar-config` now includes `TOPBAR_NETSPEED_MODE` and `TOPBAR_NETSPEED_LABELS`
- `README.md` updated with new configuration keys, manager descriptions, and menu integration notes
- `TROUBLESHOOTING.md` expanded with netspeed/dock/profile diagnostics and recovery procedures
- Menu system (`menu.sh`) now includes top-bar management submenu and improved profile workflows

### Fixed
- `scripts/restore-backup.sh` direct-run no-backup handling for `set -euo pipefail`
- CI shellcheck workflow now passes with new scripts
- All 42 test suites pass

## [1.0.0] - 2026-09-24

### Added
- Initial release
- macOS-inspired KDE Plasma 6 configuration
- Top menu bar with global menu, pager, network speed, tray, clock
- Centered, fit-to-content floating dock with pinned launchers
- Orchis look-and-feel (light/dark), color schemes, icons, cursor
- GTK 3/4 theme integration, splash screen, optional SDDM theme
- Reversible configuration with backup/rollback/reset/sync
- Profile system (export/import presets)
- Comprehensive test suite with stubbed KDE tools
- CI workflows for linting and testing
- Documentation (README, TROUBLESHOOTING, CONTRIBUTING, SECURITY)