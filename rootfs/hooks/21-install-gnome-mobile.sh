#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 21: Install GNOME Shell Mobile 51 desktop packages and sheng-gnome-mobile defaults when SHENG_DE=gnome-mobile.
set -euo pipefail

ROOTFS="${1:?Usage: 21-install-gnome-mobile.sh <rootfs-dir> [debs-dir]}"
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
DEBS_DIR="${2:-${DEBS_OUT:-$ROOT/build/debs}}"

SHENG_DE="${SHENG_DE:-gnome-mobile}"
SHENG_USER="${SHENG_USER:-sheng}"
SHENG_AUTOLOGIN="${SHENG_AUTOLOGIN:-true}"

if [[ "$SHENG_DE" != "gnome-mobile" ]]; then
    echo "[21-install-gnome-mobile] SHENG_DE=$SHENG_DE; skipping GNOME Shell Mobile."
    exit 0
fi

readarray -t GNOME_PKGS < <(python3 - "$ROOT/config/debian-forky.json" <<'PY'
import json, sys
for pkg in json.load(open(sys.argv[1]))["gnome_mobile_packages"]:
    print(pkg)
PY
)

for req in gsd-mobile.deb mutter-mobile.deb gnome-shell-mobile.deb sheng-gnome-mobile_1.0.0-1_all.deb; do
    if [[ ! -f "$DEBS_DIR/$req" ]]; then
        echo "ERROR: Missing $DEBS_DIR/$req. Run './build.sh fetch --de gnome-mobile' and './build.sh debs --de gnome-mobile' first." >&2
        exit 1
    fi
done

mkdir -p "$ROOTFS/tmp/gnome-mobile-debs"
cp -f "$DEBS_DIR/gsd-mobile.deb" \
      "$DEBS_DIR/mutter-mobile.deb" \
      "$DEBS_DIR/gnome-shell-mobile.deb" \
      "$DEBS_DIR/sheng-gnome-mobile_1.0.0-1_all.deb" \
      "$ROOTFS/tmp/gnome-mobile-debs/"
shopt -s nullglob
for gfix in "$DEBS_DIR"/sheng-gnome-fix_*.deb; do
    cp -f "$gfix" "$ROOTFS/tmp/gnome-mobile-debs/"
done
shopt -u nullglob

echo "[21-install-gnome-mobile] Installing GNOME Shell Mobile 51 packages..."
chroot "$ROOTFS" /bin/bash -e -s -- "${GNOME_PKGS[@]}" <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive
for attempt in 1 2 3; do
    apt-get update && \
    apt-get install -y --no-install-recommends -o Acquire::Retries=5 "$@" && \
    apt-get install -y --no-install-recommends --allow-downgrades \
        -o Acquire::Retries=5 \
        -o Dpkg::Options::="--force-confdef" \
        -o Dpkg::Options::="--force-confold" \
        -o Dpkg::Options::="--force-overwrite" \
        /tmp/gnome-mobile-debs/*.deb && break
    if [ "$attempt" -eq 3 ]; then exit 1; fi
    echo "[21-install-gnome-mobile] apt-get failed (attempt $attempt/3), retrying in 5s..." >&2
    sleep 5
done
rm -rf /tmp/gnome-mobile-debs
CHROOT_EOF

# Configure GDM3 autologin
mkdir -p "$ROOTFS/etc/gdm3"
if [[ "$SHENG_AUTOLOGIN" == "true" || "$SHENG_AUTOLOGIN" == "1" ]]; then
    cat > "$ROOTFS/etc/gdm3/daemon.conf" <<EOF
[daemon]
WaylandEnable=true
AutomaticLoginEnable=True
AutomaticLogin=$SHENG_USER
EOF
else
    cat > "$ROOTFS/etc/gdm3/daemon.conf" <<EOF
[daemon]
WaylandEnable=true
AutomaticLoginEnable=False
EOF
fi

echo "[21-install-gnome-mobile] GNOME Shell Mobile 51 installed."
