# NIGHTSHIFT

NIGHTSHIFT is a deliberately vulnerable Alpine Linux virtual machine (VulNyx
challenge) built as a bootable QEMU/VirtualBox disk image. It is designed as a
penetration-testing exercise: starting from an unauthenticated network position,
recover credentials from an exposed deployment artifact, gain a low-privileged
shell, then escalate to root via a PATH-based privilege escalation in the
overnight maintenance cron.

## Artifacts

| File | Description |
|------|-------------|
| `dist/nightshift.qcow2` | QEMU/KVM disk image |
| `dist/nightshift.img`   | Raw disk image |
| `dist/nightshift.ova`   | VirtualBox appliance |
| `dist/SHA256SUMS`       | SHA-256 checksums |
| `dist/BUILD_INFO.txt`   | Build metadata |

## Accounts

- `nightshift` / `NightShiftMaint2024!` — low-privileged foothold account (uid 1001)

## Flags

- User flag: `/home/nightshift/user.txt` (owner nightshift, mode 644)
- Root flag: `/root/root.txt` (owner root, mode 600)

## Vulnerability

`/etc/cron.d/nightshift-maintenance` runs `/usr/local/bin/maintenance-runner` as
root every minute. `maintenance-runner` invokes `nightly-cleanup` by name (no
absolute path) with `PATH=/opt/maintenance/bin:...`. `/opt/maintenance/bin` is
owned and writable by `nightshift`, so a malicious `nightly-cleanup` planted
there executes with root privileges.

## Shell note

The build/test scripts carry `#!/bin/bash` shebangs and run under bash regardless
of your interactive shell. If you use fish, invoke them directly (`./scripts/build.sh`)
rather than sourcing them.

Requires Docker, QEMU (`qemu-img`, `qemu-system-x86_64`), and standard
coreutils.

```sh
./scripts/build.sh
```

Stages: build rootfs image → export tar → build image-builder → create bootable
disk → convert to qcow2 → package OVA → write checksums/build info.

## Test

```sh
./scripts/test.sh            # boot + SSH + HTTP + artifact checks
./scripts/boot-validate.sh   # extended boot validation
./scripts/exploit-validate.sh # full attack-chain validation
```

## Intended Attack Chain

1. Port discovery: SSH (22) and HTTP (80).
2. HTTP enumeration of the maintenance portal.
3. Download the exposed backup artifact
   `downloads/nightshift-backup-20241129.tar.bz2`.
4. Extract `etc/nightshift/credentials.env` to recover `nightshift` credentials.
5. SSH in as `nightshift`.
6. Enumerate `/opt/maintenance/bin`, `maintenance-runner`, and the cron file.
7. Discover that `/opt/maintenance/bin` is writable and precedes system dirs in
   root's cron PATH.
8. Plant a malicious `nightly-cleanup` that creates a setuid-root shell.
9. Wait for cron (≤ 1 min) to execute it.
10. Invoke the setuid shell to obtain uid 0 and read both flags.

## Security Notes

This image is intentionally insecure and must never be exposed to an untrusted
network. Use only in isolated lab environments.
