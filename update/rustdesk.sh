#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# OS comes from the launcher; detect it ourselves if run standalone
if [[ -z "${UPDATE_OS:-}" ]]; then
    source "$SCRIPT_DIR/../lib/detect-os.sh"
    UPDATE_OS="$(detect_os)"
fi

if ! command -v rustdesk &>/dev/null; then
    echo "RustDesk is not installed. Skipping update."
    exit 0
fi

for cmd in curl jq; do
    command -v "$cmd" &>/dev/null || { echo "ERROR: '$cmd' is required but not installed."; exit 1; }
done

if [[ "$(uname -m)" != "x86_64" ]]; then
    echo "Unsupported architecture $(uname -m). Skipping RustDesk update."
    exit 0
fi

# Which release asset do we want on this OS?
case "$UPDATE_OS" in
    debian) asset_regex='^rustdesk-.*x86_64\.deb$' ;;
    fedora) asset_regex='^rustdesk-.*x86_64\.rpm$' ;;
    *)      echo "Unsupported OS ($UPDATE_OS). Skipping RustDesk update."; exit 0 ;;
esac

# Installed version ('|| true' so the empty-version check below can report it)
installed_rustdesk_version=$(rustdesk --version 2>/dev/null | grep -oP '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)

# Latest release from GitHub
github_response=$(curl -s https://api.github.com/repos/rustdesk/rustdesk/releases/latest)

if echo "$github_response" | jq -e '.message' &>/dev/null; then
    echo "ERROR: GitHub API returned an error:"
    echo "$github_response" | jq -r '.message'
    exit 1
fi

latest_rustdesk_version=$(echo "$github_response" | jq -r '.tag_name' | sed 's/^v//')

if [[ -z "$installed_rustdesk_version" ]]; then
    echo "ERROR: Could not determine installed RustDesk version."
    exit 1
fi
if [[ -z "$latest_rustdesk_version" || "$latest_rustdesk_version" == "null" ]]; then
    echo "ERROR: Could not fetch latest RustDesk version."
    exit 1
fi

echo "Installed RustDesk version: $installed_rustdesk_version"
echo "Latest RustDesk version:    $latest_rustdesk_version"

# Only update if latest is strictly newer
newest=$(printf '%s\n%s\n' "$installed_rustdesk_version" "$latest_rustdesk_version" | sort -V | tail -1)
if [[ "$newest" == "$installed_rustdesk_version" ]]; then
    echo "RustDesk is already up-to-date (version $installed_rustdesk_version)."
    exit 0
fi

# Pick the matching package URL straight from the release's asset list
download_url=$(echo "$github_response" | jq -r --arg re "$asset_regex" \
    '[.assets[] | select(.name | test($re))][0].browser_download_url // empty')

if [[ -z "$download_url" ]]; then
    echo "ERROR: No release asset matching '$asset_regex' found for $latest_rustdesk_version."
    exit 1
fi

echo "Updating RustDesk from $installed_rustdesk_version to $latest_rustdesk_version..."

temp_dir="$(mktemp -d)"
trap 'rm -rf "$temp_dir"' EXIT
package="$temp_dir/${download_url##*/}"

curl -fL -o "$package" "$download_url"

# The only really OS-specific part
case "$UPDATE_OS" in
    debian) sudo dpkg -i "$package" || sudo nala install -f -y ;;
    fedora) sudo dnf install -y "$package" ;;
esac

echo "RustDesk updated to $latest_rustdesk_version successfully."