#!/usr/bin/env bash
# Reset data uji coba Jaga Komplek di Supabase: semua komplek, akun warga,
# pengurus, satpam, tagihan, pembayaran, dan lainnya dihapus. Struktur
# database dan migrasi tetap, jadi aplikasi langsung bisa dipakai lagi
# dari awal ("Buat komplek baru").
#
# Pemakaian:
#   bash tool/reset/reset_test_data.sh            # tampilkan isi, minta konfirmasi, lalu reset
#   bash tool/reset/reset_test_data.sh --dry-run  # hanya tampilkan isi, tidak menghapus
#
# Alamat database dibaca dari variabel SUPABASE_DB_URL, atau dari file
# .env.reset di folder proyek (tidak ikut git):
#   SUPABASE_DB_URL=postgresql://postgres.<ref>:<password>@<host>:5432/postgres
# Ambil dari Supabase Dashboard > Connect > Session pooler.
#
# Perlu psql (PostgreSQL client): macOS `brew install libpq`, Ubuntu
# `sudo apt install postgresql-client`.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
dry_run=false
[[ "${1:-}" == "--dry-run" ]] && dry_run=true

if [[ -z "${SUPABASE_DB_URL:-}" && -f "$root/.env.reset" ]]; then
  SUPABASE_DB_URL="$(grep -E '^SUPABASE_DB_URL=' "$root/.env.reset" | tail -1 | cut -d= -f2- | tr -d '"'"'")"
fi
if [[ -z "${SUPABASE_DB_URL:-}" ]]; then
  echo "SUPABASE_DB_URL belum diisi."
  echo "Buat file $root/.env.reset berisi:"
  echo "  SUPABASE_DB_URL=postgresql://postgres.<ref>:<password>@<host>:5432/postgres"
  exit 1
fi
if ! command -v psql >/dev/null 2>&1; then
  echo "psql belum terpasang. macOS: brew install libpq ; Ubuntu: sudo apt install postgresql-client"
  exit 1
fi

# Tampilkan tujuan tanpa password.
target="$(printf '%s' "$SUPABASE_DB_URL" | sed -E 's#(://[^:/@]+):[^@]*@#\1:****@#')"
echo "Database tujuan: $target"
echo
echo "Isi sekarang:"
psql "$SUPABASE_DB_URL" -X -q -v ON_ERROR_STOP=1 -f "$here/count_test_data.sql"

if $dry_run; then
  echo "Mode --dry-run: tidak ada yang dihapus."
  exit 0
fi

echo "SEMUA data di atas akan DIHAPUS PERMANEN dan tidak bisa dikembalikan."
echo "Akun Google di Firebase tetap ada; saat masuk lagi, akun dianggap baru."
read -r -p "Ketik HAPUS SEMUA untuk melanjutkan: " answer
if [[ "$answer" != "HAPUS SEMUA" ]]; then
  echo "Dibatalkan. Tidak ada yang dihapus."
  exit 1
fi

psql "$SUPABASE_DB_URL" -X -q -v ON_ERROR_STOP=1 -f "$here/reset_test_data.sql"
echo
echo "Selesai. Isi sekarang:"
psql "$SUPABASE_DB_URL" -X -q -v ON_ERROR_STOP=1 -f "$here/count_test_data.sql"
cat <<'NEXT'
Langkah berikutnya di HP:
  * Android: Pengaturan > Aplikasi > Jaga Komplek > Penyimpanan > Hapus data
    (atau uninstall lalu pasang lagi), supaya data lama di HP ikut hilang.
  * PWA/browser: hapus data situs, atau buka di jendela penyamaran.
  * Masuk dengan Google lalu pilih "Buat komplek baru".
Catatan: foto bukti bayar/patroli di Supabase Storage tidak ikut terhapus;
hapus dari Dashboard > Storage bila perlu.
NEXT
