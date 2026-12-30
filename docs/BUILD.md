# Build Guide

Images are designed to be built natively on **GitHub Actions** (`ubuntu-24.04-arm`), so you do not need to cross-bootstrap an ARM64 Debian 14 rootfs on your local PC.

---

## 1. Build on GitHub Actions (Recommended)

1. Open the **Actions** tab in this repository and select **Build Debian 14 (Forky) Images for Xiaomi Pad 6S Pro**.
2. Click **Run workflow** and configure the inputs:
   - **`de`**: Desktop environment — `gnome-mobile` (default) or `denial`.
   - **`packages_tag`**: Release tag in [`alghiffaryfa19/sheng-debian-packages`](https://github.com/alghiffaryfa19/sheng-debian-packages) (default: `debian-14-deb`).
   - **`username`**: Default Linux username (default: `sheng`).
   - **`password`**: Default Linux password (default: `sheng`).
   - **`autologin`**: Enable GDM3 auto-login into the selected Wayland session (`true` by default).
   - **`enable_droidloom`**: Include the **Droidloom** Android runtime in the rootfs (`false` by default).
   - **`enable_droidloom_gapps`**: Inject **LiteGapps** (Android 17 / API 37) when Droidloom is enabled (`true` by default).
   - **`publish_release`**: Set to `true` to publish the built files to GitHub Releases.
3. *(Optional)* To keep your credentials private in CI, configure these repository secrets instead of typing them in workflow inputs:
   - `SHENG_USER`
   - `SHENG_PASSWORD` or `SHENG_PASSWORD_HASH` (generate with `openssl passwd -6`)
   - `SHENG_SSH_AUTHORIZED_KEYS`
4. When the workflow finishes, download the **`debian-forky-<de>-sheng`** artifact and decompress the rootfs image:
   ```bash
   zstd -d root-debian-<de>.sparse.img.zst
   sha256sum -c SHA256SUMS
   ```

You will have four output files:
- `root-debian-<de>.sparse.img` (`root-debian-gnome-mobile.sparse.img` or `root-debian-denial.sparse.img`) — Android sparse ext4 rootfs image for `fastboot flash linux` (Dual Boot) or `fastboot flash userdata` (Single Boot)
- `uboot-linux-bundle.tar.gz` — `Image.gz`, `initramfs.gz`, `linux.dtb`, and `cmdline.txt` for [`zkec/uboot-sheng`](https://github.com/zkec/uboot-sheng) Dual Boot
- `boot-linux-native.img` — Android v0 native Linux boot image (`root=PARTLABEL=linux`) for direct `fastboot boot` testing
- `boot-linux-singleboot.img` — Android v0 native Linux boot image (`root=PARTLABEL=userdata`) for Single Boot installation

> **Note on GNOME Shell Mobile `.deb` packages:** By default, `./build.sh fetch` downloads prebuilt Debian 14 (`forky`) `arm64` GNOME Shell Mobile 51 packages from `alghiffaryfa19/debian-xiaomi-piano` (`gnome-mobile-51` release). If you want to rebuild them in this repository, run the **Build GNOME Shell Mobile (.deb) for Debian 14 (Forky)** workflow and override `GNOME_MOBILE_RELEASE_URL` in `config/defaults.env`.

---

## 2. Local Build (Optional)

On an ARM64 Debian/Ubuntu host (or x86_64 with `qemu-user-static` + `binfmt-support`):

### Install Host Dependencies

```bash
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  android-sdk-libsparse-utils ca-certificates cpio curl \
  debootstrap dpkg-dev e2fsprogs gzip mmdebstrap python3 \
  tar xz-utils zstd
```

### Run Full Build

```bash
# GNOME Shell Mobile (default)
./build.sh all --de gnome-mobile --user sheng --password sheng

# Denial DE + Droidloom + LiteGapps
./build.sh all --de denial --enable-droidloom true --enable-droidloom-gapps true --user sheng --password sheng
```

### Run Individual Stages

```bash
./build.sh check      # Validate bash/python syntax and JSON configs
./build.sh fetch      # Download sheng-debian-packages (debian-14-deb) & DE .debs
./build.sh debs       # Build local desktop configuration .deb
./build.sh droidloom  # (Optional) Pre-build Droidloom .debs without GApps
sudo -E ./build.sh rootfs
./build.sh images     # Outputs in out/
```
