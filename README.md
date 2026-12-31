# Ubuntu 22.04 on the Motorola Moto E22 (borag) — port

Port of **Ubuntu 22.04.5 LTS (Jammy, arm64)** for the **Motorola Moto E22
(`borag`, MediaTek MT6765)** using the **Android vendor kernel 4.19.191**
(Motorola stock / Cosmic). No mainline kernel is used anywhere in this port.

## Idea of this port (reversible boot, internal storage)

- Kernel: the **borag stock kernel** (`Image.gz` extracted from the stock
  `boot.img`) or, optionally, the already built and hardware-tested **Cosmic**
  4.19.191. Both have display, touch, eMMC, USB and DRM built in (`=y`); only
  connectivity (Wi-Fi/BT/GPS/FM) comes as vendor modules.
- DTB: the **stock DTB table**, byte for byte (the DT table of the stock
  `boot.img` is not touched).
- Ramdisk: own BusyBox initramfs that looks for the partition labelled
  `LABEL=ubuntu-root`, mounts it and does `switch_root` into Ubuntu.
- Rootfs: ext4 labelled `ubuntu-root`, distributed as two equivalent images:
  - `work/system.img` — **internal-storage route (default now)**. A raw ext4
    image meant to be flashed to the internal `userdata` partition
    (`fastboot flash userdata work/system.img`). No microSD needed. See
    "Internal-storage route" below for the size table and the destructive
    warning.
  - `work/ubuntu-rootfs.img` — same ext4 content, historically written to a
    microSD partition by `install/make_sd.sh`. Kept as the legacy/fallback
    route only (see `docs/STRATEGY.md`).
- Vendor connectivity modules (`wmt_drv`, `wlan_drv_gen4m`,
  `bt_drv_connac1x`, …) and stock firmware are copied into the rootfs at build
  time from the phone dump (they are **not** in this repo).

## Internal-storage route (`system.img` → `userdata`, no microSD)

Measured on this device from the CosmicLK GPT log archived in the diag dump
(`name=…, start_sect=…, nr_sects=…`, 512-byte sectors):

| Partition | GPT order | Start (bytes) | Size |
|---|---|---|---|
| `super` | `mmcblk0p42` | 880,803,840 | 5,905,580,032 B (5.5 GiB) |
| `userdata` | `mmcblk0p46` | 6,811,549,696 | 54,992,535,552 B (51.2 GiB) |
| `boot_a` | `mmcblk0p24` | 470,810,624 | 33,554,432 B (32 MiB) |

- `work/system.img` (default 2 GiB, `SYSTEM_SIZE_MB` to override) is flashed
  **raw to `userdata`** — it is *not* a logical `system_a` image for the
  `super` partition. On this borag, `system`/`vendor`/`product` are logical,
  AVB-protected partitions inside `super`; packing Ubuntu there (via
  `lpmake`, dm-verity/AVB handling and device-mapper setup in the minimal
  initramfs) is deliberately not the v1 internal route. Rationale and roadmap:
  `docs/STRATEGY.md`.
- **Destructive warning:** flashing `system.img` to `userdata` erases the
  Android userdata contents. Returning to Android afterwards requires
  reformatting `userdata` (factory reset from recovery) because Android
  expects its own FBE/f2fs userdata. The Android system partitions inside
  `super` are not touched by this route.
- The initramfs enumerates **all** GPT partitions of `mmcblk0` (48 on borag),
  reading major:minor from sysfs when `mdev` has not created a node, and
  still searches by ext4 label `ubuntu-root`. It therefore finds the rootfs
  on the internal `userdata` partition exactly as it did on a microSD.

## Status

- Artifacts generated and verified **offline** (reproducible vendor boot v2,
  ext4 rootfs, `system.img`): see `BUILD_INFO.md`.
- **Hardware test pending**: flashing `boot_a`/`userdata` requires an
  explicitly reviewed plan with the owner (never `lk_a` or the preloader).
  Nothing has been flashed by the build; every session ends with the working
  4.19 rescue in place.
- Networking: `systemd-networkd` + `wpasupplicant` included; Wi-Fi needs the
  vendor `wmt_drv` + `wlan_drv_gen4m` modules and the stock
  `WIFI_RAM_CODE_*` firmware.
- No modem/telephony in v1 (CCCI is a module and is out of initial scope).

## Build

Requirements: WSL Ubuntu with `python3`, `curl`, `tar`, `dpkg-deb`,
`fakeroot`, `mkfs.ext4`, `resize2fs`, `cpio`, `openssl`, `ssh-keygen` and
`apt-get`/`apt-cache`. No root or qemu needed (the arm64 rootfs is assembled
by extracting `.deb`s, without chroot).

```sh
git clone https://github.com/elmendezz/moto-e22-borag-ubuntu-22-04
cd moto-e22-borag-ubuntu-22-04
# 1) Ubuntu 22.04.5 arm64 rootfs (downloads ubuntu-base + package closure)
scripts/build_rootfs.sh
# 2) Initramfs (BusyBox) from the already downloaded busybox-static
scripts/build_initramfs.sh
# 3) Vendor boot v2: stock kernel (or Cosmic with --kernel) + initramfs + stock DTB
python3 scripts/make_boot.py --stock-boot /path/to/boot.img --ramdisk work/initramfs.cpio.gz --out work/borag-ubuntu-boot.img
# 4) Internal-storage system.img (raw ext4 for the userdata partition)
scripts/build_system_img.sh
```

Useful variables: `BORAG_DUMP` (dump containing `vendor/firmware` and
`vendor/lib/modules`, default `~/borag-dump-cache` in WSL), `WORKDIR`
(builders' working directory, default `work/`) and `SYSTEM_SIZE_MB`
(`system.img` size in MiB, default 2048).

## Install (summary)

1. Internal storage (default): with the phone in CosmicLK fastboot on the
   remote PC, run
   `CONFIRM_WRITE_USERDATA=SI install/flash_internal.sh --yes --img work/system.img --boot-img work/borag-ubuntu-boot.img`.
   It flashes **`userdata`** with `system.img` and **`boot_a`** with the
   Ubuntu boot, checks product/slot and SHA-256 values, and leaves the phone
   in fastboot without auto-booting.
2. Legacy microSD route: `install/make_sd.sh /dev/sdX` (erases that card!),
   then flash only `boot_a` with `install/flash_boot.sh`.
3. Back to Android: `install/restore_rescue3.sh` (4.19 rescue + stock
   `dtbo_a`). If `userdata` was overwritten by Ubuntu, Android additionally
   needs a userdata format (factory reset) before its first boot — the
   script warns about this and never formats on its own.

Full detail, hardware matrix and risks: `docs/STRATEGY.md`.

## v1 credentials (first test only)

- User `ubuntu` / password `ubuntu` (with sudo). **Change it at first login.**
- Root is locked (no password); log in as `ubuntu` and use `sudo`.

## Kernel (vendor, no mainline)

See `kernel/README.md`: stock Motorola source (`kernel-mtk`, firmware tag)
and, as an already-built option in this project, the
`elmendezz/Kernel-Cosmic-Borag` repo. This repo contains no mainline code.
