#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MONITOR="$ROOT_DIR/scripts/net-transfer-light.sh"

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Error: '$1' is required but not installed." >&2
    exit 1
  }
}

need_cmd curl
need_cmd ip
need_cmd timeout

IFACE="${NET_IFACE:-$(ip route | awk '/default/ {print $5; exit}')}"
IFACE="${IFACE//[[:space:]]/}"
if [[ -z "$IFACE" ]]; then
  echo "Error: could not determine default interface. Set NET_IFACE=..." >&2
  exit 1
fi

echo "Demo starting on interface: $IFACE"
echo "You should see: green (idle) -> red blink (traffic) -> green (idle)."

TRANSFER_THRESHOLD_BPS="${TRANSFER_THRESHOLD_BPS:-80000}" \
ACTIVE_SECONDS="${ACTIVE_SECONDS:-1}" \
IDLE_SECONDS="${IDLE_SECONDS:-2}" \
SOFT_DIM="${SOFT_DIM:-35}" \
INTERVAL_SECONDS="${INTERVAL_SECONDS:-1}" \
NET_IFACE="$IFACE" \
"$MONITOR" &
MON_PID=$!

cleanup() {
  kill -9 "$MON_PID" >/dev/null 2>&1 || true
  podman ps -aq --filter label=io.busylight.cli=1 | xargs -r podman rm -f >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

sleep 4

echo "[demo] Burst 1: downloading ~30MB for 8s"
timeout 8 curl -L -o /dev/null 'https://speed.cloudflare.com/__down?bytes=30000000' >/dev/null 2>&1 || true

sleep 6

echo "[demo] Burst 2: downloading ~20MB for 6s"
timeout 6 curl -L -o /dev/null 'https://speed.cloudflare.com/__down?bytes=20000000' >/dev/null 2>&1 || true

sleep 6

echo "Demo complete."
