#!/bin/bash

set -euo pipefail  # exit on error, undefined vars, and pipe failures

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_SCRIPT="$SCRIPT_DIR/../install/nextcloud.sh"
PKG_NAME="nextcloud-desktop-custom"

# --- OS check -----------------------------------------------------------
# Debian-based systems build Nextcloud from source (via the install script).
# Fedora's repos already ship an up-to-date client, so `dnf upgrade` covers it.
if [[ -z "${UPDATE_OS:-}" ]]; then
    source "$SCRIPT_DIR/../lib/detect-os.sh"
    UPDATE_OS="$(detect_os)"
fi

if [[ "$UPDATE_OS" != "debian" ]]; then
    echo "Nextcloud: handled by the system package manager on $UPDATE_OS. Skipping."
    exit 0
fi

if [[ ! -f "$INSTALL_SCRIPT" ]]; then
    echo "ERROR: Install script not found: $INSTALL_SCRIPT"
    exit 1
fi

# --- Installed version ----------------------------------------------------
# Prefer the package database (our .deb), fall back to asking the binary.
installed_version=""
if dpkg-query -W -f='${Status}' "$PKG_NAME" 2>/dev/null | grep -q "install ok installed"; then
    installed_version="$(dpkg-query -W -f='${Version}' "$PKG_NAME")"
else
    for bin in nextcloud nextcloudcmd; do
        if command -v "$bin" &>/dev/null; then
            installed_version="$("$bin" --version 2>/dev/null | grep -oP '\d+\.\d+\.\d+' | head -1 || true)"
            break
        fi
    done

    if ! command -v nextcloud &>/dev/null && ! command -v nextcloudcmd &>/dev/null; then
        echo "Nextcloud is not installed. Skipping update."
        exit 0
    fi
fi

# --- Latest version ---------------------------------------------------------
latest_version="$(curl -fsSL https://api.github.com/repos/nextcloud-releases/desktop/releases/latest \
    | jq -r '.tag_name // empty' | sed 's/^v//')" || true

if [[ -z "$latest_version" ]]; then
    echo "ERROR: Could not fetch latest Nextcloud version (network problem or GitHub API rate limit)."
    exit 1
fi

echo "Installed Nextcloud version: ${installed_version:-unknown}"
echo "Latest Nextcloud version:    $latest_version"

# Same mapping the install script uses for the .deb version
latest_deb_version="${latest_version//-/~}"

# --- Compare and update -------------------------------------------------------
if [[ -z "$installed_version" ]] || dpkg --compare-versions "$latest_deb_version" gt "$installed_version"; then
    echo "Updating Nextcloud to $latest_version..."
    bash "$INSTALL_SCRIPT"
else
    echo "Nextcloud is already up-to-date (version $installed_version)."
fi