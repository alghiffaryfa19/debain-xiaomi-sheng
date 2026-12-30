#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build local desktop configuration .deb packages into build/debs/.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DEBS_OUT="${DEBS_OUT:-$ROOT/build/debs}"
WORK="$ROOT/build/pkg-work"

ENV_SHENG_DE="${SHENG_DE:-}"
source "$ROOT/config/defaults.env"
[[ -n "$ENV_SHENG_DE" ]] && SHENG_DE="$ENV_SHENG_DE"
SHENG_DE="${SHENG_DE:-gnome-mobile}"

mkdir -p "$DEBS_OUT" "$WORK"

if [[ "$SHENG_DE" != "gnome-mobile" ]]; then
    rm -f "$DEBS_OUT"/sheng-gnome-mobile_*.deb
    echo "[debs] Skipping sheng-gnome-mobile (SHENG_DE=$SHENG_DE)."
    exit 0
fi

echo "[debs] Building sheng-gnome-mobile..."
STAGE="$WORK/sheng-gnome-mobile"
rm -rf "$STAGE"
mkdir -p "$STAGE/DEBIAN"
cp -a "$ROOT/packages/sheng-gnome-mobile/." "$STAGE/"
chmod 0755 "$STAGE" "$STAGE/DEBIAN"
find "$STAGE" -type d -exec chmod 0755 {} +
find "$STAGE" -type f -exec chmod 0644 {} +

cat > "$STAGE/DEBIAN/control" <<'EOF'
Package: sheng-gnome-mobile
Version: 1.0.0-1
Architecture: all
Maintainer: debian-xiaomi-sheng <builder@localhost>
Section: x11
Priority: optional
Depends: gnome-shell, gdm3, mutter, gnome-settings-daemon
Description: GNOME Shell Mobile display and desktop defaults for Xiaomi Pad 6S Pro (sheng)
 Configures 3048x2032 @ 120 Hz at 200% scale, enables the Force Phone Mode
 and Move Workspace To Front extensions, Wayland defaults, and native KMS startup ordering.
EOF
chmod 0644 "$STAGE/DEBIAN/control"

dpkg-deb --root-owner-group --build "$STAGE" "$DEBS_OUT/sheng-gnome-mobile_1.0.0-1_all.deb"
echo "[debs] Built $DEBS_OUT/sheng-gnome-mobile_1.0.0-1_all.deb"
