# Free plan — the measured position and the exit plan

**Written:** 2026-12-09 · **Answers:** PRD §3.3 ("What if the free limit ends?")
· **Sources:** `usage_daily`, `usage_limits`, `pg_database_size`, Supabase's
published free-tier limits

## Where we stand today

Measured on the live project (`nauuumdjpdqnqgcdtwkb`, eu-central-1):

| Metric | Now | Free limit | Used |
|---|---|---|---|
| Database size | 15.9 MB | 500 MB | **3.2 %** |
| Monthly active users | 5 | 50,000 | 0.01 % |
| Egress | not instrumented in-app | 5 GB / month | unknown (dashboard only) |
| Edge Function invocations | not instrumented in-app | 500,000 / month | unknown (dashboard only) |
| Realtime messages | 0 recorded | 2,000,000 / month | 0 % |
| Realtime peak connections | — | 200 | — |
| Storage | 0 (images live in ImageKit) | 1 GB | 0 % |

Row counts: 2 profiles, 1 group, 1 daily assignment, 1 completion, 2
notifications. The 15.9 MB is almost entirely Postgres overhead (catalog,
migration history, WAL), not data.

The app already records a daily snapshot (`record_daily_usage`) of `db_bytes`,
`public_bytes`, MAU, completions, notifications sent, realtime messages and
notifier pokes, and fires an alert at **70 %** and **90 %** of a limit
(`usage_limits` + `check_usage_thresholds`). At 90 % it sets
`feature_flags.notifications_paused`, which pauses the non-essential
notifications while leaving today's wird and the last warning.

## What actually grows

| Table | Growth | Bound |
|---|---|---|
| `daily_assignments` | 1 row per member per day | ~36 KB / user / year |
| `completions` | ≤1 row per member per day | ~60 KB / user / year |
| `points_ledger` | 1 row per member per day | ~60 KB / user / year |
| `notifications_log` | 2–4 rows per member per day | **now capped at ten days** |
| `khatmahs` | 1 row per group per completed khatmah | negligible |
| `usage_daily` | 1 row per day | negligible |

Everything else is per-group, per-member or per-report and tiny. With the 60-day
notification window, the whole schema stays in the low hundreds of megabytes for
tens of thousands of users — well inside the free plan.

The retention rule and the day index it needs were added in
`20261209200000_phase_6_khatmah_archive.sql` (§9): the only table that previously
grew without bound was `notifications_log`, because `prune_notifications` only
marked rows skipped. The window is **ten days** since 2026-12-13, pruned in
bounded batches (5000 a call) with every dispatch:
`20261213006000_notification_retention_10.sql`.

## Keeping it that way (already in force)

- **No polling:** the client reads on open and on Realtime events only; the
  dispatcher runs on a schedule, not on demand.
- **Batched jobs:** one 06:00 distribution and one 00:00 finalize for every
  group, and one batched notification insert per type — never one call per
  member.
- **No binaries through Supabase:** the APK and the `.fptc` patch never touch
  the project; only the few-KB `update.json` / `patch.json` catalogs are mirrored
  (and the binaries are served by GitHub/jsDelivr).
- **Images never hit Supabase:** the device uploads to ImageKit with a signature
  from `imagekit-auth`, and `KhatwaImage` keeps a one-year disk cache, so the
  same avatar is not re-downloaded.
- **`SELECT` discipline:** explicit columns, paginated lists, precomputed
  `group_day_results`, one cached leaderboard per day.

## The exit plan (if a limit is reached)

1. **Backups first.** `tool/backup_db.sh` writes a weekly `pg_dump` of `public`
   outside the repo (last 4 kept) and `tool/restore_check.sh` restores it into a
   scratch Postgres and prints the core row counts. No move happens before a
   restore has been verified.
2. **Choose the option**, in this order, with the product owner:
   - temporary paid Supabase plan;
   - another managed Postgres (Neon/Supabase) — the schema is standard Postgres;
   - self-hosted Supabase on a cheap server.
3. **What moves:** the `public` schema and its data (the migrations replay in
   order), the Edge Functions (`send-notifications`, `imagekit-auth`), the
   `app_secrets` rows, the cron jobs, and the project's URL + anon key.
4. **What does not move:** Firebase (FCM/Analytics/Crashlytics) and ImageKit —
   both are external to Supabase, as PRD §3.3 requires.
5. **Repointing the app.** `SUPABASE_URL` and `SUPABASE_ANON_KEY` come from the
   bundled `.env` asset, not from compiled code, so a new project can be
   delivered as an **OTA asset patch** instead of forcing a reinstall. The old
   project must stay up long enough for every install to pick the patch up; a
   version bump with a fresh APK is the guaranteed fallback.
6. **The catalogs.** `update.json` / `patch.json` and the `app_catalogs` rows
   point at the new project once it is live (CI already syncs both).

## When to start worrying

- **70 % of any limit** → the built-in alert fires; prune and inspect first.
- **90 %** → notifications pause automatically; begin the plan above.
- **Database at 300 MB** (60 %) → archive old `daily_assignments` /
  `completions` / `points_ledger` rows beyond the current year, or shorten the
  notification window to 30 days.
- **Egress near 5 GB/month** → check the Realtime channel count first (it is the
  usual suspect), then image URL sizes.

Today every one of those is far away: 3 % of the database and 0.01 % of the MAU
allowance.