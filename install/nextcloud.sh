#!/bin/bash
#
# Build Nextcloud Desktop from source, package it as a .deb (saved next to this
# script, i.e. in the "install" folder) and install that .deb.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Sanity checks ---------------------------------------------------------
if [[ $EUID -eq 0 ]]; then
    echo "ERROR: Do not run this script as root (Qt is installed in your \$HOME). sudo is used where needed."
    exit 1
fi

if [[ "$(dpkg --print-architecture)" != "amd64" ]]; then
    echo "ERROR: The Qt build used here (linux_gcc_64) only supports amd64."
    exit 1
fi

# Use nala if available, otherwise plain apt-get
if command -v nala &>/dev/null; then
    PKG=(sudo nala)
else
    PKG=(sudo apt-get)
fi

# --- Qt configuration ----------------------------------------------------
QT_VERSION="6.10.0"
QT_ARCH="linux_gcc_64"                 # aqtinstall arch name
QT_SUBDIR="gcc_64"                     # resulting subfolder name under the version dir
QT_ROOT="$HOME/Qt"                     # user-local install, no sudo needed for Qt itself
QT_PREFIX="$QT_ROOT/$QT_VERSION/$QT_SUBDIR"
QT_MODULES=(qtwebsockets qt5compat qtdeclarative qtnetworkauth qtsvg qttools qthttpserver)

# --- Package configuration ---------------------------------------------------
PKG_NAME="nextcloud-desktop-custom"
INSTALL_PREFIX="/usr"

# --- Temp dir with automatic cleanup (also on failure) -----------------------
build_dir="$(mktemp -d /tmp/Nextcloud-build.XXXXXX)"
trap 'rm -rf "$build_dir"' EXIT

# --- Dependencies ------------------------------------------------------------
install_build_deps() {
    "${PKG[@]}" install -y \
        build-essential cmake git curl wget jq \
        dpkg-dev fakeroot \
        python3 python3-venv python3-pip \
        libp11-dev libssl-dev zlib1g-dev \
        extra-cmake-modules libsecret-1-dev \
        libkf6guiaddons-dev libsqlite3-dev libkf6archive-dev \
        librsvg2-bin libkf6kio-dev libcmocka-dev \
        libgl1-mesa-dev libxkbcommon-dev libxkbcommon-x11-0 libxcb-cursor0
}

ensure_qt() {
    local cmake_cfg="$QT_PREFIX/lib/cmake/Qt6/Qt6Config.cmake"
    local websockets_cfg="$QT_PREFIX/lib/cmake/Qt6WebSockets/Qt6WebSocketsConfig.cmake"

    if [[ -f "$cmake_cfg" && -f "$websockets_cfg" ]]; then
        echo "Qt $QT_VERSION (with WebSockets) already present at $QT_PREFIX"
        return
    fi

    echo "Qt $QT_VERSION not found at $QT_PREFIX - installing with aqtinstall..."

    # Use a throwaway virtualenv instead of pip --break-system-packages
    python3 -m venv "$build_dir/aqt-venv"
    "$build_dir/aqt-venv/bin/pip" install --quiet aqtinstall

    mkdir -p "$QT_ROOT"
    "$build_dir/aqt-venv/bin/aqt" install-qt linux desktop "$QT_VERSION" "$QT_ARCH" \
        -O "$QT_ROOT" \
        -m "${QT_MODULES[@]}"

    [[ -f "$cmake_cfg" ]]       || { echo "ERROR: Qt6Config.cmake not found at $cmake_cfg"; exit 1; }
    [[ -f "$websockets_cfg" ]]  || { echo "ERROR: WebSockets config not found at $websockets_cfg"; exit 1; }

    echo "Qt $QT_VERSION installed at $QT_PREFIX"
}

# --- Latest version ------------------------------------------------------------
echo "Fetching latest Nextcloud desktop version from GitHub..."
latest_version="$(curl -fsSL https://api.github.com/repos/nextcloud-releases/desktop/releases/latest \
    | jq -r '.tag_name // empty' | sed 's/^v//')" || true

if [[ -z "$latest_version" ]]; then
    echo "ERROR: Could not fetch latest Nextcloud version (network problem or GitHub API rate limit)."
    exit 1
fi
echo "Latest Nextcloud version: $latest_version"

source_url="https://github.com/nextcloud-releases/desktop/archive/refs/tags/v${latest_version}.tar.gz"
source_dir="$build_dir/desktop-${latest_version}"
stage_dir="$build_dir/stage"
# Debian versions: "-" is reserved, "~" sorts before the final release
deb_version="${latest_version//-/~}"
deb_file="$SCRIPT_DIR/${PKG_NAME}_${deb_version}_amd64.deb"

install_build_deps
ensure_qt

# --- KDSingleApplication ------------------------------------------------------
echo "Building KDSingleApplication..."
git clone --depth 1 https://github.com/KDAB/KDSingleApplication.git "$build_dir/KDSingleApplication"
cmake -S "$build_dir/KDSingleApplication" -B "$build_dir/KDSingleApplication/build" \
    -DCMAKE_PREFIX_PATH="$QT_PREFIX" \
    -DCMAKE_INSTALL_PREFIX="$QT_PREFIX" \
    -DKDSingleApplication_QT6=ON
cmake --build "$build_dir/KDSingleApplication/build" -j"$(nproc)"
cmake --install "$build_dir/KDSingleApplication/build"

# --- Qt6Keychain ---------------------------------------------------------------
echo "Building Qt6Keychain..."
git clone --depth 1 https://github.com/frankosterfeld/qtkeychain.git "$build_dir/qtkeychain"
cmake -S "$build_dir/qtkeychain" -B "$build_dir/qtkeychain/build" \
    -DCMAKE_PREFIX_PATH="$QT_PREFIX" \
    -DCMAKE_INSTALL_PREFIX="$QT_PREFIX" \
    -DBUILD_WITH_QT6=ON -DBUILD_TESTING=OFF
cmake --build "$build_dir/qtkeychain/build" -j"$(nproc)"
cmake --install "$build_dir/qtkeychain/build"

# --- Nextcloud source ----------------------------------------------------------
echo "Downloading Nextcloud $latest_version source..."
wget -q -O "$build_dir/source.tar.gz" "$source_url"
tar -xzf "$build_dir/source.tar.gz" -C "$build_dir"

echo "Building Nextcloud..."
# The binary links against the user-local Qt, so bake that lib path into the RPATH.
cmake -S "$source_dir" -B "$source_dir/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$INSTALL_PREFIX" \
    -DCMAKE_PREFIX_PATH="$QT_PREFIX;/usr/lib/cmake/KIO;/usr/lib/cmake/CMocka" \
    -DCMAKE_INSTALL_RPATH="$QT_PREFIX/lib" \
    -DCMAKE_INSTALL_RPATH_USE_LINK_PATH=ON
cmake --build "$source_dir/build" -j"$(nproc)"

# --- Stage files for the package (DESTDIR, no root needed) -----------------
echo "Staging files..."
mkdir -p "$stage_dir"
DESTDIR="$stage_dir" cmake --install "$source_dir/build"

# Check that the staged binary resolves all its libraries
if ldd "$stage_dir$INSTALL_PREFIX/bin/nextcloud" | grep -q "not found"; then
    echo "WARNING: some libraries are not resolved:"
    ldd "$stage_dir$INSTALL_PREFIX/bin/nextcloud" | grep "not found"
fi

# --- Work out runtime dependencies of system libs ------------------------------
echo "Detecting runtime dependencies..."
mkdir -p "$build_dir/shlibs/debian"
touch "$build_dir/shlibs/debian/control"
depends="$(cd "$build_dir/shlibs" && dpkg-shlibdeps -O --ignore-missing-info \
    -l"$QT_PREFIX/lib" \
    -e"$stage_dir$INSTALL_PREFIX/bin/nextcloud" 2>/dev/null \
    | sed -n 's/^shlibs:Depends=//p')" || true
depends="${depends:-libc6, libssl3 | libssl3t64, libsqlite3-0, zlib1g}"

# --- Build the .deb ------------------------------------------------------------
echo "Building .deb package..."
mkdir -p "$stage_dir/DEBIAN"
installed_size="$(du -sk --exclude=DEBIAN "$stage_dir" | cut -f1)"

cat > "$stage_dir/DEBIAN/control" <<EOF
Package: $PKG_NAME
Version: $deb_version
Architecture: amd64
Maintainer: $(whoami) <$(whoami)@localhost>
Installed-Size: $installed_size
Depends: $depends
Conflicts: nextcloud-desktop, nextcloud-desktop-cmd, libnextcloudsync0
Replaces: nextcloud-desktop, nextcloud-desktop-cmd, libnextcloudsync0
Section: net
Priority: optional
Homepage: https://github.com/nextcloud/desktop
Description: Nextcloud desktop client (built from source)
 Nextcloud desktop synchronization client built against a user-local
 Qt $QT_VERSION in $QT_PREFIX.
 This package only works for the user that owns that Qt installation.
EOF

# Refresh caches after install/removal
for script in postinst postrm; do
    cat > "$stage_dir/DEBIAN/$script" <<'EOF'
#!/bin/sh
set -e
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor 2>/dev/null || true
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q 2>/dev/null || true
command -v ldconfig >/dev/null 2>&1 && ldconfig || true
exit 0
EOF
    chmod 755 "$stage_dir/DEBIAN/$script"
done

rm -f "$SCRIPT_DIR/${PKG_NAME}_"*.deb
fakeroot dpkg-deb --build "$stage_dir" "$deb_file"
echo "Created: $deb_file"

# --- Install the .deb ------------------------------------------------------------
echo "Installing $deb_file..."
sudo apt-get install -y "$deb_file"

echo "Nextcloud $latest_version built and installed successfully."
echo "Package kept at: $deb_file"