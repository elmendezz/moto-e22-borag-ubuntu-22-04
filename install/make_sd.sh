#!/bin/bash
# Escribe el rootfs en una microSD: GPT + particion ext4 LABEL=ubuntu-root.
# DESTRUCTIVO para la tarjeta indicada. Exige CONFIRM_BORRAR_SD=SI en el entorno.
# Uso: CONFIRM_BORRAR_SD=SI install/make_sd.sh /dev/sdX [work/ubuntu-rootfs.img]
set -eu
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
DEV="${1:-}"
IMG="${2:-$ROOT/work/ubuntu-rootfs.img}"
if [ -z "$DEV" ] || [ ! -b "$DEV" ]; then echo "ERROR: $DEV no es un dispositivo de bloque"; exit 1; fi
if [ "${CONFIRM_BORRAR_SD:-}" != "SI" ]; then
  echo "POST: se borrara TODO el contenido de $DEV y se escribira $IMG como LABEL=ubuntu-root."
  echo "Repite con: CONFIRM_BORRAR_SD=SI install/make_sd.sh $DEV $IMG"
  exit 1
fi
if [ ! -f "$IMG" ]; then echo "ERROR: no existe la imagen $IMG"; exit 1; fi
IMG_SZ=$(stat -c %s "$IMG")
if [ "$IMG_SZ" -lt 1048576 ]; then echo "ERROR: la imagen $IMG es demasiado pequena ($IMG_SZ B)"; exit 1; fi
DEVSZ=$(blockdev --getsize64 "$DEV" 2>/dev/null || echo 0)
if [ "$DEVSZ" -gt 0 ] && [ "$IMG_SZ" -gt "$DEVSZ" ]; then echo "ERROR: la imagen ($IMG_SZ B) no cabe en $DEV ($DEVSZ B)"; exit 1; fi
echo "Imagen a volcar: $IMG ($IMG_SZ B)"
for p in "$DEV" "$DEV"*; do
  [ -b "$p" ] || continue
  if findmnt -n -o SOURCE "$p" >/dev/null 2>&1 || lsblk -n -o MOUNTPOINTS "$p" 2>/dev/null | grep -q '[^[:space:]]'; then
    echo "ERROR: $p parece montado; desmontala primero"; exit 1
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
# La imagen ya lleva la etiqueta; se vuelca tal cual sobre la particion
dd if="$IMG" of="$PART" bs=4M status=progress conv=fsync
sync
echo "OK: $PART contiene ubuntu-rootfs.img (ext4, LABEL=ubuntu-root)"
blkid "$PART" || true
