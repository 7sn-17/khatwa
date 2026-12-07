# Backend (Supabase)

Project `khatwa` — ref `nauuumdjpdqnqgcdtwkb`, region `eu-central-1`.
Supabase is the only source of truth (PRD §4). Firebase is FCM/Analytics/
Crashlytics only; never Firestore, never Firebase Auth.

## Layout

- `migrations/` — the authoritative schema, applied to the remote project.
  Files are named `<remote-version>_<name>.sql`; keep them in sync with what is
  deployed.
- `functions/delete-account/` — the Edge Function that deletes a user's account
  (transfers admin first). Deployed to Supabase.

## Applying changes

With the Supabase CLI on a machine that has it:

```bash
supabase link --project-ref nauuumdjpdqnqgcdtwkb
supabase db push                     # apply migrations/
supabase functions deploy delete-account
```

Or use the Supabase MCP tools (`apply_migration`, `deploy_edge_function`) from
an agent session — that is how the Phase 1.1 migrations were applied.

## Phase 1.1 schema

Tables (PRD §14): `profiles`, `groups`, `group_members`, `daily_assignments`,
`completions`, `streaks`, `daily_stats`. All have RLS enabled: a user reads only
their own groups and co-members, and writes only their own rows. Group creation,
joining and leaving go through `SECURITY DEFINER` RPCs added in later phases, so
those tables intentionally have no direct `INSERT` policy.

The `profiles` row is created automatically from the Google identity by the
`on_auth_user_created` trigger; the app also upserts it as a safety net.

## Phase 1.3 — daily wird

Migration `*_phase_1_3_daily_wird.sql` adds the daily wird and completion:

- `distribute_daily_wird()` — one batch insert for every active member of every
  active group; each member's `start_page = personal_page_pointer + 1` and
  `end_page = start_page + pages_per_day - 1` (capped at 604). Scheduled with
  **pg_cron** as `khatwa_distribute_daily_wird` at `0 3 * * *` UTC
  (= 06:00 `Asia/Damascus`; Syria is permanently UTC+3 and Supabase pg_cron has
  no per-job timezone, so the function derives the Damascus date itself).
- `my_today_assignment(group)` — the caller's assignment for the server's
  "today", so the device clock is never trusted.
- `complete_wird(assignment, key, client_time)` — idempotent finish. The server
  decides the day; an offline sync carries the real finish time and is rejected
  if that instant is not on the assignment's day.
- `undo_wird(assignment)` — same day only (before midnight).
- `update_group_pages(group, pages)` — admin only; applies from tomorrow because
  today's assignments already exist.
- Triggers on `completions` mark the assignment done and advance the reader's
  personal pointer; deleting a completion (undo) reverses both.

Writes to `completions` go through the RPCs only (the direct insert/delete
policies were dropped in this phase).

## Phase 1.4 — streaks and the midnight job

Migration `*_phase_1_4_streaks.sql` adds:

- `group_day_results` — one row per group per finalized day (members, misses,
  succeeded/froze/broken). It is the job's idempotency guard and the freeze
  history the UI reads (PRD §8.3).
- `job_state` — a watermark so a missed run is caught up day by day and a whole
  day is never lost (PRD §16.16). Internal only.
- `finalize_group_day(group, day, advance_pointer)` — marks leftover `pending`
  as `missed` (no grace period), decides the outcome (PRD §8.2: succeed / freeze
  on one miss / break on two misses or the same person twice in a row), advances
  the group pointer by `pages_per_day` once, and records the day. Re-runnable to
  recompute.
- `recompute_streaks(group)` — recomputes both streaks from history so the
  counters can never drift.
- `run_midnight_job()` — finalizes every day since the watermark up to yesterday,
  then recomputes the streaks. Scheduled with **pg_cron** as `khatwa_midnight_job`
  at `0 21 * * *` UTC (= 00:00 `Asia/Damascus`).
- `group_day_view(group)` — what members see (PRD §8.3): everyone's name,
  picture, personal streak, today's status, plus the group streak and the last
  freeze day.
- `complete_wird` now folds a late offline finish back into an already-finalized
  day (PRD §7.4, §16.15): the real finish time still decides, and the streak and
  the day's outcome are recomputed.

The completion triggers also refresh the streaks, so a personal streak reacts at
once; the midnight job remains the authority.


