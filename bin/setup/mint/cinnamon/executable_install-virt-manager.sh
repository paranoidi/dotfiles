#!/usr/bin/env bash
# virt-manager with the KVM/libvirt stack. Idempotent: installs only what is missing.
set -euo pipefail

if ! grep -Eq 'vmx|svm' /proc/cpuinfo; then
    echo "⚠️  No CPU virtualization (VT-x/AMD-V off in firmware?), skipping virt-manager."
    exit 0
fi

# QEMU/KVM, libvirtd, virsh, UEFI firmware, software TPM (Windows 11 guests),
# virtiofsd (host folder shares).
# ponytail: default network not checked; Ubuntu's libvirt autostarts it.
PKGS="virt-manager qemu-system-x86 libvirt-daemon-system libvirt-clients ovmf swtpm virtiofsd"

missing=$(for p in $PKGS; do
    dpkg-query -W -f='${db:Status-Abbrev}' "$p" 2>/dev/null | grep -q '^ii' || echo "$p"
done)
if [[ -n $missing ]]; then
    sudo apt update
    sudo apt install -y $missing
else
    echo "✅ virt-manager packages already installed."
fi

# The package normally enables it; safeguard only.
systemctl is-enabled --quiet libvirtd || sudo systemctl enable --now libvirtd

for g in libvirt kvm; do
    if ! id -nG "$USER" | tr ' ' '\n' | grep -qx "$g"; then
        sudo usermod -aG "$g" "$USER"
        echo "⚠️  Added $USER to $g: log out and back in for it to take effect."
    fi
done
echo "✅ virt-manager ready."
