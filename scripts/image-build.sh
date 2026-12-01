#!/bin/bash
# image-build.sh — Runs inside a privileged Alpine container.
# Creates a bootable 8 GB raw disk image from an exported rootfs tar.
#
# Usage: image-build.sh <rootfs.tar> <output.img>
set -euo pipefail

ROOTFS_TAR="${1:?missing rootfs.tar}"
OUTPUT_IMG="${2:?missing output.img}"
DISK_SIZE="8G"
MOUNT_DIR="/mnt/nightshift"

log() { printf '[image-build] %s\n' "$*"; }

cleanup() {
    if mountpoint -q "$MOUNT_DIR" 2>/dev/null; then
        umount "$MOUNT_DIR" 2>/dev/null || true
    fi
    if [ -n "${LOOP_DEV:-}" ]; then
        losetup -d "$LOOP_DEV" 2>/dev/null || true
    fi
}
trap cleanup EXIT

mkdir -p "$MOUNT_DIR"

# Remove any previous output
rm -f "$OUTPUT_IMG"

log "creating $DISK_SIZE raw disk image at $OUTPUT_IMG"
qemu-img create -f raw "$OUTPUT_IMG" "$DISK_SIZE" >/dev/null

# Attach loop device with partition scanning
LOOP_DEV=$(losetup -f --show -P "$OUTPUT_IMG")
log "loop device: $LOOP_DEV"

# MBR + one bootable ext4 partition
parted -s "$LOOP_DEV" mklabel msdos
parted -s -a optimal "$LOOP_DEV" mkpart primary ext4 2048s 100%
parted -s "$LOOP_DEV" set 1 boot on

PART="${LOOP_DEV}p1"
BASE="${LOOP_DEV##*/}"
for i in $(seq 1 30); do
    [ -r "/sys/block/$BASE/${BASE}p1/dev" ] && break
    sleep 0.5
done
if [ ! -b "$PART" ] && [ -r "/sys/block/$BASE/${BASE}p1/dev" ]; then
    DEVNUM=$(cat "/sys/block/$BASE/${BASE}p1/dev")
    mknod "$PART" b "${DEVNUM%%:*}" "${DEVNUM##*:}"
fi
for i in $(seq 1 30); do
    [ -b "$PART" ] && break
    sleep 0.5
done
if [ ! -b "$PART" ]; then PART="${LOOP_DEV}1"; fi
log "root partition: $PART"
[ -b "$PART" ] || { echo "partition $PART did not appear" >&2; exit 1; }

mkfs.ext4 -q -L NIGHTSHIFT "$PART"
mount "$PART" "$MOUNT_DIR"

log "extracting rootfs"
tar -xpf "$ROOTFS_TAR" -C "$MOUNT_DIR"

mkdir -p "$MOUNT_DIR/boot/grub" "$MOUNT_DIR/proc" "$MOUNT_DIR/sys" \
    "$MOUNT_DIR/dev" "$MOUNT_DIR/run" "$MOUNT_DIR/tmp" "$MOUNT_DIR/var/log"

# Locate kernel / initrd
KERNEL=$(ls "$MOUNT_DIR"/boot/vmlinuz-virt "$MOUNT_DIR"/boot/vmlinuz-* 2>/dev/null | head -1 || true)
INITRD=$(ls "$MOUNT_DIR"/boot/initramfs-virt "$MOUNT_DIR"/boot/initramfs-* "$MOUNT_DIR"/boot/initrd-* 2>/dev/null | head -1 || true)

if [ -z "$KERNEL" ]; then
    echo "no kernel found in $MOUNT_DIR/boot" >&2
    exit 1
fi
log "kernel: $KERNEL"
log "initrd: ${INITRD:-<none>}"

KERNEL_BASE=$(basename "$KERNEL")
INITRD_BASE=$(basename "$INITRD")

log "installing grub-bios to MBR"
grub-install --target=i386-pc --boot-directory="$MOUNT_DIR/boot" --recheck "$LOOP_DEV"

log "writing grub.cfg"
if [ -n "$INITRD" ]; then
cat > "$MOUNT_DIR/boot/grub/grub.cfg" <<GRUBCFG
set default=0
set timeout=5

menuentry "NIGHTSHIFT Alpine Linux" {
    linux /boot/$KERNEL_BASE root=/dev/vda1 rootfstype=ext4 rootflags=rw rw console=ttyS0,115200
    initrd /boot/$INITRD_BASE
}
GRUBCFG
else
cat > "$MOUNT_DIR/boot/grub/grub.cfg" <<GRUBCFG
set default=0
set timeout=5

menuentry "NIGHTSHIFT Alpine Linux" {
    linux /boot/$KERNEL_BASE root=/dev/vda1 rootfstype=ext4 rootflags=rw rw console=ttyS0,115200
}
GRUBCFG
fi

cat > "$MOUNT_DIR/etc/fstab" <<FSTABEOF
/dev/vda1  /  ext4  defaults  0  1
FSTABEOF

# ---------------------------------------------------------------------------
# Hostname / hosts (fully writable ext4 target filesystem here)
# ---------------------------------------------------------------------------
echo "nightshift" > "$MOUNT_DIR/etc/hostname"
cat > "$MOUNT_DIR/etc/hosts" <<'HOSTSEOF'
127.0.0.1   localhost nightshift
::1         localhost
HOSTSEOF

log "unmounting"
umount "$MOUNT_DIR"
losetup -d "$LOOP_DEV"
LOOP_DEV=""
rmdir "$MOUNT_DIR" 2>/dev/null || true

log "disk image ready: $OUTPUT_IMG"
ls -lh "$OUTPUT_IMG"
