#!/bin/bash
# Internal-storage install (NO microSD): flashes system.img RAW to the
# `userdata` partition and the Ubuntu boot to boot_a. Never lk_a/preloader/super.
#
# DESTRUCTIVE: writing userdata erases the Android userdata contents.
# Returning to Android afterwards requires reformatting userdata
# (factory reset from recovery). This script never formats anything itself;
# it only refuses to run without BOTH --yes and CONFIRM_WRITE_USERDATA=SI.
#
# Runs on the PC that has the phone in fastboot (CosmicLK) and leaves the
# phone in fastboot without auto-boot (physical Power boots it).
#
# Usage:
#   CONFIRM_WRITE_USERDATA=SI install/flash_internal.sh --yes \
#     --img work/system.img --boot-img work/borag-ubuntu-boot.img [--noop-dtbo PATH]
set -eu
IMG=""
BOOT=""
YES=""
NOOP=""
while [ $# -gt 0 ]; do
  case "${1:-}" in
    --img) IMG="${2:-}"; shift 2 ;;
    --boot-img) BOOT="${2:-}"; shift 2 ;;
    --noop-dtbo) NOOP="${2:-}"; shift 2 ;;
    --yes) YES=SI; shift ;;
    *) echo "unknown argument: ${1:-}"; exit 1 ;;
  esac
done
if [ -z "$IMG" ] || [ ! -f "$IMG" ]; then echo "ERROR: valid --img (system.img) missing"; exit 1; fi
if [ -z "$BOOT" ] || [ ! -f "$BOOT" ]; then echo "ERROR: valid --boot-img (Ubuntu boot.img) missing"; exit 1; fi
case "$IMG $BOOT" in *lk_*|*lk.*|*preloader*) echo "ERROR: suspicious bootloader image, aborting"; exit 1 ;; esac
SHA=$(sha256sum "$IMG" | awk '{print $1}')
BSHA=$(sha256sum "$BOOT" | awk '{print $1}')
SZ=$(stat -c %s "$IMG")
echo "PLAN: flash userdata with $IMG (sha256 $SHA, $SZ B)"
echo "PLAN: flash boot_a with $BOOT (sha256 $BSHA)"
if [ -n "$NOOP" ]; then echo "PLAN: dtbo_a no-op from $NOOP (must be 8388608 B)"; fi
echo "PLAN: lk_a, preloader and super are NOT touched; the phone stays in fastboot, no automatic reboot."
echo "WARNING: userdata contents (Android data) will be ERASED by the system.img below."
echo "WARNING: coming back to Android later needs a userdata format (factory reset)."
if [ "$YES" != "SI" ]; then echo "Nothing is flashed without --yes. Review the plan and repeat with --yes."; exit 1; fi
if [ "${CONFIRM_WRITE_USERDATA:-}" != "SI" ]; then
  echo "Refusing: CONFIRM_WRITE_USERDATA=SI is required to write the internal userdata partition."
  echo "Repeat with: CONFIRM_WRITE_USERDATA=SI install/flash_internal.sh --yes --img $IMG --boot-img $BOOT"
  exit 1
fi
EXPECT_SHA256="${EXPECT_SHA256:-}"
if [ -n "$EXPECT_SHA256" ] && [ "$EXPECT_SHA256" != "$SHA" ]; then echo "ERROR: system.img sha256 does not match EXPECT_SHA256=$EXPECT_SHA256"; exit 1; fi
EXPECT_BOOT_SHA256="${EXPECT_BOOT_SHA256:-}"
if [ -n "$EXPECT_BOOT_SHA256" ] && [ "$EXPECT_BOOT_SHA256" != "$BSHA" ]; then echo "ERROR: boot sha256 does not match EXPECT_BOOT_SHA256=$EXPECT_BOOT_SHA256"; exit 1; fi
fastboot devices | grep -q . || { echo "ERROR: no fastboot device visible"; exit 1; }
PROD=$(fastboot getvar product 2>&1 | awk '/^product:/{print $2}' | tr -d '\r')
SLOT=$(fastboot getvar current-slot 2>&1 | awk '/^current-slot:/{print $2}' | tr -d '\r')
echo "product=$PROD current-slot=$SLOT"
[ "$PROD" = "borag" ] || { echo "ERROR: product is not borag, aborting"; exit 1; }
[ "$SLOT" = "a" ] || { echo "ERROR: active slot is not a, aborting (this port uses boot_a/userdata)"; exit 1; }
# Optional capacity check when the bootloader reports the userdata size (hex bytes).
PSZ=$(fastboot getvar partition-size:userdata 2>&1 | awk '/^partition-size:userdata:/{print $2}' | tr -d '\r' || true)
case "${PSZ:-}" in
  0x*)
    PSZ_DEC=$(printf '%d' "$PSZ")
    echo "userdata partition-size: $PSZ_DEC B"
    [ "$SZ" -le "$PSZ_DEC" ] || { echo "ERROR: system.img ($SZ B) does not fit in userdata ($PSZ_DEC B)"; exit 1; }
    ;;
  ''|FAILED*) echo "WARNING: could not read partition-size:userdata, skipping the capacity check"; ;;
  *) echo "WARNING: unexpected partition-size:userdata value '$PSZ', skipping the capacity check"; ;;
esac
if [ -n "$NOOP" ]; then
  NSZ=$(stat -c %s "$NOOP")
  [ "$NSZ" = "8388608" ] || { echo "ERROR: the dtbo no-op must be 8388608 B, it is $NSZ"; exit 1; }
  fastboot flash dtbo_a "$NOOP"
fi
fastboot flash userdata "$IMG"
fastboot flash boot_a "$BOOT"
echo "FLASH OK. The phone stays in fastboot: press Power ONCE (no Vol) so LK decides the NORMAL boot."
echo "Ubuntu should come up from the internal userdata partition (LABEL=ubuntu-root)."
echo "Back to Android: install/restore_rescue3.sh, then format userdata (factory reset) in recovery."
