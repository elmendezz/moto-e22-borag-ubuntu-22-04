# Kernel of this port: vendor 4.19.191 (no mainline)

This port **uses no mainline kernel**. The kernel is the phone's own Android
vendor kernel:

- **Stock source**: Motorola `kernel-mtk` (MotorolaMobilityLLC/kernel-mtk),
  base of firmware `MMI-SOVS32.121-56-47`, Linux 4.19.191.
- **Default image**: the kernel section of the stock borag `boot.img`
  (dump `SOVS32.121-21-3-f5f52`), extracted with `scripts/make_boot.py`
  untouched (same bytes, same stock DTB).
- **Already-built option in this project**: the Cosmic 4.19.191 kernel
  (`borag-cosmic`), published in the `elmendezz/Kernel-Cosmic-Borag` repo
  (defconfig `borag_cosmic_defconfig`, `Image.gz` with verified vendor-module
  CRCs). It is accepted with `make_boot.py --kernel Image.gz`; the script
  checks that it is 4.19.191 and rejects any mainline 7.x.

## Why vendor and not mainline

1. It is the kernel the phone is hardware-tested with (working 4.19 rescue,
   CosmicLK intact).
2. Everything needed to boot from internal storage or microSD is built in
   (`=y`): msdc/eMMC+SD, ext4, DRM/FB, touch, USB, serial. The only modules
   are the 11 connectivity/perf ones in `vendor/lib/modules`, whose `.ko`
   files are copied to the rootfs at build time.
3. The stock DTB (with `__symbols__`, nodes CosmicLK requires) is reused byte
   for byte: zero risk of incompatibility with LK.

## Reference files (not versioned here)

- Starting stock `boot.img` and the full dump: outside this repo, on the
  project workstation (`~/borag-dump-cache`, `~/borag-ref/boot-stock.img` in WSL).
- Vendor modules and firmware: copied from that dump during
  `scripts/build_rootfs.sh` (see `BORAG_DUMP`). They are Motorola blobs and
  are not redistributed in this repository.
- Cosmic defconfig: `elmendezz/Kernel-Cosmic-Borag`
  (`output/borag_cosmic_defconfig` in that repo).
