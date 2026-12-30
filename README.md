# Debian 14 (Forky) + GNOME Shell Mobile for Xiaomi Pad 6S Pro (`sheng`)

Mainline Linux with **Debian 14 (Forky)** and **GNOME Shell Mobile 51** on the **Xiaomi Pad 6S Pro 12.4** (`xiaomi,sheng`, Qualcomm Snapdragon 8 Gen 2 / SM8550), featuring **U-Boot Dual Boot** alongside Android.

## Key Features

- **Distro & Desktop**: Debian 14 (`forky`) `arm64` + **GNOME Shell Mobile 51** (`World/MobileShell`, Wayland, 3048×2032 @ 120 Hz, 200% scale, `Force Phone Mode` quick toggle, GDM3 auto-login enabled by default).
- **Prebuilt Kernel & Device Packages**: Automatically pulled from [`alghiffaryfa19/sheng-debian-packages`](https://github.com/alghiffaryfa19/sheng-debian-packages) (`debian-14-deb` release), including the mainline SM8550 kernel (`linux-image-sm8550`), firmware, ALSA UCM2 audio, Qualcomm Iris VA-API, patched `libcamera` + PipeWire plugin, sensors, FPC1553 fingerprint support, official keyboard helpers, MiPPS fast charging, and bypass charging.
- **U-Boot Dual Boot with Android**: Powered by [`zkec/uboot-sheng`](https://github.com/zkec/uboot-sheng). Boot Android or Debian from an on-screen boot menu using **Volume Up/Down** and **Power**, without manually switching A/B slots from a PC.
- **Ready-to-Use Build Outputs**: Every build produces:
  - `root-debian-gnome-mobile.sparse.img` — Android sparse ext4 rootfs image (`PARTLABEL=linux`, auto-expands on first boot via `x-systemd.growfs`)
  - `uboot-linux-bundle.tar.gz` — Pre-validated `Image.gz`, `initramfs.gz`, `linux.dtb`, and `cmdline.txt` ready for `zkec/uboot-sheng`
  - `boot-linux-native.img` — Standard Android v0 native Linux boot image for quick `fastboot boot` testing

## Hardware Support

| Category | Feature | Status | Notes |
|---|---|---|---|
| Display | 12.4" 3K Panel | Working | 3048×2032 @ 120 Hz default, 200% scale |
| Graphics | Adreno 740 GPU | Working | Vulkan (Turnip) & OpenGL (Freedreno) |
| Video | Hardware Codecs | Working | Qualcomm Iris VA-API (`libva-v4l2-iris`) |
| Input | Touchscreen | Working | Novatek THP (`xiaomi-sheng-thp`) |
| Input | Official Keyboard & Touchpad | Working | `sheng-devauth`, backlight sync, fold-angle helper |
| Input | Stylus | Working | Works at 120 Hz (not supported at 144 Hz) |
| Security | Fingerprint Reader | Working | Side FPC1553 via QTEE (`xiaomi-sheng-fingerprint` + `fprintd`) |
| Multimedia | Audio | Working | Speakers, microphone, headset, volume buttons (`alsa-xiaomi-sheng`) |
| Multimedia | Cameras | Working | Front/rear cameras (`libcamera` 0.8 + PipeWire + `sheng-camera`) |
| Connectivity | Wi-Fi & Bluetooth | Working | WCN7850 (`ath12k` / `hci_qca`) with factory MACs from `/mnt/persist` |
| Connectivity | USB-C OTG & DisplayPort | Working | USB host/device role switching & HDMI/DP video/audio output |
| Power | Battery & Fast Charging | Working | Xiaomi MiPPS auth, bypass charging, offline charger mode |
| Sensors | Accelerometer, Gyro, ALS, Hall | Working | Auto-rotation & flip-cover detection (`sheng-sensors` + `iio-sensor-proxy`) |

## Guides

1. **[Installation Guide (`docs/INSTALL.md`)](docs/INSTALL.md)** — Full step-by-step instructions for partitioning, flashing Debian 14, building and installing the U-Boot dual-boot menu, post-install setup, and recovery.
2. **[Build Guide (`docs/BUILD.md`)](docs/BUILD.md)** — Build images on GitHub Actions (`ubuntu-24.04-arm`, recommended) or locally on Linux.

## Credits & License

Integration and build scripts in this repository are licensed under [MIT](LICENSE). See [NOTICE](NOTICE) for full attributions to **alghiffaryfa19**, **mumuxiao722**, **ianchb**, **zkec/uboot-sheng**, and **World/MobileShell**.
