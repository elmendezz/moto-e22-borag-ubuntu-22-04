#!/bin/sh
# Carga en el orden de modules.load stock los .ko vendor copiados al rootfs.
# Idempotente: si un modulo ya esta cargado, insmod falla y se ignora.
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
  insmod "$ko" 2>/dev/null || echo "borag-modules: $m no cargo (ya cargado o sin firmware aun)"
done
# Espera breve a que udev cree los nodos de wlan/bt
i=0
while [ $i -lt 10 ]; do
  if [ -e /sys/class/net/wlan0 ]; then break; fi
  sleep 0.5
  i=$((i + 1))
done
exit 0
