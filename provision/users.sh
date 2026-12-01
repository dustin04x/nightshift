#!/bin/sh
# users.sh — Create system accounts and credentials for NIGHTSHIFT.
# Creates the nightshift low-privileged account and locks root password
# login over SSH (root must use console / setuid escalation).
set -eu

echo "[users] Creating nightshift account..."

# Create nightshift user (uid 1001), home /home/nightshift, shell /bin/sh
adduser -D -h /home/nightshift -s /bin/sh -u 1001 nightshift 2>/dev/null || true

# Deliberate challenge credential (fake, documented in WALKTHROUGH.md).
# nightshift : NightShiftMaint2024!
echo 'nightshift:NightShiftMaint2024!' | chpasswd

# Ensure home directory exists with correct ownership
mkdir -p /home/nightshift
chown nightshift:nightshift /home/nightshift
chmod 750 /home/nightshift

echo "[users] nightshift account created."
