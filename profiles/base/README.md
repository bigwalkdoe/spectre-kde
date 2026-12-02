# base profile

Machine-agnostic spectre-desktop baseline. Paths use `${HOME}`/`${USER}` placeholders resolved at apply time. Portable across machines and users.

**Includes:** `dock-launchers.list`, `dock-config`, `topbar-config`, `tray-config.js`, `autostart.list`.

**Apply:**
```bash
./scripts/import-profile.sh base
./quick-update.sh   # or: ./apply.sh --light / ./apply.sh --dark
```
