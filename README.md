# BusyLight In Rootless Podman

Containerized BusyLight control using [`JnyJny/busylight`](https://github.com/JnyJny/busylight), designed to run as a regular user in a rootless Podman container.

## What You Get

- `Containerfile`: builds `busylight-for-humans[webapi]` image.
- `scripts/blight`: rootless wrapper for CLI and API modes.
- `scripts/setup-host-access.sh`: host setup helper (generates udev rules + prints required `sudo` commands).
- `scripts/net-transfer-light.sh`: network-transfer indicator (soft red blink while active, soft green when idle).
- `scripts/demo-transfer-scenario.sh`: synthetic transfer demo to validate behavior.

## Prerequisites

- Linux host with Podman.
- BusyLight device connected via USB.
- Rootless Podman working for your user.
- Ubuntu/Debian: `uidmap` installed and entries in `/etc/subuid` + `/etc/subgid`.

## Installation

### 1. Clone and enter repo

```bash
git clone <your-repo-url> busylight
cd busylight
```

### 2. Prepare host USB access (required)

```bash
./scripts/setup-host-access.sh
```

This prints the exact `sudo` commands to run (typically):

```bash
sudo cp "$(pwd)/99-busylights.rules" /etc/udev/rules.d/99-busylights.rules
sudo udevadm control --reload-rules
sudo udevadm trigger
```

Then unplug/replug the BusyLight.

### 3. Verify rootless + device detection

```bash
id -u
podman info --format '{{.Host.Security.Rootless}}'
./scripts/blight list
```

Expected:

- `id -u` is not `0`.
- Podman rootless is `true`.
- `blight list` shows your device.

## Basic Usage

### List and control

```bash
./scripts/blight list
./scripts/blight blink red --speed slow --count 2
./scripts/blight off
```

Note for Kuando/Omega devices: `on <color>` is intentionally long-running upstream (keepalive behavior).
Use finite commands (`blink --count`, `off`) when you want a command that returns quickly.

### HTTP API mode

Start:

```bash
./scripts/blight api
```

Custom port:

```bash
./scripts/blight api 18000
```

Stop:

```bash
./scripts/blight stop-api
```

## Configuration

Configuration is done via environment variables.

### Runtime security/hardening

Defaults are hardened.

- `BUSYLIGHT_HARDENED=1`
- `BUSYLIGHT_PIDS_LIMIT=128`
- `BUSYLIGHT_MEMORY_LIMIT=256m`
- `BUSYLIGHT_READ_ONLY=1`
- `BUSYLIGHT_TMPFS_SIZE=64m`

Example custom hardening:

```bash
BUSYLIGHT_MEMORY_LIMIT=128m BUSYLIGHT_PIDS_LIMIT=64 ./scripts/blight list
```

Disable hardening (debug only):

```bash
BUSYLIGHT_HARDENED=0 ./scripts/blight list
```

### Security profile compatibility

- SELinux hosts (Fedora/RHEL): wrapper auto-adds `--security-opt=label=disable`.
- AppArmor hosts (some Ubuntu setups): if needed,

```bash
BUSYLIGHT_APPARMOR_OPT='--security-opt=apparmor=unconfined' ./scripts/blight list
```

### Image/container naming

- `BUSYLIGHT_IMAGE` (default: `localhost/busylight:latest`)
- `BUSYLIGHT_CONTAINER_NAME` (default: `busylight-api`)
- `BUSYLIGHT_API_PORT` (default: `8000`)

## Use Cases

### 1. Manual status light

```bash
./scripts/blight blink yellow --speed slow --count 4
./scripts/blight off
```

### 2. Keep API available for automation

```bash
./scripts/blight api
curl http://127.0.0.1:8000/lights/on?color=red
curl http://127.0.0.1:8000/lights/off
```

### 3. Network transfer indicator

Run monitor with defaults:

```bash
./scripts/net-transfer-light.sh
```

Behavior:

- active transfer -> soft red blinking
- idle/finished -> steady soft green

Recommended tuning template:

```bash
NET_IFACE=enp0s31f6 \
TRANSFER_THRESHOLD_BPS=200000 \
ACTIVE_SECONDS=2 \
IDLE_SECONDS=5 \
SOFT_DIM=35 \
INTERVAL_SECONDS=1 \
./scripts/net-transfer-light.sh
```

Variable meanings:

- `NET_IFACE`: network interface to monitor.
- `TRANSFER_THRESHOLD_BPS`: bytes/sec threshold considered “active transfer”.
- `ACTIVE_SECONDS`: active hysteresis before switching to red.
- `IDLE_SECONDS`: idle hysteresis before switching back to green.
- `SOFT_DIM`: LED brightness percentage.
- `INTERVAL_SECONDS`: sample interval.

### 4. Demo scenario (synthetic traffic)

```bash
./scripts/demo-transfer-scenario.sh
```

This runs monitor + temporary download bursts so you can watch:

- green -> red blink -> green

## Ubuntu-Specific Checklist

If device is not detected on Ubuntu:

1. Ensure subuid/subgid mappings exist:

```bash
grep "^$USER:" /etc/subuid /etc/subgid
```

2. If missing (requires `sudo`), add and re-login:

```bash
sudo usermod --add-subuids 100000-165535 "$USER"
sudo usermod --add-subgids 100000-165535 "$USER"
```

3. Re-run setup and reconnect device:

```bash
./scripts/setup-host-access.sh
```

4. If AppArmor still blocks USB access, use:

```bash
BUSYLIGHT_APPARMOR_OPT='--security-opt=apparmor=unconfined' ./scripts/blight list
```

## Fedora/RHEL-Specific Notes

- SELinux compatibility is handled automatically by wrapper (`label=disable` added when SELinux is detected).
- If behavior is unexpected, verify with:

```bash
./scripts/blight --debug list
```

## Troubleshooting

### `list` shows no devices

- Confirm USB device exists: `lsusb`.
- Reinstall rules: `./scripts/setup-host-access.sh`.
- Unplug/replug device.
- Ensure no stale container holds the device:

```bash
podman ps --format 'table {{.ID}}\t{{.Names}}\t{{.Command}}'
podman rm -f $(podman ps -q) 2>/dev/null || true
./scripts/blight list
```

### Commands appear to hang

On Kuando/Omega, `on` is keepalive mode and stays running.
Use:

```bash
./scripts/blight --timeout 1 on green
./scripts/blight off
```

### Network monitor stays green

Lower threshold and shorten activation hysteresis:

```bash
TRANSFER_THRESHOLD_BPS=50000 ACTIVE_SECONDS=1 ./scripts/net-transfer-light.sh
```

## Security Model Summary

- Rootless containers only.
- No capabilities (`--cap-drop=all`).
- `no-new-privileges`.
- Read-only root filesystem by default.
- Limited memory/PIDs.
- USB devices passed explicitly (`/dev/bus/usb`, hidraw/tty where available).

