#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BLIGHT="$ROOT_DIR/scripts/blight"

INTERVAL_SECONDS="${INTERVAL_SECONDS:-1}"
TRANSFER_THRESHOLD_BPS="${TRANSFER_THRESHOLD_BPS:-200000}"
ACTIVE_SECONDS="${ACTIVE_SECONDS:-2}"
IDLE_SECONDS="${IDLE_SECONDS:-5}"
SOFT_DIM="${SOFT_DIM:-35}"
NET_IFACE="${NET_IFACE:-}"

LIGHT_PID=""
LIGHT_MODE=""
STATE="idle"
ACTIVE_STREAK=0
IDLE_STREAK=0

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Error: '$1' is required but not installed." >&2
    exit 1
  }
}

need_cmd awk
need_cmd podman
need_cmd "$BLIGHT"

find_default_iface() {
  ip route 2>/dev/null | awk '/default/ {print $5; exit}'
}

get_total_bytes() {
  local iface="$1"
  local rx tx
  rx=$(<"/sys/class/net/$iface/statistics/rx_bytes")
  tx=$(<"/sys/class/net/$iface/statistics/tx_bytes")
  echo $((rx + tx))
}

stop_light_process() {
  if [[ -n "${LIGHT_PID}" ]] && kill -0 "$LIGHT_PID" 2>/dev/null; then
    kill "$LIGHT_PID" >/dev/null 2>&1 || true
    wait "$LIGHT_PID" 2>/dev/null || true
  fi
  LIGHT_PID=""
  LIGHT_MODE=""

  local stale
  stale="$(podman ps -aq --filter label=io.busylight.cli=1 || true)"
  if [[ -n "$stale" ]]; then
    podman rm -f $stale >/dev/null 2>&1 || true
  fi
}

start_idle_green() {
  if [[ "$LIGHT_MODE" == "idle" ]] && [[ -n "$LIGHT_PID" ]] && kill -0 "$LIGHT_PID" 2>/dev/null; then
    return
  fi
  stop_light_process
  "$BLIGHT" --dim "$SOFT_DIM" on green >/tmp/busylight-transfer-green.log 2>&1 &
  LIGHT_PID=$!
  LIGHT_MODE="idle"
}

start_active_blink() {
  if [[ "$LIGHT_MODE" == "active" ]] && [[ -n "$LIGHT_PID" ]] && kill -0 "$LIGHT_PID" 2>/dev/null; then
    return
  fi
  stop_light_process
  "$BLIGHT" --dim "$SOFT_DIM" blink red --speed slow --count 0 >/tmp/busylight-transfer-blink.log 2>&1 &
  LIGHT_PID=$!
  LIGHT_MODE="active"
}

cleanup() {
  stop_light_process
  "$BLIGHT" off >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

if [[ -z "$NET_IFACE" ]]; then
  NET_IFACE="$(find_default_iface)"
fi

if [[ -z "$NET_IFACE" ]] || [[ ! -d "/sys/class/net/$NET_IFACE" ]]; then
  echo "Error: could not determine a valid network interface. Set NET_IFACE=<iface>." >&2
  exit 1
fi

echo "Monitoring interface '$NET_IFACE' every ${INTERVAL_SECONDS}s"
echo "Transfer active threshold: ${TRANSFER_THRESHOLD_BPS} bytes/sec"
echo "Active after ${ACTIVE_SECONDS}s, idle after ${IDLE_SECONDS}s"
echo "Light profile: soft red blink (active), soft green steady (idle)"

start_idle_green

prev_total=$(get_total_bytes "$NET_IFACE")

while true; do
  sleep "$INTERVAL_SECONDS"

  current_total=$(get_total_bytes "$NET_IFACE")
  delta=$((current_total - prev_total))
  prev_total=$current_total

  bps=$(awk -v d="$delta" -v i="$INTERVAL_SECONDS" 'BEGIN { if (i > 0) printf "%.0f", d / i; else print 0 }')

  if (( bps >= TRANSFER_THRESHOLD_BPS )); then
    ACTIVE_STREAK=$((ACTIVE_STREAK + INTERVAL_SECONDS))
    IDLE_STREAK=0
  else
    IDLE_STREAK=$((IDLE_STREAK + INTERVAL_SECONDS))
    ACTIVE_STREAK=0
  fi

  if [[ "$STATE" == "idle" ]] && (( ACTIVE_STREAK >= ACTIVE_SECONDS )); then
    STATE="active"
    echo "[$(date '+%H:%M:%S')] transfer active (${bps} B/s): red blink"
    start_active_blink
  elif [[ "$STATE" == "active" ]] && (( IDLE_STREAK >= IDLE_SECONDS )); then
    STATE="idle"
    echo "[$(date '+%H:%M:%S')] transfer idle (${bps} B/s): green steady"
    start_idle_green
  fi
done
