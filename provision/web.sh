#!/bin/sh
# web.sh — Build the NIGHTSHIFT maintenance portal served by nginx.
#
# The portal is an abandoned internal maintenance dashboard. It contains
# an intentionally exposed deployment artifact (a backup archive) that
# discloses credentials for the nightshift account.
set -eu

echo "[web] Setting up nginx maintenance portal..."

WWW=/var/www/localhost/htdocs
ASSETS=$WWW/downloads

mkdir -p "$ASSETS"
mkdir -p /etc/nginx/http.d

# ---------------------------------------------------------------------------
# index.html — abandoned maintenance dashboard
# ---------------------------------------------------------------------------
cat > "$WWW/index.html" <<'HTMLEOF'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>NIGHTSHIFT — Overnight Maintenance Console</title>
<style>
  :root { --bg:#0b1021; --panel:#141b33; --text:#d7deed; --accent:#38bdf8; --muted:#8b93b7; --danger:#f87171; }
  * { box-sizing: border-box; margin: 0; padding: 0; }
  body { background: var(--bg); color: var(--text); font-family: ui-monospace, SFMono-Regular, Menlo, monospace; line-height: 1.5; }
  header { background: #0f172a; border-bottom: 1px solid #1e294b; padding: 16px 24px; }
  header h1 { letter-spacing: 0.12em; font-size: 1.25rem; text-transform: uppercase; }
  header span { color: var(--accent); font-weight: bold; }
  main { max-width: 980px; margin: 32px auto; padding: 0 24px; }
  .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 16px; margin-top: 24px; }
  .card { background: var(--panel); border: 1px solid #273254; border-radius: 8px; padding: 20px; }
  .card h2 { font-size: 0.9rem; text-transform: uppercase; letter-spacing: 0.08em; color: var(--muted); margin-bottom: 12px; border-bottom: 1px solid #273254; padding-bottom: 8px; }
  .status { display: flex; justify-content: space-between; align-items: baseline; margin: 10px 0; font-size: 0.95rem; }
  .ok { color: #4ade80; }
  .warn { color: #fbbf24; }
  .mono { font-family: ui-monospace, monospace; font-size: 0.85rem; background: #0b1021; padding: 2px 6px; border-radius: 4px; }
  a { color: var(--accent); text-decoration: underline; }
  a:hover { color: #7dd3fc; }
  .note { font-size: 0.85rem; color: var(--muted); margin-top: 24px; border-top: 1px solid #273254; padding-top: 16px; }
  .badge { display: inline-block; font-size: 0.75rem; padding: 2px 8px; border-radius: 4px; background: #1e294b; color: var(--muted); margin-left: 8px; }
</style>
</head>
<body>
<header>
  <h1>NIGHTSHIFT <span>&#9733;</span> Overnight Maintenance Console</h1>
</header>
<main>
  <h2 style="margin-bottom:16px; font-size:1rem; color:var(--muted); text-transform:uppercase; letter-spacing:0.1em;">System status</h2>
  <div class="grid">
    <div class="card">
      <h2>Overnight Maintenance</h2>
      <div class="status"><span>Maintenance window</span><span class="ok">ACTIVE</span></div>
      <div class="status"><span>Last run</span><span class="mono">2024-11-29 02:00:00</span></div>
      <div class="status"><span>Next run</span><span class="warn">2024-11-30 02:00:00</span></div>
      <div class="status"><span>Engine</span><span class="mono">nightly-cleanup v1.4</span></div>
    </div>
    <div class="card">
      <h2>Deployment artifacts</h2>
      <p style="font-size:0.85rem;color:var(--muted);margin-bottom:10px;">Forgotten build output from the last maintenance cycle.</p>
      <a href="downloads/nightshift-backup-20241129.tar.bz2" class="mono">nightshift-backup-20241129.tar.bz2</a>
      <span class="badge">2.1 MB</span>
    </div>
    <div class="card">
      <h2>Service health</h2>
      <div class="status"><span>SSH</span><span class="ok">LISTENING</span></div>
      <div class="status"><span>HTTP</span><span class="ok">LISTENING</span></div>
      <div class="status"><span>CRON</span><span class="ok">RUNNING</span></div>
      <div class="status"><span>Uptime</span><span class="mono">12 days, 04:12</span></div>
    </div>
    <div class="card">
      <h2>Administrative notes</h2>
      <p style="font-size:0.82rem;color:var(--muted);">Original administrator departed without handover. This system continues running automated overnight maintenance tasks unattended. Do not interrupt the nightly maintenance window.</p>
    </div>
  </div>
  <div class="note">
    NIGHTSHIFT infrastructure &mdash; overnight maintenance console. Internal use only. This dashboard is not connected to the public internet.
  </div>
</main>
</body>
</html>
HTMLEOF

# ---------------------------------------------------------------------------
# deployment artifact: a backup archive that leaks nightshift credentials
# ---------------------------------------------------------------------------
BUILD=/tmp/nightshift-backup-content
rm -rf "$BUILD"
mkdir -p "$BUILD/etc/nightshift" "$BUILD/opt/maintenance" "$BUILD/var/log/maintenance"

cat > "$BUILD/etc/nightshift/credentials.env" <<'ENVEOF'
# NIGHTSHIFT maintenance service account credentials
# Recovered from decommissioned bastion host (DO NOT COMMIT TO VERSION CONTROL)
NIGHTSHIFT_USER=nightshift
NIGHTSHIFT_PASS=NightShiftMaint2024!
NIGHTSHIFT_UID=1001
ENVEOF

cat > "$BUILD/opt/maintenance/maintenance.conf" <<'CONFEOF'
# nightly maintenance runner configuration
MAINTENANCE_USER=nightshift
MAINTENANCE_INTERVAL=3600
MAINTENANCE_PATH=/opt/maintenance/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
CONFEOF

cat > "$BUILD/var/log/maintenance/last-run.log" <<'LOGEOF'
[2024-11-29 02:00:00] nightly-cleanup started (pid 312)
[2024-11-29 02:00:01] cleanup /var/tmp/maintenance complete
[2024-11-29 02:00:02] nightly-cleanup finished (exit 0)
LOGEOF

# Create the compressed artifact
tar -C "$BUILD" -cjf "$ASSETS/nightshift-backup-20241129.tar.bz2" etc opt var
rm -rf "$BUILD"

chown -R root:root "$WWW"
chmod -R 755 "$WWW"
chmod 644 "$ASSETS/nightshift-backup-20241129.tar.bz2"

# ---------------------------------------------------------------------------
# nginx server block
# ---------------------------------------------------------------------------
cat > /etc/nginx/http.d/nightshift.conf <<'NGINXEOF'
server {
    listen       80 default_server;
    server_name  _;
    root         /var/www/localhost/htdocs;
    index        index.html;

    location / {
        try_files $uri $uri/ /index.html;
    }

    # Exposed maintenance downloads (intentionally accessible)
    location /downloads/ {
        autoindex off;
    }

    error_page   404 /404.html;
    location = /404.html {
        internal;
    }
}
NGINXEOF

# Remove the stock default server that shadows nightshift.conf
rm -f /etc/nginx/http.d/default.conf

echo "[web] nginx maintenance portal configured."
