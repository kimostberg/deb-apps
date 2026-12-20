#!/usr/bin/env bash
set -euo pipefail

# Config string from your RustDesk web portal
rustdesk_cfg="Qfi0zayZXRLd3VJR2aYdFN14EUUZTcOh0UDNza1EzVFdHaUZ0YWljbSlmWNNHUiojI5V2aiwiIiojIpBXYiwiIiojI5FGblJnIsIycu9Wa0VHbvNnLqR3aus2clRGdzVnciojI0N3boJye"

# Random 16-char password
rustdesk_pw=$(tr -dc 'a-zA-Z0-9' </dev/urandom | head -c 16 || true)

# ---------------------------------------------------------------------------
if [[ $EUID -ne 0 ]]; then
    echo "This script must be run as root."
    exit 1
fi

if [[ "$(uname -m)" != "x86_64" ]]; then
    echo "ERROR: Unsupported architecture $(uname -m)."
    exit 1
fi

command -v curl &>/dev/null || { echo "ERROR: curl is required."; exit 1; }

# Detect package family from /etc/os-release
detect_family() {
    [[ -r /etc/os-release ]] || { echo "unknown"; return; }
    # shellcheck disable=SC1091
    . /etc/os-release
    for id in ${ID:-} ${ID_LIKE:-}; do
        case "$id" in
            debian|ubuntu)       echo "deb"; return ;;
            fedora|rhel|centos)  echo "rpm"; return ;;
        esac
    done
    echo "unknown"
}

family="$(detect_family)"
if [[ "$family" == "unknown" ]]; then
    echo "ERROR: Unsupported OS."
    exit 1
fi

# Find the latest release and the matching package URL
api_json=$(curl -fsS https://api.github.com/repos/rustdesk/rustdesk/releases/latest) \
    || { echo "ERROR: Could not reach the GitHub API (rate limit or network)."; exit 1; }

version=$(echo "$api_json" | grep -o '"tag_name": *"[^"]*"' | head -1 | cut -d'"' -f4 || true)
package_url=$(echo "$api_json" \
    | grep -oE "https://[^\"]*/rustdesk-[^\"/]*x86_64\.${family}\"" \
    | head -1 | tr -d '"' || true)

if [[ -z "$package_url" ]]; then
    echo "ERROR: No x86_64 .$family asset found in release ${version:-unknown}."
    exit 1
fi

echo "Installing RustDesk version: $version"
echo "Package: $package_url"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
package="$tmp_dir/${package_url##*/}"

curl -fL -o "$package" "$package_url"

case "$family" in
    deb) apt-get install -y "$package" ;;
    rpm) dnf install -y "$package" ;;
esac

# Configure
systemctl enable --now rustdesk
rustdesk --password "$rustdesk_pw" &>/dev/null || echo "[!] Could not set password."
rustdesk --config "$rustdesk_cfg"
systemctl restart rustdesk

# The service needs a moment before it can report an ID
rustdesk_id=""
for _ in {1..10}; do
    rustdesk_id=$(rustdesk --get-id 2>/dev/null | tail -n1 || true)
    [[ -n "$rustdesk_id" ]] && break
    sleep 1
done

echo "..............................................."
if [[ -n "$rustdesk_id" ]]; then
    echo "RustDesk ID: $rustdesk_id"
else
    echo "Failed to get RustDesk ID."
fi
echo "Password: $rustdesk_pw"
echo "..............................................."