#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Validate a U-Boot Linux bundle directory against zkec/uboot-sheng constraints."""
import argparse
import gzip
import io
import pathlib
import re
import struct
import sys

MAX_KERNEL = 0x6000000
MAX_FIT_PAYLOAD = 0x2000000  # 32 MiB FIT staging limit in uboot-sheng


def align(value: int, size: int) -> int:
    return (value + size - 1) // size * size


def require(cond: bool, msg: str) -> None:
    if not cond:
        raise ValueError(msg)


def check_kernel(path: pathlib.Path) -> tuple[bytes, str]:
    data = path.read_bytes()
    require(data.startswith(b"\x1f\x8b"), "Image.gz must be gzip-compressed")
    with gzip.GzipFile(fileobj=io.BytesIO(data)) as gz:
        raw = gz.read(MAX_KERNEL + 1)
    require(64 <= len(raw) <= MAX_KERNEL, "Uncompressed kernel size out of range")
    require(raw[56:60] == b"ARM\x64", "Kernel does not have ARM64 Image magic")
    m = re.search(rb"Linux version ([^\s\0]+)", raw)
    require(m is not None, "Kernel missing 'Linux version ' banner")
    return data, m.group(1).decode(errors="replace")


def check_initramfs(path: pathlib.Path) -> bytes:
    data = path.read_bytes()
    require(data.startswith(b"\x1f\x8b"), "initramfs.gz must be gzip-compressed")
    with gzip.GzipFile(fileobj=io.BytesIO(data)) as gz:
        raw = gz.read(0x8000000 + 1)
    require(len(raw) <= 0x8000000, "Uncompressed initramfs exceeds limit")

    pos = 0
    names = set()
    found_trailer = False
    while pos + 110 <= len(raw):
        require(raw[pos : pos + 6] == b"070701", "initramfs must be newc (070701) cpio format")
        fields = [int(raw[pos + 6 + i * 8 : pos + 14 + i * 8], 16) for i in range(13)]
        namesize = fields[11]
        filesize = fields[6]
        require(1 <= namesize <= 4096 and pos + 110 + namesize <= len(raw), "Invalid cpio name length")
        name_bytes = raw[pos + 110 : pos + 110 + namesize]
        require(name_bytes.endswith(b"\0"), "Unterminated cpio filename")
        name = name_bytes[:-1].decode().removeprefix("./")
        pos = align(pos + 110 + namesize, 4)
        require(pos + filesize <= len(raw), "Truncated cpio entry")
        pos = align(pos + filesize, 4)
        names.add(name)
        if name == "TRAILER!!!":
            found_trailer = True
            break

    require(found_trailer, "initramfs missing cpio TRAILER!!!")
    require("init" in names, "initramfs missing /init entrypoint")
    return data


def check_dtb(path: pathlib.Path) -> bytes:
    data = path.read_bytes()
    require(40 <= len(data) <= 0x200000, "DTB size out of range")
    magic, totalsize = struct.unpack_from(">II", data, 0)
    require(magic == 0xD00DFEED and 40 <= totalsize <= len(data), "Invalid FDT magic or totalsize")
    require(b"xiaomi,sheng\0" in data, "DTB does not contain compatible 'xiaomi,sheng'")
    return data


def check_cmdline(path: pathlib.Path) -> str:
    text = path.read_text().strip()
    require(bool(text), "cmdline.txt must not be empty")
    require("root=" in text, "cmdline.txt must specify root=")
    return text


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle_dir", type=pathlib.Path, help="Directory with Image.gz, initramfs.gz, linux.dtb, cmdline.txt")
    args = parser.parse_args()

    d = args.bundle_dir
    kernel_gz, release = check_kernel(d / "Image.gz")
    initrd_gz = check_initramfs(d / "initramfs.gz")
    dtb = check_dtb(d / "linux.dtb")
    cmdline = check_cmdline(d / "cmdline.txt")

    combined = len(kernel_gz) + len(initrd_gz)
    # Leave headroom for FIT metadata overhead (~64 KiB)
    require(
        combined + 65536 <= MAX_FIT_PAYLOAD,
        f"Image.gz ({len(kernel_gz)} B) + initramfs.gz ({len(initrd_gz)} B) exceeds uboot-sheng 32 MiB FIT limit",
    )

    print(
        f"[uboot-check] OK: kernel={release}, "
        f"Image.gz={len(kernel_gz)/1048576:.2f} MiB, "
        f"initramfs.gz={len(initrd_gz)/1048576:.2f} MiB, "
        f"linux.dtb={len(dtb)/1024:.1f} KiB, "
        f"FIT payload={combined/1048576:.2f}/32.00 MiB"
    )
    print(f"[uboot-check] cmdline: {cmdline}")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
