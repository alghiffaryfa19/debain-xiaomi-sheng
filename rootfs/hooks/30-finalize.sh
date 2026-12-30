#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 30: Enable system/device services, compile dconf, configure PAM fprintd, and scrub caches.
set -euo pipefail

ROOTFS="${1:?Usage: 30-finalize.sh <rootfs-dir>}"

chroot "$ROOTFS" /bin/bash -e <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive

# Enable essential system, desktop, and Xiaomi Pad 6S Pro hardware services
UNITS=(
    NetworkManager.service
    gdm.service
    gdm3.service
    bluetooth.service
    fprintd.service
    qrtr-ns.service
    adsprpcd-sensorspd.service
    iio-sensor-proxy.service
    mnt-persist.mount
    sheng-wlan.service
    bootmac-fix-bluetooth.service
    sheng-suspend-tuning.service
    sheng-devauth.service
    xiaomi-sheng-thp.service
    xiaomi-mipps-auth.service
    xiaomi-sheng-keyboard-helper.service
    xiaomi-sheng-fingerprint.service
    systemd-timesyncd.service
)

for unit in "${UNITS[@]}"; do
    if [[ -f "/usr/lib/systemd/system/$unit" || -f "/lib/systemd/system/$unit" || -f "/etc/systemd/system/$unit" ]]; then
        systemctl enable "$unit" 2>/dev/null || true
    fi
done

if [[ "${SHENG_DE:-gnome-mobile}" == "cli" ]]; then
    systemctl set-default multi-user.target 2>/dev/null || true
else
    systemctl set-default graphical.target 2>/dev/null || true
    if [[ "${SHENG_DE:-gnome-mobile}" == "gnome-mobile" ]]; then
        systemctl --global enable sheng-snapshot-camera-perm.service 2>/dev/null || true
    fi
fi

# Copy /etc/skel/.config defaults if sheng-gnome-mobile installed monitors.xml after hook 10
for home_dir in /home/*; do
    if [[ -d "$home_dir" && -f /etc/skel/.config/monitors.xml ]]; then
        user="$(basename "$home_dir")"
        if id -u "$user" >/dev/null 2>&1; then
            mkdir -p "$home_dir/.config"
            cp -n /etc/skel/.config/monitors.xml "$home_dir/.config/monitors.xml" || true
            chown -R "$user:$user" "$home_dir/.config"
        fi
    fi
done

# Compile system dconf database for GNOME Shell Mobile defaults
if command -v dconf >/dev/null 2>&1; then
    dconf update || true
fi

# Keep pam_fprintd out of common-auth: GDM and GNOME lockscreen already use
# /etc/pam.d/gdm-fingerprint, avoiding D-Bus Claim() races with gdm-password.
if command -v pam-auth-update >/dev/null 2>&1; then
    pam-auth-update --disable fprintd --force || true
fi

# Ensure depmod is up-to-date for installed SM8550 kernel
KVER="$(ls -1 /usr/lib/modules 2>/dev/null | sort -V | tail -n 1 || true)"
if [[ -n "$KVER" ]]; then
    depmod -a "$KVER"
    echo "[30-finalize] Verified kernel modules for $KVER"
fi

# Clean package caches, SSH host keys (regenerated on first boot), and machine-id
apt-get clean
rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
rm -f /etc/ssh/ssh_host_*
: > /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -sf /etc/machine-id /var/lib/dbus/machine-id
CHROOT_EOF

chown 0:0 "$ROOTFS" "$ROOTFS/etc" "$ROOTFS/usr" "$ROOTFS/usr/bin" "$ROOTFS/usr/lib" "$ROOTFS/usr/local" "$ROOTFS/usr/share"
chmod 0755 "$ROOTFS" "$ROOTFS/etc" "$ROOTFS/usr" "$ROOTFS/usr/bin" "$ROOTFS/usr/lib" "$ROOTFS/usr/local" "$ROOTFS/usr/share"

echo "[30-finalize] Rootfs finalization complete."
