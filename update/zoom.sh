#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# OS comes from the launcher; detect it ourselves if run standalone
if [[ -z "${UPDATE_OS:-}" ]]; then
    source "$SCRIPT_DIR/../lib/detect-os.sh"
    UPDATE_OS="$(detect_os)"
fi

if ! command -v zoom &>/dev/null; then
    echo "Zoom is not installed. Skipping Zoom update."
    exit 0
fi

if [[ "$(uname -m)" != "x86_64" ]]; then
    echo "Unsupported architecture $(uname -m). Skipping Zoom update."
    exit 0
fi

# OS-specific: package URL + installed version
case "$UPDATE_OS" in
    debian)
        zoom_url="https://zoom.us/client/latest/zoom_amd64.deb"
        installed_version=$(dpkg-query -W -f='${Version}' zoom 2>/dev/null \
            | grep -oP '^[0-9]+\.[0-9]+\.[0-9]+' || true)
        ;;
    fedora)
        zoom_url="https://zoom.us/client/latest/zoom_x86_64.rpm"
        installed_version=$(rpm -q --qf '%{VERSION}' zoom 2>/dev/null \
            | grep -oP '^[0-9]+\.[0-9]+\.[0-9]+' || true)
        ;;
    *)
        echo "Unsupported OS ($UPDATE_OS). Skipping Zoom update."
        exit 0
        ;;
esac

# Latest version via the redirect header (works for both package types)
latest_version=$(curl -sI "$zoom_url" \
    | grep -i '^location:' \
    | sed -n 's#.*/prod/\([0-9]\+\.[0-9]\+\.[0-9]\+\)\.[0-9]\+/.*#\1#p' \
    | head -1 \
    | tr -d '[:space:]' || true)

if [[ -z "$installed_version" ]]; then
    echo "ERROR: Could not determine installed Zoom version."
    exit 1
fi
if [[ -z "$latest_version" ]]; then
    echo "ERROR: Could not fetch latest Zoom version. Check your internet connection."
    exit 1
fi

echo "Installed Zoom version: $installed_version"
echo "Latest Zoom version:    $latest_version"

# Only update if latest is strictly newer
newest=$(printf '%s\n%s\n' "$installed_version" "$latest_version" | sort -V | tail -1)
if [[ "$newest" == "$installed_version" ]]; then
    echo "Zoom is already up-to-date (version $installed_version)."
    exit 0
fi

echo "Updating Zoom from $installed_version to $latest_version..."

temp_dir="$(mktemp -d)"
trap 'rm -rf "$temp_dir"' EXIT
package="$temp_dir/${zoom_url##*/}"

curl -fL -o "$package" "$zoom_url"

case "$UPDATE_OS" in
    debian) sudo dpkg -i "$package" || sudo nala install -f -y ;;
    fedora) sudo dnf install -y "$package" ;;
esac

echo "Zoom updated to $latest_version successfully."