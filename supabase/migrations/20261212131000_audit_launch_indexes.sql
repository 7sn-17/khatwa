-- ============================================================================
-- Pre-launch audit indexes (2026-12-12).
--
-- 1. `prune_group_events` deletes with
--        where created_at < now() - generate_series
--        order by created_at limit 5000
--    The only index on the table leads with `group_id`, so that ORDER BY could
--    not use it: every nightly prune seq-scanned the whole log (and sorted it).
--    On a table that is the app's highest-volume history this is the one index
--    that pays for itself immediately. `group_log` still uses the existing
--    (group_id, created_at desc, id desc) index; the two do not overlap.
--
-- 2. Two foreign keys that cascade or null out on an account deletion had no
--    leading index, so deleting one member seq-scanned the child table:
--      * group_events.actor_id      (set null — the log can be large)
--      * leaderboard_days.user_id   (cascade — one row per member per group-day)
--    (`suggestion_likes.user_id`, the third, is indexed where its table is
--    created — `20261212220000_batch_7_suggestions.sql` — because that table
--    does not exist yet at this point in filename order.)
--    The other unindexed FKs point from tables that hold a handful of rows per
--    group (warnings, announcements, freezes, member-limit requests), where an
--    index would cost more in writes than it saves in a delete.
-- ============================================================================
create index if not exists group_events_created_idx
  on public.group_events (created_at);

create index if not exists group_events_actor_idx
  on public.group_events (actor_id);

create index if not exists leaderboard_days_user_idx
  on public.leaderboard_days (user_id);