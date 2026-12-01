#!/usr/bin/env bash
# Unattended bootstrap: deps -> apply -> verify, with dry-run and resume.
set -u
ROOT="$(cd "$(dirname "$0")" && pwd)" && cd "$ROOT" || exit 1
DRYRUN=0; RESUME=0; MODE="--dark"
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRYRUN=1 ;;
    --resume) RESUME=1 ;;
    --light|--dark) MODE="$arg" ;;
  esac
done

step(){ echo "### $*"; }
if [ "$DRYRUN" -eq 1 ]; then
  echo "=== DRY RUN: planned steps ==="
  echo "1. install-deps.sh --check"
  echo "2. apply.sh $MODE"
  echo "3. verify.sh"
  exit 0
fi

STATE="$HOME/.spectre-bootstrap.state"
# shellcheck source=/dev/null
[ "$RESUME" -eq 1 ] && [ -f "$STATE" ] && source "$STATE"

if [ "${STEP_CHECKSUMS:-0}" -eq 0 ]; then
  step "Verifying asset checksums"
  bash "$ROOT/scripts/verify-checksums.sh" || { echo "checksums failed"; exit 1; }
  echo "STEP_CHECKSUMS=1" >> "$STATE"
fi

if [ "${STEP_DEPS:-0}" -eq 0 ]; then
  step "Installing dependencies"
  bash "$ROOT/install-deps.sh" --check || { echo "deps failed"; exit 1; }
  echo "STEP_DEPS=1" >> "$STATE"
fi

if [ "${STEP_APPLY:-0}" -eq 0 ]; then
  step "Applying"
  bash "$ROOT/apply.sh" "$MODE" || { echo "apply failed"; exit 1; }
  echo "STEP_DEPS=1" > "$STATE"; echo "STEP_APPLY=1" >> "$STATE"
fi

step "Verifying"
bash "$ROOT/verify.sh" || { echo "verify failed"; exit 1; }
rm -f "$STATE"
echo "Bootstrap complete."
EOF
chmod +x /home/deon/dev/github/spectre-desktop/bootstrap.sh