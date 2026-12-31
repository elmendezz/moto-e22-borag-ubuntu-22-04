#!/bin/bash
# Back to Android: flashes the 4.19 rescue (rescue3, ramoops 0x47c90000) + stock dtbo
# on the remote PC and verifies boot_completed. Only boot_a/dtbo_a, never lk_a/preloader.
# NOTE: this script never formats userdata. If Ubuntu was flashed to the internal
# userdata partition (system.img), Android will need a userdata format
# (factory reset from recovery) before it can boot again; the script warns about it.
# Usage (on the remote PC): install/restore_rescue3.sh [--yes]
set -eu
RESCUE=$HOME/borag-diag2/borag-boot-419-rescue3-47c90000.img
DTBO=""
for c in $HOME/borag-diag1-backup/dtbo_a.img $HOME/borag-diag1-backup/dtbo-stock.img $HOME/borag-diag1/dtbo-stock.img; do
  if [ -f "$c" ]; then DTBO=$c; break; fi
done
EXP_RESCUE=90887c8c0500cf3b4305fa78f93b803f5214864ac904052ff745f6d4f3759218
EXP_DTBO=e1a3f6fb
echo "PLAN: boot_a <- rescue3 ($RESCUE), dtbo_a <- stock ($DTBO)"
[ -f "$RESCUE" ] || { echo "ERROR: rescue image not found at $RESCUE"; exit 1; }
[ -n "$DTBO" ] || { echo "ERROR: expected stock dtbo not found"; exit 1; }
sha256sum "$RESCUE" | grep -q "^$EXP_RESCUE" || { echo "ERROR: unexpected rescue sha256"; exit 1; }
sha256sum "$DTBO" | grep -q "^$EXP_DTBO" || { echo "ERROR: unexpected dtbo sha256"; exit 1; }
if [ "${1:-}" != "--yes" ]; then echo "Nothing is flashed without --yes. Repeat with --yes if the plan is correct."; exit 1; fi
fastboot devices | grep -q . || { echo "ERROR: no fastboot visible (enter with Vol+ from power-on)"; exit 1; }
PROD=$(fastboot getvar product 2>&1 | awk '/^product:/{print $2}' | tr -d '\r')
SLOT=$(fastboot getvar current-slot 2>&1 | awk '/^current-slot:/{print $2}' | tr -d '\r')
echo "product=$PROD current-slot=$SLOT"
[ "$PROD" = "borag" ] || { echo "ERROR: product is not borag"; exit 1; }
[ "$SLOT" = "a" ] || { echo "ERROR: active slot is not a; aborting (this port uses boot_a)"; exit 1; }
PTYPE=$(fastboot getvar partition-type:userdata 2>&1 | awk '/^partition-type:userdata:/{print $2}' | tr -d '\r' || true)
if [ -n "${PTYPE:-}" ]; then
  echo "userdata partition-type: $PTYPE"
  case "$PTYPE" in
    ext4)
      echo "WARNING: userdata is ext4 (Ubuntu system.img): Android will NOT boot on it as-is."
      echo "WARNING: after this restore, format userdata (factory reset from recovery) before first Android boot."
      ;;
  esac
fi
fastboot flash dtbo_a "$DTBO"
fastboot flash boot_a "$RESCUE"
fastboot reboot
echo "waiting for rescue3 adb (up to 240 s)..."
adb wait-for-device
t=0
while [ $t -lt 240 ]; do
  BC=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n')
  if [ "$BC" = "1" ]; then echo "RESCUE3 UP: boot_completed=1"; adb shell uname -a; exit 0; fi
  sleep 3
  t=$((t + 3))
done
echo "ERROR: the rescue did not finish booting in 240 s; check the screen/adb by hand"
echo "Hint: if userdata holds the Ubuntu system.img, a factory reset (userdata format) is needed first."
exit 1
