#!/usr/bin/env bash
set -euo pipefail

# Reset environment testing Jaga Komplek agar bisa menguji ulang dari awal.
# Penggunaan:
#   ./scripts/reset_testing.sh                 # Reset Supabase lokal + jalankan seed.sql (Melati Asri)
#   ./scripts/reset_testing.sh --clean         # Reset Supabase lokal TANPA seed (uji onboarding komplek baru)
#   ./scripts/reset_testing.sh --with-flutter  # Reset lokal + bersihkan build/cache Flutter
#   ./scripts/reset_testing.sh --remote        # Reset staging: sama dengan tool/reset/reset_staging.sh

MODE="local-seed"
WITH_FLUTTER=false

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
      # Diabaikan; konfirmasi kini diminta oleh tool/reset/reset_staging.sh.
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
  # Reset staging kini lewat tool/reset/reset_staging.sh: ikut mengosongkan
  # Storage & Supabase Auth, menolak proyek produksi, dan minta konfirmasi.
  echo "==> Meneruskan ke tool/reset/reset_staging.sh (lihat docs/panduan-reset-staging.md)..."
  bash tool/reset/reset_staging.sh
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
