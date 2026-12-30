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

hash_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    echo "ERROR: sha256sum atau shasum tidak ditemukan" >&2
    return 1
  fi
}

EXPECTED_SUM="$(tr -d '\r' < "$CHECKSUM_FILE" | awk '{print $1}' | tr '[:upper:]' '[:lower:]')"
ACTUAL_SUM="$(hash_sha256 "$BACKUP_FILE" | tr '[:upper:]' '[:lower:]')"

case "$EXPECTED_SUM" in
  ''|*[!0-9a-f]*)
    echo "ERROR: format checksum tidak valid di $CHECKSUM_FILE" >&2
    exit 1
    ;;
esac

if [ "$EXPECTED_SUM" != "$ACTUAL_SUM" ]; then
  echo "ERROR: checksum tidak cocok! Backup rusak atau dimodifikasi. Restore dibatalkan." >&2
  exit 1
fi

if ! gzip -t "$BACKUP_FILE" 2>/dev/null; then
  echo "ERROR: file gzip rusak! Restore dibatalkan." >&2
  exit 1
fi

echo "Checksum dan integritas gzip valid. Memulihkan ke database $DB_NAME..."

gunzip -c "$BACKUP_FILE" | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" >/dev/null

echo "Restore selesai dari: $BACKUP_FILE"
