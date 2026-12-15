# The isolated SQL-suite harness

The `supabase/tests/*.sql` suites are **integration** tests: they create real
users, insert and delete rows, and `set local role`. They must therefore run
against a **disposable** database and never against production. This directory
holds the two pieces that make that possible without Docker, a Supabase branch
or any paid service:

* `supabase_shim.sql` — the minimum Supabase surface the migrations and suites
  need (the `auth` schema with `auth.users` and `auth.uid()`/`auth.jwt()`, the
  `anon`/`authenticated`/`service_role` roles, and **no-op** `cron`/`net`
  schemas), and
* `tool/sql_tests_isolated.sh` — builds the cluster, applies every migration,
  and runs each suite against its own fresh copy.

## Run it

```sh
pkg install postgresql          # once, if the server binaries are missing
./tool/sql_tests_isolated.sh    # build + run every suite; exit non-zero on red
./tool/sql_tests_isolated.sh --keep    # leave the cluster up for a psql poke
./tool/sql_tests_isolated.sh --reset   # rebuild the cluster from scratch
```

It uses a **fresh local cluster** (`initdb`) on a **unix socket only**
(`listen_addresses = ''`, so there is no host or port to point at production),
with `wal_level = logical` (the migrations `create publication
supabase_realtime`). `KHATWA_PG_BASE` moves the data directory; it defaults to
`$PREFIX/tmp/khatwa-sql-tests`, deliberately outside the repository.

## Why it is safe

* **No production anything.** No connection string, no credentials, no data —
  the cluster is built empty from the repository's own `migrations/`.
* **Notifications are structurally isolated.** `net.http_post`/`net.http_get`
  are no-ops in the shim, so the `notify_after_insert` poke can never reach
  `send-notifications` (and therefore FCM). `cron.schedule` only records a row.
* **Per-suite isolation.** Every suite runs on a fresh `createdb -T` copy, so
  the suites' real writes and their occasional unconditional `delete`s cannot
  bleed into one another.

## Known pre-existing failures (not caused by the harness)

Two suites predate later schema changes and do not pass. They are **not**
weakened or skipped here; they need their own refresh:

* `phase_6_khatmah.sql` — aborts with `khatmah_not_finished`. The test sets
  `current_group_page = 596` plus a member pointer of `604`, then expects
  `finalize_group_day` to archive the khatmah; after the day-advance rework in
  `20261212193000_batch_6_wird_settings.sql` it no longer does.
* `stage_d3_tiers_ranking.sql` — aborts on `on conflict (assignment_id)`: the
  `bids_one_per_assignment` unique constraint it upserts on was removed by
  `20261213000000_mazayada_sessions.sql`. (Past that, its point expectations are
  also from before the points-economy rework.)

## Migration replay

The repository's migrations did **not** replay in filename order when this was
first built. Four focused fixes made them do so (each a genuine defect — the
files are a logical reconstruction whose order drifted from the real apply
order; production had been applied with error-tolerant `psql`, so these failed
silently there and were corrected by later migrations):

1. `20261207232023_phase_1_5_notifications.sql` — `revoke … on function
   public.prune_notifications()` and `… dispatch_notifications()` used a 0-arg
   signature for parameterised functions; corrected to `(timestamptz)`.
2. `20261209180000_phase_5_public_groups_reports_bans.sql` — its SQL-language
   `public_groups_list` reads `groups.max_members`, which is declared four
   migrations later; the column is now declared (idempotently) before its first
   reader.
3. `20261212131000_audit_launch_indexes.sql` / `20261212220000_batch_7_suggestions.sql`
   — the `suggestion_likes(user_id)` index was created before its table existed;
   it now lives with the table.
4. `20261214000000_rolling_period_boards.sql` — `group_leaderboard` used an
   undeclared `per` (the two sibling functions declare it); corrected to
   `p_period`.

The resulting schema matches production on every aggregate measured (47 tables,
204 functions, 12 policies, 0 tables without RLS) plus each new object.
