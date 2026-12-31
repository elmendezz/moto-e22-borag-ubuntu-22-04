# Port strategy — Ubuntu 22.04 on borag with the vendor kernel

## Main decision

**Vendor kernel 4.19.191, no mainline.** The phone already has that kernel
hardware-tested (4.19 rescue / CosmicKernel) with `lk_a` (CosmicLK) intact.
The port reuses that kernel and its stock DTB as-is; only the ramdisk of the
`boot.img` is replaced by an Ubuntu initramfs.

Explicitly discarded alternative: the mainline 7.3.10 kernel (the one used by
this project's `diag*` experiments). It works for experimentation, but it is
a different project and is not used here.

## Why v1 had no `system.img` (microSD first), and the internal route now

The first build shipped `ubuntu-rootfs.img` for a microSD partition instead
of an Android-style `system.img` in internal storage. That was a deliberate
conservative choice, for four reasons:

1. **`userdata` is encrypted Android storage.** The stock
   `fstab.mt6765` declares
   `/dev/block/platform/bootdevice/by-name/userdata /data f2fs … fileencryption=aes-256-xts:aes-256-cts:v2,keydirectory=/metadata/vold/metadata_encryption`
   (FBE + metadata encryption, keys tied to Android via TEE/KeyMint). It is
   not a plain ext4 destination you can write to while keeping Android
   usable: overwriting it destroys the Android userdata contents.
2. **`super` holds logical, AVB-protected partitions.** Stock fstab lines
   `system /system ext4 ro … avb=vbmeta_system,logical,…,slotselect`,
   `vendor … avb,logical,…` and `product … avb,logical,…` mean a real
   Android `system.img` for this device has to be packed into a new `super`
   image (`lpmake` metadata), with AVB/`vbmeta_system`/`vbmeta_vendor`
   handling and dm-verity considerations — a much bigger change to the
   Android boot chain than swapping `boot_a`.
3. **The minimal initramfs cannot reach logical partitions by itself.** It
   is BusyBox-only, the stock kernel has **no `CONFIG_DEVTMPFS`** and no
   `CONFIG_VT`, and BusyBox has no `dmsetup` and no liblp reader. Mounting a
   logical partition out of `super` would require parsing the LP metadata
   and creating a device-mapper mapping from a new static helper — none of
   which existed in v1, and none of which can be fully validated offline.
4. **Recoverability.** A microSD rootfs is reversible by removing the card
   and reflashing the rescue into `boot_a`; no Android partition is touched.
   That made it the right v1 to prove boot + rootfs.

The owner has no microSD, so the port now also builds **`work/system.img`**
for internal storage, using the measured borag partition layout (CosmicLK
GPT log from the diag dump, 512-byte sectors):

| Partition | GPT order | Start (bytes) | Size (bytes) |
|---|---|---|---|
| `super` | `mmcblk0p42` | 880,803,840 | 5,905,580,032 (5.5 GiB) |
| `userdata` | `mmcblk0p46` | 6,811,549,696 | 54,992,535,552 (51.2 GiB) |
| `boot_a` | `mmcblk0p24` | 470,810,624 | 33,554,432 (32 MiB) |

Chosen internal route (v2 of this port):

- `system.img` is a **raw ext4 image** (`LABEL=ubuntu-root`, default 2 GiB,
  `SYSTEM_SIZE_MB` to resize) built from the same rootfs as
  `ubuntu-rootfs.img` by `scripts/build_system_img.sh` (copy + offline
  `resize2fs` grow + `e2fsck`).
- It is flashed **raw to the `userdata` partition**
  (`fastboot flash userdata work/system.img`) by
  `install/flash_internal.sh`, together with the Ubuntu `boot_a`. It is
  *not* a logical-`system_a` image; naming the file `system.img` follows the
  usual “the image that holds the system/rootfs” convention, and the flash
  target on this device is `userdata`.
- The initramfs still finds the root by ext4 label, but it now enumerates
  **every** GPT partition of `mmcblk0` (48 partitions; `userdata` is `p46`,
  `super` is `p42`): after `mdev -s` it creates any missing block node from
  `/sys/block/mmcblk0/mmcblk0p*/dev` (major:minor) and scans all of them.
  No device-mapper, no liblp and no microSD are involved.
- Android's `system`/`vendor`/`product` inside `super` stay untouched.
  The price is explicit and destructive: **Android userdata contents are
  erased**, and getting back to a usable Android afterwards requires
  reformatting `userdata` (factory reset from recovery), because Android
  expects its FBE/f2fs userdata. `install/flash_internal.sh` therefore
  requires both `--yes` and `CONFIRM_WRITE_USERDATA=SI`, prints this warning
  in its plan, and verifies product/slot/SHA-256 before writing anything.
  It is **not** executed by the build; flashing remains a separate phase
  that needs the owner's express OK.

### Why not a `super`-packaged `system.img` (yet)

A `super.img` carrying a logical Ubuntu partition would be the “textbook”
Android layout, but on borag it is the riskier path today:

- It needs `lpmake`-generated LP metadata for a resized `super` (5.5 GiB
  total holding both slots), plus AVB decisions (`vbmeta`, `vbmeta_system`,
  `vbmeta_vendor` flags) — our generated `boot.img` already ships without
  AVB, like the Cosmic images that boot on this phone, but `super` also
  holds the Android partitions other slot machinery expects.
- The initramfs would have to locate the logical partition inside `super`
  (LP metadata parsing) and map it (dm-linear via a new static helper, since
  BusyBox has no `dmsetup`), or mount it through a loop device at a fixed
  offset that our own `super` layout defines. Both need on-hardware
  validation that has not been done.
- Overwriting `super` destroys the stock Android `system`/`vendor`/`product`
  for the flashed slot metadata; recovery then needs a stock `super.img`
  from full firmware (not present in the local vendor dump), whereas the
  `userdata` route recovers with the rescue + a recovery factory reset.

Roadmap if the `super` route is wanted later: generate/verify LP metadata
offline (parse our own `super.img` back), add a small static dm-linear
helper (or loop-offset mount) to the initramfs, keep a stock `super.img`
backup from firmware before any flash, and only then test on hardware
behind the same explicit-OK gate.

## Boot (vendor boot v2)

- Android boot v2 format, page size 2048, header 1660 B, DTB table with magic
  `0xd7b7ab1e` — identical to the stock `boot.img`.
- `scripts/make_boot.py` starts from the stock `boot.img`, keeps the kernel
  (stock, or an explicitly passed Cosmic one) and the DTB table **byte for
  byte**, replaces the ramdisk with the initramfs and recomputes the `id`
  field (SHA-1 of sections). The script itself verifies its algorithm by
  reproducing the original stock `id` before writing anything.
- Cmdline: the stock part is kept (`bootopt=64S3,32N2,64N2
  buildvariant=user`, LK prepends its defaults) and
  `root=LABEL=ubuntu-root rootwait rw console=ttyS0,115200n8` plus
  `ramoops.*` with the rescue's already validated layout (`0x47c90000`, size
  `0xe0000`) are appended, so a pstore can be captured if the first test
  fails. The stock kernel has no `CONFIG_VT` (no `tty0`, no fbcon; the
  console is serial). No Android mode flags: init is no longer Android's, so
  `force_normal_boot` and similar do not apply and are not included.
- `dtbo_a`: for the test, the **8 MiB no-op** already used by the diagnostics
  is flashed (LK always applies the `dtbo_a` overlay; the stock DTB carries
  `__symbols__`, the verified merge fits in 512 KiB). Back to Android =
  stock `dtbo_a`.

## Initramfs

Static BusyBox (from the jammy `busybox-static` package) + our own `/init`
script:

1. Mounts `/proc`, `/sys` and `/dev`: the stock kernel has **no
   `CONFIG_DEVTMPFS`** (nor `CONFIG_VT`), so a `tmpfs` is mounted on `/dev`
   and populated with `mdev -s` plus fallback `mknod`s (consoles,
   `mmcblk*`, `sd*`).
2. Creates any missing `mmcblk0p*`/`mmcblk1p*` node directly from sysfs
   (`/sys/block/<dev>/dev` → major:minor), covering all 48 GPT partitions —
   the internal `userdata` (p46) just like a microSD partition.
3. Waits up to 30 s for a device with `LABEL=ubuntu-root` (reads the ext4
   magic and label with `dd`/`od`, because jammy's `busybox-static` has no
   `blkid` applet, across `mmcblk*`/`sd*`).
4. Mounts it on `/newroot`, moves the mounts and does `switch_root` to
   `/sbin/init` (systemd).
5. If no root is found, leaves a rescue shell on the console with
   instructions (no reboot loop; stdin/stdout/err on `/dev/console`; the
   kernel warning “unable to open an initial console” is harmless here).

All critical hardware (eMMC/msdc, SD, ext4, DRM/FB, USB, 8250 serial) is
`=y` in the stock config, so the initramfs needs no modules to mount the root.

## Rootfs

- Base: official `ubuntu-base-22.04.5-base-arm64.tar.gz` (SHA-256 verified
  against Canonical's `SHA256SUMS`). Note: ubuntu-base ships **no systemd**
  (only 101 packages); the builder therefore adds the jammy arm64 closure
  `systemd udev dbus sudo iproute2 iputils-ping kmod wpasupplicant
  openssh-server busybox-static ca-certificates libpam-systemd
  systemd-timesyncd` downloaded from `ports.ubuntu.com` and extracted with
  `dpkg-deb -x` (no chroot, no root: `fakeroot` preserves owners/permissions
  inside the assembly session and `mkfs.ext4 -d` writes them into the image).
- Enabled services: `systemd-networkd`, `systemd-resolved`,
  `systemd-timesyncd`, `ssh`, `serial-getty@ttyS0` (without VT there is no
  graphical-console getty), `wpa_supplicant@wlan0` and `borag-modules`.
- Users: `ubuntu` (uid 1000, first-test password `ubuntu`, in the sudo group)
  created by hand in `/etc/passwd`+`/etc/shadow`; system users are created
  by `systemd-sysusers` on first boot from `/usr/lib/sysusers.d` (basic,
  dbus, systemd-network, systemd-resolve, systemd-timesync,
  systemd-journal); the `.deb` postinsts were not run during assembly. Root
  is locked.
- Vendor modules and firmware: copied from the local dump
  (`vendor/lib/modules/*.ko`, `vendor/firmware/*`) at build time; **not
  versioned** in this repo (Motorola blobs). A `borag-modules.service`
  loads, in stock `modules.load` order, `mt6357-accdet`, `wmt_drv`,
  `connfem`, `wmt_chrdev_wifi`, `wlan_drv_gen4m`, `bt_drv_connac1x`,
  `gps_drv`, `fmradio_drv_mt6631` at boot.
- No kernel-module packaging: the stock config has only 11 `=m` options and
  none is needed to boot Ubuntu from internal storage or SD (CCCI/modem
  stays out of v1).
- `system.img` is the same rootfs grown offline to the requested size
  (default 2 GiB) for the internal `userdata` partition; the rest of the
  51.2 GiB partition is unused by v1 (see limitations in `BUILD_INFO.md`).

## Hardware matrix (expected with the vendor kernel)

| Part | Expected v1 state | Note |
|---|---|---|
| eMMC / SD (msdc) | OK (`=y`) | Internal `userdata` is the root by default now; eMMC system partitions untouched |
| DSI display + FB/DRM | Should work (`=y`, BOE/ICNL panel from stock DTB) | Without `CONFIG_VT` there is no fbcon/tty0; panel only via DRM/fbdev from userspace (v1 has no GUI) |
| FocalTech touch | Likely (`=y` in stock) | `.ini`/`.bin` firmware copied to the rootfs |
| Serial / console | OK (8250 + LK earlycon) | ttyS0 at 115200n8 only (no tty0 without VT) |
| USB gadget | `=y` (musb/dwc) | No gadget configured in the v1 rootfs (pending) |
| Wi-Fi MT6631 (gen4m) | After loading modules + stock firmware | `wpa_supplicant` + networkd included |
| BT / GPS / FM | Modules included, no stack in v1 | `bt_drv_connac1x`, `gps_drv`, `fmradio` load; use later |
| Modem (CCCI) | Out of v1 | Requires the full Android/rild stack |
| Camera, audio, sensors | From the kernel, no v1 userspace | Pending per-subsystem work |

## Operational safety (hard rules of the project)

- Never flash `lk_a` or the preloader. Only `boot_a` (and the `dtbo_a`
  no-op in the test), after showing the plan and with the owner's OK.
- Writing `system.img` to `userdata` is destructive to Android userdata and
  must go through `install/flash_internal.sh`'s explicit
  `--yes` + `CONFIRM_WRITE_USERDATA=SI` gate. Never accept a format of
  `/data` requested by a mainline recovery.
- At the end of each hardware session the phone is left on the **working
  4.19 rescue** (`boot_a` = rescue3, stock `dtbo_a`); if Ubuntu was flashed
  to `userdata`, Android additionally needs a userdata format (factory
  reset) before it can boot again.
- `install/flash_boot.sh` and `install/flash_internal.sh` require explicit
  `--yes`, verify product `borag`, slot `_a` and the expected SHA-256 before
  writing anything, and leave the phone in fastboot without auto-boot (LK
  decides with the physical Power button).

## Known risks of the first hardware test

1. systemd 249 (jammy) on the vendor 4.19 kernel with the Android config
   (Android cgroups v1): may need `systemd.unified_cgroup_hierarchy` or
   similar tweaks; the ramoops pstore is wired to diagnose it.
2. Wi-Fi network bring-up order depends on vendor modules with stock
   vermagic: that is why the default kernel is the **stock** one, not the
   Cosmic (Cosmic is verified ABI-compatible, but stock removes a variable).
3. Without devtmpfs, the initramfs populates `/dev` (`mdev -s` + `mknod` +
   sysfs-derived GPT partition nodes) and `switch_root` moves that `/dev`
   to `/newroot`; udev in the rootfs does not create nodes: watch that
   `ttyS0` and `mmcblk0p46` exist after `switch_root`.
4. Without a USB gadget in v1, the first access path is the ttyS0 serial
   console (no on-screen login without VT); Wi-Fi still needs credentials
   in the (internal or SD) rootfs.
5. `CONFIG_FHANDLE`: the stock kernel has it disabled and systemd
   recommends it; systemd 249 degrades via known fallbacks (statx/fdinfo) to
   warnings, but the first boot must be watched in ramoops/pstore in case
   mounts/udevd fail; if they do, first check whether the available Cosmic
   build brings `CONFIG_FHANDLE=y` before considering any kernel change.
