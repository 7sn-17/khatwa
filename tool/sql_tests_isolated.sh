#!/usr/bin/env bash
#
# Run the repository's SQL suites against a **disposable, local, isolated**
# Postgres. Nothing here touches production: the server is a fresh cluster on a
# unix socket in a temporary directory, built from `supabase/migrations/` and
# `supabase/tests/harness/supabase_shim.sql`. There is no host, no port, no
# password and no connection string to get wrong — and `net.http_post` is a
# no-op in the shim, so a notification poke can never reach FCM.
#
#   ./tool/sql_tests_isolated.sh            # build + run every suite
#   ./tool/sql_tests_isolated.sh --keep     # leave the cluster up afterwards
#   ./tool/sql_tests_isolated.sh --reset    # rebuild the cluster from scratch
#
# Requires a local PostgreSQL server binary (`initdb`, `pg_ctl`, `psql`). On
# Termux: `pkg install postgresql`. Exit code is non-zero if any suite errors or
# any check fails.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
export PATH="$PREFIX/bin:$PATH"

# A private cluster, deliberately *outside* the repository. `KHATWA_PG_BASE`
# lets a caller redirect it; it must never be a path that holds real data.
PGBASE="${KHATWA_PG_BASE:-$PREFIX/tmp/khatwa-sql-tests}"
SOCK="$PGBASE/sock"
PORT=5433
BASE_DB=khatwa_sql_base
RUN_DB=khatwa_sql_run

KEEP=0
RESET=0
for arg in "$@"; do
  case "$arg" in
    --keep) KEEP=1 ;;
    --reset) RESET=1 ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done

for bin in initdb pg_ctl psql createdb dropdb; do
  command -v "$bin" >/dev/null 2>&1 || {
    echo "missing '$bin' — install a local PostgreSQL (Termux: pkg install postgresql)." >&2
    exit 2
  }
done

psql_sock() { psql -h "$SOCK" -p "$PORT" -U postgres "$@"; }
drop_if() { dropdb -h "$SOCK" -p "$PORT" -U postgres --if-exists "$1" >/dev/null 2>&1; }

server_up() { pg_isready -h "$SOCK" -p "$PORT" -U postgres >/dev/null 2>&1; }

start_server() {
  mkdir -p "$SOCK"
  pg_ctl -D "$PGBASE/data" \
    -o "-k $SOCK -h '' -p $PORT -c wal_level=logical -c max_replication_slots=8" \
    -l "$PGBASE/server.log" -w start >/dev/null
}

stop_server() { pg_ctl -D "$PGBASE/data" -w stop >/dev/null 2>&1; }

if [ "$RESET" -eq 1 ]; then
  stop_server
  rm -rf "$PGBASE"
fi

if [ ! -s "$PGBASE/data/PG_VERSION" ]; then
  echo "== creating the isolated cluster at $PGBASE =="
  mkdir -p "$PGBASE" "$SOCK"
  initdb -D "$PGBASE/data" -U postgres -E UTF8 --locale=C >/dev/null
fi

if ! server_up; then
  echo "== starting the isolated server (unix socket only) =="
  start_server
fi
# Belt and braces: the cluster must be reachable only over a unix socket.
psql_sock -d postgres -tAc "show listen_addresses;" | grep -qx "" \
  || { echo "refusing: the test server must not listen on TCP" >&2; exit 1; }

echo "== building the baseline database (shim + every migration) =="
# A template cannot be dropped while it still allows connections.
psql_sock -d postgres -q -c \
  "update pg_database set datistemplate=false, datallowconn=true where datname='$BASE_DB';" \
  >/dev/null 2>&1
drop_if "$BASE_DB"
createdb -h "$SOCK" -p "$PORT" -U postgres "$BASE_DB"

psql_sock -q -1 -v ON_ERROR_STOP=1 -d "$BASE_DB" \
  -f "$ROOT/supabase/tests/harness/supabase_shim.sql" \
  || { echo "the shim failed to load" >&2; exit 1; }

migrations=0
while IFS= read -r migration; do
  if ! psql_sock -q -1 -v ON_ERROR_STOP=1 -d "$BASE_DB" -f "$migration" >/dev/null 2>&1; then
    echo "MIGRATION FAILED: ${migration#$ROOT/}" >&2
    exit 1
  fi
  migrations=$((migrations + 1))
done < <(ls "$ROOT"/supabase/migrations/*.sql | sort)
echo "   $migrations migrations applied cleanly"

echo "== running the suites (each against its own fresh copy) =="
fail_files=0
failed_checks=0
passed_checks=0
errored=""
for test in $(ls "$ROOT"/supabase/tests/*.sql | sort); do
  name="$(basename "$test")"
  drop_if "$RUN_DB"
  createdb -h "$SOCK" -p "$PORT" -U postgres -T "$BASE_DB" "$RUN_DB"
  out="$(psql_sock -q -1 -v ON_ERROR_STOP=1 -d "$RUN_DB" -f "$test" 2>&1)"
  rc=$?
  p=$(printf '%s\n' "$out" | grep -cE '\| PASS +\|')
  f=$(printf '%s\n' "$out" | grep -cE '\| FAIL +\|')
  passed_checks=$((passed_checks + p))
  failed_checks=$((failed_checks + f))
  if [ "$rc" -ne 0 ]; then
    fail_files=$((fail_files + 1))
    errored="$errored\n  - $name: $(printf '%s\n' "$out" | grep -m1 'ERROR:' | sed 's/^psql:[^:]*:[0-9]*: //')"
    printf '  ERROR  %-46s %s\n' "$name" "$(printf '%s\n' "$out" | grep -m1 'ERROR:' | sed 's/^psql:[^:]*:[0-9]*: ERROR:  //')"
  elif [ "$f" -gt 0 ]; then
    fail_files=$((fail_files + 1))
    printf '  FAILS  %-46s %s failed check(s)\n' "$name" "$f"
    # Name them. A red run that only says "1 failed" costs a local repro of the
    # whole harness to learn which check broke — and a flaky one costs it twice.
    printf '%s\n' "$out" \
      | grep -E '\| (FAIL|f) ' \
      | sed -E 's/^psql:[^:]*:[0-9]*: //; s/^ */           /' \
      | head -20
  fi
done

drop_if "$RUN_DB"
psql_sock -d postgres -q -c \
  "update pg_database set datistemplate=true, datallowconn=false where datname='$BASE_DB';" \
  >/dev/null 2>&1
if [ "$KEEP" -eq 0 ]; then
  stop_server
fi

echo
echo "== summary =="
echo "checks: $passed_checks passed, $failed_checks failed"
echo "suites: $fail_files with an error or a failed check"
[ "$fail_files" -eq 0 ] && echo "ALL SUITES GREEN"
exit $(( fail_files > 0 ? 1 : 0 ))
