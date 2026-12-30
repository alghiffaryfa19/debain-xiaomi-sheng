#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 20: Install Xiaomi Pad 6S Pro kernel, device-specific packages, and GNOME Shell Mobile .debs.
set -euo pipefail

ROOTFS="${1:?Usage: 20-install-debs.sh <rootfs-dir> <debs-dir>}"
DEBS_DIR="${2:?Usage: 20-install-debs.sh <rootfs-dir> <debs-dir>}"

shopt -s nullglob
DEBS=()
for f in "$DEBS_DIR"/*.deb; do
    base="$(basename "$f")"
    case "$base" in
        gsd-mobile.deb|mutter-mobile.deb|gnome-shell-mobile.deb|sheng-gnome-mobile_*.deb|sheng-gnome-fix_*.deb)
            continue
            ;;
    esac
    DEBS+=("$f")
done
if (( ${#DEBS[@]} == 0 )); then
    echo "ERROR: No sheng device/kernel .deb packages found in $DEBS_DIR. Run './build.sh fetch' first." >&2
    exit 1
fi

mkdir -p "$ROOTFS/tmp/sheng-debs"
cp -f "${DEBS[@]}" "$ROOTFS/tmp/sheng-debs/"

chroot "$ROOTFS" /bin/bash -e <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive
for attempt in 1 2 3; do
    apt-get update && \
    apt-get install -y --no-install-recommends --allow-downgrades \
        -o Acquire::Retries=5 \
        -o Dpkg::Options::="--force-confdef" \
        -o Dpkg::Options::="--force-confold" \
        -o Dpkg::Options::="--force-overwrite" \
        /tmp/sheng-debs/*.deb && break
    if [ "$attempt" -eq 3 ]; then exit 1; fi
    echo "[20-install-debs] apt-get failed (attempt $attempt/3), retrying in 5s..." >&2
    sleep 5
done
rm -rf /tmp/sheng-debs
CHROOT_EOF

echo "[20-install-debs] Installed ${#DEBS[@]} packages into rootfs."
