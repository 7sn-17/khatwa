-- The pointer's memory: a wird remembers what it was issued from.
--
-- Owner, 2026-12-15. Two reported defects had one cause — the rollback on undo
-- was a *formula*, not a memory:
--
--   * `on_completion_deleted` set `personal_page_pointer = a.start_page - 1`
--     whenever the pointer was at or beyond the wird's end. So a member who had
--     read **beyond** the wird (a bid, a mazayada session, a day read ahead) was
--     rewound past all of it; and because `complete_wird` accepts a *yesterday*
--     completion from the offline queue, undoing today could push the pointer
--     below yesterday's end — and the next wird re-issued pages already read.
--     That is the «it makes me re-read yesterday's page» report.
--
-- The fix is one recorded fact: the pointer the wird was **issued from**.
-- Restoring it cannot lose reading and cannot re-read a page, because it is
-- exactly the value the member had before the wird existed.
--
-- Scope, deliberately small: one nullable column, one backfill, one trigger that
-- fills it for every insert path, and one changed UPDATE. No new clock, no job,
-- no change to `recompute_day_points`, the ledger or the points economy, and no
-- client signature change (`my_today_assignment` returns `setof
-- daily_assignments`, so the column flows through by itself).
--
-- Applied to production. Idempotent on purpose — `add column if not exists`,
-- `create or replace`, `drop trigger if exists` — so re-running it is a no-op.

-- 1. The column --------------------------------------------------------------

alter table public.daily_assignments
  add column if not exists start_pointer integer;

comment on column public.daily_assignments.start_pointer is
  'The personal_page_pointer the wird was issued from. `undo_wird` restores it, so an undone wird can never lose pages read beyond it nor re-issue a page already read.';

-- 2. Backfill ----------------------------------------------------------------

-- `start_page - 1` is the pointer the wird was issued from, by construction
-- (`least(greatest(pointer, group_page) + pages_per_day, 604)`), so this changes
-- no historical meaning — it records it.
update public.daily_assignments
  set start_pointer = greatest(start_page - 1, 0)
  where start_pointer is null;

-- 3. Every future row records it, without touching ten insert paths ----------

-- `daily_assignments` is written by the 06:00 distribution, the join paths, the
-- backlog path and the daily reset. Editing all of them would be a wide change
-- and a future path could still forget; one BEFORE INSERT trigger cannot.
create or replace function public.set_assignment_start_pointer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.start_pointer is null then
    select m.personal_page_pointer into new.start_pointer
    from public.group_members m
    where m.group_id = new.group_id and m.user_id = new.user_id;

    -- A member who is not in the group (never should happen: the assignment
    -- exists only for members) still gets the documented fallback rather than a
    -- null, so the rollback below always has a floor.
    new.start_pointer := coalesce(
      new.start_pointer,
      greatest(new.start_page - 1, 0)
    );
  end if;
  return new;
end;
$fn$;

revoke all on function public.set_assignment_start_pointer()
  from public, anon, authenticated;

drop trigger if exists daily_assignments_set_start_pointer
  on public.daily_assignments;
create trigger daily_assignments_set_start_pointer
  before insert on public.daily_assignments
  for each row execute function public.set_assignment_start_pointer();

-- 4. Undo restores the memory, not the formula -------------------------------

-- The rest of `on_completion_deleted` is unchanged (the state flip, the bid
-- transitions and the two recomputes). Only the pointer line moves.
create or replace function public.on_completion_deleted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
  floor_pointer integer;
begin
  select * into a from public.daily_assignments where id = old.assignment_id;
  if a.id is null then
    return old;
  end if;

  update public.daily_assignments
    set status = 'pending', completed_at = null
    where id = a.id and status = 'completed';

  update public.bids
    set status = 'active', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed'
      and idempotency_key is null;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed'
      and idempotency_key is not null;

  -- The value the wird was issued from. `coalesce` keeps a row written before
  -- this migration meaningful, and the strict `>` guard means the pointer is
  -- never moved **forward** by an undo.
  floor_pointer := coalesce(a.start_pointer, greatest(a.start_page - 1, 0));

  update public.group_members
    set personal_page_pointer = floor_pointer
    where group_id = a.group_id
      and user_id = a.user_id
      and personal_page_pointer > floor_pointer;

  perform public.recompute_streaks(a.group_id);
  perform public.recompute_day_points(a.group_id, a.assignment_date);

  return old;
end;
$fn$;

revoke all on function public.on_completion_deleted()
  from public, anon, authenticated;