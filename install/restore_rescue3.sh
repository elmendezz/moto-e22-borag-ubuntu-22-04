#!/bin/bash
# Vuelta a Android: flashea el rescate 4.19 (rescue3, ramoops 0x47c90000) + dtbo stock
# en el PC remoto y verifica boot_completed. Solo boot_a/dtbo_a, nunca lk_a/preloader.
# Uso (en el PC remoto): install/restore_rescue3.sh [--yes]
set -eu
RESCUE=$HOME/borag-diag2/borag-boot-419-rescue3-47c90000.img
DTBO=""
for c in $HOME/borag-diag1-backup/dtbo_a.img $HOME/borag-diag1-backup/dtbo-stock.img $HOME/borag-diag1/dtbo-stock.img; do
  if [ -f "$c" ]; then DTBO=$c; break; fi
done
EXP_RESCUE=90887c8c0500cf3b4305fa78f93b803f5214864ac904052ff745f6d4f3759218
EXP_DTBO=e1a3f6fb
echo "PLAN: boot_a <- rescue3 ($RESCUE), dtbo_a <- stock ($DTBO)"
[ -f "$RESCUE" ] || { echo "ERROR: no existe el rescate en $RESCUE"; exit 1; }
[ -n "$DTBO" ] || { echo "ERROR: no encuentro el dtbo stock esperado"; exit 1; }
sha256sum "$RESCUE" | grep -q "^$EXP_RESCUE" || { echo "ERROR: sha256 del rescate inesperado"; exit 1; }
sha256sum "$DTBO" | grep -q "^$EXP_DTBO" || { echo "ERROR: sha256 del dtbo stock inesperado"; exit 1; }
if [ "${1:-}" != "--yes" ]; then echo "Sin --yes no se flashea. Repite con --yes si el plan es correcto."; exit 1; fi
fastboot devices | grep -q . || { echo "ERROR: sin fastboot visible (entra con Vol+ desde el encendido)"; exit 1; }
PROD=$(fastboot getvar product 2>&1 | awk '/^product:/{print $2}' | tr -d '\r')
SLOT=$(fastboot getvar current-slot 2>&1 | awk '/^current-slot:/{print $2}' | tr -d '\r')
echo "product=$PROD current-slot=$SLOT"
[ "$PROD" = "borag" ] || { echo "ERROR: product no es borag"; exit 1; }
[ "$SLOT" = "a" ] || { echo "ERROR: slot activo no es a; abortando (este port usa boot_a)"; exit 1; }
fastboot flash dtbo_a "$DTBO"
fastboot flash boot_a "$RESCUE"
fastboot reboot
echo "esperando adb del rescue3 (hasta 240 s)..."
adb wait-for-device
t=0
while [ $t -lt 240 ]; do
  BC=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n')
  if [ "$BC" = "1" ]; then echo "RESCUE3 UP: boot_completed=1"; adb shell uname -a; exit 0; fi
  sleep 3
  t=$((t + 3))
done
echo "ERROR: el rescate no termino de arrancar en 240 s; revisa pantalla/adb a mano"
exit 1
