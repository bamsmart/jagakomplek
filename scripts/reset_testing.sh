#!/usr/bin/env bash
set -euo pipefail

# Reset environment testing Jaga Komplek agar bisa menguji ulang dari awal.
# Penggunaan:
#   ./scripts/reset_testing.sh                 # Reset Supabase lokal + jalankan seed.sql (Melati Asri)
#   ./scripts/reset_testing.sh --clean         # Reset Supabase lokal TANPA seed (uji onboarding komplek baru)
#   ./scripts/reset_testing.sh --with-flutter  # Reset lokal + bersihkan build/cache Flutter
#   ./scripts/reset_testing.sh --remote --confirm-remote  # Reset DB staging/UAT via psql ($DATABASE_URL)

MODE="local-seed"
WITH_FLUTTER=false
CONFIRM_REMOTE=false

for arg in "$@"; do
  case "$arg" in
    --clean)
      MODE="local-clean"
      ;;
    --remote)
      MODE="remote"
      ;;
    --with-flutter)
      WITH_FLUTTER=true
      ;;
    --confirm-remote)
      CONFIRM_REMOTE=true
      ;;
    -h|--help)
      sed -n '3,10p' "$0"
      exit 0
      ;;
    *)
      echo "Argumen tidak dikenal: $arg" >&2
      exit 1
      ;;
  esac
done

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if [[ "$MODE" == "remote" ]]; then
  if [[ "$CONFIRM_REMOTE" != true ]]; then
    echo "DIBATALKAN: --remote akan MENGHAPUS seluruh data di DATABASE_URL."
    echo "Tambahkan --confirm-remote jika yakin targetnya adalah database staging/UAT (BUKAN produksi)."
    exit 1
  fi
  if [[ -z "${DATABASE_URL:-}" ]]; then
    echo "ERROR: Environment variable DATABASE_URL belum diisi." >&2
    exit 1
  fi
  if ! command -v psql >/dev/null 2>&1; then
    echo "ERROR: psql tidak ditemukan di PATH." >&2
    exit 1
  fi
  echo "==> Mereset data staging/UAT di DATABASE_URL..."
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/reset_remote_testing.sql
  echo "==> Selesai. Database UAT bersih dan siap uji dari awal."
else
  if ! command -v supabase >/dev/null 2>&1; then
    echo "ERROR: Supabase CLI tidak ditemukan di PATH." >&2
    exit 1
  fi

  if [[ "$MODE" == "local-clean" ]]; then
    echo "==> Reset Supabase lokal TANPA seed (testing onboarding dari nol)..."
    supabase db reset --no-seed
  else
    echo "==> Reset Supabase lokal + seed.sql (Komplek Melati Asri)..."
    supabase db reset
  fi
fi

if [[ "$WITH_FLUTTER" == true ]]; then
  echo "==> Membersihkan cache build Flutter & mengambil ulang dependensi..."
  flutter clean
  flutter pub get
fi

echo "==> Reset testing selesai!"
