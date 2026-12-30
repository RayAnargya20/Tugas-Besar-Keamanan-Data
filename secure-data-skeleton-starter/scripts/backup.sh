#!/bin/sh
set -eu

# Load .env jika belum dimuat
if [ -f .env ]; then
  set -a
  . ./.env
  set +a
fi

BACKUP_DIR="${BACKUP_DIR:-backups}"
POLICY_FILE="${POLICY_FILE:-policy.json}"
DB_USER="${DB_USER:-postgres}"
DB_NAME="${DB_NAME:-onprem_db}"

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

# Ambil retention_count dari policy.json lewat cmd/policy
RETENTION="$(POLICY_FILE="$POLICY_FILE" go run ./cmd/policy retention_count)"

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
BACKUP_FILE="$BACKUP_DIR/backup_${TIMESTAMP}.sql.gz"
TMP_FILE="${BACKUP_FILE}.tmp"
CHECKSUM_FILE="${BACKUP_FILE}.sha256"

# Dump database dari container Docker Compose lalu kompresi
docker compose exec -T db pg_dump -U "$DB_USER" -d "$DB_NAME" --clean --if-exists | gzip -9 > "$TMP_FILE"

if [ ! -s "$TMP_FILE" ]; then
  rm -f "$TMP_FILE"
  echo "ERROR: backup gagal atau file kosong" >&2
  exit 1
fi

mv "$TMP_FILE" "$BACKUP_FILE"
chmod 600 "$BACKUP_FILE"

# Buat checksum SHA-256 (gunakan basename agar mudah dipindahkan/diverifikasi)
(
  cd "$BACKUP_DIR"
  sha256sum "$(basename "$BACKUP_FILE")" > "$(basename "$CHECKSUM_FILE")"
)
chmod 600 "$CHECKSUM_FILE"

echo "Backup berhasil dibuat: $BACKUP_FILE"
echo "Checksum berhasil dibuat: $CHECKSUM_FILE"

# Terapkan retensi: simpan hanya N backup terbaru
OLD_BACKUPS="$(ls -1t "$BACKUP_DIR"/backup_*.sql.gz 2>/dev/null | tail -n +"$((RETENTION + 1))" || true)"
if [ -n "$OLD_BACKUPS" ]; then
  echo "$OLD_BACKUPS" | while IFS= read -r old; do
    rm -f "$old" "${old}.sha256"
    echo "Retensi: menghapus backup lama $old"
  done
fi
