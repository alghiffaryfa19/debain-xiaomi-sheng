#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build native Denial apps (Calculator, Clock + clock-service, Files, Gallery)
# from https://github.com/denialwm/denial-apps into a Debian (.deb) package.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${DENIAL_APPS_WORK_DIR:-$ROOT/build/pkg-work/denial-apps-src}"
OUT_DIR="${DENIAL_APPS_DEB_DIR:-$ROOT/build/denial-apps-debs}"

DENIAL_APPS_REPO="${DENIAL_APPS_REPO:-https://github.com/denialwm/denial-apps.git}"
GPUI_REPO="${GPUI_REPO:-https://github.com/denialwm/gpui.git}"
PHONEWAVE_REPO="${PHONEWAVE_REPO:-https://github.com/denialwm/phonewave.git}"

if [[ -n "${SUDO_USER:-}" && -d "/home/${SUDO_USER}/.cargo/bin" ]]; then
    export PATH="/home/${SUDO_USER}/.cargo/bin:$PATH"
fi
if [[ -d "/root/.cargo/bin" ]]; then
    export PATH="/root/.cargo/bin:$PATH"
fi

for cmd in git cargo dpkg-deb sed; do
    command -v "$cmd" >/dev/null || { echo "ERROR: Missing required command: $cmd" >&2; exit 1; }
done

HOST_ARCH="$(uname -m)"
case "$HOST_ARCH" in
    aarch64) DEB_ARCH="arm64" ;;
    x86_64)  DEB_ARCH="amd64" ;;
    *) echo "ERROR: Unsupported architecture: $HOST_ARCH" >&2; exit 1 ;;
esac

mkdir -p "$WORK_DIR" "$OUT_DIR"

clone_or_update() {
    local url="$1"
    local dir="$2"
    if [[ -d "$dir/.git" ]]; then
        echo "[denial-apps] Using existing checkout: $dir"
    else
        echo "[denial-apps] Cloning $url -> $dir..."
        git clone --depth 1 "$url" "$dir"
    fi
}

# denial-apps expects gpui/ and phonewave/ as sibling directories next to denial-apps/
clone_or_update "$DENIAL_APPS_REPO" "$WORK_DIR/denial-apps"
clone_or_update "$GPUI_REPO" "$WORK_DIR/gpui"
clone_or_update "$PHONEWAVE_REPO" "$WORK_DIR/phonewave"

echo "[denial-apps] Building release binaries (calculator, clock, clock-service, files, gallery)..."
(
    cd "$WORK_DIR/denial-apps"
    cargo build --release \
        -p calculator \
        -p clock \
        -p clock-service \
        -p files \
        -p gallery
)

COMMIT_SHORT="$(git -C "$WORK_DIR/denial-apps" rev-parse --short HEAD)"
BUILD_DATE="$(date -u +%Y%m%d)"
PKG_VER="0.1.0+git${BUILD_DATE}.${COMMIT_SHORT}-1"

STAGE="$WORK_DIR/stage-denial-apps"
rm -rf "$STAGE"
mkdir -p \
    "$STAGE/DEBIAN" \
    "$STAGE/usr/lib/denial-apps" \
    "$STAGE/usr/share/applications" \
    "$STAGE/usr/share/icons/hicolor/512x512/apps" \
    "$STAGE/usr/lib/systemd/user" \
    "$STAGE/usr/lib/systemd/system" \
    "$STAGE/usr/share/dbus-1/services" \
    "$STAGE/usr/share/dbus-1/system-services" \
    "$STAGE/usr/share/dbus-1/system.d" \
    "$STAGE/usr/share/doc/denial-apps"

SRC="$WORK_DIR/denial-apps"
BIN_DIR="$SRC/target/release"

for bin in calculator clock denial-clockd denial-clock-wake files gallery; do
    install -m 0755 "$BIN_DIR/$bin" "$STAGE/usr/lib/denial-apps/$bin"
done

# Install .desktop entries and normalize Exec paths to /usr/lib/denial-apps/
for desktop in \
    "$SRC/apps/calculator/org.denialwm.Calculator.desktop" \
    "$SRC/apps/clock/org.denialwm.Clock.desktop" \
    "$SRC/apps/files/org.denialwm.Files.desktop" \
    "$SRC/apps/gallery/org.denialwm.Gallery.desktop"; do
    base="$(basename "$desktop")"
    sed 's|/home/logix/\.local/bin/|/usr/lib/denial-apps/|g' "$desktop" > "$STAGE/usr/share/applications/$base"
    chmod 0644 "$STAGE/usr/share/applications/$base"
done

# Install 512x512 PNG icons
for icon in \
    "$SRC/apps/calculator/org.denialwm.Calculator.png" \
    "$SRC/apps/clock/org.denialwm.Clock.png" \
    "$SRC/apps/files/org.denialwm.Files.png" \
    "$SRC/apps/gallery/org.denialwm.Gallery.png"; do
    install -m 0644 "$icon" "$STAGE/usr/share/icons/hicolor/512x512/apps/$(basename "$icon")"
done

# Install systemd units & D-Bus activation files for clock-service and files
install -m 0644 "$SRC/apps/clock-service/packaging/denial-clockd.service" "$STAGE/usr/lib/systemd/user/"
install -m 0644 "$SRC/apps/clock-service/packaging/denial-clock-wake.service" "$STAGE/usr/lib/systemd/system/"
install -m 0644 "$SRC/apps/clock-service/packaging/org.denialwm.Clock1.service" "$STAGE/usr/share/dbus-1/services/"
install -m 0644 "$SRC/apps/clock-service/packaging/org.denialwm.ClockWake1.service" "$STAGE/usr/share/dbus-1/system-services/"
install -m 0644 "$SRC/apps/clock-service/packaging/org.denialwm.ClockWake1.conf" "$STAGE/usr/share/dbus-1/system.d/"
# Use a vendor-prefixed filename to avoid dpkg file conflicts with nautilus's org.freedesktop.FileManager1.service
install -m 0644 "$SRC/apps/files/packaging/org.freedesktop.FileManager1.service" "$STAGE/usr/share/dbus-1/services/org.denialwm.FileManager1.service"

# License & attribution
install -m 0644 "$SRC/LICENSE.md" "$STAGE/usr/share/doc/denial-apps/LICENSE.md"
if [[ -f "$SRC/LICENSES/CC-BY-SA-4.0.txt" ]]; then
    install -m 0644 "$SRC/LICENSES/CC-BY-SA-4.0.txt" "$STAGE/usr/share/doc/denial-apps/CC-BY-SA-4.0.txt"
fi

chmod 0755 "$STAGE" "$STAGE/DEBIAN"
INSTALLED_KB="$(du -sk "$STAGE/usr" | awk '{print $1}')"

cat > "$STAGE/DEBIAN/control" <<EOF
Package: denial-apps
Version: ${PKG_VER}
Architecture: ${DEB_ARCH}
Maintainer: debian-xiaomi-sheng <builder@localhost>
Installed-Size: ${INSTALLED_KB}
Section: utils
Priority: optional
Depends: denial, ffmpeg, libarchive-tools, libdrm2, libfreetype6, libfontconfig1, libpipewire-0.3-0t64 | libpipewire-0.3-0, libwayland-client0, libxkbcommon0, libvulkan1, pipewire-audio, pipewire-bin
Homepage: https://github.com/denialwm/denial-apps
Description: Native GPUI apps for Denial DE (Calculator, Clock, Files, Gallery)
 Built from denialwm/denial-apps for Debian 14 (Forky) arm64, including
 Calculator, Clock (with denial-clockd and denial-clock-wake), Files, and Gallery.
EOF
chmod 0644 "$STAGE/DEBIAN/control"

DEB_PATH="$OUT_DIR/denial-apps_${PKG_VER}_${DEB_ARCH}.deb"
rm -f "$OUT_DIR"/denial-apps_*_"${DEB_ARCH}".deb
dpkg-deb --root-owner-group --build "$STAGE" "$DEB_PATH"
rm -rf "$STAGE"

echo "[denial-apps] Built $DEB_PATH"
ls -lh "$DEB_PATH"
