#!/usr/bin/env bash
# Back up the Synapse database, media, signing key and configs.
# Keeps the last $KEEP daily backups. Copy /var/backups/matrix off this machine regularly.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)"; exit 1; }

DEST_ROOT="/var/backups/matrix"
KEEP=7
DATE="$(date +%F)"
DEST="$DEST_ROOT/$DATE"

mkdir -p "$DEST"
chmod 700 "$DEST_ROOT"

# Database: custom format, restorable with pg_restore (root writes the file)
# shellcheck disable=SC2024
sudo -u postgres pg_dump -Fc synapse > "$DEST/synapse.dump"

# Media uploads
tar -czf "$DEST/media.tar.gz" /var/lib/matrix-synapse/media

# Signing key and configs (contain secrets: the backup dir is root-only)
tar -czf "$DEST/config.tar.gz" \
  /etc/matrix-synapse \
  /etc/nginx/sites-available

# Remove old backups
find "$DEST_ROOT" -mindepth 1 -maxdepth 1 -type d -mtime +"$KEEP" -exec rm -rf {} +

echo "Backup written to $DEST ($(du -sh "$DEST" | cut -f1))"
