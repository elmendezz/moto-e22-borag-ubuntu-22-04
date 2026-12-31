#!/bin/bash
# Flashes ONLY boot_a (optionally the dtbo_a no-op) on the remote PC. Never lk_a/preloader.
# Runs on the PC that has the phone in fastboot (CosmicLK). Leaves the phone in
# fastboot without auto-boot: a human boots it with the physical Power button (LK NORMAL path).
# Usage: install/flash_boot.sh --img work/borag-ubuntu-boot.img --yes [--noop-dtbo PATH]
set -eu
IMG=""
YES=""
NOOP=""
while [ $# -gt 0 ]; do
  case "${1:-}" in
    --img) IMG="${2:-}"; shift 2 ;;
    --noop-dtbo) NOOP="${2:-}"; shift 2 ;;
    --yes) YES=SI; shift ;;
    *) echo "unknown argument: ${1:-}"; exit 1 ;;
  esac
done
EXPECT_SHA256="${EXPECT_SHA256:-}"
if [ -z "$IMG" ] || [ ! -f "$IMG" ]; then echo "ERROR: valid --img missing"; exit 1; fi
case "$IMG" in *lk*|*preloader*) echo "ERROR: suspicious bootloader image, aborting"; exit 1 ;; esac
SHA=$(sha256sum "$IMG" | awk '{print $1}')
echo "PLAN: flash boot_a with $IMG (sha256 $SHA)"
if [ -n "$NOOP" ]; then echo "PLAN: dtbo_a no-op from $NOOP (must be 8388608 B)"; fi
echo "PLAN: lk_a and preloader are NOT touched; the phone stays in fastboot with no automatic reboot."
if [ "$YES" != "SI" ]; then echo "Nothing is flashed without --yes. Review the plan and repeat with --yes."; exit 1; fi
if [ -n "$EXPECT_SHA256" ] && [ "$EXPECT_SHA256" != "$SHA" ]; then echo "ERROR: sha256 does not match EXPECT_SHA256=$EXPECT_SHA256"; exit 1; fi
fastboot devices | grep -q . || { echo "ERROR: no fastboot device visible"; exit 1; }
PROD=$(fastboot getvar product 2>&1 | awk '/^product:/{print $2}' | tr -d '\r')
SLOT=$(fastboot getvar current-slot 2>&1 | awk '/^current-slot:/{print $2}' | tr -d '\r')
echo "product=$PROD current-slot=$SLOT"
[ "$PROD" = "borag" ] || { echo "ERROR: product is not borag, aborting"; exit 1; }
[ "$SLOT" = "a" ] || { echo "ERROR: active slot is not a, aborting (this port uses boot_a)"; exit 1; }
if [ -n "$NOOP" ]; then
  SZ=$(stat -c %s "$NOOP")
  [ "$SZ" = "8388608" ] || { echo "ERROR: the dtbo no-op must be 8388608 B, it is $SZ"; exit 1; }
  fastboot flash dtbo_a "$NOOP"
fi
fastboot flash boot_a "$IMG"
echo "FLASH OK. The phone stays in fastboot: press Power ONCE (no Vol) so LK decides the NORMAL boot."
echo "If anything goes wrong: enter fastboot with Vol+ at power-on and run install/restore_rescue3.sh"
