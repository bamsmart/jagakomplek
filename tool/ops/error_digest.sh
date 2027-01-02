#!/usr/bin/env bash
# Mengubah keluaran client_error_daily_report() (JSON, stdin) menjadi ringkasan
# Markdown. Tidak mencetak apa pun bila hari itu tanpa error.
set -euo pipefail
jq -r '
  if .total == 0 then empty else
    "### Ringkasan error \(.day)",
    "",
    "**\(.total) error** dari **\(.accounts) akun**.",
    "",
    "| Jenis | Halaman | Perangkat | Akun | Jumlah | Versi |",
    "| --- | --- | --- | ---: | ---: | --- |",
    (.groups[] | "| \(.kind) | `\(.route)` | \(.platform) | \(.accounts) | \(.count) | \(.versions | join(", ")) |"),
    (if .group_count > (.groups | length)
     then "", "Ditambah \(.group_count - (.groups | length)) kelompok lain yang lebih jarang."
     else empty end),
    "",
    "Teks error lengkap tidak ditampilkan karena repo ini publik. Lihat tabel `client_errors` di Supabase (disimpan 30 hari)."
  end'
