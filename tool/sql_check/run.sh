#!/usr/bin/env bash
# Applies every migration in supabase/migrations to a throwaway local Postgres
# and then runs the scenario files in tool/sql_check/scenarios/*.sql.
# Usage: tool/sql_check/run.sh   (needs Postgres 16 binaries; no Supabase needed)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PGBIN="${PGBIN:-/usr/lib/postgresql/16/bin}"
WORK="$(mktemp -d)"
PORT="${PGPORT_CHECK:-54329}"
RUN_AS=()
if [ "$(id -u)" = "0" ]; then chown postgres "$WORK"; RUN_AS=(su postgres -c); fi
run() { if [ ${#RUN_AS[@]} -gt 0 ]; then "${RUN_AS[@]}" "$*"; else bash -c "$*"; fi; }
run "$PGBIN/initdb -D $WORK/data -A trust >/dev/null"
run "$PGBIN/pg_ctl -D $WORK/data -o '-p $PORT -k $WORK' -l $WORK/log start >/dev/null"
trap 'run "$PGBIN/pg_ctl -D $WORK/data stop -m fast >/dev/null"; rm -rf "$WORK"' EXIT
P=(psql -h "$WORK" -p "$PORT" -U postgres -v ON_ERROR_STOP=1 -q)
"${P[@]}" -c "CREATE DATABASE jk"
"${P[@]}" -d jk -f "$ROOT/tool/sql_check/supabase_stub.sql"
for f in "$ROOT"/supabase/migrations/*.sql; do
  PGOPTIONS='-c search_path=public,extensions' "${P[@]}" -d jk -f "$f" >/dev/null
done
echo "Migrations OK"
for f in "$ROOT"/tool/sql_check/scenarios/*.sql; do
  [ -e "$f" ] || continue
  echo "== $(basename "$f")"
  "${P[@]}" -d jk -f "$f"
done

# Reset data uji (tool/reset): semua data hilang, struktur tetap, komplek
# baru bisa langsung dibuat lagi.
echo "== reset_test_data.sql"
"${P[@]}" -d jk -f "$ROOT/tool/reset/reset_test_data.sql" 2>/dev/null
"${P[@]}" -d jk <<'SQL'
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM complexes) = 0, 'komplek masih ada';
  ASSERT (SELECT count(*) FROM users) = 0, 'akun masih ada';
  ASSERT (SELECT count(*) FROM bills) = 0, 'tagihan masih ada';
  ASSERT (SELECT count(*) FROM schema_migrations) > 0, 'riwayat migrasi ikut terhapus';
END $$;
SET request.jwt.claims = '{"sub":"uid-after-reset","email":"baru@example.com"}';
SELECT count(*) = 1 AS komplek_baru_bisa_dibuat
FROM create_complex_v2('Komplek Baru','Pak Baru','081200009999','A','1','occupied','BCA','1234567890','Pak Baru',100000,50000,'op_reset');
SQL
echo "reset_test_data OK"
