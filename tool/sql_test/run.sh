#!/usr/bin/env bash
# tool/sql_test/run.sh
# Applies every migration in supabase/migrations/ to a throwaway PostgreSQL
# cluster and runs the pgTAP suites in supabase/tests/. No Docker needed.
#
# Requirements: PostgreSQL 15+ server binaries and pgTAP
#   Ubuntu/Debian: sudo apt-get install postgresql-16 postgresql-16-pgtap
#
# Usage: tool/sql_test/run.sh            (from the repo root)
#        PG_BIN=/usr/lib/postgresql/16/bin tool/sql_test/run.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PG_BIN="${PG_BIN:-$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)}"
PORT="${PG_TEST_PORT:-55432}"
WORK="$(mktemp -d)"
DATA="$WORK/data"
LOG="$WORK/postgres.log"

if [ -z "$PG_BIN" ] || [ ! -x "$PG_BIN/initdb" ]; then
  echo "PostgreSQL server binaries not found. Set PG_BIN." >&2
  exit 2
fi

# initdb refuses to run as root; use the postgres OS user when we are root.
RUN_AS=()
if [ "$(id -u)" = "0" ]; then
  chown -R postgres "$WORK"
  RUN_AS=(sudo -u postgres)
  if ! command -v sudo >/dev/null; then RUN_AS=(su postgres -s /bin/bash -c); fi
fi
as_pg() {
  if [ "${#RUN_AS[@]}" -eq 0 ]; then "$@";
  elif [ "${RUN_AS[0]}" = "su" ]; then "${RUN_AS[@]}" "$(printf '%q ' "$@")";
  else "${RUN_AS[@]}" "$@"; fi
}

cleanup() {
  as_pg "$PG_BIN/pg_ctl" -D "$DATA" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

as_pg "$PG_BIN/initdb" -D "$DATA" -U postgres --auth=trust -E UTF8 >/dev/null
as_pg "$PG_BIN/pg_ctl" -D "$DATA" -l "$LOG" -o "-p $PORT -k $WORK -c listen_addresses=''" -w start >/dev/null

export PGOPTIONS="-c client_min_messages=warning"
PSQL=(psql -h "$WORK" -p "$PORT" -U postgres -d postgres -X -q -v ON_ERROR_STOP=1)

echo "== bootstrap"
"${PSQL[@]}" -f "$ROOT/tool/sql_test/bootstrap.sql" >/dev/null

echo "== migrations"
for f in "$ROOT"/supabase/migrations/*.sql; do
  echo "   $(basename "$f")"
  "${PSQL[@]}" -f "$f" >/dev/null
done

fail=0
for t in "$ROOT"/supabase/tests/*.sql; do
  name="$(basename "$t")"
  out="$("${PSQL[@]}" -t -A -f "$t" 2>&1)" || { echo "$out"; echo "FAIL $name (psql error)"; fail=1; continue; }
  if echo "$out" | grep -qE '^not ok|Looks like you (failed|planned)'; then
    echo "$out" | grep -E '^not ok|^#' || true
    echo "FAIL $name"
    fail=1
  else
    echo "ok   $name ($(echo "$out" | grep -c '^ok') assertions)"
  fi
done

exit "$fail"
