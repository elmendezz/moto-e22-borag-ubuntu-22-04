# BUILD_INFO — Ubuntu 22.04 for Moto E22 (borag), vendor kernel

Port: Ubuntu 22.04 arm64 with a vendor boot v2 — stock 4.19.191 kernel and
stock DTB table byte for byte + own initramfs. The internal-storage route
(default) puts the same ext4 rootfs (`LABEL=ubuntu-root`) in
`work/system.img`, to be flashed raw to the internal `userdata` partition
(no microSD). The microSD route (`ubuntu-rootfs.img` + `install/make_sd.sh`)
is kept as legacy/fallback. Mainline kernel forbidden and not used. No
kernel recompilation in this build.

Build date: 2026-12-31 (WSL Ubuntu-24.04, user elmendezz)

## Build commands

    scripts/build_rootfs.sh
    scripts/build_initramfs.sh
    python3 scripts/make_boot.py --stock-boot ~/borag-ref/boot-stock.img --ramdisk work/initramfs.cpio.gz --out work/borag-ubuntu-boot.img
    scripts/build_system_img.sh

No sudo. The arm64 package closure download (121 .deb) and the Ubuntu base
were already cached in `~/borag-ubuntu22-work` (`work/` links to that cache).

## Generated artifacts (not versioned in the repo)

- work/ubuntu-rootfs.img
  size: 947912704 B
  sha256: b5d1d970fc63e1243bdbb1ea35c94bed36de8bff1a8f4c9f5046926ea04f554b
- work/ubuntu-rootfs.tar
  size: 140492800 B
  sha256: 0a4ffda82079b239ae2bc5d51064d1e8fc229e3271316c16bd7a97adb3ffbcb0
- work/initramfs.cpio.gz
  size: 966451 B
  sha256: 22fdcf60aa1af65dac0e7a107dc83315b32218f8cbeaba813f823f972a7e8c04
- work/borag-ubuntu-boot.img
  size: 13002752 B
  sha256: ba8e1453896948f89d7e4d4d1b19c9df9a02d493fe149ac8357d8183ec372bfc
- work/system.img
  size: 2147483648 B (2048 MiB, `SYSTEM_SIZE_MB` to override)
  sha256: e1cd1869646ecd17507e0b26baf28c3bb4cc174bf14af39eb723fe678351fbeb
  Raw ext4 `LABEL=ubuntu-root`, built by `scripts/build_system_img.sh`
  (sparse copy of `ubuntu-rootfs.img` + offline `resize2fs` grow). Flash
  target on borag: the internal `userdata` partition (mmcblk0p46,
  54,992,535,552 B) — **not** a logical `system_a` inside `super`; see
  `docs/STRATEGY.md`.

## Starting inputs

- ubuntu-base-22.04.5-base-arm64.tar.gz
  sha256: 075d4abd2817a5023ab0a82f5cb314c5ec0aa64a9c0b40fd3154ca3bfdae979f (official)
- boot-stock.img (32 MiB partition dump, stock kernel + DTB)
  sha256: 0dd5ebd566213e1be959bbfea97f0d014392a8057f626405aff19598a3fd9a29
  Note: the v2 layout ends at 24387584 B; the rest (9166848 B) is an AVB tail
  (AVB0 vbmeta + AVBf footer) that make_boot.py checks and ignores.
  The generated output carries NO AVB/vbmeta.
- Kernel used: the stock boot's (Linux version 4.19.191-g062abb82c9dd-dirty),
  size 11917987 B. Verified byte for byte against stock after generation.

## Partition layout used (measured, borag)

From the CosmicLK GPT log archived in the diag dump
(`name=…, start_sect=…, nr_sects=…`, 512-byte sectors):

- `super`: GPT order p42, start byte 880803840, size 5905580032 B (5.5 GiB).
- `userdata`: GPT order p46, start byte 6811549696, size 54992535552 B (51.2 GiB).
  `system.img` (2147483648 B) fits with ample room; the rest of the
  partition stays unused in v1.
- `boot_a`: GPT order p24, size 33554432 B (32 MiB).

## Offline verification performed (2026-12-31)

- `e2fsck -fn work/ubuntu-rootfs.img`: clean
  (6788/57856 files, 45422/231424 blocks, 0.1% non-contiguous).
- `e2fsck -fn work/system.img`: clean
  (6788/115712 files, 49168/524288 blocks, 0.1% non-contiguous);
  dumpe2fs: volume `ubuntu-root`, 524288 blocks of 4096 B, 475120 free.
- `system.img` size (2147483648 B) <= `userdata` size (54992535552 B): OK.
- initramfs.cpio.gz (cpio -t): ./init, ./bin/busybox, sh, mount, umount,
  mknod, mkdir, cat, ls, dd, tr, od, mdev, sleep, echo, switch_root.
  No blkid (jammy's busybox-static lacks the applet).
  The `init` inside the cpio is byte-identical to `initramfs/init`, and
  contains the sysfs GPT enumeration
  (`/sys/block/mmcblk0/*`, `mmcblk0p*` scan).
- Generated boot (sections re-read): kernel == stock, DTB table == stock
  (113828 B), stored_id == recomputed SHA1 of sections.
- Cmdline of the generated boot:
  bootopt=64S3,32N2,64N2 buildvariant=user root=LABEL=ubuntu-root rootwait rw
  console=ttyS0,115200n8 ramoops.mem_address=0x47c90000 ramoops.mem_size=0xe0000
  ramoops.record_size=0x1000 ramoops.console_size=0x40000
  ramoops.pmsg_size=0x10000 ramoops.ftrace_size=0x1000
  (single root=; serial console ttyS0 because the stock kernel has no CONFIG_VT).
- Rootfs image (debugfs, checked on `system.img`): /etc/fstab mode 0644 with
  `LABEL=ubuntu-root / ext4 defaults,noatime` and tmpfs /tmp size=256m,
  /etc/ssh/sshd_config mode 0600, /etc/machine-id 33 B (32 hex + newline),
  /var/tmp 01777, /run/sshd root:root 0755, wants with
  serial-getty@ttyS0.service (no getty@ttyS0), journald.conf.d/borag.conf
  present, apt/motd/e2scrub/dpkg timers masked to /dev/null,
  wpa_supplicant-wlan0.conf mode 0600 (template, `PUT_PASSWORD_HERE`),
  user ubuntu in passwd.

## Fixes included in this build

- initramfs/init: the stock kernel has no CONFIG_DEVTMPFS and jammy's
  busybox has no blkid applet. It now uses `mdev -s` + fallback `mknod`,
  creates **every** GPT partition node of mmcblk0/mmcblk1 from sysfs
  major:minor (48 partitions on borag; this is what makes the internal
  `userdata` p46 reachable without a microSD), reads the ext4 label with
  `dd` (magic at offset 1080, s_volume_name at offset 1144), scans
  `/dev/mmcblk0p*` / `/dev/mmcblk1p*` / `sd*`, and puts
  stdin/stdout/stderr on /dev/console from the start
  (`exec </dev/console >/dev/console 2>&1`).
- make_boot.py: accepts the AVB tail of the partition dump, uses the serial
  console `console=ttyS0,115200n8` instead of tty0, and asserts on
  `extra_cmdline` (hdr[608:1632]) for forbidden root=/force_normal_boot/
  androidboot.mode flags.
- rootfs_assemble.sh: `chmod -R go-w` bounded to /etc, /usr/local and
  /usr/lib/systemd/system + explicit 0644 on overlay files (they came 0777
  from drvfs), /var/tmp 1777, /run/sshd root:root 0755, template copied to
  /etc/ssh/sshd_config (0600), serial-getty@ttyS0 instead of getty@ttyS0,
  16-random-byte machine-id (33 B file: 32 hex + newline), useless timers
  masked (apt-daily, apt-daily-upgrade, motd-news, e2scrub_all,
  dpkg-db-backup; fstrim.timer kept).
- Overlay: bounded volatile journald (Storage=volatile, RuntimeMaxUse=16M),
  /tmp tmpfs size=256m, wpa_supplicant-wlan0.conf template.
- systemd-networkd-wait-online is not linked (no boot delay).
- System users (systemd-*, messagebus) are not in passwd: systemd-sysusers
  creates them on first boot (sysusers.d present in the image).
- `scripts/build_system_img.sh` + `install/flash_internal.sh`: new internal
  route (see above). `flash_internal.sh` refuses to run without `--yes` and
  `CONFIRM_WRITE_USERDATA=SI`, verifies product/slot and SHA-256 values,
  optionally checks `partition-size:userdata`, and flashes only `userdata`
  and `boot_a` (never lk/preloader/super).

## Known limitations

- Boot on hardware NOT tested yet: everything above is offline
  verification. Flashing is a separate, later phase — only `boot_a` (plus
  `userdata` for the internal route, destructive) with the owner's express
  OK, and `restore_rescue3.sh` as the safety net. Nothing was flashed by
  this build.
- The output boot image carries no AVB footer/vbmeta (same as the Cosmic
  images without AVB that already booted on this phone). If the bootloader
  ever required AVB in some scenario, review before flashing.
- Writing `system.img` to `userdata` erases Android userdata contents.
  Coming back to a usable Android afterwards requires reformatting
  `userdata` (factory reset from recovery); the stock Android partitions
  inside `super` are untouched by this route. `system.img` is a fixed
  2 GiB filesystem by default — the remaining ~49 GiB of `userdata` is
  unused in v1 (growing the mounted rootfs later is future work).
- There is deliberately **no `super`-packaged logical `system.img`** in
  this version: it would need lpmake LP metadata, AVB handling and
  device-mapper (or loop-offset) access from the minimal initramfs, and
  overwriting `super` would destroy the stock Android slots with recovery
  only via a full stock firmware `super.img` (not in the local dump).
  Roadmap in `docs/STRATEGY.md`.
- SSH host keys are generated at build time and embedded in the image:
  every install from this image shares the same keys. Regenerate them at
  first real exposed use.
- v1 credential: user ubuntu / password ubuntu (sudo). Root locked.
  Change before any exposed use.
- WiFi: wpa_supplicant-wlan0.conf is a TEMPLATE (ssid BORAG_WIFI_SSID,
  placeholder key). Edit ssid/psk in the rootfs before wlan0 can connect.
  The planned first access path is the ttyS0 serial console.
- No /etc/ssl/certs/ca-certificates.crt bundle (postinst not run when
  extracting the .debs): no HTTPS/TLS in v1. apt over http works if there
  is network.
- zram NOT included: the stock kernel has ZRAM=y but on 4.19 it defaults to
  num_devices=1; only reconsider after a hardware test.
- Stock kernel without CONFIG_FHANDLE: systemd 249 degrades via known
  fallbacks (statx/fdinfo) to warnings; watch the first boot in
  ramoops/pstore in case mounts/udevd fail (see docs/STRATEGY.md).
- The initramfs rescue shell uses /dev/console on stdin/stdout/stderr; the
  kernel's initial "unable to open an initial console" warning is harmless.
- ld.so.cache inherited from the base without ldconfig: harmless (fallback).

## Planned next step (outside this build)

Internal route: `CONFIRM_WRITE_USERDATA=SI install/flash_internal.sh --yes
--img work/system.img --boot-img work/borag-ubuntu-boot.img` on the remote
PC (phone in CosmicLK fastboot), press Power once, and check over ttyS0
that systemd reaches login, sysusers creates the dynamic users and
borag-modules loads the 11 .ko. Only with the owner's express OK for
erasing the Android userdata contents. Legacy fallback: write the microSD
with install/make_sd.sh and flash only boot_a with install/flash_boot.sh.
