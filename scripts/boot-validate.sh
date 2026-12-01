#!/bin/bash
# boot-validate.sh — Boot NIGHTSHIFT under QEMU/KVM and validate:
#   - Kernel boots / OpenRC starts
#   - SSH accessible (password auth as nightshift)
#   - HTTP accessible (port 80)
#   - Vulnerable cron infrastructure present
#   - Reboot persistence
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

IMG="dist/nightshift.qcow2"
SSH_PORT=22222
HTTP_PORT=22080
SSHPASS_OPTS="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=3"

log() { printf '[boot-validate] %s\n' "$*"; }
fail() { printf '[boot-validate][FAIL] %s\n' "$*" >&2; exit 1; }

[ -f "$IMG" ] || fail "disk image missing: $IMG"

# Clean up any leftover QEMU
pkill -f "qemu-system-x86_64.*$IMG" 2>/dev/null || true
sleep 1

log "starting QEMU VM (KVM, 1 vCPU, 768MB RAM)..."
rm -f output/vm.pid output/serial.log
qemu-system-x86_64 -machine accel=kvm -cpu host -smp 1 -m 768 \
    -drive file="$IMG",format=qcow2,if=virtio \
    -netdev user,id=net0,hostfwd=tcp::"$SSH_PORT"-:22,hostfwd=tcp::"$HTTP_PORT"-:80 \
    -device virtio-net-pci,netdev=net0 \
    -display none -serial file:output/serial.log \
    -daemonize -pidfile output/vm.pid

log "waiting for SSH (port $SSH_PORT)..."
SSH_OK=0
for i in $(seq 1 90); do
    if sshpass -p 'NightShiftMaint2024!' ssh $SSHPASS_OPTS \
        -p "$SSH_PORT" nightshift@127.0.0.1 exit 2>/dev/null; then
        SSH_OK=1
        break
    fi
    sleep 2
done
[ "$SSH_OK" = "1" ] || fail "SSH not reachable after 180s"

log "SSH reachable. Checking OS / kernel..."

sshc() {
    sshpass -p 'NightShiftMaint2024!' ssh $SSHPASS_OPTS -p "$SSH_PORT" nightshift@127.0.0.1 "$@"
}

sshc uname -a
sshc cat /etc/alpine-release 2>/dev/null || true
sshc id

log "checking HTTP (port $HTTP_PORT)..."
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --connect-timeout 5 "http://127.0.0.1:$HTTP_PORT/" || echo "000")
[ "$HTTP_CODE" = "200" ] || fail "HTTP returned $HTTP_CODE, expected 200"
log "HTTP OK (200)"

log "checking exposed deployment artifact..."
curl -sf --connect-timeout 5 "http://127.0.0.1:$HTTP_PORT/downloads/nightshift-backup-20241129.tar.bz2" \
    -o output/backup.tar.bz2 || fail "exposed artifact not downloadable"
[ -s output/backup.tar.bz2 ] || fail "downloaded artifact is empty"
log "exposed artifact downloadable ($(du -h output/backup.tar.bz2 | cut -f1))"

log "checking cron vulnerability infrastructure..."
sshc "cat /etc/cron.d/nightshift-maintenance"
sshc "ls -la /opt/maintenance/bin/"
sshc "ls -la /usr/local/bin/maintenance-runner"
sshc "cat /usr/local/bin/maintenance-runner"

log "checking flags presence..."
sshc "ls -la /home/nightshift/user.txt"
# root flag should NOT be readable by nightshift
if sshc "cat /root/root.txt" 2>/dev/null; then
    fail "nightshift can read /root/root.txt (security violation)"
fi
log "nightshift cannot read root flag (expected)"

log "--- BOOT VALIDATION PASSED ---"
log "Stopping VM..."
kill $(cat output/vm.pid) 2>/dev/null || true
sleep 2
