#!/bin/bash
# Legacy route: writes the rootfs to a microSD card (GPT + ext4 partition LABEL=ubuntu-root).
# The default route is now internal storage (scripts/build_system_img.sh +
# install/flash_internal.sh); this script is kept for the microSD fallback only.
# DESTRUCTIVE for the indicated card. Requires CONFIRM_BORRAR_SD=SI in the environment.
# Usage: CONFIRM_BORRAR_SD=SI install/make_sd.sh /dev/sdX [work/ubuntu-rootfs.img]
set -eu
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
DEV="${1:-}"
IMG="${2:-$ROOT/work/ubuntu-rootfs.img}"
if [ -z "$DEV" ] || [ ! -b "$DEV" ]; then echo "ERROR: $DEV is not a block device"; exit 1; fi
if [ "${CONFIRM_BORRAR_SD:-}" != "SI" ]; then
  echo "PLAN: EVERYTHING on $DEV will be erased and $IMG written as LABEL=ubuntu-root."
  echo "Repeat with: CONFIRM_BORRAR_SD=SI install/make_sd.sh $DEV $IMG"
  exit 1
fi
if [ ! -f "$IMG" ]; then echo "ERROR: image $IMG does not exist"; exit 1; fi
IMG_SZ=$(stat -c %s "$IMG")
if [ "$IMG_SZ" -lt 1048576 ]; then echo "ERROR: image $IMG is too small ($IMG_SZ B)"; exit 1; fi
DEVSZ=$(blockdev --getsize64 "$DEV" 2>/dev/null || echo 0)
if [ "$DEVSZ" -gt 0 ] && [ "$IMG_SZ" -gt "$DEVSZ" ]; then echo "ERROR: the image ($IMG_SZ B) does not fit on $DEV ($DEVSZ B)"; exit 1; fi
echo "Image to write: $IMG ($IMG_SZ B)"
for p in "$DEV" "$DEV"*; do
  [ -b "$p" ] || continue
  if findmnt -n -o SOURCE "$p" >/dev/null 2>&1 || lsblk -n -o MOUNTPOINTS "$p" 2>/dev/null | grep -q '[^[:space:]]'; then
    echo "ERROR: $p looks mounted; unmount it first"; exit 1
  fi
done
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINTS "$DEV"
parted -s "$DEV" mklabel gpt
parted -s "$DEV" mkpart primary ext4 1MiB 100%
partprobe "$DEV" || true
sleep 2
PART=${DEV}p1
if [ ! -b "$PART" ]; then PART=${DEV}1; fi
mkfs.ext4 -F -L ubuntu-root "$PART"
# The image already carries the label; it is written as-is onto the partition
dd if="$IMG" of="$PART" bs=4M status=progress conv=fsync
sync
echo "OK: $PART contains ubuntu-rootfs.img (ext4, LABEL=ubuntu-root)"
blkid "$PART" || true
