#!/bin/bash
# Runs INSIDE fakeroot (single session): extracts base + arm64 .debs,
# applies overlay/, creates users/services and packs the ext4 image.
# Args: WORK DUMP
set -euo pipefail
export PATH="$PATH:/usr/sbin"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
WORK="${1:-}"
DUMP="${2:-}"
[ -n "$WORK" ] || { echo "ERROR: missing WORK argument"; exit 1; }
[ -n "$DUMP" ] || { echo "ERROR: missing DUMP argument"; exit 1; }
case "$WORK" in /*) ;; *) WORK="$ROOT/$WORK" ;; esac
ROOTFS=$WORK/rootfs
IMG=$WORK/ubuntu-rootfs.img

UBUNTU_HASH="${UBUNTU_HASH:-}"
if [ -z "$UBUNTU_HASH" ]; then
  if command -v openssl >/dev/null 2>&1; then
    UBUNTU_HASH=$(openssl passwd -6 ubuntu)
    echo "WARNING: UBUNTU_HASH empty; generated default hash (password ubuntu)"
  else
    echo "ERROR: UBUNTU_HASH empty and openssl unavailable to generate it"
    exit 1
  fi
fi

[ -d "$WORK/debs" ] || { echo "ERROR: $WORK/debs does not exist"; exit 1; }
ls "$WORK"/debs/*.deb >/dev/null 2>&1 || { echo "ERROR: no .deb files in $WORK/debs"; exit 1; }
[ -f "$WORK/ubuntu-base-22.04.5-base-arm64.tar.gz" ] || { echo "ERROR: missing base $WORK/ubuntu-base-22.04.5-base-arm64.tar.gz"; exit 1; }
[ -d "$DUMP/vendor/lib/modules" ] || { echo "ERROR: missing $DUMP/vendor/lib/modules (incomplete vendor dump)"; exit 1; }
[ -d "$DUMP/vendor/firmware" ] || { echo "ERROR: missing $DUMP/vendor/firmware (incomplete vendor dump)"; exit 1; }

rm -rf "$ROOTFS" "$IMG"
mkdir -p "$ROOTFS"
tar xpf "$WORK/ubuntu-base-22.04.5-base-arm64.tar.gz" -C "$ROOTFS"
echo "base extracted; extracting closure with dpkg-deb --fsys-tarfile + tar (usrmerge preserved) ..."
for d in "$WORK"/debs/*.deb; do
  dpkg-deb --fsys-tarfile "$d" | tar -xpf - --keep-directory-symlink -C "$ROOTFS"
done
cp -a "$ROOT/overlay/." "$ROOTFS/"
chmod -R go-w "$ROOTFS/etc" "$ROOTFS/usr/local" "$ROOTFS/usr/lib/systemd/system"
chmod 0644 "$ROOTFS/etc/fstab" "$ROOTFS/etc/hostname" "$ROOTFS/etc/hosts" "$ROOTFS/etc/apt/sources.list" "$ROOTFS/etc/ssh/sshd_config.d/10-borag.conf" "$ROOTFS/etc/systemd/journald.conf.d/borag.conf" "$ROOTFS/etc/systemd/network/10-borag-wifi.network" "$ROOTFS/etc/systemd/network/20-borag-usb.network" "$ROOTFS/usr/lib/systemd/system/borag-modules.service"
if [ ! -f "$ROOTFS/etc/ssh/sshd_config" ] && [ -f "$ROOTFS/usr/share/openssh/sshd_config" ]; then
  cp "$ROOTFS/usr/share/openssh/sshd_config" "$ROOTFS/etc/ssh/sshd_config"
  chmod 600 "$ROOTFS/etc/ssh/sshd_config"
fi
if [ -f "$ROOTFS/etc/wpa_supplicant/wpa_supplicant-wlan0.conf" ]; then chmod 600 "$ROOTFS/etc/wpa_supplicant/wpa_supplicant-wlan0.conf"; fi
# Users: explicit sshd (116:65534) and ubuntu (1000) only; systemd-sysusers creates
# systemd-network/systemd-resolve/systemd-timesync/messagebus on first boot.
grep -q '^sshd:' "$ROOTFS/etc/passwd" || echo 'sshd:x:116:65534::/run/sshd:/usr/sbin/nologin' >> "$ROOTFS/etc/passwd"
grep -q '^ubuntu:' "$ROOTFS/etc/passwd" || echo 'ubuntu:x:1000:1000:Ubuntu borag:/home/ubuntu:/bin/bash' >> "$ROOTFS/etc/passwd"
grep -q '^ubuntu:' "$ROOTFS/etc/group" || echo 'ubuntu:x:1000:' >> "$ROOTFS/etc/group"
sed -i 's/^sudo:.*/sudo:x:27:ubuntu/' "$ROOTFS/etc/group"
touch "$ROOTFS/etc/shadow"
grep -q '^ubuntu:' "$ROOTFS/etc/shadow" || echo "ubuntu:$UBUNTU_HASH:20000:0:99999:7:::" >> "$ROOTFS/etc/shadow"
grep -q '^root:' "$ROOTFS/etc/shadow" || echo 'root:!:20000:0:99999:7:::' >> "$ROOTFS/etc/shadow"
mkdir -p "$ROOTFS/home/ubuntu"
chown -R 1000:1000 "$ROOTFS/home/ubuntu"
chmod 755 "$ROOTFS/home/ubuntu"
# Services the postinst would have enabled (the .debs already ship the rest of wants/)
WANTS=$ROOTFS/etc/systemd/system/multi-user.target.wants
mkdir -p "$WANTS"
for s in systemd-networkd systemd-resolved systemd-timesyncd ssh; do
  if [ -f "$ROOTFS/lib/systemd/system/$s.service" ]; then ln -sf "/lib/systemd/system/$s.service" "$WANTS/$s.service"; fi
done
if [ -f "$ROOTFS/lib/systemd/system/wpa_supplicant@.service" ]; then
  ln -sf /lib/systemd/system/wpa_supplicant@.service "$WANTS/wpa_supplicant@wlan0.service"
fi
if [ -f "$ROOTFS/lib/systemd/system/serial-getty@.service" ]; then
  ln -sf /lib/systemd/system/serial-getty@.service "$ROOTFS/etc/systemd/system/multi-user.target.wants/serial-getty@ttyS0.service"
fi
if [ -f "$ROOTFS/lib/systemd/system/borag-modules.service" ]; then
  ln -sf /usr/lib/systemd/system/borag-modules.service "$WANTS/borag-modules.service"
fi
ln -sf /run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"
( head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n'; echo ) > "$ROOTFS/etc/machine-id"
mkdir -p "$ROOTFS/run/sshd"
chown 0:0 "$ROOTFS/run/sshd"
chmod 0755 "$ROOTFS/run/sshd"
# SSH host keys (architecture-independent format)
if command -v ssh-keygen >/dev/null 2>&1; then
  for t in ed25519 ecdsa rsa; do
    [ -f "$ROOTFS/etc/ssh/ssh_host_${t}_key" ] || ssh-keygen -t "$t" -f "$ROOTFS/etc/ssh/ssh_host_${t}_key" -N '' -q
  done
  chmod 600 "$ROOTFS"/etc/ssh/ssh_host_*_key
  chmod 644 "$ROOTFS"/etc/ssh/ssh_host_*.pub
fi
# Vendor modules and stock firmware (not versioned in the repo)
mkdir -p "$ROOTFS/usr/lib/modules/borag-vendor"
cp "$DUMP/vendor/lib/modules/"*.ko "$ROOTFS/usr/lib/modules/borag-vendor/"
chmod 644 "$ROOTFS/usr/lib/modules/borag-vendor/"*.ko
if [ -f "$DUMP/vendor/lib/modules/modules.load" ]; then
  cp "$DUMP/vendor/lib/modules/modules.load" "$ROOTFS/usr/lib/modules/borag-vendor/modules.load"
fi
echo "vendor modules copied: $(ls "$ROOTFS/usr/lib/modules/borag-vendor/"*.ko | wc -l)"
mkdir -p "$ROOTFS/lib/firmware/mediatek"
cp -a "$DUMP/vendor/firmware/." "$ROOTFS/lib/firmware/"
cp -a "$DUMP/vendor/firmware/." "$ROOTFS/lib/firmware/mediatek/"
echo "stock firmware copied to /lib/firmware"
mkdir -p "$ROOTFS/run" "$ROOTFS/var/tmp"
chmod 1777 "$ROOTFS/tmp"
chmod 1777 "$ROOTFS/var/tmp"
for t in apt-daily.timer apt-daily-upgrade.timer motd-news.timer e2scrub_all.timer dpkg-db-backup.timer; do
  ln -sf /dev/null "$ROOTFS/etc/systemd/system/$t"
done
SIZE_MB=$(du -sm "$ROOTFS" | awk '{print int($1 * 1.4 + 700)}')
echo "rootfs used MB: $(du -sm "$ROOTFS" | awk '{print $1}'), image of $SIZE_MB MB"
tar cpf "$WORK/ubuntu-rootfs.tar" -C "$ROOTFS" .
mkfs.ext4 -q -d "$ROOTFS" -L ubuntu-root -F "$IMG" "${SIZE_MB}M"
echo "image created: $IMG"
