#!/bin/sh
set -eu

if [ $# -lt 1 ] || [ -z "${1:-}" ]; then
  echo "Usage: sh scripts/restore.sh <path-to-backup.sql.gz>" >&2
  exit 1
fi

BACKUP_FILE="$1"
CHECKSUM_FILE="${BACKUP_FILE}.sha256"

if [ -f .env ]; then
  set -a
  . ./.env
  set +a
fi

DB_USER="${DB_USER:-postgres}"
DB_NAME="${DB_NAME:-onprem_db}"

if [ ! -f "$BACKUP_FILE" ]; then
  echo "ERROR: file backup tidak ditemukan: $BACKUP_FILE" >&2
  exit 1
fi

if [ ! -f "$CHECKSUM_FILE" ]; then
  echo "ERROR: file checksum tidak ditemukan: $CHECKSUM_FILE" >&2
  exit 1
fi

# 1. Verifikasi checksum SHA-256 (fail closed sebelum menyentuh DB)
BACKUP_DIR_PATH="$(dirname "$BACKUP_FILE")"
EXPECTED_SUM="$(awk '{print $1}' "$CHECKSUM_FILE")"
ACTUAL_SUM="$(sha256sum "$BACKUP_FILE" | awk '{print $1}')"

if [ -z "$EXPECTED_SUM" ] || [ "$EXPECTED_SUM" != "$ACTUAL_SUM" ]; then
  echo "ERROR: checksum tidak cocok! Backup rusak atau dimodifikasi. Restore dibatalkan." >&2
  exit 1
fi

# 2. Verifikasi integritas arsip gzip sebelum menyentuh DB
if ! gzip -t "$BACKUP_FILE" 2>/dev/null; then
  echo "ERROR: file gzip rusak! Restore dibatalkan." >&2
  exit 1
fi

echo "Checksum dan integritas gzip valid. Memulihkan ke database $DB_NAME..."

# 3. Restore ke PostgreSQL
gunzip -c "$BACKUP_FILE" | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" >/dev/null

echo "Restore selesai dari: $BACKUP_FILE"
