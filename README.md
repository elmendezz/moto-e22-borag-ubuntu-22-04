# Ubuntu 22.04 en Motorola Moto E22 (borag) — port v1

Port de **Ubuntu 22.04.5 LTS (Jammy, arm64)** para el **Motorola Moto E22 (`borag`, MediaTek MT6765)** usando el **kernel vendor 4.19.191 de Android** (stock de Motorola / Cosmic). No se usa ningún kernel mainline en este port.

## Idea de la v1 (segura y reversible)

- Kernel: el **stock de borag** (`Image.gz` extraído del `boot.img` stock) o, opcionalmente, el **Cosmic** 4.19.191 ya compilado y probado en este equipo. Ambos traen pantalla, táctil, eMMC, USB y DRM integrados (`=y`); solo la conectividad (Wi-Fi/BT/GPS/FM) va como módulo vendor.
- DTB: el **stock**, byte a byte (la tabla DT del `boot.img` stock no se toca).
- Ramdisk: initramfs propio con BusyBox que busca la partición `LABEL=ubuntu-root`, la monta y hace `switch_root` a Ubuntu.
- Rootfs: ext4 etiquetado `ubuntu-root` en una **tarjeta microSD** (partición 1). No se toca `/data` cifrado de Android ni la partición `super`: Ubuntu y Android conviven y volver a Android es reflashear el rescate en `boot_a`.
- Módulos vendor de conectividad (`wmt_drv`, `wlan_drv_gen4m`, `bt_drv_connac1x`, etc.) y firmware stock se copian desde el dump del teléfono al rootfs durante la compilación (no van en este repo).

## Estado

- Artefactos generados y verificados **offline** (boot v2 reproducible, rootfs ext4): ver `BUILD_INFO.md`.
- **Pendiente de prueba en hardware**: flashear `boot_a` requiere revisión del plan con el usuario (nunca `lk_a` ni preloader) y deja siempre el rescate 4.19 funcional al terminar.
- Red: `systemd-networkd` + `wpasupplicant` incluidos; Wi-Fi depende de cargar `wmt_drv` + `wlan_drv_gen4m` y del firmware `WIFI_RAM_CODE_*` stock.
- Sin módem/telefonía en v1 (CCCI es módulo y queda fuera de alcance inicial).

## Compilar

Requisitos: WSL Ubuntu con `python3`, `curl`, `tar`, `dpkg-deb`, `fakeroot`, `mkfs.ext4`, `cpio`, `openssl`, `ssh-keygen` y `apt-get`/`apt-cache`. No hace falta root ni qemu (el rootfs arm64 se ensambla extrayendo `.deb`, sin chroot).

```sh
git clone https://github.com/elmendezz/moto-e22-borag-ubuntu-22-04
cd moto-e22-borag-ubuntu-22-04
# 1) Rootfs Ubuntu 22.04.5 arm64 (descarga ubuntu-base + cierre de paquetes)
scripts/build_rootfs.sh
# 2) Initramfs (BusyBox) desde el busybox-static ya descargado
scripts/build_initramfs.sh
# 3) Boot de vendor v2: kernel stock (o Cosmic con --kernel) + initramfs + DTB stock
python3 scripts/make_boot.py --stock-boot /ruta/boot.img --ramdisk work/initramfs.cpio.gz --out work/borag-ubuntu-boot.img
```

Variables útiles: `BORAG_DUMP` (dump con `vendor/firmware` y `vendor/lib/modules`, por defecto `~/borag-dump-cache` en WSL) y `WORKDIR` (directorio de trabajo de los builders, por defecto `work/`).

## Instalar (resumen)

1. microSD con el rootfs: `install/make_sd.sh /dev/sdX` (¡borra esa tarjeta!).
2. Boot: en el PC remoto con el teléfono en fastboot de CosmicLK, `install/flash_boot.sh --yes --img work/borag-ubuntu-boot.img` flashea **solo `boot_a`** (y `dtbo_a` no-op si se pide) y deja el teléfono en fastboot sin auto-arrancar.
3. Para volver a Android: `install/restore_rescue3.sh` (rescate 4.19 + `dtbo_a` stock).

Detalle completo, matriz de hardware y riesgos: `docs/ESTRATEGIA.md`.

## Credenciales de la v1 (solo para la primera prueba)

- Usuario `ubuntu` / contraseña `ubuntu` (con sudo). **Cámbiala al primer login.**
- Root bloqueado (sin contraseña); entra con `ubuntu` y usa `sudo`.

## Kernel (vendor, sin mainline)

Ver `kernel/README.md`: fuente stock de Motorola (`kernel-mtk`, tag del firmware) y, como opción ya compilada en este proyecto, el repo `elmendezz/Kernel-Cosmic-Borag`. Este repo no contiene código mainline.
