#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 20: Install Xiaomi Pad 6S Pro kernel, device-specific packages, and GNOME Shell Mobile .debs.
set -euo pipefail

ROOTFS="${1:?Usage: 20-install-debs.sh <rootfs-dir> <debs-dir>}"
DEBS_DIR="${2:?Usage: 20-install-debs.sh <rootfs-dir> <debs-dir>}"

shopt -s nullglob
DEBS=("$DEBS_DIR"/*.deb)
if (( ${#DEBS[@]} == 0 )); then
    echo "ERROR: No .deb packages found in $DEBS_DIR. Run './build.sh fetch' and './build.sh debs' first." >&2
    exit 1
fi

mkdir -p "$ROOTFS/tmp/sheng-debs"
cp -f "${DEBS[@]}" "$ROOTFS/tmp/sheng-debs/"

chroot "$ROOTFS" /bin/bash -e <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends --allow-downgrades \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    -o Dpkg::Options::="--force-overwrite" \
    /tmp/sheng-debs/*.deb
rm -rf /tmp/sheng-debs
CHROOT_EOF

echo "[20-install-debs] Installed ${#DEBS[@]} packages into rootfs."
