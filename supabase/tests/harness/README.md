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

## The two suites that used to be stale (refreshed 2026-12-15)

Both suites predated later schema changes and did not pass. They were never
weakened or skipped here — they were refreshed, and every suite in this
directory now runs green:

* `phase_6_khatmah.sql` — its fixtures wrote `daily_assignments` without the
  `due_start_page`/`due_end_page` pair, and the day-advance rework
  (`20261212193000_batch_6_wird_settings.sql`) advances the group pointer by
  **that** pair. The group was therefore never reaching 604, `restart_khatmah`
  kept refusing with `khatmah_not_finished`, and the run aborted. The fixtures
  now carry the issued portion (597–600, then 601–604 from a group parked at
  596), which is what the suite always meant.
* `stage_d3_tiers_ranking.sql` — three later reworks had passed it by:
  `on conflict (assignment_id)` on `bids` (that unique constraint was removed by
  `20261213000000_mazayada_sessions.sql`, so a member's sessions are many); the
  leaderboard signatures (`get_global_leaderboard`/`my_global_rank` gained
  `p_sort_by` and `p_period`); and the points economy itself (it asserted 10 a
  page, +30 before noon and +50 a bid). It now pins every finish time — the
  order bonus needs a decided sequence and «before noon» must not depend on the
  hour the test runs — and asserts the current economy: the flat 10, a page
  each (the wird's own capped at 20, a mazayada page on top), +5 before noon,
  +3/+2/+1 for the day's order, backlog earning nothing. Its three sample
  members are written in the order the **live** `global_totals` requires (the
  day rows first, the totals last), which is what keeps three deliberately
  different readings three different readings.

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
