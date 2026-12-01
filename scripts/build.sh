#!/bin/bash
# build.sh — Reproducible build of the NIGHTSHIFT VulNyx machine.
#
# Stages:
#   1. Build the Alpine rootfs Docker image
#   2. Export the container filesystem to a rootfs tar
#   3. Build a privileged image-builder container
#   4. Create a bootable 8 GB disk image (raw + qcow2) with grub-bios
#   5. Package the OVA, SHA256SUMS, and BUILD_INFO.txt into dist/
#
# All privileged operations (loop device, mount, grub-install) run inside
# a privileged Docker container — the host is not modified.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

log() { printf '[build] %s\n' "$*"; }
err() { printf '[build][ERROR] %s\n' "$*" >&2; }

ROOTFS_IMG="nightshift-rootfs"
BUILDER_IMG="nightshift-image-builder"
CONTAINER="nightshift-export"
ROOTFS_TAR="output/nightshift-rootfs.tar"
DISK_IMG="output/nightshift.img"
QCOW2="dist/nightshift.qcow2"
OVA="dist/nightshift.ova"
SUMS="dist/SHA256SUMS"
BUILD_INFO="dist/BUILD_INFO.txt"

mkdir -p output dist

# ---------------------------------------------------------------------------
# Stage 1: Docker rootfs image
# ---------------------------------------------------------------------------
log "Stage 1: building rootfs image '$ROOTFS_IMG'..."
docker build -t "$ROOTFS_IMG" .

# ---------------------------------------------------------------------------
# Stage 2: Export rootfs tar
# ---------------------------------------------------------------------------
log "Stage 2: exporting rootfs to $ROOTFS_TAR..."
docker rm -f "$CONTAINER" 2>/dev/null || true
docker create --name "$CONTAINER" "$ROOTFS_IMG" >/dev/null
docker export "$CONTAINER" > "$ROOTFS_TAR"
docker rm -f "$CONTAINER" >/dev/null
log "rootfs tar: $(du -h "$ROOTFS_TAR" | cut -f1)"

# ---------------------------------------------------------------------------
# Stage 3: Build image-builder container
# ---------------------------------------------------------------------------
log "Stage 3: building image-builder image '$BUILDER_IMG'..."
docker build -t "$BUILDER_IMG" -f Dockerfile.builder .

# ---------------------------------------------------------------------------
# Stage 4: Create bootable disk image (inside privileged container)
# ---------------------------------------------------------------------------
log "Stage 4: creating bootable disk image $DISK_IMG..."
rm -rf "$DISK_IMG"
docker run --rm --privileged \
    -v "$(pwd)/$ROOTFS_TAR:/rootfs.tar:ro" \
    -v "$(pwd)/output:/output" \
    "$BUILDER_IMG" /rootfs.tar /output/nightshift.img

log "raw disk image: $(du -h "$DISK_IMG" | cut -f1)"

# ---------------------------------------------------------------------------
# Stage 5: Convert to qcow2
# ---------------------------------------------------------------------------
log "Stage 5: converting to qcow2..."
rm -f "$QCOW2"
qemu-img convert -f raw -O qcow2 "$DISK_IMG" "$QCOW2"
log "qcow2 image: $(du -h "$QCOW2" | cut -f1)"

# ---------------------------------------------------------------------------
# Stage 6: Package OVA
# ---------------------------------------------------------------------------
log "Stage 6: packaging OVA..."
OVA_DIR="dist/ova-work"
mkdir -p "$OVA_DIR"
rm -rf "$OVA_DIR"/*

VMDK="$OVA_DIR/disk1.vmdk"
qemu-img convert -f raw -O vmdk "$DISK_IMG" "$VMDK"

cat > "$OVA_DIR/nightshift.ovf" <<OVEOF
<Envelope xmlns="http://schemas.dmtf.org/ovf/envelope/1"
          xmlns:ovf="http://schemas.dmtf.org/ovf/envelope/1"
          xmlns:rasd="http://schemas.dmtf.org/wbem/wscim/1/cim-schema/2/CIM_ResourceAllocationSettingData"
          xmlns:vssd="http://schemas.dmtf.org/wbem/wscim/1/cim-schema/2/CIM_VirtualSystemSettingData"
          xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <References>
    <File ovf:id="file1" href="disk1.vmdk" size="$(stat -c%s "$VMDK")"/>
  </References>
  <Disk ovf:diskId="vmdisk1" ovf:fileRef="file1" ovf:capacity="8589934592"
        ovf:capacityAllocationUnits="byte" ovf:populatedSize="$(stat -c%s "$VMDK")"/>
  <VirtualSystem ovf:id="nightshift">
    <Name>NIGHTSHIFT</Name>
    <OperatingSystemSection ovf:id="101" ovf:type="http://schemas.dmtf.org/ovf/envelope/1/operatingSystemSection">
      <Info>Alpine Linux x86_64</Info>
    </OperatingSystemSection>
    <VirtualHardwareSection>
      <Info>Virtual hardware requirements</Info>
      <System>
        <rasd:ResourceType>3</rasd:ResourceType>
        <rasd:ElementName>1 virtual CPU</rasd:ElementName>
        <rasd:Quantity>1</rasd:Quantity>
      </System>
      <System>
        <rasd:ResourceType>4</rasd:ResourceType>
        <rasd:ElementName>768 MB of memory</rasd:ElementName>
        <rasd:Quantity>768</rasd:Quantity>
      </System>
      <Item>
        <rasd:ResourceType>5</rasd:ResourceType>
        <rasd:ElementName>IDE Controller</rasd:ElementName>
        <rasd:Quantity>1</rasd:Quantity>
      </Item>
      <Item>
        <rasd:ResourceType>10</rasd:ResourceType>
        <rasd:ElementName>IDE adapter 0, device 0</rasd:ElementName>
        <rasd:Quantity>1</rasd:Quantity>
        <rasd:AddressOnParent>0</rasd:AddressOnParent>
        <rasd:HostResource ovf:vcl:disk="true">ovf:/disk/vmdisk1</rasd:HostResource>
      </Item>
      <Item>
        <rasd:ResourceType>20</rasd:ResourceType>
        <rasd:ElementName>E1000 Ethernet Adapter</rasd:ElementName>
        <rasd:Quantity>1</rasd:Quantity>
        <rasd:Connection>NAT</rasd:Connection>
      </Item>
    </VirtualHardwareSection>
  </VirtualSystem>
</Envelope>
OVEOF

cat > "$OVA_DIR/nightshift.mf" <<MFEF
$(cd "$OVA_DIR" && sha256sum nightshift.ovf disk1.vmdk)
MFEF

tar -C "$OVA_DIR" -cf "$OVA" nightshift.ovf nightshift.mf disk1.vmdk
rm -rf "$OVA_DIR"
log "OVA: $(du -h "$OVA" | cut -f1)"

# ---------------------------------------------------------------------------
# Stage 7: SHA256SUMS and BUILD_INFO.txt
# ---------------------------------------------------------------------------
log "Stage 7: writing checksums and build info..."
cd dist
sha256sum nightshift.qcow2 nightshift.ova > SHA256SUMS
cd ..

BUILD_DATE=$(date -u +%Y-%m-%dT%H:%M:%SZ)
KERNEL_VER="linux-virt"

cat > "$BUILD_INFO" <<BINF
NIGHTSHIFT Build Information
============================
Build date   : $BUILD_DATE
Builder      : $(whoami)
Host         : $(awk -F= '/^PRETTY_NAME=/{gsub(/"/,"",$2); print $2}' /etc/os-release 2>/dev/null || echo unknown)
Architecture : x86_64
OS           : Alpine Linux (linux-virt kernel)
Init         : OpenRC
Disk size    : 8 GB
RAM target   : 768 MB
vCPU         : 1

Artifacts:
  nightshift.qcow2  QEMU/KVM disk image (qcow2)
  nightshift.img    Raw disk image
  nightshift.ova    VirtualBox appliance (OVA)
  SHA256SUMS        SHA-256 checksums
  BUILD_INFO.txt    This file

Accounts:
  nightshift / NightShiftMaint2024!   (low-privileged foothold account)

Flags:
  /home/nightshift/user.txt   (user flag)
  /root/root.txt              (root flag)

Vulnerability:
  /etc/cron.d/nightshift-maintenance runs /usr/local/bin/maintenance-runner
  as root every minute. maintenance-runner invokes 'nightly-cleanup' via PATH,
  and /opt/maintenance/bin (writable by nightshift) precedes system dirs in
  root's cron PATH. Plant a malicious nightly-cleanup in /opt/maintenance/bin
  to gain root.

Build stages completed:
  1. Docker rootfs image      : DONE
  2. Rootfs tar export        : DONE
  3. Image-builder image      : DONE
  4. Bootable disk image      : DONE
  5. qcow2 conversion         : DONE
  6. OVA packaging            : DONE
  7. Checksums & build info   : DONE
BINF

log "BUILD COMPLETE."
log "Artifacts in dist/:"
ls -lh dist/
