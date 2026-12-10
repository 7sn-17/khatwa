-- Stage B — the group log's cost is bounded, on purpose.
--
-- The log is a feature, not an archive. Three properties keep it cheap on the
-- free plan, and this migration adds the last one:
--
--   1. **Recording is one small insert per real change**, written by triggers and
--      never per member per day (a day's wird is deliberately *not* an event).
--   2. **Reading is one paged call** (`group_log`, at most 50 rows, one lean
--      index `(group_id, created_at desc, id desc)`), never a scan and never a
--      request per row. The table is not in the Realtime publication, so an
--      insert costs no broadcast; it is revoked from `anon`/`authenticated` and
--      has RLS on with no policy, so it is reachable only through that RPC.
--   3. **Nothing is kept forever.** `prune_group_events` already existed but was
--      never scheduled — the only way this table could grow without limit. It is
--      now a nightly job, and it deletes in **bounded batches** so a neglected or
--      very busy table can never produce one enormous transaction that locks the
--      table or blows the database's disk budget.
--
-- Retention is 180 days (the function clamps anything under 30). At realistic
-- rates — a join here, a rename there, a few bids a day — that is a few thousand
-- rows per group, i.e. well under a megabyte.

-- Bounded batch: `limit` caps one run, oldest first. Replacing the function adds
-- a parameter, so the old signature is dropped rather than left ambiguous.
drop function if exists public.prune_group_events(integer);

create or replace function public.prune_group_events(
  p_days integer default 180,
  p_limit integer default 5000
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  removed bigint;
begin
  with doomed as (
    select e.id
    from public.group_events e
    where e.created_at < now() - make_interval(
      days => greatest(coalesce(p_days, 180), 30)
    )
    order by e.created_at
    limit greatest(coalesce(p_limit, 5000), 1)
  )
  delete from public.group_events e
  using doomed d
  where e.id = d.id;

  get diagnostics removed = row_count;
  return removed;
end;
$fn$;

-- Maintenance only: an app user must never be able to delete another group's
-- history. It runs as the cron owner.
revoke all on function public.prune_group_events(integer, integer) from public;
revoke all on function public.prune_group_events(integer, integer)
  from anon, authenticated;
grant execute on function public.prune_group_events(integer, integer)
  to service_role;

-- Nightly, 20 minutes after the midnight job (21:20 UTC = 00:20 Damascus), so
-- the day's streak and settings events are already written when it runs.
do $schedule$
begin
  if exists (
    select 1 from cron.job where jobname = 'khatwa_prune_group_events'
  ) then
    perform cron.unschedule('khatwa_prune_group_events');
  end if;
  perform cron.schedule(
    'khatwa_prune_group_events',
    '20 21 * * *',
    'select public.prune_group_events(180, 5000)'
  );
end;
$schedule$;