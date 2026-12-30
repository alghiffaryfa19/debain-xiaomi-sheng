# Build Guide

Images are designed to be built natively on **GitHub Actions** (`ubuntu-24.04-arm`), so you do not need to cross-bootstrap an ARM64 Debian 14 rootfs on your local PC.

---

## 1. Build & Release on GitHub Actions (Recommended)

The main workflow (**Build & Release Debian 14 (Forky) Images for Xiaomi Pad 6S Pro (sheng)**) uses a 3-stage pipeline on `ubuntu-24.04-arm`:

1. **Stage 1 (`base-cli` + `droidloom-debs`)**:
   - Bootstraps Debian 14 (`forky`) `arm64` **CLI** once, installs all `sheng-debian-packages` + kernel, saves a reusable `base-cli-rootfs.tar.zst`, packs `root-debian-cli.sparse.img.zst`, and generates the shared boot files (`uboot-linux-bundle.tar.gz`, `boot-linux-native.img`, `boot-linux-singleboot.img`).
   - In parallel, builds `droidloom-base`, `droidloom-image`, and `droidloom-runtime` `.deb` packages once.
2. **Stage 2 (`variants`, 6 parallel jobs)**:
   - Extracts `base-cli-rootfs.tar.zst` and builds all 6 graphical variants in parallel:
     - `gnome-mobile`, `gnome-mobile-droidloom`, `gnome-mobile-droidloom-gapps`
     - `denial`, `denial-droidloom`, `denial-droidloom-gapps`
   - Compresses each sparse image with `zstd` and automatically splits any file larger than 1900 MiB into 1800 MiB `.part00`/`.part01` chunks to stay under GitHub Releases' 2 GiB asset limit.
3. **Stage 3 (`release`)**:
   - Collects all 7 rootfs variants + shared boot images, generates a unified `SHA256SUMS`, and publishes everything to **GitHub Releases** so users can download prebuilt images directly.

### Running the Workflow

1. Open the **Actions** tab → **Build & Release Debian 14 (Forky) Images for Xiaomi Pad 6S Pro (sheng)** → **Run workflow**:
   - **`packages_tag`**: Release tag in [`alghiffaryfa19/sheng-debian-packages`](https://github.com/alghiffaryfa19/sheng-debian-packages) (default: `debian-14-deb`).
   - **`release_tag`**: Optional custom GitHub Release tag (defaults to `build-<run_number>` or git tag `v*`).
   - **`username` / `password`**: Default Linux user credentials (default: `sheng` / `sheng`).
   - **`autologin`**: Enable GDM3 auto-login for graphical variants (`true` by default).
   - **`publish_release`**: Publish all variants to GitHub Releases (`true` by default).
2. *(Optional)* Configure repository secrets (`SHENG_USER`, `SHENG_PASSWORD` or `SHENG_PASSWORD_HASH`, `SHENG_SSH_AUTHORIZED_KEYS`) to keep credentials private.

> **Note on GNOME Shell Mobile `.deb` packages:** By default, `./build.sh fetch` downloads prebuilt Debian 14 (`forky`) `arm64` GNOME Shell Mobile 51 packages from `alghiffaryfa19/debian-xiaomi-piano` (`gnome-mobile-51` release). If you want to rebuild them in this repository, run the **Build GNOME Shell Mobile (.deb) for Debian 14 (Forky)** workflow and override `GNOME_MOBILE_RELEASE_URL` in `config/defaults.env`.

---

## 2. Local Build (Optional)

On an ARM64 Debian/Ubuntu host (or x86_64 with `qemu-user-static` + `binfmt-support`):

### Install Host Dependencies

```bash
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  android-sdk-libsparse-utils build-essential ca-certificates \
  cpio curl debootstrap dpkg-dev e2fsprogs gnupg gzip \
  mmdebstrap python3 tar xz-utils zstd
```

### Build Single Variant Directly

```bash
# Minimal CLI
./build.sh all --de cli --user sheng --password sheng

# GNOME Shell Mobile (default)
./build.sh all --de gnome-mobile --user sheng --password sheng

# Denial DE + Droidloom + LiteGapps
./build.sh all --de denial --enable-droidloom true --enable-droidloom-gapps true --user sheng --password sheng
```

### Staged Local Build (CLI Base → Multiple Variants)

```bash
# 1. Build base CLI once and save reusable tarball
./build.sh fetch --de cli
sudo -E ./build.sh rootfs --de cli --save-base-tar build/base-cli-rootfs.tar.zst
sudo -E ./build.sh images --de cli

# 2. Extend base CLI into any desktop/Droidloom variant
python3 tools/fetch-debs.py --gnome-only
./build.sh debs --de gnome-mobile
sudo -E ./build.sh extend --base-tar build/base-cli-rootfs.tar.zst --de gnome-mobile --enable-droidloom true --enable-droidloom-gapps false
sudo -E ./build.sh images --de gnome-mobile --enable-droidloom true --enable-droidloom-gapps false --rootfs-only
```
