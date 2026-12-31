# Estrategia del port — Ubuntu 22.04 en borag con kernel vendor

## Decisión principal

**Kernel vendor 4.19.191, nada de mainline.** El teléfono ya tiene probado en hardware ese kernel (rescate 4.19 / CosmicKernel) con `lk_a` (CosmicLK) intacta. El port reutiliza ese kernel y su DTB stock tal cual; solo cambia el ramdisk del `boot.img` por un initramfs Ubuntu.

Alternativa descartada explícitamente: kernel mainline 7.3.10 (el de los diagnósticos `diag*` de este proyecto). Funciona para experimentar, pero es otro proyecto y aquí no se usa.

## Por qué microSD y no `super`/`/data`

- `/data` está cifrado (FBE + metadata encryption) y atado a Android vía TEE/KeyMint; no es un destino directo para un rootfs ext4 sin destruir Android.
- `super` (particiones dinámicas Android) implica reempaquetar `system`/`vendor`/`product` y tocar el flujo de arranque de Android (early mount, AVB, `vbmeta`): superficie de brick mucho mayor.
- La ranura microSD (`mmc1`, HS200/SDR104 en el DTS stock) da una partición ext4 plana, etiquetable como `ubuntu-root`, reversible quitando la tarjeta y reflasheando el rescate. Es el camino v1 de menor riesgo.
- v2 podrá mover el rootfs a una partición `userdata` formateada (con autorización expresa, es destructivo) o a una imagen dentro de `super`.

## Arranque (boot v2 de vendor)

- Formato Android boot v2, página 2048, header 1660 B, tabla DTB con magic `0xd7b7ab1e` — idéntico al `boot.img` stock.
- `scripts/make_boot.py` parte del `boot.img` stock, conserva kernel (stock o Cosmic indicado) y tabla DTB **byte a byte**, sustituye el ramdisk por el initramfs y recalcula el campo `id` (SHA1 de secciones). El propio script verifica su algoritmo reproduciendo el `id` del boot stock original antes de escribir nada.
- Cmdline: se conserva el stock (`bootopt=64S3,32N2,64N2 buildvariant=user`, LK antepone sus defaults) y se añade `root=LABEL=ubuntu-root rootwait rw console=ttyS0,115200n8` más `ramoops.*` con el layout ya validado del rescate (`0x47c90000`, tamaño `0xe0000`) para poder capturar un pstore si la primera prueba falla. El kernel stock no tiene `CONFIG_VT` (no hay `tty0` ni `fbcon`; la consola es serie). Sin flags Android de modo: el init ya no es el de Android, así que `force_normal_boot` y similares no aplican ni se incluyen.
- `dtbo_a`: para la prueba se flashea el **no-op de 8 MiB** ya usado por los diagnósticos (LK aplica siempre el overlay de `dtbo_a`; el DTB stock lleva `__symbols__`, el merge verificado cabe en 512 KiB). Volver a Android = `dtbo_a` stock.

## Initramfs

BusyBox estático (del paquete `busybox-static` de jammy) + script `/init` propio:

1. Monta `/proc`, `/sys` y `/dev`: el kernel stock NO trae `CONFIG_DEVTMPFS` (ni `CONFIG_VT`), así que se monta `tmpfs` en `/dev` y se puebla con `mdev -s` más `mknod` de respaldo (consolas, `mmcblk*`, `sd*`).
2. Espera hasta 30 s a que aparezca un dispositivo con `LABEL=ubuntu-root` (lee la magia y la etiqueta ext4 con `dd`/`od`, porque el `busybox-static` de jammy no trae applet `blkid`, en `mmcblk*`/`sd*`).
3. Lo monta en `/newroot`, mueve mounts y hace `switch_root` a `/sbin/init` (systemd).
4. Si no encuentra raíz, deja una shell de rescate en consola con instrucciones (sin reiniciar en bucle) (stdin/stdout/err sobre `/dev/console`; el aviso del kernel 'unable to open an initial console' es inocuo en este esquema).

Todo el hardware crítico (eMMC/msdc, SD, ext4, DRM/FB, USB, serie 8250) está `=y` en la config stock, así que el initramfs no necesita módulos para montar la raíz.

## Rootfs

- Base: `ubuntu-base-22.04.5-base-arm64.tar.gz` oficial (SHA-256 verificado contra `SHA256SUMS` de Canonical). Ojo: ubuntu-base **no trae systemd** (solo 101 paquetes); por eso el builder añade el cierre jammy arm64 `systemd udev dbus sudo iproute2 iputils-ping kmod wpasupplicant openssh-server busybox-static ca-certificates libpam-systemd systemd-timesyncd` descargado de `ports.ubuntu.com` y extraído con `dpkg-deb -x` (sin chroot ni root: `fakeroot` preserva dueños/permisos dentro de la sesión de ensamblado y `mkfs.ext4 -d` los escribe en la imagen).
- Servicios habilitados: `systemd-networkd`, `systemd-resolved`, `systemd-timesyncd`, `ssh`, `serial-getty@ttyS0` (sin VT no hay getty de consola gráfica), `wpa_supplicant@wlan0` y `borag-modules`.
- Usuarios: `ubuntu` (uid 1000, contraseña de primera prueba `ubuntu`, en grupo sudo) creada a mano en `/etc/passwd`+`/etc/shadow`; los usuarios de sistema los crea `systemd-sysusers` en el primer arranque desde `/usr/lib/sysusers.d` (basic, dbus, systemd-network, systemd-resolve, systemd-timesync, systemd-journal); los postinst de los `.deb` no se ejecutaron en el ensamblado. Root bloqueado.
- Módulos y firmware vendor: se copian del dump local (`vendor/lib/modules/*.ko`, `vendor/firmware/*`) en tiempo de compilación; **no se versionan** en este repo (blobs de Motorola). Un servicio `borag-modules.service` carga en orden `mt6357-accdet`, `wmt_drv`, `connfem`, `wmt_chrdev_wifi`, `wlan_drv_gen4m`, `bt_drv_connac1x`, `gps_drv`, `fmradio_drv_mt6631` (orden de `modules.load` stock) al arrancar.
- Sin empaquetado de módulos del kernel: la config stock solo trae 11 opciones `=m` y ninguna es necesaria para arrancar Ubuntu en la SD (CCCI/módem queda fuera de v1).

## Matriz de hardware (esperado con kernel vendor)

| Pieza | Estado esperado v1 | Nota |
|---|---|---|
| eMMC / SD (msdc) | OK (`=y`) | La SD es la raíz; la eMMC no se toca |
| Pantalla DSI + FB/DRM | Debería funcionar (`=y`, panel BOE/ICNL del DTB stock) | sin CONFIG_VT no hay fbcon ni tty0; panel solo via DRM/fbdev desde usuariospace (v1 sin GUI) |
| Táctil focaltech | Probable (`=y` en stock) | Firmware `.ini`/`.bin` copiado al rootfs |
| Serie / consola | OK (8250 + earlycon de LK) | solo ttyS0 a 115200n8 (tty0 no existe sin VT) |
| USB gadget | `=y` (musb/dwc) | Sin gadget configurado en v1 rootfs (pendiente) |
| Wi-Fi MT6631 (gen4m) | Tras cargar módulos + firmware stock | `wpa_supplicant` + networkd incluidos |
| BT / GPS / FM | Módulos incluidos, sin stack en v1 | `bt_drv_connac1x`, `gps_drv`, `fmradio` cargan; uso posterior |
| Módem (CCCI) | Fuera de v1 | Requiere stack Android/ril completo |
| Cámara, audio, sensores | Del kernel, sin usuariospace v1 | Pendiente de trabajo por subsistema |

## Seguridad operativa (reglas duras del proyecto)

- Nunca flashear `lk_a` ni preloader. Solo `boot_a` (y `dtbo_a` no-op en la prueba), tras mostrar el plan y con OK del usuario.
- Nunca formatear `/data` ni aceptar el formateo que pida un recovery mainline.
- Al terminar cada sesión de hardware, el teléfono queda en el **rescate 4.19 funcional** (`boot_a` = rescue3, `dtbo_a` stock).
- `install/flash_boot.sh` exige `--yes` explícito y verifica producto `borag`, slot `_a` y SHA-256 esperado antes de escribir nada; deja el equipo en fastboot sin auto-boot (LK decide con Power físico).

## Riesgos conocidos de la primera prueba

1. systemd 249 (jammy) sobre kernel vendor 4.19 con config Android (cgroups v1 de Android): puede necesitar `systemd.unified_cgroup_hierarchy` o ajustes; el pstore de ramoops está cableado para diagnosticarlo.
2. El orden de boots de red Wi-Fi depende de módulos vendor con vermagic stock: por eso el kernel por defecto es el **stock**, no el Cosmic (el Cosmic es ABI-compatible verificado, pero el stock elimina una variable).
3. Sin devtmpfs, `/dev` lo puebla el initramfs (`mdev -s` + `mknod`) y `switch_root` mueve ese `/dev` a `/newroot`; udev en el rootfs no crea nodos: vigilar que `ttyS0` y `mmcblk*` existan tras `switch_root`.
4. Sin USB gadget en v1, la primera vía de acceso es la consola serie ttyS0 (sin VT no hay login en pantalla); WiFi pendiente de credenciales en la SD.
5. `CONFIG_FHANDLE`: el kernel stock lo trae desactivado y systemd lo recomienda; systemd 249 degrada por fallbacks conocidos (statx/fdinfo) a avisos, pero hay que vigilar el primer arranque en ramoops/pstore por si mounts/udevd fallan; si fallaran, comprobar primero si el Cosmic disponible trae `CONFIG_FHANDLE=y` antes de plantear cambiar de kernel.
