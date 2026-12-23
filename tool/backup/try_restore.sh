#!/usr/bin/env bash
# Membuktikan sebuah backup bisa dipulihkan: menyalakan PostgreSQL sekali pakai
# di mesin ini, memulihkan berkasnya, lalu menghapusnya lagi.
#
#   BACKUP_ENCRYPTION_PASSPHRASE=... tool/backup/try_restore.sh backup.dump.gpg
#
# Tanpa berkas: membuat komplek contoh, mem-backup, memulihkan, dan
# membandingkan isinya (dipakai CI).
set -euo pipefail

FILE="${1:-}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PG_BIN="${PG_BIN:-$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)}"
export PG_BIN
PORT="${TRY_RESTORE_PORT:-55439}"
WORK="$(mktemp -d /tmp/jk_restore.XXXXXX)"
chmod 755 "$WORK"

as_pg() { if [ "$(id -u)" = 0 ]; then sudo -u postgres "$@"; else "$@"; fi; }
if [ "$(id -u)" = 0 ]; then chown postgres "$WORK"; fi
cleanup() {
  as_pg "$PG_BIN/pg_ctl" -D "$WORK/data" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

as_pg "$PG_BIN/initdb" -D "$WORK/data" -U postgres --auth=trust -E UTF8 >/dev/null
as_pg "$PG_BIN/pg_ctl" -D "$WORK/data" -l "$WORK/log" \
  -o "-p $PORT -k $WORK -c listen_addresses=''" -w start >/dev/null

url() { echo "postgresql://postgres@/$1?host=$WORK&port=$PORT"; }
new_db() {
  "$PG_BIN/psql" "$(url postgres)" -X -q -c "CREATE DATABASE $1"
  PGOPTIONS="-c client_min_messages=warning" "$PG_BIN/psql" "$(url "$1")" -X -q \
    -v ON_ERROR_STOP=1 -f "$ROOT/tool/sql_test/bootstrap.sql" >/dev/null
}

if [ -n "$FILE" ]; then
  new_db hasil
  DB_URL="$(url hasil)" "$ROOT/tool/backup/restore.sh" "$FILE"
  exit 0
fi

BACKUP_ENCRYPTION_PASSPHRASE="$(openssl rand -hex 20)"
export BACKUP_ENCRYPTION_PASSPHRASE
export PGOPTIONS="-c client_min_messages=warning"
new_db asal
for f in "$ROOT"/supabase/migrations/*.sql; do
  "$PG_BIN/psql" "$(url asal)" -X -q -v ON_ERROR_STOP=1 -f "$f" >/dev/null
done
"$PG_BIN/psql" "$(url asal)" -X -q -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
SELECT set_config('request.jwt.claims', '{"sub":"uji_backup","role":"authenticated","kind":"user"}', FALSE);
SET ROLE authenticated;
SELECT create_complex('Komplek Uji Backup', E'Pak "Uji"\tCoba', '0812333999', 100000, 0);
SQL

DB_URL="$(url asal)" "$ROOT/tool/backup/backup.sh" "$WORK/uji.dump.gpg"
new_db hasil
DB_URL="$(url hasil)" "$ROOT/tool/backup/restore.sh" "$WORK/uji.dump.gpg"

isi() { "$PG_BIN/pg_dump" "$(url "$1")" --no-owner --schema=public --schema=app |
  grep -v '^\\\(un\)\?restrict ' | sort | sha256sum; }
if [ "$(isi asal)" != "$(isi hasil)" ]; then
  echo "GAGAL: data, skema, atau hak akses hasil pemulihan berbeda dari asalnya." >&2
  exit 1
fi
if DB_URL="$(url asal)" "$ROOT/tool/backup/restore.sh" "$WORK/uji.dump.gpg" 2>/dev/null; then
  echo "GAGAL: database yang sudah berisi seharusnya ditolak." >&2
  exit 1
fi
if BACKUP_ENCRYPTION_PASSPHRASE="$(openssl rand -hex 20)" \
  DB_URL="$(url postgres)" "$ROOT/tool/backup/restore.sh" "$WORK/uji.dump.gpg" 2>/dev/null; then
  echo "GAGAL: kata sandi yang salah seharusnya ditolak." >&2
  exit 1
fi
echo "Uji backup dan pemulihan lulus: data, skema, dan hak akses sama persis."
