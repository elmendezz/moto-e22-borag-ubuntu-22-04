#!/bin/bash
# Builds work/initramfs.cpio.gz with busybox-static (from the already downloaded closure) + init.
# Usage: scripts/build_initramfs.sh   (variables: WORKDIR, BUSYBOX_BIN)
set -euo pipefail
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
WORK="${WORKDIR:-$ROOT/work}"
case "$WORK" in /*) ;; *) WORK="$ROOT/$WORK" ;; esac
OUT=$WORK/initramfs.cpio.gz
STAGE=$WORK/initramfs-stage
rm -rf "$STAGE"
mkdir -p "$STAGE/bin" "$STAGE/sbin" "$STAGE/proc" "$STAGE/sys" "$STAGE/dev" "$STAGE/newroot"
BB="${BUSYBOX_BIN:-}"
if [ -z "$BB" ]; then
  cand=$(ls "$WORK"/debs/busybox-static_*.deb 2>/dev/null | head -n 1 || true)
  if [ -n "$cand" ]; then
    rm -rf "$WORK/busybox-extract"
    mkdir -p "$WORK/busybox-extract"
    dpkg-deb -x "$cand" "$WORK/busybox-extract"
    BB=$WORK/busybox-extract/bin/busybox
  fi
fi
if [ -z "$BB" ] || [ ! -f "$BB" ]; then
  echo "ERROR: busybox-static binary not found in $WORK/debs (run build_rootfs.sh first)"
  exit 1
fi
echo "busybox: $BB"
file "$BB" | grep -i static || echo "WARNING: busybox may not be static"
cp "$BB" "$STAGE/bin/busybox"
chmod 755 "$STAGE/bin/busybox"
(
  cd "$STAGE/bin"
  for app in sh mount umount sleep echo mkdir mknod cat ls dd tr od mdev switch_root; do ln -sf busybox "$app"; done
)
cp "$ROOT/initramfs/init" "$STAGE/init"
chmod 755 "$STAGE/init"
(
  cd "$STAGE"
  find . -print0 | cpio --null -o -H newc --owner root:root 2>/dev/null | gzip -9 > "$OUT"
)
echo "OK $OUT"
ls -lh "$OUT"
