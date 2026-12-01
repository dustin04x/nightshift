#!/bin/sh
# maintenance.sh — Configure the overnight maintenance infrastructure
# and the deliberate PATH-based privilege escalation vulnerability.
#
# Design:
#   /etc/cron.d/nightshift-maintenance runs /usr/local/bin/maintenance-runner
#   as root every minute. maintenance-runner invokes `nightly-cleanup` by
#   name (no absolute path). cron's PATH places /opt/maintenance/bin FIRST.
#   /opt/maintenance/bin is owned/writable by nightshift, so nightshift can
#   plant a malicious nightly-cleanup that runs with root privileges.
set -eu

echo "[maintenance] Setting up overnight maintenance infrastructure..."

# ---------------------------------------------------------------------------
# Directory layout
# ---------------------------------------------------------------------------
mkdir -p /opt/maintenance/bin
mkdir -p /usr/local/bin
mkdir -p /var/log/maintenance
mkdir -p /etc/cron.d

# ---------------------------------------------------------------------------
# /usr/local/bin/maintenance-runner  (ROOT-OWNED, not writable by nightshift)
#
# Trusted privileged script invoked by cron. It resolves `nightly-cleanup`
# via PATH — the unsafe trust relationship.
# ---------------------------------------------------------------------------
cat > /usr/local/bin/maintenance-runner <<'RUNNEREOF'
#!/bin/sh
# =======================================================================
# NIGHTSHIFT overnight maintenance runner
# Executed by cron as root every minute.
# =======================================================================
# Nightly cleanup routine. The cleanup command is resolved through PATH
# so that site-local overrides in /opt/maintenance/bin take precedence.
# PATH is configured here with /opt/maintenance/bin FIRST — the unsafe
# trust boundary. maintenance-runner (root-owned) trusts PATH to resolve
# 'nightly-cleanup', and /opt/maintenance/bin is writable by nightshift,
# so a malicious nightly-cleanup planted there executes as root.
export PATH=/opt/maintenance/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
nightly-cleanup
RUNNEREOF

chown root:root /usr/local/bin/maintenance-runner
chmod 755 /usr/local/bin/maintenance-runner

# ---------------------------------------------------------------------------
# /opt/maintenance/bin  (OWNED BY nightshift — writable by the low-priv user)
#
# This directory appears first in root's cron PATH. A normal user can drop
# a nightly-cleanup shim here that will be executed as root.
# ---------------------------------------------------------------------------
chown nightshift:nightshift /opt/maintenance/bin
chmod 775 /opt/maintenance/bin

# Place a legitimate (benign) nightly-cleanup so the system looks normal.
cat > /opt/maintenance/bin/nightly-cleanup <<'CLEANEOF'
#!/bin/sh
# Legitimate nightly cleanup (template).
# Performs log rotation and temp-file cleanup for the maintenance window.
/bin/rm -f /var/tmp/maintenance/*.tmp 2>/dev/null || true
/bin/echo "nightly-cleanup: maintenance cycle complete" >> /var/log/maintenance/cron.log 2>/dev/null || true
exit 0
CLEANEOF
chown nightshift:nightshift /opt/maintenance/bin/nightly-cleanup
chmod 755 /opt/maintenance/bin/nightly-cleanup

# ---------------------------------------------------------------------------
# /etc/cron.d/nightshift-maintenance  (ROOT-OWNED cron definition)
#
# PATH deliberately includes /opt/maintenance/bin first — the unsafe PATH
# configuration that makes the privilege escalation deterministic.
# ---------------------------------------------------------------------------
cat > /etc/cron.d/nightshift-maintenance <<'CRONEOF'
# Run the overnight maintenance runner as root every minute.
# maintenance-runner (root-owned) resolves 'nightly-cleanup' via PATH,
# which includes /opt/maintenance/bin FIRST. Since /opt/maintenance/bin
# is writable by nightshift, a malicious nightly-cleanup planted there
# executes with root privileges.
* * * * * root /usr/local/bin/maintenance-runner >> /var/log/maintenance/cron.log 2>&1
CRONEOF

chown root:root /etc/cron.d/nightshift-maintenance
chmod 644 /etc/cron.d/nightshift-maintenance

# Touch the cron log so it exists
touch /var/log/maintenance/cron.log
chown nightshift:nightshift /var/log/maintenance/cron.log 2>/dev/null || true

echo "[maintenance] PATH-based privilege escalation configured."
