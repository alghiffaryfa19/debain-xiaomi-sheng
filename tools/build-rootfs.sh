#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Assemble the Debian 14 (Forky) arm64 + GNOME Shell Mobile rootfs in build/rootfs/.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
ROOTFS_DIR="${ROOTFS_DIR:-$ROOT/build/rootfs}"
DEBS_DIR="${DEBS_OUT:-$ROOT/build/debs}"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERROR: build-rootfs.sh must run as root (or via sudo)." >&2
    exit 1
fi

# Preserve any explicit CI / caller environment overrides before sourcing defaults.env
ENV_SHENG_USER="${SHENG_USER:-}"
ENV_SHENG_PASSWORD="${SHENG_PASSWORD:-}"
ENV_SHENG_PASSWORD_HASH="${SHENG_PASSWORD_HASH:-}"
ENV_SHENG_HOSTNAME="${SHENG_HOSTNAME:-}"
ENV_SHENG_LOCALE="${SHENG_LOCALE:-}"
ENV_SHENG_TIMEZONE="${SHENG_TIMEZONE:-}"
ENV_SHENG_AUTOLOGIN="${SHENG_AUTOLOGIN:-}"
ENV_SHENG_SSH_AUTHORIZED_KEYS="${SHENG_SSH_AUTHORIZED_KEYS:-}"

source "$ROOT/config/defaults.env"

[[ -n "$ENV_SHENG_USER" ]] && SHENG_USER="$ENV_SHENG_USER"
[[ -n "$ENV_SHENG_PASSWORD" ]] && SHENG_PASSWORD="$ENV_SHENG_PASSWORD"
[[ -n "$ENV_SHENG_PASSWORD_HASH" ]] && SHENG_PASSWORD_HASH="$ENV_SHENG_PASSWORD_HASH"
[[ -n "$ENV_SHENG_HOSTNAME" ]] && SHENG_HOSTNAME="$ENV_SHENG_HOSTNAME"
[[ -n "$ENV_SHENG_LOCALE" ]] && SHENG_LOCALE="$ENV_SHENG_LOCALE"
[[ -n "$ENV_SHENG_TIMEZONE" ]] && SHENG_TIMEZONE="$ENV_SHENG_TIMEZONE"
[[ -n "$ENV_SHENG_AUTOLOGIN" ]] && SHENG_AUTOLOGIN="$ENV_SHENG_AUTOLOGIN"
[[ -n "$ENV_SHENG_SSH_AUTHORIZED_KEYS" ]] && SHENG_SSH_AUTHORIZED_KEYS="$ENV_SHENG_SSH_AUTHORIZED_KEYS"

export SHENG_USER SHENG_PASSWORD SHENG_PASSWORD_HASH SHENG_HOSTNAME \
       SHENG_LOCALE SHENG_TIMEZONE SHENG_AUTOLOGIN SHENG_SSH_AUTHORIZED_KEYS

readarray -t CFG < <(python3 - "$ROOT/config/debian-forky.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(d["suite"])
print(d["arch"])
print(d["mirror"])
print(",".join(d["components"]))
print(",".join(d["base_packages"] + d["gnome_mobile_packages"]))
PY
)
SUITE="${CFG[0]}"
ARCH="${CFG[1]}"
MIRROR="${CFG[2]}"
COMPONENTS="${CFG[3]}"
PACKAGES="${CFG[4]}"

rm -rf "$ROOTFS_DIR"
mkdir -p "$ROOTFS_DIR"

echo "[rootfs] Bootstrapping Debian 14 ($SUITE) [$ARCH] + GNOME Shell Mobile..."
KEYRING="/usr/share/keyrings/debian-archive-keyring.gpg"
if [[ ! -f "$KEYRING" ]] || ! gpg --list-keys --keyring "$KEYRING" 78DBA3BC47EF2265 >/dev/null 2>&1; then
    echo "[rootfs] Installing latest debian-archive-keyring (2025.1) for Debian 14 Forky..."
    curl -sSL https://deb.debian.org/debian/pool/main/d/debian-archive-keyring/debian-archive-keyring_2025.1_all.deb -o /tmp/debian-archive-keyring.deb
    dpkg -i /tmp/debian-archive-keyring.deb
    rm -f /tmp/debian-archive-keyring.deb
fi

if command -v mmdebstrap >/dev/null 2>&1; then
    mmdebstrap \
        --architectures="$ARCH" \
        --components="$COMPONENTS" \
        --keyring="$KEYRING" \
        --include="$PACKAGES" \
        "$SUITE" "$ROOTFS_DIR" "$MIRROR"
else
    debootstrap \
        --arch="$ARCH" \
        --components="$COMPONENTS" \
        --keyring="$KEYRING" \
        --include="$PACKAGES" \
        "$SUITE" "$ROOTFS_DIR" "$MIRROR"
fi

echo "[rootfs] Applying static rootfs overlay..."
rm -f "$ROOTFS_DIR/etc/apt/sources.list"
cp -a "$ROOT/rootfs/overlay/." "$ROOTFS_DIR/"

mount_pseudo() {
    mount -t proc proc "$ROOTFS_DIR/proc"
    mount -t sysfs sysfs "$ROOTFS_DIR/sys"
    mount --bind /dev "$ROOTFS_DIR/dev"
    mount --bind /dev/pts "$ROOTFS_DIR/dev/pts"
}
umount_pseudo() {
    umount -lf "$ROOTFS_DIR/dev/pts" 2>/dev/null || true
    umount -lf "$ROOTFS_DIR/dev" 2>/dev/null || true
    umount -lf "$ROOTFS_DIR/sys" 2>/dev/null || true
    umount -lf "$ROOTFS_DIR/proc" 2>/dev/null || true
}
trap umount_pseudo EXIT
mount_pseudo

echo "[rootfs] Running Hook 10: User & GDM3 autologin setup..."
"$ROOT/rootfs/hooks/10-user-setup.sh" "$ROOTFS_DIR"

echo "[rootfs] Running Hook 20: Installing sheng kernel, hardware packages, and GNOME Shell Mobile..."
"$ROOT/rootfs/hooks/20-install-debs.sh" "$ROOTFS_DIR" "$DEBS_DIR"

echo "[rootfs] Running Hook 30: Finalizing services, dconf, PAM fprintd, and cleanup..."
"$ROOT/rootfs/hooks/30-finalize.sh" "$ROOTFS_DIR"

umount_pseudo
trap - EXIT
echo "[rootfs] Rootfs ready at: $ROOTFS_DIR"
