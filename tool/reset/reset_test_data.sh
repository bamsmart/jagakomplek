#!/usr/bin/env bash
# Nama lama, tetap ada supaya perintah lama tidak rusak.
# Sekarang memanggil tool/reset/reset_staging.sh, yang juga mengosongkan
# Storage dan Supabase Auth serta menolak proyek produksi.
# Panduan: docs/panduan-reset-staging.md
exec bash "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/reset_staging.sh" "$@"
