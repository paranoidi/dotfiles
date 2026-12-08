#!/usr/bin/env bash
# CLI packages for any machine, servers included. Desktop apps: ../mint/apps/packages.sh
# Idempotent: installs only what is missing.
set -euo pipefail

APT="htop silversearcher-ag shellcheck sshfs mosquitto-clients ffmpeg"

# Proxmox (and other root-only hosts) ship without sudo
if [[ $EUID -eq 0 ]]; then
    SUDO=""
elif command -v sudo &>/dev/null; then
    SUDO="sudo"
else
    echo "❌ Run as root or install sudo." >&2
    exit 1
fi

missing=$(for p in $APT; do
    dpkg-query -W -f='${db:Status-Abbrev}' "$p" 2>/dev/null | grep -q '^ii' || echo "$p"
done)
if [[ -n $missing ]]; then
    $SUDO apt update
    $SUDO apt install -y $missing
else
    echo "✅ CLI packages already installed."
fi
