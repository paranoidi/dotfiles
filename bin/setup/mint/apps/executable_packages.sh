#!/usr/bin/env bash
# Desktop packages: remove Mint defaults we don't use, install the ones we do.
# Idempotent: removes only what is installed, installs only what is missing.
set -euo pipefail

# Mint defaults to remove (apt)
REMOVE="warpinator celluloid hypnotix matrix rhythmbox transmission transmission-common transmission-gtk thunderbird drawing simple-scan"

# APT packages to install (CLI tools: ../../common/packages.sh)
APT="keepassxc copyq vlc"

# Flatpak packages to install (full Flatpak IDs, from flathub)
FLATPAK="org.nomacs.ImageLounge"

# Remove: no -y on purpose. Removing Mint defaults can take mint-meta-cinnamon
# with it; apt's confirm shows that before it happens.
installed=$(dpkg-query -W -f='${db:Status-Abbrev} ${binary:Package}\n' $REMOVE 2>/dev/null | awk '$1=="ii" {print $2}' || true)
if [[ -n $installed ]]; then
    sudo apt remove $installed
else
    echo "✅ Nothing to remove."
fi

apt_missing=$(for p in $APT; do
    dpkg-query -W -f='${db:Status-Abbrev}' "$p" 2>/dev/null | grep -q '^ii' || echo "$p"
done)
if [[ -n $apt_missing ]]; then
    sudo apt update
    sudo apt install -y $apt_missing
else
    echo "✅ APT packages already installed."
fi

flatpak_installed=$(flatpak list --app --columns=application)
flatpak_missing=$(for p in $FLATPAK; do
    grep -qx "$p" <<< "$flatpak_installed" || echo "$p"
done)
if [[ -n $flatpak_missing ]]; then
    flatpak install --user -y flathub $flatpak_missing
else
    echo "✅ Flatpak packages already installed."
fi
