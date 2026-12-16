#!/usr/bin/env bash
# Reset TOTAL Supabase staging/lokal Jaga Komplek:
#   1. semua file di SEMUA bucket Storage (lewat Storage API),
#   2. semua data aplikasi di schema public (struktur & migrasi tetap),
#   3. semua akun di Supabase Auth (auth.users),
#   4. opsional: isi ulang data contoh dari supabase/seed.sql.
# Data yang sudah dihapus TIDAK bisa dikembalikan.
#
# Pemakaian:
#   bash tool/reset/reset_staging.sh --dry-run   # hanya tampilkan isi, tidak menghapus
#   bash tool/reset/reset_staging.sh             # reset staging (minta konfirmasi 2x)
#   bash tool/reset/reset_staging.sh --seed      # reset staging lalu isi seed.sql
#   bash tool/reset/reset_staging.sh --local     # reset Supabase lokal (supabase db reset)
#   bash tool/reset/reset_staging.sh --local --no-seed
#
# Pengaturan staging dibaca dari file .env.reset di folder proyek (tidak
# ikut git) atau dari environment variable dengan nama yang sama:
#   STAGING_PROJECT_REF=abcdefghijklmnopqrst   # ref proyek staging
#   PROD_PROJECT_REF=tsrqponmlkjihgfedcba      # ref proyek PRODUKSI (penolak)
#   SUPABASE_DB_URL=postgresql://postgres.<ref>:<password>@<host>:5432/postgres
#   SUPABASE_URL=https://<ref>.supabase.co
#   SUPABASE_SECRET_KEY=<secret key staging>   # atau service_role key lama
# Panduan lengkap: docs/panduan-reset-staging.md
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"

mode="remote"
dry_run=false
seed=""
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=true ;;
    --local) mode="local" ;;
    --seed) seed=true ;;
    --no-seed) seed=false ;;
    -h|--help) sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Argumen tidak dikenal: $arg (lihat --help)" >&2; exit 1 ;;
  esac
done

die() { echo "DIBATALKAN: $*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 belum terpasang. $2"; }

need curl "Pasang curl terlebih dahulu."
need psql "macOS: brew install libpq && brew link --force libpq ; Ubuntu: sudo apt install postgresql-client"

# Baca KEY=VALUE dari .env.reset tanpa menimpa environment yang sudah diisi.
load_env_reset() {
  local file="$root/.env.reset" key line value
  [[ -f "$file" ]] || return 0
  for key in STAGING_PROJECT_REF PROD_PROJECT_REF SUPABASE_DB_URL SUPABASE_URL \
             SUPABASE_SECRET_KEY SUPABASE_SERVICE_ROLE_KEY; do
    [[ -n "${!key:-}" ]] && continue
    line="$(grep -E "^${key}=" "$file" | tail -1 || true)"
    [[ -z "$line" ]] && continue
    value="${line#*=}"
    value="${value%\"}"; value="${value#\"}"; value="${value%\'}"; value="${value#\'}"
    printf -v "$key" '%s' "$value"
  done
}

# Ambil project ref dari URL database Supabase (pooler atau koneksi langsung).
ref_from_db_url() {
  local url="$1"
  if [[ "$url" =~ ://postgres\.([a-z0-9]{20})[:@] ]]; then
    echo "${BASH_REMATCH[1]}"
  elif [[ "$url" =~ @db\.([a-z0-9]{20})\.supabase\.co ]]; then
    echo "${BASH_REMATCH[1]}"
  fi
}

ref_from_api_url() {
  local url="$1"
  if [[ "$url" =~ ^https://([a-z0-9]{20})\.supabase\.co/?$ ]]; then
    echo "${BASH_REMATCH[1]}"
  fi
}

PSQL=()
API_URL=""
API_KEY=""

psql_q() { "${PSQL[@]}" -X -q -v ON_ERROR_STOP=1 "$@"; }

show_counts() {
  psql_q -f "$here/count_test_data.sql"
}

# Kunci rahasia baru (berawalan sb_secret) hanya boleh di header apikey; kunci
# service_role lama (JWT) juga dikirim sebagai Bearer.
storage_api() {
  local method="$1" path="$2" body="${3:-}"
  local args=(-sS -o /tmp/jk_reset_resp.$$ -w '%{http_code}' -X "$method"
              -H "apikey: $API_KEY" -H 'Content-Type: application/json')
  [[ "$API_KEY" == eyJ* ]] && args+=(-H "Authorization: Bearer $API_KEY")
  [[ -n "$body" ]] && args+=(--data "$body")
  local code
  code="$(curl "${args[@]}" "$API_URL/storage/v1/$path")" || code="000"
  if [[ "$code" != 2* ]]; then
    echo "  Storage API $method $path gagal (HTTP $code): $(cat /tmp/jk_reset_resp.$$ 2>/dev/null)" >&2
    rm -f /tmp/jk_reset_resp.$$
    return 1
  fi
  rm -f /tmp/jk_reset_resp.$$
}

remaining_objects() {
  psql_q -A -t -c "select count(*) from storage.objects where bucket_id = '$1'"
}

empty_all_buckets() {
  local buckets bucket left batch
  buckets="$(psql_q -A -t -c "select id from storage.buckets order by id")"
  if [[ -z "$buckets" ]]; then
    echo "  Tidak ada bucket Storage."
    return 0
  fi
  while IFS= read -r bucket; do
    [[ -z "$bucket" ]] && continue
    [[ "$bucket" =~ ^[A-Za-z0-9._-]+$ ]] || die "nama bucket tidak biasa: $bucket"
    echo "  Bucket $bucket: $(remaining_objects "$bucket") file"
    storage_api POST "bucket/$bucket/empty" '{}' || true

    # Mengosongkan bucket besar bisa berjalan di latar belakang; tunggu
    # sebentar lalu hapus sisanya per 500 file lewat Storage API.
    for _ in 1 2 3 4 5 6; do
      left="$(remaining_objects "$bucket")"
      [[ "$left" == "0" ]] && break
      sleep 5
    done
    while [[ "$(remaining_objects "$bucket")" != "0" ]]; do
      batch="$(psql_q -A -t -c "select json_build_object('prefixes', json_agg(name)) from (select name from storage.objects where bucket_id = '$bucket' order by name limit 500) s")"
      storage_api DELETE "object/$bucket" "$batch" || die "gagal menghapus file di bucket $bucket. Tidak ada data database yang dihapus."
    done
    echo "  Bucket $bucket: kosong"
  done <<< "$buckets"
}

load_env_reset

if [[ "$mode" == "local" ]]; then
  need supabase "Pasang Supabase CLI: https://supabase.com/docs/guides/local-development/cli/getting-started"
  cd "$root"
  status_env="$(supabase status -o env 2>/dev/null)" || die "Supabase lokal belum berjalan. Jalankan: supabase start"
  get_status() { grep -E "^$1=" <<< "$status_env" | tail -1 | cut -d= -f2- | tr -d '"'; }
  API_URL="$(get_status API_URL)"
  API_KEY="$(get_status SECRET_KEY)"
  [[ -z "$API_KEY" ]] && API_KEY="$(get_status SERVICE_ROLE_KEY)"
  db_url="$(get_status DB_URL)"
  [[ "$API_URL" =~ ^http://(127\.0\.0\.1|localhost)(:[0-9]+)?$ ]] || die "API lokal tidak dikenali: $API_URL"
  [[ "$db_url" =~ @(127\.0\.0\.1|localhost): ]] || die "database lokal tidak dikenali."
  [[ -n "$API_KEY" ]] || die "kunci service lokal tidak ditemukan di 'supabase status'."
  PSQL=(psql "$db_url")

  echo "Target: Supabase LOKAL ($API_URL)"
  show_counts
  if $dry_run; then echo "Mode --dry-run: tidak ada yang dihapus."; exit 0; fi

  echo "==> Mengosongkan semua bucket Storage lokal..."
  empty_all_buckets
  if [[ "$seed" == false ]]; then
    echo "==> supabase db reset --no-seed (hapus database, jalankan ulang migrasi)..."
    supabase db reset --no-seed
  else
    echo "==> supabase db reset (hapus database, jalankan ulang migrasi + seed.sql)..."
    supabase db reset
  fi
  echo "Selesai. Supabase lokal bersih."
  exit 0
fi

# ---------------------------------------------------------------- remote
[[ -n "${STAGING_PROJECT_REF:-}" ]] || die "STAGING_PROJECT_REF belum diisi di .env.reset."
[[ -n "${PROD_PROJECT_REF:-}" ]] || die "PROD_PROJECT_REF belum diisi di .env.reset (dipakai untuk menolak produksi)."
[[ "$STAGING_PROJECT_REF" =~ ^[a-z0-9]{20}$ ]] || die "STAGING_PROJECT_REF tidak valid (harus 20 huruf kecil/angka)."
[[ "$PROD_PROJECT_REF" =~ ^[a-z0-9]{20}$ ]] || die "PROD_PROJECT_REF tidak valid (harus 20 huruf kecil/angka)."
[[ "$STAGING_PROJECT_REF" != "$PROD_PROJECT_REF" ]] || die "STAGING_PROJECT_REF sama dengan PROD_PROJECT_REF."
[[ -n "${SUPABASE_DB_URL:-}" ]] || die "SUPABASE_DB_URL belum diisi di .env.reset."
[[ -n "${SUPABASE_URL:-}" ]] || die "SUPABASE_URL belum diisi di .env.reset."
API_KEY="${SUPABASE_SECRET_KEY:-${SUPABASE_SERVICE_ROLE_KEY:-}}"
[[ -n "$API_KEY" ]] || die "SUPABASE_SECRET_KEY belum diisi di .env.reset."
[[ "$API_KEY" != sb_publishable_* ]] || die "SUPABASE_SECRET_KEY berisi publishable key; pakai secret key."

db_ref="$(ref_from_db_url "$SUPABASE_DB_URL")"
api_ref="$(ref_from_api_url "${SUPABASE_URL%/}")"
[[ -n "$db_ref" ]] || die "project ref tidak terbaca dari SUPABASE_DB_URL. Pakai URL dari Dashboard > Connect."
[[ -n "$api_ref" ]] || die "SUPABASE_URL harus berbentuk https://<ref>.supabase.co"
for r in "$db_ref" "$api_ref"; do
  [[ "$r" != "$PROD_PROJECT_REF" ]] || die "target adalah proyek PRODUKSI ($r). Script ini hanya untuk staging."
  [[ "$r" == "$STAGING_PROJECT_REF" ]] || die "target ($r) bukan STAGING_PROJECT_REF ($STAGING_PROJECT_REF)."
done
API_URL="${SUPABASE_URL%/}"
PSQL=(psql "$SUPABASE_DB_URL")

if [[ "$seed" == true ]]; then
  [[ -f "$root/supabase/seed.sql" ]] || die "supabase/seed.sql tidak ditemukan."
fi

target="$(printf '%s' "$SUPABASE_DB_URL" | sed -E 's#(://[^:/@]+):[^@]*@#\1:****@#')"
echo "Target   : STAGING $STAGING_PROJECT_REF"
echo "Database : $target"
echo "API      : $API_URL"
echo
echo "Isi sekarang:"
show_counts

if $dry_run; then
  echo "Mode --dry-run: tidak ada yang dihapus."
  exit 0
fi

echo
echo "SEMUA data di atas, SEMUA file Storage, dan SEMUA akun Supabase Auth"
echo "di proyek $STAGING_PROJECT_REF akan DIHAPUS PERMANEN."
read -r -p "Ketik ref proyek staging untuk melanjutkan: " typed_ref
[[ "$typed_ref" == "$STAGING_PROJECT_REF" ]] || die "ref tidak cocok. Tidak ada yang dihapus."
read -r -p "Ketik HAPUS SEMUA untuk melanjutkan: " answer
[[ "$answer" == "HAPUS SEMUA" ]] || die "konfirmasi tidak cocok. Tidak ada yang dihapus."

echo "==> 1/3 Mengosongkan semua bucket Storage..."
empty_all_buckets
echo "==> 2/3 Mengosongkan data aplikasi (schema public)..."
psql_q -f "$here/reset_test_data.sql"
echo "==> 3/3 Menghapus akun Supabase Auth..."
psql_q -f "$here/reset_auth_users.sql"
if [[ "$seed" == true ]]; then
  echo "==> Mengisi data contoh dari supabase/seed.sql..."
  psql_q -f "$root/supabase/seed.sql"
fi

echo
echo "Selesai. Isi sekarang:"
show_counts
cat <<'NEXT'
Langkah berikutnya di HP:
  * Android: Pengaturan > Aplikasi > Jaga Komplek > Penyimpanan > Hapus data
    (atau uninstall lalu pasang lagi), supaya sesi dan cache lama hilang.
  * PWA/browser: hapus data situs, atau buka di jendela penyamaran.
  * Akun Google di Firebase tetap ada; saat masuk lagi, akun dianggap baru.
NEXT
