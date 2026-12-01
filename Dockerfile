# Dockerfile for NIGHTSHIFT VM rootfs construction
#
# Builds a minimal Alpine Linux rootfs configured as a vulnerable
# maintenance server. The resulting container filesystem is exported
# and used to build the QEMU/VirtualBox disk image.
#
# Build:  docker build -t nightshift-rootfs .
# Export: docker create --name nightshift-export nightshift-rootfs
#         docker export nightshift-export > rootfs.tar

FROM alpine:latest

LABEL org.opencontainers.image.title="NIGHTSHIFT rootfs"
LABEL org.opencontainers.image.description="VulNyx vulnerable maintenance machine rootfs"
LABEL org.opencontainers.image.vendor="NIGHTSHIFT"
LABEL org.opencontainers.image.architecture="amd64"

# ---------------------------------------------------------------------------
# Packages (minimal, no desktop, no unneeded services)
# ---------------------------------------------------------------------------
#   alpine-base          base system
#   openrc               init system
#   linux-virt           kernel for virtualized environments
#   grub-bios            bootloader for BIOS boot (VirtualBox/QEMU)
#   e2fsprogs            filesystem tools
#   util-linux           misc system utilities
#   dhcpcd               DHCP client (networking)
#   openssh-server       SSH daemon
#   nginx                lightweight HTTP server
#   dcron                cron daemon (scheduled maintenance)
#   busybox-initscripts  inittab / getty support
#   sudo                 not used intentionally (kept out)
# ---------------------------------------------------------------------------
RUN apk add --no-cache \
        alpine-base \
        openrc \
        linux-virt \
        e2fsprogs \
        util-linux \
        dhcpcd \
        openssh-server \
        nginx \
        dcron \
    && rm -rf /var/cache/apk/*

# ---------------------------------------------------------------------------
# Overlay: static configuration and content files
# ---------------------------------------------------------------------------
COPY overlay/ /
COPY provision/ /provision/

# ---------------------------------------------------------------------------
# Run provisioning: users, web, maintenance infra, flags, services
# ---------------------------------------------------------------------------
RUN chmod +x /provision/*.sh && \
    /provision/users.sh && \
    /provision/web.sh && \
    /provision/maintenance.sh && \
    /provision/flags.sh && \
    /provision/services.sh

# The container filesystem is the rootfs. Nothing to run at container start.
CMD ["/bin/true"]
