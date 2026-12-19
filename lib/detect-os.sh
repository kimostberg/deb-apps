#!/usr/bin/env bash
# Sourced, not executed. Prints: debian | fedora | unknown
detect_os() {
    [[ -r /etc/os-release ]] || { echo "unknown"; return; }
    # shellcheck disable=SC1091
    . /etc/os-release
    for id in ${ID:-} ${ID_LIKE:-}; do
        case "$id" in
            fedora|rhel)   echo "fedora"; return ;;
            debian|ubuntu) echo "debian"; return ;;
        esac
    done
    echo "unknown"
}