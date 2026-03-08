#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RULE_FILE="$ROOT_DIR/99-busylights.rules"

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Error: '$1' is required but not installed." >&2
    exit 1
  }
}

need_cmd id
need_cmd podman
need_cmd grep

echo "[1/4] Verifying container image exists (build if missing)"
"$ROOT_DIR/scripts/blight" --help >/dev/null

echo "[2/4] Generating udev rules into $RULE_FILE"
"$ROOT_DIR/scripts/blight" udev-rules > "$RULE_FILE"

echo "[3/4] Your current groups: $(id -nG)"
cat <<MSG

Run these commands with sudo to install USB access rules:

  sudo cp "$RULE_FILE" /etc/udev/rules.d/99-busylights.rules
  sudo udevadm control --reload-rules
  sudo udevadm trigger

Then unplug and replug your BusyLight device.
MSG

echo "[4/4] Checking rootless container UID/GID mapping prerequisites"
if ! grep -qE "^${USER}:" /etc/subuid || ! grep -qE "^${USER}:" /etc/subgid; then
  cat <<MSG
Missing /etc/subuid or /etc/subgid entries for '$USER'.
Run these with sudo (then log out/log in):

  sudo usermod --add-subuids 100000-165535 $USER
  sudo usermod --add-subgids 100000-165535 $USER
MSG
else
  echo "subuid/subgid entries for '$USER' are present."
fi

echo
echo "Rules generated. No group change is needed for this ruleset (MODE=0666)."
echo "After relogin, test:"
echo "  $ROOT_DIR/scripts/blight list"
