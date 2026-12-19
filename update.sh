#!/usr/bin/env bash
set -euo pipefail

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SCRIPT_PATH")"

# ---------------------------------------------------------------------------
# 1. Self-update: check whether GitHub has newer commits
# ---------------------------------------------------------------------------
if [[ -z "${UPDATER_REEXEC:-}" ]] && command -v git &>/dev/null \
   && git -C "$SCRIPT_DIR" rev-parse --is-inside-work-tree &>/dev/null; then
    echo "[*] Checking GitHub for updated scripts..."
    if git -C "$SCRIPT_DIR" fetch --quiet 2>/dev/null; then
        BEHIND=$(git -C "$SCRIPT_DIR" rev-list --count 'HEAD..@{u}' 2>/dev/null || echo 0)
        if [[ "$BEHIND" -gt 0 ]]; then
            echo "[*] $BEHIND new commit(s) found. Pulling..."
            if git -C "$SCRIPT_DIR" pull --ff-only --quiet; then
                echo "[*] Scripts updated. Restarting..."
                UPDATER_REEXEC=1 exec bash "$SCRIPT_PATH" "$@"
            else
                echo "[!] Pull failed (local changes?). Continuing with current version."
            fi
        else
            echo "[*] Scripts are up to date."
        fi
    else
        echo "[!] Could not reach GitHub. Continuing with local version."
    fi
fi

# ---------------------------------------------------------------------------
# 2. Detect OS
# ---------------------------------------------------------------------------
source "$SCRIPT_DIR/lib/detect-os.sh"
OS="$(detect_os)"
export UPDATE_OS="$OS"
OS_SCRIPT="$SCRIPT_DIR/os/$OS.sh"

# ---------------------------------------------------------------------------
# 3. sudo credential caching (once, for all child scripts)
# ---------------------------------------------------------------------------
sudo -v

while true; do sudo -n true; sleep 60; kill -0 "$$" || exit; done 2>/dev/null &
SUDO_KEEPALIVE_PID=$!
trap 'kill "$SUDO_KEEPALIVE_PID" 2>/dev/null' EXIT

echo "========================================"
echo " System Update ($OS) — $(date '+%Y-%m-%d %H:%M:%S')"
echo "========================================"

# ---------------------------------------------------------------------------
# 4. Run the steps (a failing step doesn't stop the rest)
# ---------------------------------------------------------------------------
run_step() {
    echo ""
    echo "--- Running: ${1#"$SCRIPT_DIR"/} ---"
    bash "$1" || echo "[!] $(basename "$1") exited with an error."
}

run_step "$OS_SCRIPT"
run_step "$SCRIPT_DIR/lib/flatpak.sh"

UPDATE_DIR="$SCRIPT_DIR/update"
if [[ -d "$UPDATE_DIR" ]]; then
    for script in "$UPDATE_DIR"/*.sh; do
        [[ -f "$script" ]] || continue
        run_step "$script"
    done
else
    echo ""
    echo "[*] No update/ directory found. Skipping extra scripts."
fi

echo ""
echo "========================================"
echo " Update complete — $(date '+%Y-%m-%d %H:%M:%S')"
echo "========================================"
