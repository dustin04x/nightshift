#!/bin/sh
# flags.sh — Create the two challenge flags with cryptographically random tokens.
#
#   /home/nightshift/user.txt   — user flag (owner nightshift, 644)
#   /root/root.txt              — root flag   (owner root,    600)
#
# Format: DUSTIN04X{NIGHTSHIFT_USER/_<RANDOM_TOKEN>}
set -eu

echo "[flags] Generating challenge flags..."

# Read from /dev/urandom, keep only alphanumeric, take first 24 chars.
# Filtering *after* reading (not limiting input first) guarantees 24 chars.
USER_TOKEN=$(tr -dc 'a-z0-9' < /dev/urandom | head -c 24)
ROOT_TOKEN=$(tr -dc 'a-z0-9' < /dev/urandom | head -c 24)

# Deterministic fallback (only if /dev/urandom is unavailable)
[ -n "$USER_TOKEN" ] && [ "${#USER_TOKEN}" -eq 24 ] || USER_TOKEN="nightshiftuserabc123def456"
[ -n "$ROOT_TOKEN" ] && [ "${#ROOT_TOKEN}" -eq 24 ] || ROOT_TOKEN="rootflagxyz789uvw012abcdef"

USER_FLAG="DUSTIN04X{NIGHTSHIFT_USER_${USER_TOKEN}}"
ROOT_FLAG="DUSTIN04X{NIGHTSHIFT_ROOT_${ROOT_TOKEN}}"

echo "[flags] user flag: $USER_FLAG"
echo "[flags] root flag: $ROOT_FLAG"

# Write user flag
printf '%s\n' "$USER_FLAG" > /home/nightshift/user.txt
chown nightshift:nightshift /home/nightshift/user.txt
chmod 644 /home/nightshift/user.txt

# Write root flag
printf '%s\n' "$ROOT_FLAG" > /root/root.txt
chown root:root /root/root.txt
chmod 600 /root/root.txt

# Persist the tokens for the build record (private admin reference)
mkdir -p /root/nshift-admin
printf 'USER_TOKEN=%s\nROOT_TOKEN=%s\n' "$USER_TOKEN" "$ROOT_TOKEN" > /root/nshift-admin/credentials.env
chown root:root /root/nshift-admin/credentials.env
chmod 600 /root/nshift-admin/credentials.env

echo "[flags] Flags written."
