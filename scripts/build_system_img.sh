#!/bin/bash
# Builds work/system.img: the raw ext4 rootfs (LABEL=ubuntu-root) for INTERNAL storage.
#
# On borag, system.img is flashed RAW to the internal `userdata` partition
# (mmcblk0p46, 54,992,535,552 B, measured from the CosmicLK GPT log):
#     fastboot flash userdata work/system.img
# It is NOT a logical-system image for the `super` partition (see
# docs/STRATEGY.md for why the super route is not used in this version).
#
# Usage: scripts/build_system_img.sh [source ubuntu-rootfs.img [output system.img]]
# Env:   SYSTEM_SIZE_MB   output size in MiB (default 2048, must be >= source size)
set -euo pipefail
export PATH="$PATH:/usr/sbin"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
WORK="${WORKDIR:-$ROOT/work}"
case "$WORK" in /*) ;; *) WORK="$ROOT/$WORK" ;; esac
SRC="${1:-$WORK/ubuntu-rootfs.img}"
OUT="${2:-$WORK/system.img}"
SIZE_MB="${SYSTEM_SIZE_MB:-2048}"
case "$SRC" in /*) ;; *) SRC="$ROOT/$SRC" ;; esac
case "$OUT" in /*) ;; *) OUT="$ROOT/$OUT" ;; esac
[ -f "$SRC" ] || { echo "ERROR: source image not found: $SRC (run scripts/build_rootfs.sh first)"; exit 1; }
command -v resize2fs >/dev/null 2>&1 || { echo "ERROR: resize2fs not found"; exit 1; }
command -v e2fsck >/dev/null 2>&1 || { echo "ERROR: e2fsck not found"; exit 1; }
case "$SIZE_MB" in ''|*[!0-9]*) echo "ERROR: SYSTEM_SIZE_MB must be a positive integer, got: $SIZE_MB"; exit 1 ;; esac
SRC_BYTES=$(stat -c %s "$SRC")
SRC_MB=$(( (SRC_BYTES + 1048575) / 1048576 ))
if [ "$SIZE_MB" -le "$SRC_MB" ]; then
  echo "ERROR: SYSTEM_SIZE_MB=$SIZE_MB must be greater than the source size ($SRC_MB MiB); growing only"
  exit 1
fi
echo "source: $SRC ($SRC_BYTES B)"
echo "output: $OUT (${SIZE_MB} MiB)"
cp --sparse=always "$SRC" "$OUT"
truncate -s "${SIZE_MB}M" "$OUT"
resize2fs "$OUT"
e2fsck -fn "$OUT"
LBL=$(dumpe2fs -h "$OUT" 2>/dev/null | awk '/^Filesystem volume name:/{print $4}')
[ "$LBL" = "ubuntu-root" ] || { echo "ERROR: unexpected filesystem label (got: $LBL)"; exit 1; }
echo "OK $OUT"
stat -c 'size: %s B' "$OUT"
sha256sum "$OUT"
echo "Flash target (internal storage): fastboot flash userdata $OUT"
