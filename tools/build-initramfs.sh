#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build a compact, single-stream gzipped newc cpio initramfs.gz compatible with zkec/uboot-sheng.
# Uses busybox-static from the arm64 rootfs so Image.gz + initramfs.gz stays well under the
# 32 MiB FIT staging limit enforced by uboot-sheng.
set -euo pipefail

ROOTFS_DIR="${1:?Usage: build-initramfs.sh <rootfs-dir> <output-initramfs.gz>}"
OUT_FILE="${2:?Usage: build-initramfs.sh <rootfs-dir> <output-initramfs.gz>}"

BUSYBOX_BIN="$ROOTFS_DIR/bin/busybox"
if [[ ! -x "$BUSYBOX_BIN" ]]; then
    BUSYBOX_BIN="$ROOTFS_DIR/usr/bin/busybox"
fi
if [[ ! -x "$BUSYBOX_BIN" ]]; then
    echo "ERROR: busybox-static not found in $ROOTFS_DIR/bin/busybox or /usr/bin/busybox" >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK"/{bin,sbin,etc,proc,sys,dev,mnt/root,run}
cp -f "$BUSYBOX_BIN" "$WORK/bin/busybox"
chmod 0755 "$WORK/bin/busybox"

for cmd in sh ash mount umount switch_root sleep cat mkdir ln ls grep sed awk blkid mknod dmesg; do
    ln -sf busybox "$WORK/bin/$cmd"
done

cat > "$WORK/init" <<'EOF'
#!/bin/sh
export PATH=/bin:/sbin

mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mount -t proc proc /proc
mount -t sysfs sysfs /sys

ROOT_SPEC=""
ROOT_FSTYPE="ext4"
ROOT_OPTS="rw"

for arg in $(cat /proc/cmdline); do
    case "$arg" in
        root=*)       ROOT_SPEC="${arg#root=}" ;;
        rootfstype=*) ROOT_FSTYPE="${arg#rootfstype=}" ;;
        ro)           ROOT_OPTS="ro" ;;
        rw)           ROOT_OPTS="rw" ;;
    esac
done

[ -n "$ROOT_SPEC" ] || ROOT_SPEC="PARTLABEL=linux"

resolve_root() {
    case "$1" in
        /dev/*)
            [ -b "$1" ] && echo "$1" && return 0
            ;;
        PARTLABEL=*)
            target="${1#PARTLABEL=}"
            for uev in /sys/class/block/*/uevent; do
                [ -r "$uev" ] || continue
                if grep -qx "PARTNAME=$target" "$uev" 2>/dev/null; then
                    devname="$(sed -n 's/^DEVNAME=//p' "$uev")"
                    if [ -n "$devname" ] && [ -b "/dev/$devname" ]; then
                        echo "/dev/$devname"
                        return 0
                    fi
                fi
            done
            ;;
        LABEL=*|UUID=*|PARTUUID=*)
            dev="$(blkid -t "$1" -o device 2>/dev/null | head -n 1)"
            if [ -n "$dev" ] && [ -b "$dev" ]; then
                echo "$dev"
                return 0
            fi
            ;;
    esac
    return 1
}

ROOT_DEV=""
i=0
while [ "$i" -lt 300 ]; do
    ROOT_DEV="$(resolve_root "$ROOT_SPEC" || true)"
    [ -n "$ROOT_DEV" ] && break
    sleep 0.1
    i=$((i + 1))
done

if [ -z "$ROOT_DEV" ]; then
    echo "initramfs: timed out waiting for root device '$ROOT_SPEC'"
    exec /bin/sh
fi

if ! mount -t "$ROOT_FSTYPE" -o "$ROOT_OPTS" "$ROOT_DEV" /mnt/root 2>/dev/null; then
    if ! mount -o "$ROOT_OPTS" "$ROOT_DEV" /mnt/root; then
        echo "initramfs: failed to mount $ROOT_DEV on /mnt/root"
        exec /bin/sh
    fi
fi

umount /sys /proc 2>/dev/null || true
umount /dev 2>/dev/null || true

exec /bin/busybox switch_root /mnt/root /sbin/init
EOF

chmod 0755 "$WORK/init"

mkdir -p "$(dirname "$OUT_FILE")"
(
    cd "$WORK"
    find . -print0 | LC_ALL=C sort -z | cpio --null -o -H newc --quiet | gzip -9n > "$OUT_FILE"
)

echo "[initramfs] Built $OUT_FILE ($(du -h "$OUT_FILE" | awk '{print $1}'))"
