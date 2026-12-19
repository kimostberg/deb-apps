#!/usr/bin/env bash
set -eo pipefail

if ! command -v nala &>/dev/null; then
    echo "[*] Nala not found. Installing via apt..."
    sudo apt update && sudo apt install -y nala
else
    echo "[*] Nala is already installed."
fi

echo "[*] Running full system upgrade..."
sudo nala full-upgrade -y