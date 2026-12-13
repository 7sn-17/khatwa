-- Notification retention: ten days, pruned in bounded batches (owner, 2026-12-13).
--
-- **What was wrong.** The retention was **60 days**, and it ran as one unbounded
-- `delete from notifications_log where day < today - 60` behind a once-a-day
-- `job_state` guard. On a table that grows with every push the app sends, that is
-- a single statement holding locks on as many rows as the window holds — the kind
-- of delete that is invisible until the night it is slow.
--
-- **What it is now.**
--   * `notification_retention_days()` is the one place the number lives (ten),
--     exactly like `freeze_price()` — so the next change is one line, and the
--     docs and the tests read the same source the prune does;
--   * the delete is a **bounded batch**: it takes at most `p_limit` rows per call,
--     oldest first, so a backlog drains over a few runs instead of one huge
--     statement (the same shape `prune_group_events` has);
--   * it runs with **every prune call** — which is the dispatcher's own, four
--     times an hour — instead of once a day, and the `job_state` guard is gone:
--     a window that shrinks (like this one, 60 → 10) drains in hours, and when
--     there is nothing to remove the statement is an index probe that finds
--     nothing.
--
-- The boundary is the one the old rule used: a row is deleted when its `day` is
-- **older than** ten days (`day < today - 10`), so the day exactly ten days back
-- is still history («the last ten days are kept»), and `notifications_log_day_idx`
-- is the index the delete walks.
--
-- Nothing else about the function changes: it still marks a stale `pending` row
-- `skipped` first (that part is the dispatcher's, and it must keep happening
-- before the enqueues), and it still answers with that count.

-- The retention, in one place.
create or replace function public.notification_retention_days()
returns integer
language sql
immutable
as $function$ select 10 $function$;

revoke all on function public.notification_retention_days() from public;
revoke all on function public.notification_retention_days() from anon, authenticated;
grant execute on function public.notification_retention_days() to service_role;

-- A new parameter list is a new function: the old signature has to go, and its
-- grants come back below.
drop function if exists public.prune_notifications(timestamptz);

create function public.prune_notifications(
  p_now timestamptz default null,
  p_limit integer default 5000
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (coalesce(p_now, now()) at time zone 'Asia/Damascus')::date;
  pruned integer;
begin
  update public.notifications_log n
    set status = 'skipped',
        error = case
          when n.day < today then 'stale_day'
          else 'already_completed'
        end
    where n.status = 'pending'
      and (
        n.day < today
        or (
          n.type in ('wird', 'afternoon', 'warning')
          and n.group_id is not null
          and exists (
            select 1
            from public.daily_assignments a
            where a.group_id = n.group_id
              and a.user_id = n.user_id
              and a.assignment_date = n.day
              and a.status = 'completed'
          )
        )
      );
  get diagnostics pruned = row_count;

  -- Ten days of history, in bounded batches: oldest first, `p_limit` rows a
  -- call, so a backlog can never lock the table and a shrinking window drains
  -- over the next few runs. When there is nothing older, this is an index probe.
  with doomed as (
    select n.id
    from public.notifications_log n
    where n.day < today - public.notification_retention_days()
    order by n.day, n.id
    limit greatest(coalesce(p_limit, 5000), 1)
  )
  delete from public.notifications_log n
  using doomed d
  where n.id = d.id;

  return pruned;
end;
$fn$;

comment on function public.prune_notifications(timestamptz, integer) is
  'Marks a stale pending notification skipped, then deletes up to p_limit rows older than notification_retention_days() (ten) in one bounded batch. Runs with every dispatch; the count it answers is the stale rows it marked.';

revoke all on function public.prune_notifications(timestamptz, integer) from public;
revoke all on function public.prune_notifications(timestamptz, integer)
  from anon, authenticated;
grant execute on function public.prune_notifications(timestamptz, integer)
  to service_role;

-- The once-a-day guard's row has no reader any more.
delete from public.job_state where job = 'retention';
