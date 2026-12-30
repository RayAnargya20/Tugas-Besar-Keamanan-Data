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

RPO_HOURS="$(POLICY_FILE="$POLICY_FILE" go run ./cmd/policy rpo_hours)"
RTO_MINUTES="$(POLICY_FILE="$POLICY_FILE" go run ./cmd/policy rto_minutes)"
RTO_SECONDS=$((RTO_MINUTES * 60))
RPO_SECONDS=$((RPO_HOURS * 3600))

CORRUPT_BACKUP=""
cleanup() {
  if [ -n "$CORRUPT_BACKUP" ]; then
    rm -f "$CORRUPT_BACKUP" "${CORRUPT_BACKUP}.sha256"
  fi
}
trap cleanup EXIT INT TERM

file_mtime_epoch() {
  if date -r "$1" +%s >/dev/null 2>&1; then
    date -r "$1" +%s
  elif stat -c %Y "$1" >/dev/null 2>&1; then
    stat -c %Y "$1"
  else
    stat -f %m "$1"
  fi
}

count_rows() {
  docker compose exec -T db psql -t -A -U "$DB_USER" -d "$DB_NAME" -c \
    "SELECT (SELECT count(*) FROM users) + (SELECT count(*) FROM participants) + (SELECT count(*) FROM releases) + (SELECT count(*) FROM audit_logs);"
}

count_participants() {
  docker compose exec -T db psql -t -A -U "$DB_USER" -d "$DB_NAME" -c \
    "SELECT count(*) FROM participants;"
}

echo "=== DISASTER RECOVERY DRILL ==="
echo "Tanggal: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "Target RTO: ${RTO_MINUTES} menit (${RTO_SECONDS} detik)"
echo "Target RPO: ${RPO_HOURS} jam (${RPO_SECONDS} detik)"

BEFORE_TOTAL="$(count_rows)"
BEFORE_PARTICIPANTS="$(count_participants)"
echo "Baris sebelum bencana - total: ${BEFORE_TOTAL}, participants: ${BEFORE_PARTICIPANTS}"

sh scripts/backup.sh
LATEST_BACKUP="$(ls -1t "$BACKUP_DIR"/backup_*.sql.gz | head -n 1)"
echo "Backup terbaru: ${LATEST_BACKUP}"

NOW_EPOCH="$(date +%s)"
FILE_EPOCH="$(file_mtime_epoch "$LATEST_BACKUP")"
AGE_SECONDS=$((NOW_EPOCH - FILE_EPOCH))
echo "Usia backup: ${AGE_SECONDS} detik (maks RPO: ${RPO_SECONDS} detik)"
if [ "$AGE_SECONDS" -gt "$RPO_SECONDS" ]; then
  echo "FAIL: backup melebihi batas RPO" >&2
  exit 1
fi

echo "Menghapus seluruh isi basis data (simulasi bencana)..."
docker compose exec -T db psql -v ON_ERROR_STOP=1 -U "$DB_USER" -d "$DB_NAME" -c \
  "TRUNCATE users, participants, releases, audit_logs RESTART IDENTITY CASCADE;" >/dev/null
WIPED_TOTAL="$(count_rows)"
echo "Baris setelah bencana: ${WIPED_TOTAL}"

START_EPOCH="$(date +%s)"
sh scripts/restore.sh "$LATEST_BACKUP"
END_EPOCH="$(date +%s)"
ELAPSED=$((END_EPOCH - START_EPOCH))

AFTER_TOTAL="$(count_rows)"
AFTER_PARTICIPANTS="$(count_participants)"

echo "Baris sesudah pulih - total: ${AFTER_TOTAL}, participants: ${AFTER_PARTICIPANTS}"
echo "Waktu pulih: ${ELAPSED} detik (target RTO: ${RTO_SECONDS} detik)"

if [ "$AFTER_TOTAL" -ne "$BEFORE_TOTAL" ]; then
  echo "FAIL: jumlah baris tidak sama (sebelum=${BEFORE_TOTAL}, sesudah=${AFTER_TOTAL})" >&2
  exit 1
fi

if [ "$ELAPSED" -gt "$RTO_SECONDS" ]; then
  echo "FAIL: waktu pemulihan melebihi RTO (${ELAPSED}s > ${RTO_SECONDS}s)" >&2
  exit 1
fi

CORRUPT_BACKUP="$BACKUP_DIR/.tmp_corrupt_drill_$$.sql.gz"
cp "$LATEST_BACKUP" "$CORRUPT_BACKUP"
cp "${LATEST_BACKUP}.sha256" "${CORRUPT_BACKUP}.sha256"
printf 'korup\n' >> "$CORRUPT_BACKUP"

if sh scripts/restore.sh "$CORRUPT_BACKUP" >/dev/null 2>&1; then
  echo "FAIL: backup rusak malah diterima!" >&2
  exit 1
else
  echo "PASS: backup rusak berhasil ditolak"
fi

rm -f "$CORRUPT_BACKUP" "${CORRUPT_BACKUP}.sha256"
CORRUPT_BACKUP=""

FINAL_TOTAL="$(count_rows)"
if [ "$FINAL_TOTAL" -ne "$BEFORE_TOTAL" ]; then
  echo "FAIL: data berubah setelah percobaan restore backup rusak" >&2
  exit 1
fi

echo "=== DRILL BERHASIL (SEMUA BARIS KEMBALI DALAM RTO & RPO) ==="
