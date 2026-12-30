#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Compress a sparse rootfs image with zstd and split into <= 1800 MiB chunks
# if the compressed file exceeds GitHub Releases' 2 GiB per-asset limit.
set -euo pipefail

IMG_PATH="${1:?Usage: pack-release-file.sh <path/to/image.sparse.img>}"
MAX_BYTES="${MAX_RELEASE_ASSET_BYTES:-1992294400}"  # 1900 MiB (safe margin under 2 GiB)
SPLIT_SIZE="${RELEASE_SPLIT_SIZE:-1800M}"

if [[ ! -f "$IMG_PATH" ]]; then
    echo "ERROR: File not found: $IMG_PATH" >&2
    exit 1
fi

ZST_PATH="${IMG_PATH}.zst"
echo "[pack] Compressing $(basename "$IMG_PATH") -> $(basename "$ZST_PATH")..."
zstd -T0 -12 --rm "$IMG_PATH" -o "$ZST_PATH"

SIZE_BYTES="$(stat -c%s "$ZST_PATH")"
SIZE_MIB=$(( SIZE_BYTES / 1048576 ))
echo "[pack] Compressed size: ${SIZE_MIB} MiB (${SIZE_BYTES} bytes)"

if (( SIZE_BYTES > MAX_BYTES )); then
    echo "[pack] Exceeds $(( MAX_BYTES / 1048576 )) MiB threshold; splitting into ${SPLIT_SIZE} chunks..."
    split -b "$SPLIT_SIZE" -d -a 2 "$ZST_PATH" "${ZST_PATH}.part"
    rm -f "$ZST_PATH"
    ls -lh "${ZST_PATH}.part"*
else
    ls -lh "$ZST_PATH"
fi
