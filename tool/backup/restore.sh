#!/usr/bin/env bash
# Memulihkan backup ke database Supabase yang MASIH KOSONG.
#
#   DB_URL=... BACKUP_ENCRYPTION_PASSPHRASE=... tool/backup/restore.sh backup.dump.gpg
#
# Database yang sudah berisi aplikasi ditolak, jadi data produksi tidak bisa
# tertimpa. Urutannya:
#   1. pasang migrasi sampai versi saat backup dibuat (skema, hak akses, bucket);
#   2. masukkan datanya, lalu cocokkan jumlah baris tiap tabel;
#   3. pasang migrasi yang lebih baru dari backup.
set -euo pipefail

FILE="${1:?Sebutkan berkas backup}"
: "${DB_URL:?DB_URL belum diisi}"
: "${BACKUP_ENCRYPTION_PASSPHRASE:?BACKUP_ENCRYPTION_PASSPHRASE belum diisi}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BIN="${PG_BIN:+$PG_BIN/}"
export PGOPTIONS="${PGOPTIONS:--c client_min_messages=warning}"
# Log GitHub Actions repo ini bisa dibaca umum, jadi pesan error tidak boleh
# memuat isi baris (nama, nomor HP). `terse` membuang DETAIL dan CONTEXT.
PSQL=("${BIN}psql" "$DB_URL" -X -q -v ON_ERROR_STOP=1 -v VERBOSITY=terse -v SHOW_CONTEXT=never)

if [ "$("${PSQL[@]}" -Atc "SELECT to_regclass('public.complexes') IS NULL AND to_regnamespace('app') IS NULL")" != "t" ]; then
  echo "DITOLAK: database tujuan sudah berisi aplikasi. Pakai proyek Supabase baru yang kosong." >&2
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

gpg --batch --yes --quiet --pinentry-mode loopback --passphrase-fd 3 \
  --output "$WORK/db.dump" --decrypt "$FILE" 3<<<"$BACKUP_ENCRYPTION_PASSPHRASE" ||
  { echo "Berkas tidak bisa dibuka: kata sandi salah atau berkas rusak." >&2; exit 1; }

"${BIN}pg_restore" --data-only --no-owner --schema=public --schema=app \
  --file="$WORK/data.raw.sql" "$WORK/db.dump"
# Baris ini hanya dikenal PostgreSQL 17; tanpa dibuang, server 15/16 menolaknya.
sed '/^SET transaction_timeout = 0;$/d' "$WORK/data.raw.sql" > "$WORK/data.sql"
rm "$WORK/data.raw.sql"

# Jumlah baris tiap tabel menurut berkas backup: "skema.tabel jumlah".
awk '
  !in_copy && /^COPY .* FROM stdin;$/ { t = $2; n = 0; in_copy = 1; next }
  in_copy && $0 == "\\." { print t, n; in_copy = 0; next }
  in_copy { n++ }' "$WORK/data.sql" | sort > "$WORK/expected.txt"

VERSION="$(awk '
  /^COPY public\.schema_migrations / { in_copy = 1; next }
  in_copy && $0 == "\\." { exit }
  in_copy { print $1 }' "$WORK/data.sql" | sort | tail -1)"
if [ -z "$VERSION" ]; then
  echo "Berkas backup tidak memuat versi migrasi; tidak bisa dipulihkan." >&2
  exit 1
fi
if ! compgen -G "$ROOT/supabase/migrations/${VERSION}_*.sql" >/dev/null; then
  echo "Backup memakai migrasi $VERSION yang belum ada di kode ini. Pakai kode yang lebih baru." >&2
  exit 1
fi

apply() { # apply sampai|setelah
  local f v
  for f in "$ROOT"/supabase/migrations/*.sql; do
    v="$(basename "$f")"
    v="${v%%_*}"
    if [ "$1" = "sampai" ] && [[ "$v" > "$VERSION" ]]; then continue; fi
    if [ "$1" = "setelah" ] && [[ ! "$v" > "$VERSION" ]]; then continue; fi
    "${PSQL[@]}" -f "$f" >/dev/null
  done
}

echo "1/3 Memasang migrasi sampai $VERSION"
apply sampai

echo "2/3 Memasukkan data"
"${PSQL[@]}" -Atc "
  SELECT format('TRUNCATE %s CASCADE;', string_agg(format('%I.%I', schemaname, tablename), ', '))
  FROM pg_tables WHERE schemaname IN ('public', 'app')" > "$WORK/truncate.sql"
while read -r t _; do
  printf "SELECT '%s ' || count(*) FROM %s;\n" "$t" "$t"
done < "$WORK/expected.txt" > "$WORK/count.sql"
# Mode replica: pemicu tidak jalan, jadi tidak ada notifikasi atau tagihan baru.
# Hitungan ada di transaksi yang sama, supaya jadwal otomatis tidak menyela.
# `sqlstate`: hanya kode error yang tampil, bukan isi datanya.
"${PSQL[@]}" -At -v VERBOSITY=sqlstate --single-transaction -f "$WORK/truncate.sql" \
  -c 'SET session_replication_role = replica' -f "$WORK/data.sql" \
  -c "\\o $WORK/actual.raw" -f "$WORK/count.sql" >/dev/null
sort "$WORK/actual.raw" > "$WORK/actual.txt"
if ! diff "$WORK/expected.txt" "$WORK/actual.txt" >/dev/null; then
  echo "GAGAL: jumlah baris setelah dipulihkan tidak sama dengan isi backup." >&2
  exit 1
fi

echo "3/3 Memasang migrasi yang lebih baru"
apply setelah

# Catatan untuk Supabase CLI, supaya deploy berikutnya tidak memasang ulang.
{
  echo "CREATE SCHEMA IF NOT EXISTS supabase_migrations;"
  echo "CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (version TEXT PRIMARY KEY, statements TEXT[], name TEXT);"
  for f in "$ROOT"/supabase/migrations/*.sql; do
    b="$(basename "$f" .sql)"
    echo "INSERT INTO supabase_migrations.schema_migrations (version, name) VALUES ('${b%%_*}', '${b#*_}') ON CONFLICT DO NOTHING;"
  done
} | "${PSQL[@]}" >/dev/null

echo "Berhasil: $(wc -l < "$WORK/expected.txt") tabel dipulihkan dan jumlah barisnya cocok."
