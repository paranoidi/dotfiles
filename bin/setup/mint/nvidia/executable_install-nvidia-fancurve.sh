#!/usr/bin/env bash
# Install NVIDIA fan curve as a global systemd service
# Installs the script to /usr/local/bin and creates a systemd unit
# so it runs automatically on boot for the X11 user.
#
# Requires: Coolbits 4 (or 28) in Xorg config, nvidia-settings
set -euo pipefail

# ── Config ────────────────────────────────────────────────────────────
SOURCE_SCRIPT="$(cd "$(dirname "$0")" && pwd)/resources/nvidia-fan-curve.sh"
DEST_SCRIPT=/usr/local/bin/nvidia-fan-curve.sh
SERVICE_FILE=/etc/systemd/system/nvidia-fan-curve.service

# ── Self-elevate ──────────────────────────────────────────────────────
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  exec sudo -- "$0" "$@"
fi

# ── Dependency checks ─────────────────────────────────────────────────
need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Error: required command not found: $1" >&2
    exit 1
  }
}

need systemctl
need nvidia-smi
need nvidia-settings

echo "  ✓ nvidia-smi, nvidia-settings, systemctl all present"

# ── Detect the X11 user ───────────────────────────────────────────────
# Try SUDO_USER first (most reliable when self-elevated), then the owner
# of the active X display, then fall back to the first logged-in session.
TARGET_USER="${SUDO_USER:-}"

if [[ -z "$TARGET_USER" ]]; then
  TARGET_USER=$(ps aux | grep -E 'Xorg\b|X\b' | grep -v grep | head -1 | awk '{print $1}')
fi

if [[ -z "$TARGET_USER" ]]; then
  TARGET_USER=$(logname 2>/dev/null || who | awk '{print $1; exit}' || echo "")
fi

if [[ -z "$TARGET_USER" ]]; then
  echo "Error: could not detect the X11 display user." >&2
  echo "       Run this script from an interactive X session or set TARGET_USER=yourname." >&2
  exit 1
fi

echo "  ✓ Target user: $TARGET_USER"

# Resolve home dir
TARGET_HOME=$(eval echo "~$TARGET_USER")
if [[ ! -d "$TARGET_HOME" ]]; then
  echo "Error: home directory not found: $TARGET_HOME" >&2
  exit 1
fi

# ── Source script check ───────────────────────────────────────────────
if [[ ! -f "$SOURCE_SCRIPT" ]]; then
  echo "Error: source fan-curve script not found at:" >&2
  echo "       $SOURCE_SCRIPT" >&2
  echo "       Expected at: resources/nvidia-fan-curve.sh alongside this installer" >&2
  exit 1
fi

# ── Coolbits check ────────────────────────────────────────────────────
COOLBITS=$(nvidia-settings -q NvidiaDriverVersion 2>/dev/null 1>&2 && \
  nvidia-smi --query-gpu=driver_version --format=csv,noheader 2>/dev/null | head -1)
echo "  ✓ NVIDIA driver: ${COOLBITS:-detected}"

# Verify we can query (loose check — Coolbits shows up on actual control)
if ! nvidia-settings -q GPUFanControlState -t 2>/dev/null >/dev/null; then
  echo ""
  echo "  WARNING: Could not query fan control state."
  echo "  Make sure Coolbits is enabled in Xorg:"
  echo "    Section \"Device\""
  echo "      Identifier  \"Device0\""
  echo "      Driver      \"nvidia\""
  echo "      Option      \"Coolbits\" \"4\""
  echo "    EndSection"
  echo "  (Value 4 = fan control; 28 = fan+overclock+voltage)"
  echo ""
  echo "  Proceeding anyway - you can fix Coolbits and restart the service later."
fi

# ── Install the script ────────────────────────────────────────────────
echo ""
echo "Installing fan-curve script..."
install -d -m 755 /usr/local/bin
cp "$SOURCE_SCRIPT" "$DEST_SCRIPT"
chown root:root "$DEST_SCRIPT"
chmod 755 "$DEST_SCRIPT"
echo "  ✓ $DEST_SCRIPT"

# ── Install systemd service ───────────────────────────────────────────
echo ""
echo "Installing systemd service..."
cat > "$SERVICE_FILE" <<UNIT
[Unit]
Description=NVIDIA dynamic fan curve (RTX 2070 Super)
Documentation=https://github.com/NVIDIA/nvidia-settings
After=multi-user.target display-manager.service

[Service]
Type=simple
User=$TARGET_USER
Environment=DISPLAY=:0
Environment=XAUTHORITY=$TARGET_HOME/.Xauthority
ExecStart=$DEST_SCRIPT
Restart=on-failure
RestartSec=5

# Hardening
ProtectSystem=full
PrivateTmp=true
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
UNIT

chown root:root "$SERVICE_FILE"
chmod 644 "$SERVICE_FILE"
echo "  ✓ $SERVICE_FILE"

# ── Reload & enable ───────────────────────────────────────────────────
echo ""
echo "Reloading systemd..."
systemctl daemon-reload

echo "Enabling service (starts on boot)..."
systemctl enable nvidia-fan-curve.service

echo "Starting service..."
systemctl restart nvidia-fan-curve.service

# ── Verification ──────────────────────────────────────────────────────
sleep 1
STATUS=$(systemctl is-active nvidia-fan-curve.service)
if [[ "$STATUS" == "active" ]]; then
  echo ""
  echo "  ✓ NVIDIA fan curve service is ACTIVE"
  echo ""
  echo "Recent log output:"
  journalctl -u nvidia-fan-curve.service --no-hostname --since "1 min ago" -n 5
else
  echo ""
  echo "⚠  Service status: $STATUS (not active)"
  echo "   Check logs with: sudo journalctl -u nvidia-fan-curve.service -n 50 --no-pager"
fi

echo ""
echo "─── Management commands ───────────────────────────"
echo "  Status:  systemctl status nvidia-fan-curve.service"
echo "  Logs:    journalctl -u nvidia-fan-curve.service -f"
echo "  Start:   sudo systemctl start  nvidia-fan-curve.service"
echo "  Stop:    sudo systemctl stop   nvidia-fan-curve.service"
echo "  Restart: sudo systemctl restart nvidia-fan-curve.service"
