#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Fetch Xiaomi Pad 6S Pro (sheng) device/kernel .debs and GNOME Shell Mobile 51 .debs."""
import argparse
import json
import os
import pathlib
import sys
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent

# Exclude development headers / debug / optional Qt viewer packages by default
# to keep the rootfs lean while installing all runtime hardware packages and kernel.
DEFAULT_EXCLUDE_PREFIXES = (
    "libcamera-dev_",
    "libssc-dev_",
    "python3-libcamera_",
    "qcam_",
)

GNOME_MOBILE_DEBS = (
    "gsd-mobile.deb",
    "mutter-mobile.deb",
    "gnome-shell-mobile.deb",
)


def load_defaults_env() -> dict[str, str]:
    env: dict[str, str] = {}
    defaults_path = ROOT / "config" / "defaults.env"
    if not defaults_path.is_file():
        return env
    for raw_line in defaults_path.read_text().splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        v = v.strip()
        if (v.startswith('"') and v.endswith('"')) or (v.startswith("'") and v.endswith("'")):
            v = v[1:-1]
        env[k.strip()] = v
    return env


def github_headers() -> dict[str, str]:
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "debian-xiaomi-sheng-builder",
    }
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return headers


def download_file(url: str, dest: pathlib.Path) -> None:
    req = urllib.request.Request(url, headers={"User-Agent": "debian-xiaomi-sheng-builder"})
    tmp = dest.with_suffix(dest.suffix + ".tmp")
    with urllib.request.urlopen(req, timeout=120) as resp, tmp.open("wb") as out:
        while True:
            chunk = resp.read(1024 * 256)
            if not chunk:
                break
            out.write(chunk)
    tmp.replace(dest)


def fetch_sheng_packages(repo: str, tag: str, out_dir: pathlib.Path, include_dev: bool) -> list[str]:
    api_url = f"https://api.github.com/repos/{repo}/releases/tags/{tag}"
    print(f"[fetch] Querying GitHub release {repo}@{tag}...")
    req = urllib.request.Request(api_url, headers=github_headers())
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            release = json.loads(resp.read().decode())
    except urllib.error.HTTPError as exc:
        raise RuntimeError(f"Failed to query {api_url}: HTTP {exc.code} {exc.reason}") from exc

    assets = release.get("assets", [])
    if not assets:
        raise RuntimeError(f"No release assets found in {repo}@{tag}")

    downloaded: list[str] = []
    has_kernel_image = False

    for asset in assets:
        name = asset.get("name", "")
        url = asset.get("browser_download_url", "")
        if not name.endswith(".deb") or not url:
            continue
        if not include_dev and name.startswith(DEFAULT_EXCLUDE_PREFIXES):
            print(f"  [skip] {name}")
            continue
        if name.startswith("linux-image-sm8550_"):
            has_kernel_image = True

        dest = out_dir / name
        expected_size = asset.get("size")
        if dest.is_file() and expected_size is not None and dest.stat().st_size == expected_size:
            print(f"  [cached] {name}")
        else:
            print(f"  [download] {name}")
            download_file(url, dest)
        downloaded.append(name)

    if not has_kernel_image:
        raise RuntimeError(
            f"No linux-image-sm8550_*.deb found in {repo}@{tag}! "
            f"Ensure the 'Build Debian Kernel' workflow in https://github.com/{repo} "
            f"has completed and published the kernel .deb to tag '{tag}'."
        )

    return downloaded


def fetch_sheng_gnome_fix(out_dir: pathlib.Path) -> str:
    api_url = "https://api.github.com/repos/mumuxiao722/sheng-gnome-fix/releases/latest"
    print("[fetch] Querying latest release of mumuxiao722/sheng-gnome-fix...")
    req = urllib.request.Request(api_url, headers=github_headers())
    with urllib.request.urlopen(req, timeout=60) as resp:
        release = json.loads(resp.read().decode())
    for asset in release.get("assets", []):
        name = asset.get("name", "")
        url = asset.get("browser_download_url", "")
        if name.startswith("sheng-gnome-fix_") and name.endswith(".deb") and url:
            dest = out_dir / name
            expected_size = asset.get("size")
            if dest.is_file() and expected_size is not None and dest.stat().st_size == expected_size:
                print(f"  [cached] {name}")
            else:
                print(f"  [download] {name}")
                download_file(url, dest)
            return name
    raise RuntimeError("No sheng-gnome-fix_*.deb asset found in mumuxiao722/sheng-gnome-fix latest release")


def fetch_gnome_mobile(base_url: str, out_dir: pathlib.Path) -> list[str]:
    base_url = base_url.rstrip("/")
    print(f"[fetch] Fetching GNOME Shell Mobile 51 packages from {base_url}...")
    downloaded: list[str] = []
    for name in GNOME_MOBILE_DEBS:
        dest = out_dir / name
        if dest.is_file() and dest.stat().st_size > 0:
            print(f"  [cached] {name}")
        else:
            print(f"  [download] {name}")
            download_file(f"{base_url}/{name}", dest)
        downloaded.append(name)
    downloaded.append(fetch_sheng_gnome_fix(out_dir))
    return downloaded


def main() -> None:
    defaults = load_defaults_env()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--out",
        type=pathlib.Path,
        default=pathlib.Path(os.environ.get("DEBS_OUT", ROOT / "build" / "debs")),
        help="Destination directory for downloaded .deb packages",
    )
    parser.add_argument(
        "--packages-repo",
        default=os.environ.get("SHENG_PACKAGES_REPO", defaults.get("SHENG_PACKAGES_REPO", "alghiffaryfa19/sheng-debian-packages")),
    )
    parser.add_argument(
        "--packages-tag",
        default=os.environ.get("SHENG_PACKAGES_TAG", defaults.get("SHENG_PACKAGES_TAG", "debian-14-deb")),
    )
    parser.add_argument(
        "--gnome-mobile-url",
        default=os.environ.get(
            "GNOME_MOBILE_RELEASE_URL",
            defaults.get("GNOME_MOBILE_RELEASE_URL", "https://github.com/alghiffaryfa19/debian-xiaomi-piano/releases/download/gnome-mobile-51"),
        ),
    )
    parser.add_argument(
        "--de",
        default=os.environ.get("SHENG_DE", defaults.get("SHENG_DE", "gnome-mobile")),
        choices=["cli", "gnome-mobile", "denial"],
        help="Desktop environment to fetch packages for (default: gnome-mobile)",
    )
    parser.add_argument("--gnome-only", action="store_true", help="Only download GNOME Shell Mobile 51 .deb packages")
    parser.add_argument("--include-dev", action="store_true", help="Also download -dev and optional libcamera packages")
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    if args.gnome_only:
        gnome_debs = fetch_gnome_mobile(args.gnome_mobile_url, args.out)
        print(f"[fetch] Ready: {len(gnome_debs)} GNOME Shell Mobile packages in {args.out}")
        return

    sheng_debs = fetch_sheng_packages(args.packages_repo, args.packages_tag, args.out, args.include_dev)
    if args.de == "gnome-mobile":
        gnome_debs = fetch_gnome_mobile(args.gnome_mobile_url, args.out)
        print(f"[fetch] Ready: {len(sheng_debs)} sheng packages + {len(gnome_debs)} GNOME Shell Mobile packages in {args.out}")
    else:
        for name in GNOME_MOBILE_DEBS:
            stale = args.out / name
            if stale.exists():
                stale.unlink()
        print(f"[fetch] Ready: {len(sheng_debs)} sheng packages in {args.out} (DE={args.de})")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
