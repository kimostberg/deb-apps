#!/usr/bin/env bash
set -o pipefail

echo "[*] Running full system upgrade..."
sudo dnf upgrade --refresh -y

echo "[*] Removing unused packages..."
sudo dnf autoremove -y

if command -v fwupdmgr &>/dev/null; then
    echo "[*] Checking firmware updates..."
    sudo fwupdmgr refresh --force 2>/dev/null || true
    sudo fwupdmgr get-updates 2>/dev/null && sudo fwupdmgr update -y || true
fi

if sudo dnf needs-restarting -r &>/dev/null; then
    echo "[*] No reboot required."
else
    echo "[!] A reboot is recommended."
fi