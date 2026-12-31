#!/bin/bash
# Flashea SOLO boot_a (opcionalmente dtbo_a no-op) en el PC remoto. Nunca lk_a/preloader.
# Se ejecuta en el PC que tiene el telefono en fastboot (CosmicLK). Deja el equipo en
# fastboot sin auto-boot: arranca el humano con Power fisico (ruta NORMAL de LK).
# Uso: install/flash_boot.sh --img work/borag-ubuntu-boot.img --yes [--noop-dtbo RUTA]
set -eu
IMG=""
YES=""
NOOP=""
while [ $# -gt 0 ]; do
  case "${1:-}" in
    --img) IMG="${2:-}"; shift 2 ;;
    --noop-dtbo) NOOP="${2:-}"; shift 2 ;;
    --yes) YES=SI; shift ;;
    *) echo "argumento desconocido: ${1:-}"; exit 1 ;;
  esac
done
EXPECT_SHA256="${EXPECT_SHA256:-}"
if [ -z "$IMG" ] || [ ! -f "$IMG" ]; then echo "ERROR: falta --img valido"; exit 1; fi
case "$IMG" in *lk*|*preloader*) echo "ERROR: imagen sospechosa de bootloader, abortando"; exit 1 ;; esac
SHA=$(sha256sum "$IMG" | awk '{print $1}')
echo "PLAN: flashear boot_a con $IMG (sha256 $SHA)"
if [ -n "$NOOP" ]; then echo "PLAN: dtbo_a no-op desde $NOOP (debe medir 8388608 B)"; fi
echo "PLAN: NO se toca lk_a ni preloader; el telefono queda en fastboot sin reboot automatico."
if [ "$YES" != "SI" ]; then echo "Sin --yes no se flashea nada. Revisa el plan y repite con --yes."; exit 1; fi
if [ -n "$EXPECT_SHA256" ] && [ "$EXPECT_SHA256" != "$SHA" ]; then echo "ERROR: el sha256 no coincide con EXPECT_SHA256=$EXPECT_SHA256"; exit 1; fi
fastboot devices | grep -q . || { echo "ERROR: sin dispositivo fastboot visible"; exit 1; }
PROD=$(fastboot getvar product 2>&1 | awk '/^product:/{print $2}' | tr -d '\r')
SLOT=$(fastboot getvar current-slot 2>&1 | awk '/^current-slot:/{print $2}' | tr -d '\r')
echo "product=$PROD current-slot=$SLOT"
[ "$PROD" = "borag" ] || { echo "ERROR: product no es borag, abortando"; exit 1; }
[ "$SLOT" = "a" ] || { echo "ERROR: slot activo no es a, abortando (este port usa boot_a)"; exit 1; }
if [ -n "$NOOP" ]; then
  SZ=$(stat -c %s "$NOOP")
  [ "$SZ" = "8388608" ] || { echo "ERROR: el dtbo no-op debe medir 8388608 B y mide $SZ"; exit 1; }
  fastboot flash dtbo_a "$NOOP"
fi
fastboot flash boot_a "$IMG"
echo "FLASH OK. El telefono sigue en fastboot: pulsa Power UNA vez (sin Vol) para que LK decida el arranque NORMAL."
echo "Si algo va mal: entra en fastboot con Vol+ al arrancar y ejecuta install/restore_rescue3.sh"
