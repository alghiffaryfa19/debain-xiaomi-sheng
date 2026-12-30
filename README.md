# Debian 14 (Forky) for Xiaomi Pad 6S Pro (`sheng`)

Mainline Linux with **Debian 14 (Forky)** and your choice of **GNOME Shell Mobile 51** or **Denial DE** (plus optional **Droidloom** Android runtime & **LiteGapps**) on the **Xiaomi Pad 6S Pro 12.4** (`xiaomi,sheng`, Qualcomm Snapdragon 8 Gen 2 / SM8550), featuring **U-Boot Dual Boot** alongside Android.

## Key Features

- **Desktop Environments (`--de`)**:
  - **`gnome-mobile` (default)**: Debian 14 (`forky`) `arm64` + **GNOME Shell Mobile 51** (`World/MobileShell`, Wayland, 3048×2032 @ 120 Hz, 200% scale, `Force Phone Mode` & `Move Workspace To Front` extensions enabled by default, GDM3 auto-login).
  - **`denial`**: Debian 14 (`forky`) `arm64` + [**Denial DE**](https://github.com/denialwm/denial) installed from the official signed Denial APT repository (`denial` + `denial-flutter-engine`, Wayland, GDM3 auto-login into the `denial` session), bundled with native [**denial-apps**](https://github.com/denialwm/denial-apps) (Calculator, Clock, Files, and Gallery).
- **Optional Android Apps (`--enable-droidloom`)**: Optionally bake [**Droidloom**](https://github.com/denialwm/droidloom) (`droidloom-base`, `droidloom-image`, `droidloom-runtime` with Debian `unshare --forward-signals` wrapper) and **LiteGapps** (`--enable-droidloom-gapps`) directly into the rootfs.
- **Prebuilt Kernel & Device Packages**: Automatically pulled from [`alghiffaryfa19/sheng-debian-packages`](https://github.com/alghiffaryfa19/sheng-debian-packages) (`debian-14-deb` release), including the mainline SM8550 kernel (`linux-image-sm8550`), firmware, ALSA UCM2 audio, Qualcomm Iris VA-API, patched `libcamera` + PipeWire plugin, sensors, FPC1553 fingerprint support, official keyboard helpers, MiPPS fast charging, and bypass charging.
- **U-Boot Dual Boot with Android**: Powered by [`zkec/uboot-sheng`](https://github.com/zkec/uboot-sheng). Boot Android or Debian from an on-screen boot menu using **Volume Up/Down** and **Power**, without manually switching A/B slots from a PC.
- **Prebuilt Release Variants**: GitHub Actions builds a shared **CLI** base first and extends it in parallel into 7 ready-to-download variants on GitHub Releases (automatically split into `.part00`/`.part01` chunks if > 1.9 GiB):
  - `root-debian-cli` — Minimal CLI (no desktop environment)
  - `root-debian-gnome-mobile` — GNOME Shell Mobile 51
  - `root-debian-gnome-mobile-droidloom` — GNOME Shell Mobile 51 + Droidloom
  - `root-debian-gnome-mobile-droidloom-gapps` — GNOME Shell Mobile 51 + Droidloom + LiteGapps
  - `root-debian-denial` — Denial DE
  - `root-debian-denial-droidloom` — Denial DE + Droidloom
  - `root-debian-denial-droidloom-gapps` — Denial DE + Droidloom + LiteGapps
- **Shared Boot Outputs**:
  - `uboot-linux-bundle.tar.gz` — Pre-validated `Image.gz`, `initramfs.gz`, `linux.dtb`, and `cmdline.txt` ready for `zkec/uboot-sheng` Dual Boot
  - `boot-linux-native.img` — Standard Android v0 native Linux boot image (`root=PARTLABEL=linux`) for quick `fastboot boot` testing
  - `boot-linux-singleboot.img` — Standard Android v0 native Linux boot image (`root=PARTLABEL=userdata`) for Single Boot installation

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
