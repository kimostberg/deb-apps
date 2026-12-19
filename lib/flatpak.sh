#!/usr/bin/env bash

if command -v flatpak &>/dev/null; then
    echo "[*] Updating Flatpak packages (user)..."
    flatpak update -y --user
    echo "[*] Updating Flatpak packages (system)..."
    sudo flatpak update -y
    echo "[*] Removing unused Flatpak runtimes..."
    flatpak uninstall --unused -y --user
    sudo flatpak uninstall --unused -y
else
    echo "[*] Flatpak is not installed. Skipping."
fi