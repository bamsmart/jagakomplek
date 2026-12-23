#!/usr/bin/env bash
# Membuat satu berkas backup terenkripsi (AES-256).
#
#   DB_URL=... BACKUP_ENCRYPTION_PASSPHRASE=... tool/backup/backup.sh hasil.dump.gpg
#
# Isinya semua data aplikasi (skema public dan app) lengkap dengan hak akses.
# Foto di Supabase Storage tidak termasuk.
set -euo pipefail

OUT="${1:?Sebutkan nama berkas hasil}"
: "${DB_URL:?DB_URL belum diisi}"
: "${BACKUP_ENCRYPTION_PASSPHRASE:?BACKUP_ENCRYPTION_PASSPHRASE belum diisi}"
if [ "${#BACKUP_ENCRYPTION_PASSPHRASE}" -lt 20 ]; then
  echo "BACKUP_ENCRYPTION_PASSPHRASE terlalu pendek: minimal 20 karakter." >&2
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

"${PG_BIN:+$PG_BIN/}pg_dump" "$DB_URL" --no-owner --format=custom \
  --schema=public --schema=app --file="$WORK/db.dump"

# Kata sandi lewat berkas deskriptor, supaya tidak terlihat di daftar proses.
gpg --batch --yes --pinentry-mode loopback --passphrase-fd 3 \
  --symmetric --cipher-algo AES256 --s2k-digest-algo SHA512 --s2k-count 65011712 \
  --output "$OUT" "$WORK/db.dump" 3<<<"$BACKUP_ENCRYPTION_PASSPHRASE"
echo "Backup selesai: $OUT"
