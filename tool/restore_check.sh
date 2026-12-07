#!/usr/bin/env bash
#
# Verify a backup by restoring it (PRD §3.3, §18.13): "the restore has been
# tested successfully at least once". Restores the newest dump (or the one given)
# into a scratch Postgres and prints the row counts of the core tables, so a lost
# or truncated backup is caught before it is ever needed.
#
# Usage:
#   SCRATCH_DB_URL='postgresql://localhost/khatwa_restore' tool/restore_check.sh
#   tool/restore_check.sh path/to/khatwa-....dump.gz 'postgresql://...'
#
# The scratch database must be an empty, throwaway Postgres — never the live
# Supabase database.
set -euo pipefail

DEST="${KHATWA_BACKUP_DIR:-$HOME/khatwa-backups}"
FILE="${1:-}"
SCRATCH="${SCRATCH_DB_URL:-${2:-}}"

if [[ -z "$FILE" ]]; then
  FILE="$(ls -1t "$DEST"/khatwa-*.dump.gz 2>/dev/null | head -n 1 || true)"
fi
if [[ -z "$FILE" || ! -f "$FILE" ]]; then
  echo "error: no backup file found (looked in $DEST)." >&2
  exit 2
fi
if [[ -z "$SCRATCH" ]]; then
  echo "error: set SCRATCH_DB_URL (an empty scratch Postgres)." >&2
  exit 2
fi
command -v psql >/dev/null 2>&1 || {
  echo "error: psql not found. Install the PostgreSQL client tools." >&2
  exit 2
}

echo "restoring $FILE -> scratch database"
gunzip -c "$FILE" | psql "$SCRATCH" -v ON_ERROR_STOP=1 --quiet >/dev/null

echo "row counts in the restored database:"
for table in profiles groups group_members daily_assignments completions streaks; do
  count="$(psql "$SCRATCH" -tAc "select count(*) from public.$table")"
  printf '  %-20s %s\n' "$table" "$count"
done

echo "restore OK"
