#!/usr/bin/env bash
# Nightly encrypted PostgreSQL backup (run from cron on the server). Requires: docker, openssl.
# Restore test: ./restore.sh <file>  — run it regularly on a staging server.
set -euo pipefail
cd "$(dirname "$0")"; source .env
OUT=backups/school-$(date +%Y%m%d-%H%M%S).sql.gz.enc; mkdir -p backups
docker compose exec -T db pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB" | gzip | \
  openssl enc -aes-256-cbc -pbkdf2 -salt -pass env:BACKUP_KEY -out "$OUT"
find backups -name 'school-*.enc' -mtime +30 -delete   # retention: 30 days (adjust to policy)
echo "Backup written: $OUT"
