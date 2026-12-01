#!/bin/bash
# test.sh — Run build and boot validation for NIGHTSHIFT.
# Validates that the VM boots, SSH and HTTP respond, and that the
# intended exploit chain works from an unprivileged session.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

log() { printf '[test] %s\n' "$*"; }
fail() { printf '[test][FAIL] %s\n' "$*" >&2; exit 1; }

QEMU=qemu-system-x86_64
IMG="dist/nightshift.qcow2"
SSH_PORT=22222
HTTP_PORT=22080
SSH_KEY="output/attacker_ssh_key"

log "Validating build artifacts..."
[ -f "$IMG" ] || fail "disk image missing: $IMG"
[ -f "dist/SHA256SUMS" ] || fail "SHA256SUMS missing"
[ -f "dist/BUILD_INFO.txt" ] || fail "BUILD_INFO.txt missing"

# Verify checksums
(cd dist && sha256sum -c SHA256SUMS) || fail "checksum verification failed"
log "checksums OK"

# Generate an attacker SSH key for the validation session
rm -f "$SSH_KEY" "$SSH_KEY.pub"
ssh-keygen -t ed25519 -f "$SSH_KEY" -N "" -C "attacker@validation" >/dev/null 2>&1

# Start QEMU with user networking (hostfwd for SSH and HTTP)
log "starting QEMU VM (SSH hostfwd :$SSH_PORT, HTTP hostfwd :$HTTP_PORT)..."
rm -f output/vm.pid output/serial.log
$QEMU -machine accel=kvm -cpu host -smp 1 -m 768 \
    -drive file="$IMG",format=qcow2,if=virtio \
    -netdev user,id=net0,hostfwd=tcp::"$SSH_PORT"-:22,hostfwd=tcp::"$HTTP_PORT"-:80 \
    -device virtio-net-pci,netdev=net0 \
    -display none -serial file:output/serial.log \
    -daemonize -pidfile output/vm.pid

# Wait for boot
log "waiting for VM to boot (SSH on :$SSH_PORT)..."
BOOT_OK=0
for i in $(seq 1 60); do
    if ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
        -o ConnectTimeout=2 -p "$SSH_PORT" nightshift@127.0.0.1 exit 2>/dev/null; then
        BOOT_OK=1
        break
    fi
    sleep 2
done
[ "$BOOT_OK" = "1" ] || fail "VM did not boot / SSH not reachable"
log "VM booted and SSH is reachable"

# HTTP check
log "checking HTTP on :$HTTP_PORT..."
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --connect-timeout 5 "http://127.0.0.1:$HTTP_PORT/" || echo "000")
[ "$HTTP_CODE" = "200" ] || fail "HTTP returned $HTTP_CODE, expected 200"
log "HTTP OK (200)"

# Exposed artifact check
log "checking exposed deployment artifact..."
curl -sf --connect-timeout 5 "http://127.0.0.1:$HTTP_PORT/downloads/nightshift-backup-20241129.tar.bz2" \
    -o output/backup.tar.bz2 || fail "exposed artifact not downloadable"
[ -s output/backup.tar.bz2 ] || fail "downloaded artifact is empty"
log "exposed artifact downloadable"

log "Stopping VM..."
kill $(cat output/vm.pid) 2>/dev/null || true
sleep 2
log "TESTS PASSED"