#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Assemble Debian 14 (Forky) arm64 base CLI rootfs in build/rootfs/,
# optionally saving a reusable CLI tarball (--save-base-tar) and/or installing DE + Droidloom.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
ROOTFS_DIR="${ROOTFS_DIR:-$ROOT/build/rootfs}"
DEBS_DIR="${DEBS_OUT:-$ROOT/build/debs}"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERROR: build-rootfs.sh must run as root (or via sudo)." >&2
    exit 1
fi

ENV_SHENG_DE="${SHENG_DE:-}"
ENV_SHENG_USER="${SHENG_USER:-}"
ENV_SHENG_PASSWORD="${SHENG_PASSWORD:-}"
ENV_SHENG_PASSWORD_HASH="${SHENG_PASSWORD_HASH:-}"
ENV_SHENG_HOSTNAME="${SHENG_HOSTNAME:-}"
ENV_SHENG_LOCALE="${SHENG_LOCALE:-}"
ENV_SHENG_TIMEZONE="${SHENG_TIMEZONE:-}"
ENV_SHENG_AUTOLOGIN="${SHENG_AUTOLOGIN:-}"
ENV_SHENG_SSH_AUTHORIZED_KEYS="${SHENG_SSH_AUTHORIZED_KEYS:-}"
ENV_SHENG_ENABLE_DROIDLOOM="${SHENG_ENABLE_DROIDLOOM:-}"
ENV_SHENG_ENABLE_DROIDLOOM_GAPPS="${SHENG_ENABLE_DROIDLOOM_GAPPS:-}"
SAVE_BASE_TAR="${SHENG_SAVE_BASE_TAR:-}"

source "$ROOT/config/defaults.env"

[[ -n "$ENV_SHENG_DE" ]] && SHENG_DE="$ENV_SHENG_DE"
[[ -n "$ENV_SHENG_USER" ]] && SHENG_USER="$ENV_SHENG_USER"
[[ -n "$ENV_SHENG_PASSWORD" ]] && SHENG_PASSWORD="$ENV_SHENG_PASSWORD"
[[ -n "$ENV_SHENG_PASSWORD_HASH" ]] && SHENG_PASSWORD_HASH="$ENV_SHENG_PASSWORD_HASH"
[[ -n "$ENV_SHENG_HOSTNAME" ]] && SHENG_HOSTNAME="$ENV_SHENG_HOSTNAME"
[[ -n "$ENV_SHENG_LOCALE" ]] && SHENG_LOCALE="$ENV_SHENG_LOCALE"
[[ -n "$ENV_SHENG_TIMEZONE" ]] && SHENG_TIMEZONE="$ENV_SHENG_TIMEZONE"
[[ -n "$ENV_SHENG_AUTOLOGIN" ]] && SHENG_AUTOLOGIN="$ENV_SHENG_AUTOLOGIN"
[[ -n "$ENV_SHENG_SSH_AUTHORIZED_KEYS" ]] && SHENG_SSH_AUTHORIZED_KEYS="$ENV_SHENG_SSH_AUTHORIZED_KEYS"
[[ -n "$ENV_SHENG_ENABLE_DROIDLOOM" ]] && SHENG_ENABLE_DROIDLOOM="$ENV_SHENG_ENABLE_DROIDLOOM"
[[ -n "$ENV_SHENG_ENABLE_DROIDLOOM_GAPPS" ]] && SHENG_ENABLE_DROIDLOOM_GAPPS="$ENV_SHENG_ENABLE_DROIDLOOM_GAPPS"

case "$SHENG_DE" in
    cli|gnome-mobile|denial) ;;
    *) echo "ERROR: Unsupported SHENG_DE='$SHENG_DE' (expected: cli|gnome-mobile|denial)" >&2; exit 1 ;;
esac

export SHENG_DE SHENG_USER SHENG_PASSWORD SHENG_PASSWORD_HASH SHENG_HOSTNAME \
       SHENG_LOCALE SHENG_TIMEZONE SHENG_AUTOLOGIN SHENG_SSH_AUTHORIZED_KEYS \
       SHENG_ENABLE_DROIDLOOM SHENG_ENABLE_DROIDLOOM_GAPPS \
       DENIAL_APT_URI DENIAL_APT_SUITE DENIAL_KEY_URL DENIAL_KEY_FPR

readarray -t CFG < <(python3 - "$ROOT/config/debian-forky.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(d["suite"])
print(d["arch"])
print(d["mirror"])
print(",".join(d["components"]))
print(",".join(d["base_packages"]))
PY
)
SUITE="${CFG[0]}"
ARCH="${CFG[1]}"
MIRROR="${CFG[2]}"
COMPONENTS="${CFG[3]}"
BASE_PACKAGES="${CFG[4]}"

rm -rf "$ROOTFS_DIR"
mkdir -p "$ROOTFS_DIR"

echo "[rootfs] Bootstrapping Debian 14 ($SUITE) [$ARCH] base CLI rootfs..."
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
        --include="$BASE_PACKAGES" \
        "$SUITE" "$ROOTFS_DIR" "$MIRROR"
else
    debootstrap \
        --arch="$ARCH" \
        --components="$COMPONENTS" \
        --keyring="$KEYRING" \
        --include="$BASE_PACKAGES" \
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

echo "[rootfs] Running Hook 10: User & system setup..."
"$ROOT/rootfs/hooks/10-user-setup.sh" "$ROOTFS_DIR"

echo "[rootfs] Running Hook 20: Installing sheng kernel & hardware packages..."
"$ROOT/rootfs/hooks/20-install-debs.sh" "$ROOTFS_DIR" "$DEBS_DIR"

if [[ -n "$SAVE_BASE_TAR" && "$SHENG_DE" != "cli" ]]; then
    echo "[rootfs] Saving reusable base CLI tarball before DE install: $SAVE_BASE_TAR"
    umount_pseudo
    mkdir -p "$(dirname "$SAVE_BASE_TAR")"
    tar --numeric-owner --xattrs --acls -C "$ROOTFS_DIR" -cf - . | zstd -T0 -6 -o "$SAVE_BASE_TAR"
    mount_pseudo
fi

echo "[rootfs] Running Hook 21: Optional GNOME Shell Mobile 51..."
"$ROOT/rootfs/hooks/21-install-gnome-mobile.sh" "$ROOTFS_DIR" "$DEBS_DIR"

echo "[rootfs] Running Hook 22: Optional Denial DE..."
"$ROOT/rootfs/hooks/22-install-denial.sh" "$ROOTFS_DIR"

echo "[rootfs] Running Hook 25: Optional Droidloom Android runtime & LiteGapps..."
"$ROOT/rootfs/hooks/25-install-droidloom.sh" "$ROOTFS_DIR"

echo "[rootfs] Running Hook 30: Finalizing services, dconf, PAM fprintd, and cleanup..."
"$ROOT/rootfs/hooks/30-finalize.sh" "$ROOTFS_DIR"

umount_pseudo
trap - EXIT

if [[ -n "$SAVE_BASE_TAR" && "$SHENG_DE" == "cli" ]]; then
    echo "[rootfs] Saving finalized base CLI tarball: $SAVE_BASE_TAR"
    mkdir -p "$(dirname "$SAVE_BASE_TAR")"
    tar --numeric-owner --xattrs --acls -C "$ROOTFS_DIR" -cf - . | zstd -T0 -6 -o "$SAVE_BASE_TAR"
fi

echo "[rootfs] Rootfs ready at: $ROOTFS_DIR (DE=$SHENG_DE, Droidloom=$SHENG_ENABLE_DROIDLOOM)"
