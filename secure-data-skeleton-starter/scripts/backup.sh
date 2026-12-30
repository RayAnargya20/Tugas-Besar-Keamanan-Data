#!/bin/sh
set -eu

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

RETENTION="$(POLICY_FILE="$POLICY_FILE" go run ./cmd/policy retention_count)"
case "$RETENTION" in
  ''|*[!0-9]*)
    echo "ERROR: retention_count tidak valid: $RETENTION" >&2
    exit 1
    ;;
esac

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

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
BACKUP_FILE="$BACKUP_DIR/backup_${TIMESTAMP}.sql.gz"
TMP_FILE="${BACKUP_FILE}.tmp.$$"
CHECKSUM_FILE="${BACKUP_FILE}.sha256"

cleanup() {
  rm -f "$TMP_FILE"
}
trap cleanup EXIT INT TERM

docker compose exec -T db pg_dump -U "$DB_USER" -d "$DB_NAME" --clean --if-exists | gzip -9 > "$TMP_FILE"

if [ ! -s "$TMP_FILE" ]; then
  echo "ERROR: backup gagal atau file kosong" >&2
  exit 1
fi

mv "$TMP_FILE" "$BACKUP_FILE"
trap - EXIT INT TERM
chmod 600 "$BACKUP_FILE"

SUM="$(hash_sha256 "$BACKUP_FILE")"
printf '%s  %s\n' "$SUM" "$(basename "$BACKUP_FILE")" > "$CHECKSUM_FILE"
chmod 600 "$CHECKSUM_FILE"

echo "Backup berhasil dibuat: $BACKUP_FILE"
echo "Checksum berhasil dibuat: $CHECKSUM_FILE"

# Simpan hanya N backup terbaru sesuai retention_count
if [ "$RETENTION" -gt 0 ]; then
  OLD_BACKUPS="$(ls -1t "$BACKUP_DIR"/backup_*.sql.gz 2>/dev/null | tail -n +"$((RETENTION + 1))" || true)"
  if [ -n "$OLD_BACKUPS" ]; then
    echo "$OLD_BACKUPS" | while IFS= read -r old; do
      [ -n "$old" ] || continue
      rm -f "$old" "${old}.sha256"
      echo "Retensi: menghapus backup lama $old"
    done
  fi
fi
