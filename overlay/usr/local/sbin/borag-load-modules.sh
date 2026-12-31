#!/bin/sh
# Loads the vendor .ko files copied into the rootfs, in stock modules.load order.
# Idempotent: if a module is already loaded, insmod fails and is ignored.
DIR=/usr/lib/modules/borag-vendor
[ -d "$DIR" ] || exit 0
ORDER="mt6357-accdet trace_mmstat bt_drv_connac1x wmt_drv connfem fmradio_drv_mt6631 gps_drv wmt_chrdev_wifi wlan_drv_gen4m fpsgo met"
if [ -f "$DIR/modules.load" ]; then
  ORDER=$(sed 's/\.ko$//' $DIR/modules.load | tr '\n' ' ')
fi
for m in $ORDER; do
  ko=$DIR/$m.ko
  [ -f "$ko" ] || ko=$DIR/${m}.ko
  [ -f "$ko" ] || continue
  insmod "$ko" 2>/dev/null || echo "borag-modules: $m did not load (already loaded or no firmware yet)"
done
# Brief wait for udev to create the wlan/bt nodes
i=0
while [ $i -lt 10 ]; do
  if [ -e /sys/class/net/wlan0 ]; then break; fi
  sleep 0.5
  i=$((i + 1))
done
exit 0
