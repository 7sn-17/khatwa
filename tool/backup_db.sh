#!/usr/bin/env bash
#
# Weekly manual backup of the Khatwa database (PRD §3.3, §18.13).
#
# A plain `pg_dump` of the app's `public` schema, gzipped, so the dump restores
# into any Postgres — it does not lock the data into Supabase. The last few
# copies are kept and older ones are pruned; the restore is verified separately
# with `tool/restore_check.sh`.
#
# Usage:
#   SUPABASE_DB_URL='postgresql://...' tool/backup_db.sh
#   tool/backup_db.sh 'postgresql://...'          # or pass it as $1
#
# The connection string is the Supabase "Direct connection" string (Project
# settings → Database). It contains the database password: keep it in the
# environment, never in the repo. Supabase-managed schemas (auth, storage,
# realtime, ...) are not dumped; the app's data all lives in `public`.
set -euo pipefail

DB_URL="${SUPABASE_DB_URL:-${1:-}}"
if [[ -z "$DB_URL" ]]; then
  echo "error: set SUPABASE_DB_URL (Supabase 'Direct connection' string)." >&2
  exit 2
fi
command -v pg_dump >/dev/null 2>&1 || {
  echo "error: pg_dump not found. Install the PostgreSQL client tools." >&2
  exit 2
}

DEST="${KHATWA_BACKUP_DIR:-$HOME/khatwa-backups}"
KEEP="${KHATWA_BACKUP_KEEP:-4}"
mkdir -p "$DEST"

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
file="$DEST/khatwa-$stamp.dump.gz"

echo "backing up public schema -> $file"
# Plain SQL + gzip keeps the dump readable and restorable with psql anywhere.
pg_dump "$DB_URL" \
  --no-owner --no-privileges --format=plain --schema=public \
  | gzip -9 > "$file"

# Keep only the newest $KEEP dumps.
ls -1t "$DEST"/khatwa-*.dump.gz 2>/dev/null \
  | sed -n "$((KEEP + 1)),\$p" \
  | while IFS= read -r old; do
      echo "pruning $old"
      rm -f "$old"
    done

echo "backups kept:"
ls -1t "$DEST"/khatwa-*.dump.gz
