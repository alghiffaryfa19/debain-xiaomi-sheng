#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Hook 10: Provision user, password, hostname, locale, timezone, and GDM3 autologin.
set -euo pipefail

ROOTFS="${1:?Usage: 10-user-setup.sh <rootfs-dir>}"

SHENG_USER="${SHENG_USER:-sheng}"
SHENG_PASSWORD="${SHENG_PASSWORD:-sheng}"
SHENG_PASSWORD_HASH="${SHENG_PASSWORD_HASH:-}"
SHENG_HOSTNAME="${SHENG_HOSTNAME:-xiaomi-sheng}"
SHENG_LOCALE="${SHENG_LOCALE:-en_US.UTF-8}"
SHENG_TIMEZONE="${SHENG_TIMEZONE:-UTC}"
SHENG_AUTOLOGIN="${SHENG_AUTOLOGIN:-true}"
SHENG_SSH_AUTHORIZED_KEYS="${SHENG_SSH_AUTHORIZED_KEYS:-}"

if [[ ! "$SHENG_USER" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
    echo "ERROR: Invalid username '$SHENG_USER'." >&2
    exit 1
fi

if [[ -z "$SHENG_PASSWORD_HASH" && -z "$SHENG_PASSWORD" ]]; then
    echo "ERROR: Either SHENG_PASSWORD_HASH or SHENG_PASSWORD must be provided for user '$SHENG_USER'." >&2
    exit 1
fi

# Hostname & /etc/hosts
echo "$SHENG_HOSTNAME" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<EOF
127.0.0.1   localhost
127.0.1.1   $SHENG_HOSTNAME
::1         localhost ip6-localhost ip6-loopback
ff02::1     ip6-allnodes
ff02::2     ip6-allrouters
EOF

# Locale & Timezone
sed -i "s/^# *\($SHENG_LOCALE\)/\1/" "$ROOTFS/etc/locale.gen" 2>/dev/null || true
if ! grep -q "^$SHENG_LOCALE" "$ROOTFS/etc/locale.gen" 2>/dev/null; then
    echo "$SHENG_LOCALE UTF-8" >> "$ROOTFS/etc/locale.gen"
fi
echo "LANG=$SHENG_LOCALE" > "$ROOTFS/etc/default/locale"
ln -sf "/usr/share/zoneinfo/$SHENG_TIMEZONE" "$ROOTFS/etc/localtime"
echo "$SHENG_TIMEZONE" > "$ROOTFS/etc/timezone"

# Create user and set groups inside chroot
chroot "$ROOTFS" /bin/bash -e <<CHROOT_EOF
locale-gen >/dev/null 2>&1 || true

for grp in sudo video render audio input plugdev netdev bluetooth; do
    getent group "\$grp" >/dev/null || groupadd -r "\$grp"
done

if ! id -u "$SHENG_USER" >/dev/null 2>&1; then
    useradd -m -s /bin/bash -G sudo,video,render,audio,input,plugdev,netdev,bluetooth -c "Xiaomi Pad 6S Pro User" "$SHENG_USER"
else
    usermod -aG sudo,video,render,audio,input,plugdev,netdev,bluetooth "$SHENG_USER"
fi

# Lock root password
passwd -l root >/dev/null 2>&1 || true
CHROOT_EOF

if [[ -n "$SHENG_PASSWORD_HASH" ]]; then
    chroot "$ROOTFS" usermod -p "$SHENG_PASSWORD_HASH" "$SHENG_USER"
else
    printf '%s:%s\n' "$SHENG_USER" "$SHENG_PASSWORD" | chroot "$ROOTFS" chpasswd
fi

# Copy /etc/skel/.config defaults (GNOME monitors.xml 3048x2032@120Hz scale 2)
USER_HOME="$ROOTFS/home/$SHENG_USER"
mkdir -p "$USER_HOME/.config"
if [[ -d "$ROOTFS/etc/skel/.config" ]]; then
    cp -a "$ROOTFS/etc/skel/.config/." "$USER_HOME/.config/"
fi

# Optional SSH authorized_keys
if [[ -n "$SHENG_SSH_AUTHORIZED_KEYS" ]]; then
    mkdir -p "$USER_HOME/.ssh"
    printf '%s\n' "$SHENG_SSH_AUTHORIZED_KEYS" > "$USER_HOME/.ssh/authorized_keys"
    chmod 700 "$USER_HOME/.ssh"
    chmod 600 "$USER_HOME/.ssh/authorized_keys"
fi

chroot "$ROOTFS" chown -R "$SHENG_USER:$SHENG_USER" "/home/$SHENG_USER"

# GDM3 Auto-Login configuration (only for graphical DEs; skipped for CLI)
if [[ "${SHENG_DE:-gnome-mobile}" != "cli" ]]; then
    mkdir -p "$ROOTFS/etc/gdm3"
    if [[ "$SHENG_AUTOLOGIN" == "true" || "$SHENG_AUTOLOGIN" == "1" ]]; then
        cat > "$ROOTFS/etc/gdm3/daemon.conf" <<EOF
[daemon]
WaylandEnable=true
AutomaticLoginEnable=True
AutomaticLogin=$SHENG_USER
EOF
        echo "[10-user-setup] Configured GDM3 autologin for '$SHENG_USER'"
    else
        cat > "$ROOTFS/etc/gdm3/daemon.conf" <<EOF
[daemon]
WaylandEnable=true
AutomaticLoginEnable=False
EOF
        echo "[10-user-setup] GDM3 autologin disabled"
    fi
fi
