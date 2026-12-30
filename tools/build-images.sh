#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build release artifacts in out/:
#   1. root-debian-<variant>.sparse.img  (Android sparse ext4 for `fastboot flash linux` or `userdata`)
#   2. uboot-linux-bundle.tar.gz         (Image.gz, initramfs.gz, linux.dtb, cmdline.txt for zkec/uboot-sheng)
#   3. boot-linux-native.img             (Android v0 boot image for Dual Boot / `fastboot boot` testing)
#   4. boot-linux-singleboot.img         (Android v0 boot image for Single Boot on `userdata`)
#   5. SHA256SUMS
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
ROOTFS_DIR="${ROOTFS_DIR:-$ROOT/build/rootfs}"
OUT_DIR="${OUT_DIR:-$ROOT/out}"

ENV_SHENG_DE="${SHENG_DE:-}"
ENV_SHENG_ENABLE_DROIDLOOM="${SHENG_ENABLE_DROIDLOOM:-}"
ENV_SHENG_ENABLE_DROIDLOOM_GAPPS="${SHENG_ENABLE_DROIDLOOM_GAPPS:-}"
ROOTFS_ONLY="${SHENG_IMAGES_ROOTFS_ONLY:-false}"

source "$ROOT/config/defaults.env"
[[ -n "$ENV_SHENG_DE" ]] && SHENG_DE="$ENV_SHENG_DE"
[[ -n "$ENV_SHENG_ENABLE_DROIDLOOM" ]] && SHENG_ENABLE_DROIDLOOM="$ENV_SHENG_ENABLE_DROIDLOOM"
[[ -n "$ENV_SHENG_ENABLE_DROIDLOOM_GAPPS" ]] && SHENG_ENABLE_DROIDLOOM_GAPPS="$ENV_SHENG_ENABLE_DROIDLOOM_GAPPS"

HEADROOM_MIB="${SHENG_ROOT_HEADROOM_MIB:-1536}"

VARIANT="$SHENG_DE"
if [[ "$SHENG_ENABLE_DROIDLOOM" == "true" ]]; then
    VARIANT="${VARIANT}-droidloom"
    if [[ "$SHENG_ENABLE_DROIDLOOM_GAPPS" == "true" ]]; then
        VARIANT="${VARIANT}-gapps"
    fi
fi
ROOT_SPARSE_NAME="root-debian-${VARIANT}.sparse.img"

for tool in mke2fs img2simg gzip cpio tar sha256sum python3; do
    command -v "$tool" >/dev/null || { echo "ERROR: Missing required tool: $tool" >&2; exit 1; }
done

if [[ ! -d "$ROOTFS_DIR/usr" ]]; then
    echo "ERROR: Rootfs directory $ROOTFS_DIR does not exist. Run './build.sh rootfs' or './build.sh extend' first." >&2
    exit 1
fi

mkdir -p "$OUT_DIR"
BUILT_FILES=()

if [[ "$ROOTFS_ONLY" != "true" ]]; then
    # 1. Locate installed SM8550 kernel Image and DTB inside rootfs
    KERNEL_IMG="$ROOTFS_DIR/boot/sheng/vmlinuz"
    DTB_FILE="$ROOTFS_DIR/boot/sheng/sheng.dtb"
    if [[ ! -f "$KERNEL_IMG" ]]; then
        KERNEL_IMG="$(find "$ROOTFS_DIR/boot" -maxdepth 1 -name 'vmlinuz-*' | sort -V | tail -n 1 || true)"
    fi
    if [[ ! -f "$DTB_FILE" ]]; then
        DTB_FILE="$(find "$ROOTFS_DIR/boot" -maxdepth 1 -name 'sm8550-xiaomi-sheng-*.dtb' | sort -V | tail -n 1 || true)"
    fi
    if [[ -z "$KERNEL_IMG" || ! -f "$KERNEL_IMG" ]]; then
        echo "ERROR: Could not find installed kernel image in $ROOTFS_DIR/boot" >&2
        exit 1
    fi
    if [[ -z "$DTB_FILE" || ! -f "$DTB_FILE" ]]; then
        echo "ERROR: Could not find installed sm8550-xiaomi-sheng DTB in $ROOTFS_DIR/boot" >&2
        exit 1
    fi

    CMDLINE="$(python3 -c 'import json; print(json.load(open("'"$ROOT/config/debian-forky.json"'"))["kernel_cmdline"])')"

    # 2. Build U-Boot Linux bundle (Image.gz, initramfs.gz, linux.dtb, cmdline.txt)
    BUNDLE_DIR="$ROOT/build/uboot-linux"
    rm -rf "$BUNDLE_DIR"
    mkdir -p "$BUNDLE_DIR"

    echo "[images] Preparing U-Boot Linux bundle from $KERNEL_IMG..."
    if head -c 2 "$KERNEL_IMG" | od -An -tx1 | tr -d ' \n' | grep -qi '^1f8b$'; then
        cp -f "$KERNEL_IMG" "$BUNDLE_DIR/Image.gz"
    else
        gzip -9nc "$KERNEL_IMG" > "$BUNDLE_DIR/Image.gz"
    fi
    cp -f "$DTB_FILE" "$BUNDLE_DIR/linux.dtb"
    printf '%s\n' "$CMDLINE" > "$BUNDLE_DIR/cmdline.txt"
    "$ROOT/tools/build-initramfs.sh" "$ROOTFS_DIR" "$BUNDLE_DIR/initramfs.gz"

    # Validate bundle strictly against zkec/uboot-sheng constraints
    python3 "$ROOT/tools/check-uboot-bundle.py" "$BUNDLE_DIR"

    tar -C "$BUNDLE_DIR" -czf "$OUT_DIR/uboot-linux-bundle.tar.gz" Image.gz initramfs.gz linux.dtb cmdline.txt
    echo "[images] Created $OUT_DIR/uboot-linux-bundle.tar.gz"

    # 3. Build Android v0 native Linux boot images:
    #    - boot-linux-native.img     (Dual Boot: root=PARTLABEL=linux)
    #    - boot-linux-singleboot.img (Single Boot: root=PARTLABEL=userdata)
    python3 - "$BUNDLE_DIR" "$OUT_DIR/boot-linux-native.img" "$OUT_DIR/boot-linux-singleboot.img" <<'PY'
import hashlib, pathlib, struct, sys

bundle = pathlib.Path(sys.argv[1])
dual_out = pathlib.Path(sys.argv[2])
single_out = pathlib.Path(sys.argv[3])

kernel = (bundle / "Image.gz").read_bytes() + (bundle / "linux.dtb").read_bytes()
ramdisk = (bundle / "initramfs.gz").read_bytes()
dual_cmdline = (bundle / "cmdline.txt").read_text().strip()
if "root=PARTLABEL=linux" in dual_cmdline:
    single_cmdline = dual_cmdline.replace("root=PARTLABEL=linux", "root=PARTLABEL=userdata", 1)
else:
    single_cmdline = f"root=PARTLABEL=userdata {dual_cmdline}"

def build_v0_boot(out_path: pathlib.Path, cmdline_str: str) -> None:
    cmdline = cmdline_str.encode("ascii")
    page = 4096
    base = 0x00000000
    kernel_addr = base + 0x00008000
    ramdisk_addr = base + 0x01000000
    second_addr = base + 0x00F00000
    tags_addr = base + 0x01E00000

    if len(cmdline) > 512 + 1024 - 1:
        raise ValueError("cmdline exceeds Android boot v0 limit")
    cmd_main = cmdline[:512].ljust(512, b"\x00")
    cmd_extra = cmdline[512:].ljust(1024, b"\x00")

    h = hashlib.sha1()
    for blob in (kernel, ramdisk):
        h.update(blob)
        h.update(struct.pack("<I", len(blob)))
    h.update(struct.pack("<I", 0))  # second_size
    boot_id = h.digest().ljust(32, b"\x00")

    header = struct.pack(
        "<8s10I16s512s32s1024s",
        b"ANDROID!",
        len(kernel), kernel_addr,
        len(ramdisk), ramdisk_addr,
        0, second_addr,
        tags_addr, page,
        0,  # header_version = 0
        0,  # os_version
        b"",  # name
        cmd_main,
        boot_id,
        cmd_extra,
    )
    header = header.ljust(page, b"\x00")

    def pad(data: bytes) -> bytes:
        rem = len(data) % page
        return data if rem == 0 else data + b"\x00" * (page - rem)

    out_path.write_bytes(header + pad(kernel) + pad(ramdisk))
    print(f"[images] Created {out_path} ({out_path.stat().st_size / 1048576:.2f} MiB)")

build_v0_boot(dual_out, dual_cmdline)
build_v0_boot(single_out, single_cmdline)
PY
    BUILT_FILES+=(uboot-linux-bundle.tar.gz boot-linux-native.img boot-linux-singleboot.img)
fi

# 4. Build Root ext4 image (4096-byte block size, label SHENGROOT) & convert to Android sparse image
USED_MIB="$(du -sm "$ROOTFS_DIR" | awk '{print $1}')"
TOTAL_MIB=$(( ((USED_MIB + HEADROOM_MIB + 63) / 64) * 64 ))
ROOT_RAW="$OUT_DIR/root-debian-${VARIANT}.ext4.img"

echo "[images] Packing rootfs (${USED_MIB} MiB used -> ${TOTAL_MIB} MiB ext4 image)..."
rm -f "$ROOT_RAW"
truncate -s "${TOTAL_MIB}M" "$ROOT_RAW"
mke2fs -t ext4 -b 4096 -L SHENGROOT -d "$ROOTFS_DIR" -F "$ROOT_RAW"

echo "[images] Converting rootfs to Android sparse image (${ROOT_SPARSE_NAME})..."
img2simg -s "$ROOT_RAW" "$OUT_DIR/$ROOT_SPARSE_NAME"
rm -f "$ROOT_RAW"
BUILT_FILES=("$ROOT_SPARSE_NAME" "${BUILT_FILES[@]}")

# 5. Generate SHA256SUMS
(
    cd "$OUT_DIR"
    sha256sum "${BUILT_FILES[@]}" > SHA256SUMS
)

echo "[images] Release artifacts ready in $OUT_DIR:"
cat "$OUT_DIR/SHA256SUMS"
