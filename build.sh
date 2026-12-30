#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Master build entrypoint for Debian 14 (Forky) on Xiaomi Pad 6S Pro (sheng).
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

usage() {
    cat <<'EOF'
Usage: ./build.sh <command> [options]

Commands:
  fetch       Download device-specific packages & kernel from sheng-debian-packages
              (and GNOME Shell Mobile 51 .debs when --de gnome-mobile) into build/debs/
  debs        Build local desktop configuration .deb packages into build/debs/
  denial-apps Build native Denial apps (Calculator, Clock, Files, Gallery) .deb package
  droidloom   Build Droidloom Android runtime .deb packages (--no-gapps by default)
  rootfs      Bootstrap base CLI rootfs (and optionally install DE + Droidloom)
  extend      Extend a prebuilt CLI rootfs tarball (--base-tar) with DE and/or Droidloom
  images      Build root-debian-<variant>.sparse.img (+ boot images for CLI/full builds) in out/
  all         Run fetch -> debs -> rootfs -> images
  check       Run bash/python syntax and JSON configuration checks
  clean       Remove build/ and out/ directories

Options:
  --de <cli|gnome-mobile|denial>        Target variant (default: gnome-mobile)
  --base-tar <path>                     Base CLI rootfs .tar.zst for `extend`
  --save-base-tar <path>                Save base CLI rootfs tarball during `rootfs`
  --rootfs-only                         Only pack sparse rootfs image in `images` (skip boot images)
  --user <username>                     Override SHENG_USER (default: sheng)
  --password <pass>                     Override SHENG_PASSWORD (default: sheng)
  --password-hash <hash>                Override SHENG_PASSWORD_HASH (takes precedence over --password)
  --hostname <name>                     Override SHENG_HOSTNAME (default: xiaomi-sheng)
  --locale <locale>                     Override SHENG_LOCALE (default: en_US.UTF-8)
  --timezone <tz>                       Override SHENG_TIMEZONE (default: UTC)
  --autologin <true|false>              Override SHENG_AUTOLOGIN (default: true)
  --packages-tag <tag>                  Override SHENG_PACKAGES_TAG (default: debian-14-deb)
  --enable-droidloom <true|false>       Include Droidloom Android runtime in rootfs (default: false)
  --enable-droidloom-gapps <true|false> Inject LiteGapps when Droidloom is enabled (default: true)
EOF
}

CMD="${1:-help}"
shift || true

while [[ $# -gt 0 ]]; do
    case "$1" in
        --de)                     export SHENG_DE="$2"; shift 2 ;;
        --base-tar)               export SHENG_BASE_TAR="$2"; shift 2 ;;
        --save-base-tar)          export SHENG_SAVE_BASE_TAR="$2"; shift 2 ;;
        --rootfs-only)            export SHENG_IMAGES_ROOTFS_ONLY="true"; shift ;;
        --user)                   export SHENG_USER="$2"; shift 2 ;;
        --password)               export SHENG_PASSWORD="$2"; shift 2 ;;
        --password-hash)          export SHENG_PASSWORD_HASH="$2"; shift 2 ;;
        --hostname)               export SHENG_HOSTNAME="$2"; shift 2 ;;
        --locale)                 export SHENG_LOCALE="$2"; shift 2 ;;
        --timezone)               export SHENG_TIMEZONE="$2"; shift 2 ;;
        --autologin)              export SHENG_AUTOLOGIN="$2"; shift 2 ;;
        --packages-tag)           export SHENG_PACKAGES_TAG="$2"; shift 2 ;;
        --enable-droidloom)       export SHENG_ENABLE_DROIDLOOM="$2"; shift 2 ;;
        --enable-droidloom-gapps) export SHENG_ENABLE_DROIDLOOM_GAPPS="$2"; shift 2 ;;
        -h|--help)                usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
    esac
done

case "${SHENG_DE:-gnome-mobile}" in
    cli|gnome-mobile|denial) ;;
    *) echo "ERROR: Invalid --de '${SHENG_DE}' (expected: cli|gnome-mobile|denial)" >&2; exit 1 ;;
esac

run_check() {
    echo "[check] 1. Checking bash script syntax..."
    for sh in "$ROOT/build.sh" "$ROOT"/tools/*.sh "$ROOT"/rootfs/hooks/*.sh; do
        bash -n "$sh"
    done

    echo "[check] 2. Checking Python script syntax..."
    python3 -m py_compile "$ROOT"/tools/*.py

    echo "[check] 3. Validating JSON configuration files..."
    for jf in "$ROOT"/config/*.json \
              "$ROOT"/packages/sheng-gnome-mobile/usr/share/gnome-shell/extensions/*/metadata.json; do
        python3 -c "import json, sys; json.load(open(sys.argv[1]))" "$jf"
    done

    echo "[check] All checks passed!"
}

case "$CMD" in
    fetch)     python3 "$ROOT/tools/fetch-debs.py" ;;
    debs)        "$ROOT/tools/build-local-debs.sh" ;;
    denial-apps) "$ROOT/tools/build-denial-apps-deb.sh" ;;
    droidloom)   "$ROOT/tools/build-droidloom-debs.sh" --no-gapps ;;
    rootfs)    "$ROOT/tools/build-rootfs.sh" ;;
    extend)    "$ROOT/tools/extend-rootfs.sh" ;;
    images)    "$ROOT/tools/build-images.sh" ;;
    all)
        python3 "$ROOT/tools/fetch-debs.py"
        "$ROOT/tools/build-local-debs.sh"
        if [[ "$(id -u)" -eq 0 ]]; then
            "$ROOT/tools/build-rootfs.sh"
        else
            sudo -E "$ROOT/tools/build-rootfs.sh"
        fi
        "$ROOT/tools/build-images.sh"
        ;;
    check)  run_check ;;
    clean)  rm -rf "$ROOT/build" "$ROOT/out" ;;
    help|-h|--help) usage ;;
    *) echo "Unknown command: $CMD" >&2; usage; exit 1 ;;
esac
