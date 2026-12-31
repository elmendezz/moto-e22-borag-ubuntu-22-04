# Kernel de este port: vendor 4.19.191 (sin mainline)

Este port **no usa ningún kernel mainline**. El kernel es el vendor de Android del propio teléfono:

- **Fuente stock**: Motorola `kernel-mtk` (MotorolaMobilityLLC/kernel-mtk), base del firmware `MMI-SOVS32.121-56-47`, Linux 4.19.191.
- **Imagen usada por defecto**: la sección kernel del `boot.img` stock de borag (dump `SOVS32.121-21-3-f5f52`), extraída con `scripts/make_boot.py` sin tocarla (mismos bytes, mismo DTB stock).
- **Opción ya compilada en este proyecto**: el kernel Cosmic 4.19.191 (`borag-cosmic`), publicado en el repo `elmendezz/Kernel-Cosmic-Borag` (defconfig `borag_cosmic_defconfig`, Image.gz con CRC de módulos vendor verificados). Se admite con `make_boot.py --kernel Image.gz`; el script comprueba que es un 4.19.191 y rechaza cualquier 7.x mainline.

## Por qué vendor y no mainline

1. Es el kernel con el que el teléfono está probado en hardware (rescate 4.19 funcional, CosmicLK intacta).
2. Trae `=y` todo lo necesario para arrancar desde microSD (msdc/SD, ext4, DRM/FB, táctil, USB, serie); los únicos módulos son los 11 de conectividad/perfume de `vendor/lib/modules`, cuyos `.ko` se copian al rootfs en compilación.
3. El DTB stock (con `__symbols__`, nodos que CosmicLK exige) se reutiliza byte a byte: cero riesgo de incompatibilidad con LK.

## Archivos de referencia (no versionados aqui)

- `boot.img` stock de partida y dump completo: fuera de este repo, en el PC de trabajo del proyecto (`~/borag-dump-cache`, `~/borag-ref/boot-stock.img` en WSL).
- Módulos y firmware vendor: se copian desde ese dump durante `scripts/build_rootfs.sh` (ver `BORAG_DUMP`). Son blobs de Motorola y no se redistribuyen en este repositorio.
- Defconfig Cosmic: `elmendezz/Kernel-Cosmic-Borag` (`output/borag_cosmic_defconfig` en ese repo).
