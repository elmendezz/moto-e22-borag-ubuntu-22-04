# BUILD_INFO — Ubuntu 22.04 para Moto E22 (borag), kernel vendor

Port: Ubuntu 22.04 arm64 en microSD (ext4 LABEL=ubuntu-root) con boot v2 de
vendor: kernel stock 4.19.191 y tabla DTB stock byte a byte + initramfs propio.
Kernel mainline prohibido y no usado. Sin recompilar kernel.

Fecha de compilación: 2026-12-31 (WSL Ubuntu-24.04, usuario elmendezz)

## Comandos de compilación

    scripts/build_rootfs.sh
    scripts/build_initramfs.sh
    python3 scripts/make_boot.py --stock-boot ~/borag-ref/boot-stock.img --ramdisk work/initramfs.cpio.gz --out work/borag-ubuntu-boot.img

Sin sudo. La descarga del cierre arm64 (121 .deb) y la base Ubuntu ya estaban
en caché en ~/borag-ubuntu22-work y work/ enlaza a esa caché.

## Artefactos generados (no versionados en el repo)

- work/ubuntu-rootfs.img
  tamano: 947912704 B
  sha256: 959f708dbc030b7f1fd5a0fae7caa713e8807c78871dbe8c638cd680f41d2021
- work/ubuntu-rootfs.tar
  tamano: 140492800 B
  sha256: 31e85901b7877ea78d633177f542274131990c80f6ac1454c5b30bcc327c11bd
- work/initramfs.cpio.gz
  tamano: 966271 B
  sha256: 45ce889218c6f32893f8e746fc281cf8b81a9f01d5cf4629efca01ff3681289b
- work/borag-ubuntu-boot.img
  tamano: 13002752 B
  sha256: 9f2434114720cf18efe40915a26801d957fc7a90bcef70261f50c4382f2622d3

## Insumos de partida

- ubuntu-base-22.04.5-base-arm64.tar.gz
  sha256: 075d4abd2817a5023ab0a82f5cb314c5ec0aa64a9c0b40fd3154ca3bfdae979f (oficial)
- boot-stock.img (dump de particion 32 MiB, kernel + DTB stock)
  sha256: 0dd5ebd566213e1be959bbfea97f0d014392a8057f626405aff19598a3fd9a29
  Nota: el layout v2 termina en 24387584 B; el resto (9166848 B) es cola AVB
  (vbmeta AVB0 + footer AVBf) que make_boot.py ignora tras comprobarla.
  La salida generada NO lleva AVB/vbmeta.
- Kernel usado: el del boot stock (Linux version 4.19.191-g062abb82c9dd-dirty),
  tamano 11917987 B. Verificado byte a byte contra el stock tras la generación.

## Verificación offline ejecutada (2026-12-31)

- e2fsck -fn work/ubuntu-rootfs.img: sin errores
  (6788/57856 files, 45422/231424 blocks, 0.1% non-contiguous).
- dumpe2fs: volumen ubuntu-root.
- initramfs.cpio.gz (cpio -t): ./init, ./bin/busybox, sh, mount, umount,
  mknod, mkdir, cat, ls, dd, tr, od, mdev, sleep, echo, switch_root.
  Sin blkid (busybox-static de jammy no trae el applet).
- Boot generado (secciones releídas): kernel == stock, tabla DTB == stock
  (113828 B), stored_id == SHA1 de secciones recalculado.
- Cmdline del boot generado:
  bootopt=64S3,32N2,64N2 buildvariant=user root=LABEL=ubuntu-root rootwait rw
  console=ttyS0,115200n8 ramoops.mem_address=0x47c90000 ramoops.mem_size=0xe0000
  ramoops.record_size=0x1000 ramoops.console_size=0x40000
  ramoops.pmsg_size=0x10000 ramoops.ftrace_size=0x1000
  (un solo root=; consola serial ttyS0 porque el kernel stock no tiene CONFIG_VT).
- Imagen rootfs (debugfs): /etc/ssh/sshd_config modo 0600 presente,
  /etc/machine-id 33 B (32 hex + salto), fstab modo 0644 con raiz noatime y
  tmpfs /tmp size=256m, /var/tmp 01777, /run/sshd root:root 0755,
  wants con serial-getty@ttyS0.service (sin getty@ttyS0),
  journald.conf.d/borag.conf presente, timers apt/motd/e2scrub/dpkg enmascarados
  a /dev/null, wpa_supplicant-wlan0.conf modo 0600, usuario ubuntu en passwd.

## Correcciones aplicadas en esta compilación (sobre la auditoría previa)

- initramfs/init: el kernel stock no tiene CONFIG_DEVTMPFS ni el busybox applet
  blkid. Ahora usa mdev -s + mknod de respaldo (consola y bloques mmcblk con
  minors de CONFIG_MMC_BLOCK_MINORS=32) y lee la etiqueta ext4 con dd
  (magia en offset 1080, s_volume_name en offset 1144). stdin/stdout/err
  sobre /dev/console desde el arranque (`exec </dev/console >/dev/console 2>&1`)
  y /dev/sdc1 incluido en la lista de búsqueda.
- make_boot.py: acepta la cola AVB del dump de particion y consola
  console=ttyS0,115200n8 en vez de tty0; assert sobre extra_cmdline
  (hdr[608:1632]) sin root=/force_normal_boot/androidboot.mode.
- rootfs_assemble.sh: chmod -R go-w acotado a /etc, /usr/local y
  /usr/lib/systemd/system + chmod 0644 explicito a los ficheros del overlay
  (venian 0777 de drvfs), /var/tmp 1777, /run/sshd root:root 0755,
  copia la plantilla a /etc/ssh/sshd_config (0600), serial-getty@ttyS0 en vez
  de getty@ttyS0, machine-id de 16 bytes aleatorios (fichero de 33 B: 32 hex + salto), mascaras de timers inutiles
  (apt-daily, apt-daily-upgrade, motd-news, e2scrub_all, dpkg-db-backup;
  fstrim.timer se conserva).
- Overlay: journald volátil acotado (Storage=volatile, RuntimeMaxUse=16M),
  /tmp tmpfs con size=256m, plantilla wpa_supplicant-wlan0.conf.
- systemd-networkd-wait-online no está enlazado (sin retraso de arranque).
- Usuarios de sistema (systemd-*, messagebus) no están en passwd: los crea
  systemd-sysusers en el primer arranque (sysusers.d presente en la imagen).

## Limitaciones conocidas

- Arranque en hardware NO probado todavía: todo lo anterior es verificación
  offline. El flasheo es una fase posterior separada, solo boot_a, con
  restore_rescue3.sh como red de seguridad. No tocar /data ni super.
- La imagen de boot de salida no lleva footer/vbmeta AVB (igual que las
  imágenes Cosmic sin AVB que ya arrancaron en este equipo). Si el bootloader
  exigiera AVB en algún escenario, habría que revisar antes de flashear.
- Claves SSH de host generadas en tiempo de build y embebidas en la imagen:
  todas las instalaciones desde esta imagen comparten las mismas claves.
  Regenerarlas en el primer uso real expuesto.
- Credencial v1: usuario ubuntu / contraseña ubuntu (sudo). Root bloqueado.
  Cambiar antes de cualquier uso expuesto.
- WiFi: wpa_supplicant-wlan0.conf es una PLANTILLA (ssid BORAG_WIFI_SSID).
  Hay que editar ssid/psk en la microSD antes de que wlan0 pueda conectar.
  La primera vía de acceso prevista es la consola serial ttyS0.
- Sin bundle /etc/ssl/certs/ca-certificates.crt (postinst no ejecutado al
  extraer los .deb): HTTPS/TLS no disponible en v1. apt por http sí funciona
  si hay red.
- zram NO incluido: el kernel stock trae ZRAM=y pero en 4.19 usa num_devices=1
  por defecto; solo se valorará tras prueba en hardware.
- Kernel stock sin CONFIG_FHANDLE: systemd 249 degrada por fallbacks conocidos
  (statx/fdinfo) a avisos; vigilar el primer arranque en ramoops/pstore por si
  mounts/udevd fallan (ver docs/ESTRATEGIA.md).
- La shell de rescate del initramfs usa /dev/console en stdin/stdout/err; el
  aviso inicial del kernel 'unable to open an initial console' es inocuo.
- ld.so.cache heredado de la base sin ldconfig: inocuo (hay fallback).

## Siguiente paso previsto (fuera de esta compilación)

Preparar microSD con install/make_sd.sh, flashear solo boot_a con
install/flash_boot.sh --yes, arrancar y comprobar por ttyS0 que systemd llega
a login, sysusers crea los usuarios dinamicos y borag-modules carga los 11 .ko.
