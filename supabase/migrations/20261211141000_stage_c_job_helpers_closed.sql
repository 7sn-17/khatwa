-- Stage C — the two new job helpers start closed, and so does every future one.
--
-- `notify_weekly_summaries` and `notify_streak_milestones` are called by the
-- 00:00 Damascus job and by nothing else. They were created without a revoke,
-- which left PostgreSQL's own default in place: **EXECUTE to PUBLIC**, and
-- therefore to `anon` as well. An anonymous caller could have queued a weekly
-- summary and a streak milestone for every member by calling them directly.
--
-- The Phase 1.5 suite, which enumerates exactly what a client role may execute,
-- caught it — the same way it caught four earlier batches that forgot. So the
-- revoke below is the fix, and the `alter default privileges` line is the
-- prevention: **PUBLIC is now named too**, not just `anon` and `authenticated`,
-- so a future migration that forgets its revoke still starts closed.
--
-- Anything a client really needs keeps its explicit grant; those grants are the
-- enumerated list in `tests/phase_1_5_notifications.sql`, and they are the only
-- functions that answer to a member.

revoke all on function public.notify_weekly_summaries(date)
  from public, anon, authenticated;

revoke all on function public.notify_streak_milestones(date)
  from public, anon, authenticated;

-- Future functions in `public` start private to everyone, PUBLIC included.
alter default privileges in schema public
  revoke execute on functions from public, anon, authenticated;

comment on function public.notify_weekly_summaries(date) is
  $c$
Internal, called by the 00:00 Damascus job: queues ONE weekly summary per member
whose week covered p_week_end, listing each group's pages and days and then the
total, delivered in the inbox and never pushed. No client role holds EXECUTE.
  $c$;

comment on function public.notify_streak_milestones(date) is
  $c$
Internal, called by the 00:00 Damascus job after the streaks are recomputed:
queues a personal-streak milestone (7, 30 or 100 days) for each member who has
reached it and has never been told. No client role holds EXECUTE.
  $c$;
