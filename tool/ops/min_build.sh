#!/usr/bin/env bash
# Mencetak `min_build=<versionCode>` untuk versi rilis Play ($VERSI, mis. 1.1.5).
# Nomor build = nomor run rilis + OFFSET, sama seperti release.yml.
set -euo pipefail

if [ "$VERSI" = "0" ]; then
  echo "min_build=0"
  exit 0
fi
if ! [[ "$VERSI" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "::error::Tulis versi seperti 1.1.5, atau 0 untuk mematikan." >&2
  exit 1
fi
if [ "$TERSEDIA" != "true" ]; then
  echo "::error::Centang dulu bahwa versi ini sudah bisa diunduh semua warga. Kalau belum, mereka terkunci tanpa bisa memperbarui." >&2
  exit 1
fi
RUN_NUMBER="$(gh api "repos/$REPO/actions/workflows/release.yml/runs?event=push&status=success&branch=v$VERSI&per_page=1" \
  --jq '.workflow_runs[0].run_number // empty')"
if [ -z "$RUN_NUMBER" ]; then
  echo "::error::Tidak ada rilis v$VERSI yang berhasil." >&2
  exit 1
fi
echo "min_build=$((RUN_NUMBER + OFFSET))"
