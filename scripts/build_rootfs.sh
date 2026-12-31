#!/bin/bash
# Downloads ubuntu-base 22.04.5 arm64 + the jammy arm64 closure and assembles the rootfs.
# Output: work/ubuntu-rootfs.img (ext4 LABEL=ubuntu-root) and work/ubuntu-rootfs.tar
# No root or chroot: an isolated apt downloads arm64 .debs and everything is extracted under fakeroot.
set -euo pipefail
export PATH="$PATH:/usr/sbin"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
WORK="${WORKDIR:-$ROOT/work}"
case "$WORK" in /*) ;; *) WORK="$ROOT/$WORK" ;; esac
mkdir -p "$WORK/debs" "$WORK/apt/lists/partial" "$WORK/apt/cache/archives/partial" "$WORK/apt/state" "$WORK/apt/etc" "$WORK/apt/dpkg"
touch "$WORK/apt/dpkg/status"
BASE_URL=https://cdimage.ubuntu.com/ubuntu-base/releases/22.04/release
BASE_TAR=$WORK/ubuntu-base-22.04.5-base-arm64.tar.gz
if [ ! -f "$BASE_TAR" ]; then curl -fL -o "$BASE_TAR" "$BASE_URL/ubuntu-base-22.04.5-base-arm64.tar.gz"; fi
if [ ! -f "$WORK/SHA256SUMS" ]; then
  BASE_DIR=$(dirname "$(readlink -f "$BASE_TAR")")
  if [ -f "$BASE_DIR/SHA256SUMS" ]; then
    cp "$BASE_DIR/SHA256SUMS" "$WORK/SHA256SUMS"
  else
    curl -fsSL -o "$WORK/SHA256SUMS" "$BASE_URL/SHA256SUMS"
  fi
fi
exp=$(grep ubuntu-base-22.04.5-base-arm64.tar.gz "$WORK/SHA256SUMS" | awk '{print $1}')
got=$(sha256sum "$BASE_TAR" | awk '{print $1}')
if [ "$exp" != "$got" ]; then echo "ERROR: ubuntu-base sha256 mismatch: expected $exp got $got"; exit 1; fi
echo "ubuntu-base verified: $got"
cat > "$WORK/apt/sources.list" <<'EOF2'
deb [arch=arm64 signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] http://ports.ubuntu.com/ubuntu-ports jammy main restricted universe multiverse
deb [arch=arm64 signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] http://ports.ubuntu.com/ubuntu-ports jammy-updates main restricted universe multiverse
deb [arch=arm64 signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] http://ports.ubuntu.com/ubuntu-ports jammy-security main restricted universe multiverse
EOF2
APT=(apt-get -o "Dir::State=$WORK/apt/state" -o "Dir::State::lists=$WORK/apt/lists" -o "Dir::State::status=$WORK/apt/dpkg/status" -o "Dir::Cache=$WORK/apt/cache" -o "Dir::Etc::sourcelist=$WORK/apt/sources.list" -o "Dir::Etc::sourceparts=-" -o APT::Architecture=arm64 -o APT::Architectures=arm64 -o Default::Release=jammy)
CACHE=(apt-cache -o "Dir::State=$WORK/apt/state" -o "Dir::State::lists=$WORK/apt/lists" -o "Dir::State::status=$WORK/apt/dpkg/status" -o "Dir::Cache=$WORK/apt/cache" -o "Dir::Etc::sourcelist=$WORK/apt/sources.list" -o "Dir::Etc::sourceparts=-" -o APT::Architecture=arm64 -o APT::Architectures=arm64 -o Default::Release=jammy)
shopt -s nullglob
LISTS=("$WORK"/apt/lists/*_binary-arm64_Packages)
shopt -u nullglob
if [ ${#LISTS[@]} -eq 0 ]; then "${APT[@]}" update; fi
PKGS="systemd udev dbus sudo iproute2 iputils-ping kmod wpasupplicant openssh-server busybox-static ca-certificates libpam-systemd systemd-timesyncd"
"${CACHE[@]}" depends --recurse --no-recommends --no-suggests --no-conflicts --no-breaks --no-replaces --no-enhances $PKGS 2>/dev/null | grep -E '^[A-Za-z0-9][A-Za-z0-9+_.-]*$' | sort -u > "$WORK/closure.txt"
cd "$WORK/debs"
ok=0; fail=""
for p in $(cat "$WORK/closure.txt"); do
  if compgen -G "$WORK/debs/${p}_*.deb" >/dev/null; then ok=$((ok+1)); continue; fi
  if "${APT[@]}" download "$p" >/dev/null 2>&1; then ok=$((ok+1)); continue; fi
  prov=""
  for deb in "$WORK"/debs/*.deb; do
    [ -f "$deb" ] || continue
    if dpkg-deb -f "$deb" Provides 2>/dev/null | tr ',' '\n' | sed 's/[[:space:]]*(.*//' | awk '{print $1}' | grep -qx "$p"; then prov=$deb; break; fi
  done
  if [ -n "$prov" ]; then
    ok=$((ok+1)); echo "virtual OK $p (provided by $(basename "$prov"))"; continue
  fi
  fn=$("${CACHE[@]}" show "$p" 2>/dev/null | awk '/^Filename:/{print $2; exit}' || true)
  if [ -n "$fn" ] && curl -fsSL -o "$(basename "$fn")" "http://ports.ubuntu.com/ubuntu-ports/$fn" 2>/dev/null; then
    ok=$((ok+1)); echo "pool OK $p"
  else
    fail="$fail $p"
  fi
done
cd "$ROOT"
echo "debs OK=$ok FAIL:$fail"
if [ -n "$fail" ]; then echo "ERROR: real packages missing from closure.txt:$fail"; exit 1; fi
for c in systemd udev sudo wpasupplicant openssh-server busybox-static kmod iproute2 dbus; do
  ls "$WORK/debs/${c}_"*.deb >/dev/null 2>&1 || { echo "ERROR: missing critical .deb $c"; exit 1; }
done
DUMP="${BORAG_DUMP:-$HOME/borag-dump-cache}"
echo "stock dump (firmware/modules): $DUMP"
UBUNTU_HASH=$(openssl passwd -6 ubuntu)
export UBUNTU_HASH
fakeroot bash "$ROOT/scripts/rootfs_assemble.sh" "$WORK" "$DUMP"
echo "OK $WORK/ubuntu-rootfs.img"
sha256sum "$WORK/ubuntu-rootfs.img"
