#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Extend a prebuilt base CLI rootfs tarball (--base-tar) with a Desktop Environment
# (gnome-mobile or denial) and optional Droidloom + LiteGapps.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
ROOTFS_DIR="${ROOTFS_DIR:-$ROOT/build/rootfs}"
DEBS_DIR="${DEBS_OUT:-$ROOT/build/debs}"
BASE_TAR="${SHENG_BASE_TAR:-$ROOT/build/base-cli-rootfs.tar.zst}"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERROR: extend-rootfs.sh must run as root (or via sudo)." >&2
    exit 1
fi

if [[ ! -f "$BASE_TAR" ]]; then
    echo "ERROR: Base CLI rootfs tarball not found: $BASE_TAR" >&2
    exit 1
fi

ENV_SHENG_DE="${SHENG_DE:-}"
ENV_SHENG_USER="${SHENG_USER:-}"
ENV_SHENG_AUTOLOGIN="${SHENG_AUTOLOGIN:-}"
ENV_SHENG_ENABLE_DROIDLOOM="${SHENG_ENABLE_DROIDLOOM:-}"
ENV_SHENG_ENABLE_DROIDLOOM_GAPPS="${SHENG_ENABLE_DROIDLOOM_GAPPS:-}"

source "$ROOT/config/defaults.env"

[[ -n "$ENV_SHENG_DE" ]] && SHENG_DE="$ENV_SHENG_DE"
[[ -n "$ENV_SHENG_USER" ]] && SHENG_USER="$ENV_SHENG_USER"
[[ -n "$ENV_SHENG_AUTOLOGIN" ]] && SHENG_AUTOLOGIN="$ENV_SHENG_AUTOLOGIN"
[[ -n "$ENV_SHENG_ENABLE_DROIDLOOM" ]] && SHENG_ENABLE_DROIDLOOM="$ENV_SHENG_ENABLE_DROIDLOOM"
[[ -n "$ENV_SHENG_ENABLE_DROIDLOOM_GAPPS" ]] && SHENG_ENABLE_DROIDLOOM_GAPPS="$ENV_SHENG_ENABLE_DROIDLOOM_GAPPS"

export SHENG_DE SHENG_USER SHENG_AUTOLOGIN \
       SHENG_ENABLE_DROIDLOOM SHENG_ENABLE_DROIDLOOM_GAPPS \
       DENIAL_APT_URI DENIAL_APT_SUITE DENIAL_KEY_URL DENIAL_KEY_FPR

echo "[extend] Extracting base CLI rootfs from $BASE_TAR..."
rm -rf "$ROOTFS_DIR"
mkdir -p "$ROOTFS_DIR"
zstd -dc "$BASE_TAR" | tar --numeric-owner --xattrs --acls -C "$ROOTFS_DIR" -xf -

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

echo "[extend] Running Hook 21: Optional GNOME Shell Mobile 51..."
"$ROOT/rootfs/hooks/21-install-gnome-mobile.sh" "$ROOTFS_DIR" "$DEBS_DIR"

echo "[extend] Running Hook 22: Optional Denial DE..."
"$ROOT/rootfs/hooks/22-install-denial.sh" "$ROOTFS_DIR"

echo "[extend] Running Hook 25: Optional Droidloom Android runtime & LiteGapps..."
"$ROOT/rootfs/hooks/25-install-droidloom.sh" "$ROOTFS_DIR"

echo "[extend] Running Hook 30: Finalizing services, dconf, PAM fprintd, and cleanup..."
"$ROOT/rootfs/hooks/30-finalize.sh" "$ROOTFS_DIR"

umount_pseudo
trap - EXIT
echo "[extend] Extended rootfs ready at: $ROOTFS_DIR (DE=$SHENG_DE, Droidloom=$SHENG_ENABLE_DROIDLOOM, GApps=$SHENG_ENABLE_DROIDLOOM_GAPPS)"
