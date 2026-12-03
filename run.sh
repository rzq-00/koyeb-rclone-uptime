#!/bin/sh
set -eu
umask 077

RCLONE_CONFIG=/tmp/rclone.conf
DB_PATH=/app/data/kuma.db
BACKUP_PATH=/app/data/kuma_backup.db
REMOTE_DIR="r2:/$BUCKET/kuma"
REMOTE_PATH="$REMOTE_DIR/kuma_backup.db"

cat > "$RCLONE_CONFIG" <<EOF2
[r2]
type = s3
provider = Other
env_auth = false
access_key_id = ${ACCESS_ID}
secret_access_key = ${ACCESS_SECRET_KEY}
endpoint = ${ENDPOINT}
EOF2
chmod 600 "$RCLONE_CONFIG"

# Storage harus bisa diakses. Gagal akses != backup belum ada.
if ! rclone --config "$RCLONE_CONFIG" lsf "$REMOTE_DIR" >/tmp/remote-list.txt 2>/tmp/remote-list.err; then
  echo "Storage backup tidak dapat diakses; startup dihentikan." >&2
  cat /tmp/remote-list.err >&2 || true
  exit 1
fi

if grep -qx 'kuma_backup.db' /tmp/remote-list.txt; then
  echo "Restoring database from backup..."
  rclone --config "$RCLONE_CONFIG" copyto "$REMOTE_PATH" "$DB_PATH.restore"
  test "$(sqlite3 "$DB_PATH.restore" 'PRAGMA integrity_check;')" = "ok"
  mv "$DB_PATH.restore" "$DB_PATH"
else
  echo "Backup belum ada; database baru akan dibuat."
fi

echo "Starting Uptime Kuma..."
npm start &
KUMA_PID=$!
trap 'kill "$KUMA_PID" 2>/dev/null || true' INT TERM

# Tunggu sampai web benar-benar menjawab dan proses masih hidup.
i=0
until curl -fsS "http://127.0.0.1:${UPTIME_KUMA_PORT:-3001}/" >/dev/null 2>&1; do
  kill -0 "$KUMA_PID" 2>/dev/null || { echo "Uptime Kuma berhenti saat startup." >&2; exit 1; }
  i=$((i+1))
  [ "$i" -lt 60 ] || { echo "Uptime Kuma tidak siap dalam 60 detik." >&2; kill "$KUMA_PID" 2>/dev/null || true; exit 1; }
  sleep 1
done

backup_once() {
  sqlite3 "$DB_PATH" ".backup \"$BACKUP_PATH.tmp\""
  test "$(sqlite3 "$BACKUP_PATH.tmp" 'PRAGMA integrity_check;')" = "ok"
  mv "$BACKUP_PATH.tmp" "$BACKUP_PATH"
  STAMP=$(date +%Y%m%d%H%M%S)
  VERSIONED="$REMOTE_DIR/kuma_backup-$STAMP.db"
  rclone --config "$RCLONE_CONFIG" copyto "$BACKUP_PATH" "$VERSIONED"
  rclone --config "$RCLONE_CONFIG" lsf "$REMOTE_DIR" | grep -qx "kuma_backup-$STAMP.db"
  rclone --config "$RCLONE_CONFIG" copyto "$VERSIONED" "$REMOTE_PATH"
}

while kill -0 "$KUMA_PID" 2>/dev/null; do
  echo "Attempting to backup database..."
  if backup_once; then
    echo "backup finish"
  else
    echo "Backup gagal; backup aktif lama tidak diganti." >&2
  fi
  sleep 21600 &
  wait $! || true
done

echo "Uptime Kuma berhenti." >&2
exit 1
