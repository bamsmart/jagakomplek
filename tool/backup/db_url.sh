#!/usr/bin/env bash
# Mencetak alamat database Supabase untuk backup.
#
# Urutan: SUPABASE_DB_URL bila diisi. Bila tidak, alamat pooler ditanyakan ke
# Supabase memakai secret yang sudah dipakai deploy (SUPABASE_ACCESS_TOKEN,
# SUPABASE_PROJECT_REF, SUPABASE_DB_PASSWORD). Sambungan langsung tidak dipakai
# karena hanya IPv6, sedangkan mesin GitHub hanya IPv4.
set -euo pipefail

if [ -n "${SUPABASE_DB_URL:-}" ]; then
  printf '%s\n' "$SUPABASE_DB_URL"
  exit 0
fi

missing=""
for n in SUPABASE_ACCESS_TOKEN SUPABASE_PROJECT_REF SUPABASE_DB_PASSWORD; do
  if [ -z "${!n:-}" ]; then missing="$missing $n"; fi
done
if [ -n "$missing" ]; then
  echo "Isi secret SUPABASE_DB_URL, atau:$missing" >&2
  exit 1
fi

# Port 5432 = mode session, yang dibutuhkan pg_dump (6543 = mode transaction).
curl -fsS -H "Authorization: Bearer $SUPABASE_ACCESS_TOKEN" \
  "https://api.supabase.com/v1/projects/$SUPABASE_PROJECT_REF/config/database/pooler" |
  jq -er --arg pw "$SUPABASE_DB_PASSWORD" '
    (map(select(.database_type == "PRIMARY")) | first)
    | "postgresql://\(.db_user | @uri):\($pw | @uri)@\(.db_host):5432/\(.db_name)"'
