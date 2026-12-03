#!/usr/bin/env bash
# Restores an encrypted backup into the running database (REPLACES current data).
set -euo pipefail
cd "$(dirname "$0")"; source .env
[ $# -eq 1 ] || { echo "usage: $0 backups/<file>.sql.gz.enc"; exit 1; }
read -p "This replaces ALL data in $POSTGRES_DB. Type YES: " ok; [ "$ok" = "YES" ] || exit 1
docker compose exec -T db psql -U "$POSTGRES_USER" -d postgres -c "DROP DATABASE IF EXISTS ${POSTGRES_DB}_restore;" -c "CREATE DATABASE ${POSTGRES_DB}_restore;"
openssl enc -d -aes-256-cbc -pbkdf2 -pass env:BACKUP_KEY -in "$1" | gunzip | docker compose exec -T db psql -U "$POSTGRES_USER" -d "${POSTGRES_DB}_restore" -q
docker compose stop api
docker compose exec -T db psql -U "$POSTGRES_USER" -d postgres -c "DROP DATABASE $POSTGRES_DB;" -c "ALTER DATABASE ${POSTGRES_DB}_restore RENAME TO $POSTGRES_DB;"
docker compose start api && echo "Restore complete."
