# Installation Guide (Dual Boot & Single Boot)

This guide explains how to install **Debian 14 (Forky)** (GNOME Shell Mobile or Denial DE) on the **Xiaomi Pad 6S Pro 12.4 (`sheng`)** in either:
- **Option A: Dual Boot (Recommended)** — Keeps Android alongside Debian using the [`zkec/uboot-sheng`](https://github.com/zkec/uboot-sheng) direct U-Boot boot menu.
- **Option B: Single Boot (`userdata` partition)** — Linux-only installation using the entire `userdata` partition for maximum storage, without needing `parted` or U-Boot.

> **WARNING**
> Modifying partitions and flashing boot images carries a risk of data loss or bricking your device if steps are skipped or performed incorrectly. **Back up all important data and your stock `boot.img` / `dtbo.img`** before starting. Proceed at your own risk.

---

## Option A: Dual Boot (Recommended — Keeps Android via U-Boot)

### Prerequisites

1. **Xiaomi Pad 6S Pro (`sheng`)** with an **unlocked bootloader**.
2. **Android on Slot A** (`fastboot getvar current-slot` reports `a`).
3. **Rooted Android** (Magisk / KernelSU / SukiSU) with USB debugging enabled (needed once to capture the live Android device tree `/sys/firmware/fdt` for U-Boot).
4. **Stock `boot.img`** matching your exact installed Android/HyperOS firmware version.
5. **TWRP or another custom recovery** with ADB shell access (for resizing `userdata` and creating the `linux` partition).
6. **A Linux PC** with `adb`, `fastboot`, `zstd`, and the [`zkec/uboot-sheng`](https://github.com/zkec/uboot-sheng) build tools installed.
7. **Prebuilt Release files** downloaded from this repository's **GitHub Releases** page:
   - Your chosen rootfs variant: `root-debian-<variant>.sparse.img.zst` (or split `.part00`, `.part01`, ... files)
     - Available variants: `cli`, `gnome-mobile`, `gnome-mobile-droidloom`, `gnome-mobile-droidloom-gapps`, `denial`, `denial-droidloom`, `denial-droidloom-gapps`
   - `uboot-linux-bundle.tar.gz`
   - `boot-linux-native.img` *(optional, for quick RAM-boot testing)*

> **Decompressing (and reassembling split files):**
> Large images (such as Droidloom + LiteGapps) are automatically split into `.part00`, `.part01`, ... chunks to stay under GitHub's 2 GiB release asset limit. Reassemble and decompress before flashing:
> ```bash
> # Only needed if your variant was split into .part* files:
> cat root-debian-<variant>.sparse.img.zst.part* > root-debian-<variant>.sparse.img.zst
>
> # Decompress:
> zstd -d root-debian-<variant>.sparse.img.zst
> ```

---

## Step 1: Create the `linux` Partition (Dual Boot)

> **Note:** Shrinking and recreating `userdata` **erases all Android user data**. Back up your Android data first, and re-flash/format `userdata` or set up Android again afterward if needed. Skip this step if you already have an ext4 partition named `linux` on `/dev/block/sda`.

1. Boot the tablet into **TWRP** recovery:
   ```bash
   adb reboot recovery
   ```
2. Push a static ARM64 `parted` binary to the tablet (if TWRP does not already include `parted`):
   ```bash
   adb push parted /tmp/parted
   adb shell chmod +x /tmp/parted
   ```
3. Open an ADB shell and inspect `/dev/block/sda`:
   ```bash
   adb shell
   /tmp/parted /dev/block/sda
   ```
4. Inside `parted`, list the current partitions and note the **partition number**, **Start**, and **End** of `userdata` (commonly partition `29`, starting around `12.7GB`):
   ```text
   (parted) unit GB
   (parted) print
   ```
5. Delete `userdata` and recreate both `userdata` and `linux` using the exact original `Start` of `userdata`. For example, on a 256 GB tablet splitting ~128 GB for Android and the rest for Debian:
   ```text
   (parted) rm 29
   (parted) mkpart userdata ext4 12.7GB 140.7GB
   (parted) mkpart linux ext4 140.7GB 100%
   (parted) print
   (parted) quit
   ```
   Verify that partition `29` is named `userdata` and partition `30` is named `linux`.
6. Exit the shell and reboot to **Fastboot**:
   ```bash
   exit
   adb reboot bootloader
   ```

---

## Step 2: Flash the Debian 14 Rootfs

With the tablet in Fastboot mode (**Volume Down + Power**), verify the device and active slot, then flash the sparse rootfs image to the `linux` partition:

```bash
fastboot getvar product       # Must be: sheng
fastboot getvar current-slot  # Must be: a
fastboot flash linux root-debian-gnome-mobile.sparse.img
```

*(Optional)* If you recreated `userdata` in Step 1, format it cleanly so Android boots properly:
```bash
fastboot format:f2fs userdata
```
*(Or use TWRP's **Wipe → Format Data** if your HyperOS build expects F2FS/ext4 encryption setup from recovery.)*

---

## Step 3: Build the U-Boot Dual-Boot Image (`selector.img`)

On your Linux PC, follow [`zkec/uboot-sheng`](https://github.com/zkec/uboot-sheng) to build the direct ABL → U-Boot boot menu combining your stock Android `boot.img` with this Debian 14 kernel & initramfs.

### 3.1 Install U-Boot Build Dependencies

On Debian/Ubuntu:
```bash
sudo apt update
sudo apt install -y git build-essential bc bison flex \
  libssl-dev libgnutls28-dev python3 python3-venv python3-dev \
  python3-pyelftools swig gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu \
  clang lld llvm device-tree-compiler u-boot-tools xxd adb fastboot
```

### 3.2 Clone & Compile `uboot-sheng`

```bash
git clone https://github.com/zkec/uboot-sheng.git
cd uboot-sheng
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements-test.txt
make build
```

### 3.3 Prepare the Inputs

Create `private/linux` and extract `uboot-linux-bundle.tar.gz` into it:

```bash
mkdir -p private/linux
tar -xzf /path/to/uboot-linux-bundle.tar.gz -C private/linux
ls -la private/linux
# Should contain: Image.gz  initramfs.gz  linux.dtb  cmdline.txt
```

Next, gather your Android inputs:

1. **Stock Android `boot.img`**: Copy your unwrapped stock Android `boot.img` (matching your current HyperOS version) to `private/android-boot.img`.
2. **Live Android Device Tree**: Boot into rooted Android with USB debugging enabled and run:
   ```bash
   adb exec-out su -c 'cat /sys/firmware/fdt' > private/android-handoff.dtb
   ```
3. **Physical RAM Layout**: Save your reviewed `private/layout.json`. The example below was tested on `sheng` with HyperOS `OS3.0.305.0.WNXMIXM` (verify against your firmware if different):
   ```bash
   cat > private/layout.json <<'EOF'
   {
     "schema": 1,
     "device": "sheng",
     "android_load": "0xa8000000",
     "control_dtb": "0xb4000000",
     "linux_dtb": "0xb4200000",
     "linux_load": "0xbc000000",
     "linux_initrd": "0xb2000000",
     "uboot_arena_start": "0xc0000000",
     "uboot_arena_size": "0x08000000"
   }
   EOF
   ```

### 3.4 Build & Verify `selector.img`

Reboot the tablet into Fastboot (**Volume Down + Power**) and check the `boot_a` partition capacity:

```bash
fastboot getvar partition-size:boot_a
```

Replace `BOOT_CAPACITY` below with the reported hex value (for example `0xc000000`), then build and verify:

```bash
BOOT_CAPACITY=0xc000000
python3 tools/build_direct_menu.py \
  --android private/android-boot.img \
  --android-dtb private/android-handoff.dtb \
  --linux private/linux \
  --layout private/layout.json \
  --boot-capacity "$BOOT_CAPACITY"

.venv/bin/python tools/verify_direct_arm64.py --directory .build/sheng-direct
(cd .build/sheng-direct && sha256sum -c selector.img.sha256)
```

---

## Step 4: Test Both OSes from RAM (Safe Trial)

Before flashing anything to `boot_a`, load `selector.img` into RAM using `fastboot boot`:

```bash
fastboot boot .build/sheng-direct/selector.img
```

1. In the U-Boot menu, use **Volume Up/Down** to highlight **Android** and press **Power** to select. Confirm Android boots normally.
2. Reboot to Fastboot (**Volume Down + Power**) and run `fastboot boot .build/sheng-direct/selector.img` again.
3. This time select **Linux** and confirm the tablet boots into **Debian 14 + GNOME Shell Mobile**.

> Because `fastboot boot` only loads the image into RAM, a normal reboot will immediately return to your untouched stock `boot_a` if anything goes wrong.

---

## Step 5: Back Up & Install U-Boot Permanently to `boot_a`

Once both **Android** and **Linux** are confirmed working from the RAM trial, install `selector.img` from inside Debian on the tablet:

1. In Debian on the tablet, clone `uboot-sheng` and capture a private backup of your original boot partitions:
   ```bash
   git clone https://github.com/zkec/uboot-sheng.git
   cd uboot-sheng
   mkdir -p private/candidate
   sudo python3 tools/capture_device.py --output private/capture
   ```
   **Copy `private/capture` off the tablet to a safe backup location on your PC.**
2. Copy the verified `selector.img`, `report.json`, and `qa.json` from `.build/sheng-direct/` on your PC into `private/candidate/` on the tablet (e.g. via `scp` or USB drive).
3. Run the installer on the tablet:
   ```bash
   sudo python3 tools/install.py \
     --capture private/capture \
     --candidate private/candidate \
     --install
   ```
4. Wait until you see **`Boot A readback verified`**, then reboot normally and test selecting both **Android** and **Linux** from the U-Boot menu.

---

## Option B: Single Boot (Linux-Only on `userdata` Partition)

Single Boot flashes Debian directly onto the stock `userdata` partition so Linux gets the full internal storage without repartitioning `/dev/block/sda` or building U-Boot.

> **WARNING:** Flashing `userdata` **erases all Android user data and replaces Android** as the booted OS. Keep a copy of your stock HyperOS firmware (`boot.img` and `dtbo.img`, or full Fastboot ROM) if you ever want to restore Android later.

### Prerequisites

1. **Xiaomi Pad 6S Pro (`sheng`)** with an **unlocked bootloader**.
2. **A PC** with `fastboot` and `zstd` installed.
3. **Two release files** from this repository's build output (`out/`):
   - `root-debian-<de>.sparse.img` (decompress `.zst` with `zstd -d` first — e.g. `root-debian-gnome-mobile.sparse.img` or `root-debian-denial.sparse.img`)
   - `boot-linux-singleboot.img` *(preconfigured with `root=PARTLABEL=userdata`)*

> **Note:** If you previously resized `userdata` for Dual Boot and want maximum storage for Single Boot, restore the full-size `userdata` partition in TWRP/`parted` (deleting the `linux` partition and expanding `userdata` to `100%`) before flashing.

### Flashing Steps

1. Power off the tablet and hold **Volume Down + Power** to enter Fastboot mode.
2. Verify the device and active slot (note whether `current-slot` is `a` or `b`):
   ```bash
   fastboot getvar product       # Must be: sheng
   fastboot getvar current-slot  # Usually: a
   ```
3. *(Optional)* Test-boot first or flash directly to the active slot (the commands below assume Slot **A**; replace `_a` with `_b` if your active slot is `b`):
   ```bash
   fastboot erase dtbo_a
   fastboot flash boot_a boot-linux-singleboot.img
   fastboot erase userdata
   fastboot flash userdata root-debian-<de>.sparse.img
   fastboot set_active a
   fastboot reboot
   ```
4. The tablet will boot straight into Debian 14. On first boot, `systemd` automatically expands the ext4 filesystem (`LABEL=SHENGROOT`) to fill the entire `userdata` partition via `x-systemd.growfs`.

### Returning to Stock Android (From Single Boot)

Enter Fastboot (**Volume Down + Power**) and restore your stock HyperOS `boot.img` and `dtbo.img`, then format `userdata` (or flash a full HyperOS Fastboot ROM via MiFlash):
```bash
fastboot flash dtbo_a dtbo.img
fastboot flash boot_a boot.img
fastboot erase userdata
fastboot erase metadata
fastboot reboot
```

---

## Step 6: First Boot & Everyday Use

### Default Credentials

Unless customized at build time:
- **Username**: `sheng`
- **Password**: `sheng`

Change your password immediately after first login:
```bash
passwd
```

### Automatic Rootfs Expansion

On first boot, `systemd` automatically expands the ext4 filesystem to fill your entire `linux` partition (`x-systemd.growfs` in `/etc/fstab`).

### Switching Between Android and Debian

Every time you power on or reboot the tablet, the **U-Boot menu** appears:
- Press **Volume Up / Volume Down** to choose **Android** or **Linux**.
- Press **Power** to boot the selected OS.

### GNOME Shell Mobile Tips

- **Mobile / Desktop Toggle**: Open Quick Settings (top-right) and toggle **Mobile mode** (`force-phone-mode@fauzan.id`) to switch between mobile-optimized and desktop layouts at any time.
- **Workspace Auto-Reordering**: `move-workspace-to-front@ozan` is enabled by default to automatically move the active workspace to the front for smoother tablet multitasking.
- **Display & Stylus**: The display defaults to **3048×2032 @ 120 Hz** at **200% scale**. Keep the refresh rate at 120 Hz (or lower) if you use the Xiaomi Focus Pen — stylus input does not work at 144 Hz.

### Fingerprint Enrollment

Open a terminal (Console) and run:
```bash
fprintd-enroll
```
Touch the side power/fingerprint sensor repeatedly until enrollment finishes. You can now unlock the lock screen with your fingerprint.

### Official Magnetic Keyboard

`sheng-devauth.service` is enabled automatically. If the keyboard does not respond after boot, check the service status and re-attach the pogo pins:
```bash
sudo systemctl status sheng-devauth
```

### Sensors Verification

Verify that auto-rotation and ambient light sensors are active:
```bash
sudo systemctl status iio-sensor-proxy adsprpcd-sensorspd
monitor-sensor
```

---

## Step 7: Recovery / Restoring Stock `boot_a`

To uninstall the U-Boot menu and restore your original `boot_a` image, boot into Debian on Slot A and run:

```bash
cd uboot-sheng
sudo python3 tools/install.py \
  --capture private/capture \
  --candidate private/candidate \
  --restore
```

If the installed menu ever fails to start Linux, enter Fastboot (**Volume Down + Power**), RAM-boot `boot-linux-native.img` (or your verified `selector.img`):
```bash
fastboot boot boot-linux-native.img
```
Then run the restore command above from inside Debian, or flash your backed-up stock `boot.img` directly with `fastboot flash boot_a android-boot.img`.
