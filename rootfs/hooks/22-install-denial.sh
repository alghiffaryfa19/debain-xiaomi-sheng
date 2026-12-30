#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 22: Install Denial DE packages + official signed Denial APT repository when SHENG_DE=denial.
set -euo pipefail

ROOTFS="${1:?Usage: 22-install-denial.sh <rootfs-dir>}"
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"

SHENG_DE="${SHENG_DE:-gnome-mobile}"
SHENG_USER="${SHENG_USER:-sheng}"
SHENG_AUTOLOGIN="${SHENG_AUTOLOGIN:-true}"
DENIAL_APT_URI="${DENIAL_APT_URI:-https://packages.denialwm.org/apt}"
DENIAL_APT_SUITE="${DENIAL_APT_SUITE:-trixie}"
DENIAL_KEY_URL="${DENIAL_KEY_URL:-https://packages.denialwm.org/denial-repo-key.asc}"
DENIAL_KEY_FPR="${DENIAL_KEY_FPR:-AE4108FA5E91E26BE0EE331E0F5B3AD16E023091}"

if [[ "$SHENG_DE" != "denial" ]]; then
    echo "[22-install-denial] SHENG_DE=$SHENG_DE; skipping Denial DE."
    exit 0
fi

readarray -t DENIAL_PKGS < <(python3 - "$ROOT/config/debian-forky.json" <<'PY'
import json, sys
for pkg in json.load(open(sys.argv[1]))["denial_packages"]:
    print(pkg)
PY
)

echo "[22-install-denial] Configuring official signed Denial APT repository..."
KEY_TMP="$(mktemp)"
trap 'rm -f "$KEY_TMP"' EXIT

curl -fsSL "$DENIAL_KEY_URL" -o "$KEY_TMP"
ACTUAL_FPR="$(gpg --show-keys --with-colons "$KEY_TMP" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }')"
if [[ "$ACTUAL_FPR" != "$DENIAL_KEY_FPR" ]]; then
    echo "ERROR: Denial APT key fingerprint mismatch: expected $DENIAL_KEY_FPR, got ${ACTUAL_FPR:-<empty>}" >&2
    exit 1
fi

install -d -m 0755 "$ROOTFS/etc/apt/keyrings"
install -m 0644 "$KEY_TMP" "$ROOTFS/etc/apt/keyrings/denial.asc"

cat > "$ROOTFS/etc/apt/sources.list.d/denial.sources" <<EOF
Types: deb
URIs: ${DENIAL_APT_URI}
Suites: ${DENIAL_APT_SUITE}
Components: main
Architectures: arm64
Signed-By: /etc/apt/keyrings/denial.asc
EOF

echo "[22-install-denial] Installing Denial desktop dependencies, denial, and denial-flutter-engine..."
chroot "$ROOTFS" /bin/bash -e -s -- "${DENIAL_PKGS[@]}" <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive
for attempt in 1 2 3; do
    apt-get update && \
    apt-get install -y --no-install-recommends -o Acquire::Retries=5 "$@" denial && break
    if [ "$attempt" -eq 3 ]; then exit 1; fi
    echo "[22-install-denial] apt-get failed (attempt $attempt/3), retrying in 5s..." >&2
    sleep 5
done
CHROOT_EOF

# Install prebuilt denial-apps (Calculator, Clock, Files, Gallery) if staged
DENIAL_APPS_DIR="${DENIAL_APPS_DEB_DIR:-$ROOT/build/denial-apps-debs}"
shopt -s nullglob
DENIAL_APPS_DEBS=("$DENIAL_APPS_DIR"/denial-apps_*.deb)
shopt -u nullglob
if (( ${#DENIAL_APPS_DEBS[@]} > 0 )); then
    echo "[22-install-denial] Installing denial-apps (${#DENIAL_APPS_DEBS[@]} package)..."
    mkdir -p "$ROOTFS/tmp/denial-apps-debs"
    cp -f "${DENIAL_APPS_DEBS[@]}" "$ROOTFS/tmp/denial-apps-debs/"
    chroot "$ROOTFS" /bin/bash -e <<'CHROOT_EOF'
export DEBIAN_FRONTEND=noninteractive
apt-get install -y --no-install-recommends \
    -o Acquire::Retries=5 \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    -o Dpkg::Options::="--force-overwrite" \
    /tmp/denial-apps-debs/*.deb
rm -rf /tmp/denial-apps-debs
systemctl enable denial-clock-wake.service 2>/dev/null || true
systemctl --global enable denial-clockd.service 2>/dev/null || true
CHROOT_EOF
else
    echo "[22-install-denial] No prebuilt denial-apps_*.deb in $DENIAL_APPS_DIR; skipping native denial-apps."
fi

# Ensure gnome-terminal is visible in Denial's launcher (override OnlyShowIn=GNOME in /usr/local/share/applications
# so it survives future apt upgrades of gnome-terminal).
if [[ -f "$ROOTFS/usr/share/applications/org.gnome.Terminal.desktop" ]]; then
    install -d -m 0755 "$ROOTFS/usr/local/share/applications"
    sed '/^OnlyShowIn=/d' "$ROOTFS/usr/share/applications/org.gnome.Terminal.desktop" \
        > "$ROOTFS/usr/local/share/applications/org.gnome.Terminal.desktop"
    chmod 0644 "$ROOTFS/usr/local/share/applications/org.gnome.Terminal.desktop"
fi

# Ensure GDM3 waits briefly for the native Adreno/DPU KMS card before starting
install -d -m 0755 "$ROOTFS/usr/lib/systemd/system/gdm.service.d"
cp -f "$ROOT/packages/sheng-gnome-mobile/usr/lib/systemd/system/gdm.service.d/20-native-kms.conf" \
      "$ROOTFS/usr/lib/systemd/system/gdm.service.d/20-native-kms.conf"

# Configure GDM3 autologin
mkdir -p "$ROOTFS/etc/gdm3"
if [[ "$SHENG_AUTOLOGIN" == "true" || "$SHENG_AUTOLOGIN" == "1" ]]; then
    cat > "$ROOTFS/etc/gdm3/daemon.conf" <<EOF
[daemon]
WaylandEnable=true
AutomaticLoginEnable=True
AutomaticLogin=$SHENG_USER
EOF
else
    cat > "$ROOTFS/etc/gdm3/daemon.conf" <<EOF
[daemon]
WaylandEnable=true
AutomaticLoginEnable=False
EOF
fi

# Set Denial as the default GDM3 Wayland session for the provisioned user
install -d -m 0755 "$ROOTFS/var/lib/AccountsService/users"
cat > "$ROOTFS/var/lib/AccountsService/users/$SHENG_USER" <<EOF
[User]
Session=denial
SystemAccount=false
EOF
chmod 0644 "$ROOTFS/var/lib/AccountsService/users/$SHENG_USER"

echo "[22-install-denial] Denial DE installed and configured as default session for '$SHENG_USER'."
