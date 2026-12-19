#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -z "${UPDATE_OS:-}" ]]; then
    source "$SCRIPT_DIR/../lib/detect-os.sh"
    UPDATE_OS="$(detect_os)"
fi

if command -v zoom &>/dev/null; then
    echo "Zoom is already installed. Use update.sh to keep it current."
    exit 0
fi

if [[ "$(uname -m)" != "x86_64" ]]; then
    echo "ERROR: Unsupported architecture $(uname -m)."
    exit 1
fi

case "$UPDATE_OS" in
    debian) zoom_url="https://zoom.us/client/latest/zoom_amd64.deb" ;;
    fedora) zoom_url="https://zoom.us/client/latest/zoom_x86_64.rpm" ;;
    *)      echo "ERROR: Unsupported OS ($UPDATE_OS)."; exit 1 ;;
esac

echo "Installing Zoom..."

temp_dir="$(mktemp -d)"
trap 'rm -rf "$temp_dir"' EXIT
package="$temp_dir/${zoom_url##*/}"

curl -fL -o "$package" "$zoom_url"

case "$UPDATE_OS" in
    debian) sudo apt install -y "$package" ;;
    fedora) sudo dnf install -y "$package" ;;
esac

echo "Zoom installed successfully."