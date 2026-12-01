#!/bin/sh
# services.sh — Enable OpenRC services and configure SSH, nginx, cron, networking.
set -eu

echo "[services] Configuring OpenRC services..."

RC=/etc/runlevels/default

# ---------------------------------------------------------------------------
# Networking: DHCP via dhcpcd (brings up eth0 with an IP)
# ---------------------------------------------------------------------------
ln -sf /etc/init.d/dhcpcd "$RC/dhcpcd" 2>/dev/null || true

# ---------------------------------------------------------------------------
# SSH daemon
# ---------------------------------------------------------------------------
ln -sf /etc/init.d/sshd "$RC/sshd" 2>/dev/null || true

# Generate SSH host keys so sshd can start.
ssh-keygen -A >/dev/null 2>&1 || true

# Harden sshd: password auth on for nightshift, root login disabled
cat > /etc/ssh/sshd_config <<'SSHDCFG'
Port 22
AddressFamily any
ListenAddress 0.0.0.0
HostKey /etc/ssh/ssh_host_rsa_key
HostKey /etc/ssh/ssh_host_ed25519_key
PermitRootLogin no
PasswordAuthentication yes
KbdInteractiveAuthentication no
ChallengeResponseAuthentication no
Subsystem sftp /usr/lib/ssh/sftp-server
SSHDCFG
chmod 644 /etc/ssh/sshd_config

# ---------------------------------------------------------------------------
# nginx (HTTP on port 80)
# ---------------------------------------------------------------------------
ln -sf /etc/init.d/nginx "$RC/nginx" 2>/dev/null || true

# nginx needs log and temp directories
mkdir -p /var/log/nginx /var/lib/nginx/tmp/client_body /var/lib/nginx/tmp/proxy \
         /var/lib/nginx/tmp/fastcgi /var/lib/nginx/tmp/uwsgi /var/lib/nginx/tmp/scgi
chown root:root /var/log/nginx /var/lib/nginx /var/lib/nginx/tmp

# ---------------------------------------------------------------------------
# dcron (scheduled maintenance — the vulnerable path)
# ---------------------------------------------------------------------------
ln -sf /etc/init.d/dcron "$RC/dcron" 2>/dev/null || true

# ---------------------------------------------------------------------------
# getty on console (ttyS0 for QEMU serial, tty1 for local)
# ---------------------------------------------------------------------------
ln -sf /etc/init.d/agetty "$RC/agetty.ttyS0" 2>/dev/null || true
ln -sf /etc/init.d/agetty "$RC/agetty.tty1" 2>/dev/null || true

# ---------------------------------------------------------------------------
# Populate the sysinit and boot runlevels so Alpine reaches a working
# multi-user state (default runlevel alone is insufficient).
# ---------------------------------------------------------------------------
SYSINIT=/etc/runlevels/sysinit
BOOT=/etc/runlevels/boot

ln -sf /etc/init.d/devfs        "$SYSINIT/devfs" 2>/dev/null || true
ln -sf /etc/init.d/procfs       "$SYSINIT/procfs" 2>/dev/null || true
ln -sf /etc/init.d/sysfs        "$SYSINIT/sysfs" 2>/dev/null || true
ln -sf /etc/init.d/hwdrivers    "$SYSINIT/hwdrivers" 2>/dev/null || true
ln -sf /etc/init.d/mdev         "$SYSINIT/mdev" 2>/dev/null || true
ln -sf /etc/init.d/modloop      "$SYSINIT/modloop" 2>/dev/null || true

ln -sf /etc/init.d/loopback     "$BOOT/loopback" 2>/dev/null || true
ln -sf /etc/init.d/hostname     "$BOOT/hostname" 2>/dev/null || true
ln -sf /etc/init.d/bootmisc     "$BOOT/bootmisc" 2>/dev/null || true
ln -sf /etc/init.d/modules      "$BOOT/modules" 2>/dev/null || true
ln -sf /etc/init.d/sysctl       "$BOOT/sysctl" 2>/dev/null || true
ln -sf /etc/init.d/binfmt       "$BOOT/binfmt" 2>/dev/null || true
ln -sf /etc/init.d/hwclock      "$BOOT/hwclock" 2>/dev/null || true

# ---------------------------------------------------------------------------
# Configure mkinitfs so the initramfs includes virtio block + ext4 drivers
# needed for booting on virtio disk (QEMU/KVM, VirtualBox).
# Then rebuild the initramfs for the installed linux-virt kernel.
# ---------------------------------------------------------------------------
mkdir -p /etc/mkinitfs
cat > /etc/mkinitfs/mkinitfs.conf <<'MKINITFSCONF'
# NIGHTSHIFT initramfs configuration
# Include virtio and ext4 so the root filesystem can be mounted at boot.
hostonly="no"
features="base ata virtio ext4 usb scsi"
MKINITFSCONF

# Rebuild initramfs for the installed kernel(s)
for kver in /lib/modules/*; do
    [ -d "$kver" ] || continue
    mkinitfs "$(basename "$kver")" 2>/dev/null || true
done
# Also ensure the generic initramfs-virt is regenerated
mkinitfs -o /boot/initramfs-virt "$(ls /lib/modules/ | head -1)" 2>/dev/null || true

# ---------------------------------------------------------------------------
# Hostname / hosts are set at image-build time (image-build.sh) because the
# ext4 target filesystem is fully writable there, whereas Docker's overlayfs
# can make /etc/hosts read-only during the image build.
# ---------------------------------------------------------------------------

echo "[services] OpenRC services configured."
