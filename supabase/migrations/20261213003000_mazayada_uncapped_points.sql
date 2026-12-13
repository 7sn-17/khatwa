-- A mazayada page is now worth a point, without a daily cap (owner, 2026-12-13).
--
-- The rebalance of 2026-12-12 paid a completed bid at 1 a page **up to ten**,
-- because a group's page count is what the wird's own cap protects against. But
-- a mazayada is not the wird: it is reading the member chose to do *beyond* the
-- day, page after page, and the owner's rule is that every one of those pages is
-- recorded and paid. So:
--
--   total = 10                      -- you finished the day's wird
--         + least(billable, 10)     -- the wird's own pages, 1 a page, capped
--         + bid_pages               -- **every** mazayada page, 1 a page
--         + 5                       -- before 12:00 Damascus
--         + 3 / 2 / 1               -- the day's first three finishers
--
-- The wird's own cap stays on purpose: it is what keeps a 20-page group and a
-- 5-page group comparable for the *day's* reading. A mazayada is extra, and it
-- is now the part of the score a member can grow by reading more — which is what
-- a competition between friends is for.
--
-- Nothing else moves: `pages_read` was already the exact sum (it never had a
-- cap), the columns and the sum in `global_points_days` are untouched, and no
-- schema changes. One line of one function.

create or replace function public.recompute_day_points(p_group uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  touched uuid[];
begin
  with base as (
    select
      a.user_id,
      (a.end_page - a.start_page + 1) + coalesce(b.bid_pages, 0) as pages,
      greatest(
        (a.end_page - a.start_page + 1)
          - greatest(0, coalesce(a.due_start_page, a.start_page) - a.start_page),
        0
      ) as billable,
      coalesce(b.bid_pages, 0) as bid_pages,
      a.completed_at as finished_at,
      (a.completed_at at time zone 'Asia/Damascus')::time < time '12:00'
        as before_noon,
      row_number() over (order by a.completed_at, a.user_id) as rank
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
    left join (
      select assignment_id, sum(extra_pages) as bid_pages
      from public.bids
      where status = 'completed' and day = p_day
      group by assignment_id
    ) b on b.assignment_id = a.id
    where a.group_id = p_group
      and a.assignment_date = p_day
      and a.status = 'completed'
      and a.completed_at is not null
  ),
  scored as (
    select
      base.user_id, base.pages, base.bid_pages, base.finished_at, base.rank,
      -- The wird's own pages are capped; every mazayada page is paid.
      least(base.billable, 10) + base.bid_pages as pages_points,
      (case when base.before_noon then 5 else 0 end)
        + (case base.rank
             when 1 then 3
             when 2 then 2
             when 3 then 1
             else 0
           end) as speed_points
    from base
  ),
  t as (
    select
      scored.user_id,
      scored.pages,
      scored.pages_points,
      scored.speed_points,
      10 as bonus_points,
      scored.pages_points + scored.speed_points + 10 as total_points,
      scored.rank,
      scored.finished_at,
      scored.bid_pages
    from scored
  ),
  lb as (
    insert into public.leaderboard_days (
      group_id, day, user_id, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, bid_pages
    )
    select p_group, p_day, t.user_id, t.pages, t.pages_points, t.speed_points,
           t.bonus_points, t.total_points, t.rank, t.finished_at, t.bid_pages
    from t
    on conflict (group_id, day, user_id) do update
      set pages_read = excluded.pages_read, pages_points = excluded.pages_points,
          speed_points = excluded.speed_points, bonus_points = excluded.bonus_points,
          total_points = excluded.total_points, finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at, bid_pages = excluded.bid_pages
      where (public.leaderboard_days.pages_read, public.leaderboard_days.pages_points,
             public.leaderboard_days.speed_points, public.leaderboard_days.bonus_points,
             public.leaderboard_days.total_points, public.leaderboard_days.finish_rank,
             public.leaderboard_days.finished_at, public.leaderboard_days.bid_pages)
        is distinct from (excluded.pages_read, excluded.pages_points,
                          excluded.speed_points, excluded.bonus_points,
                          excluded.total_points, excluded.finish_rank,
                          excluded.finished_at, excluded.bid_pages)
    returning user_id
  ),
  lb_gone as (
    delete from public.leaderboard_days d
     where d.group_id = p_group and d.day = p_day
       and not exists (select 1 from t where t.user_id = d.user_id)
    returning d.user_id
  ),
  pl as (
    insert into public.points_ledger (
      user_id, group_id, day, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, source
    )
    select t.user_id, p_group, p_day, t.pages, t.pages_points, t.speed_points,
           t.bonus_points, t.total_points, t.rank, t.finished_at, 'daily'
    from t
    on conflict (user_id, group_id, day) where source = 'daily' do update
      set pages_read = excluded.pages_read, pages_points = excluded.pages_points,
          speed_points = excluded.speed_points, bonus_points = excluded.bonus_points,
          total_points = excluded.total_points, finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at
      where (public.points_ledger.pages_read, public.points_ledger.pages_points,
             public.points_ledger.speed_points, public.points_ledger.bonus_points,
             public.points_ledger.total_points, public.points_ledger.finish_rank,
             public.points_ledger.finished_at)
        is distinct from (excluded.pages_read, excluded.pages_points,
                          excluded.speed_points, excluded.bonus_points,
                          excluded.total_points, excluded.finish_rank,
                          excluded.finished_at)
    returning user_id
  ),
  pl_gone as (
    delete from public.points_ledger l
     where l.group_id = p_group and l.day = p_day and l.source = 'daily'
       and not exists (select 1 from t where t.user_id = l.user_id)
    returning l.user_id
  )
  select coalesce(array_agg(x.user_id), '{}'::uuid[]) into touched
  from (
    select user_id from lb
    union select user_id from lb_gone
    union select user_id from pl
    union select user_id from pl_gone
  ) x;

  insert into public.global_points_days (user_id, day, points, pages)
  select l.user_id, p_day,
         coalesce(sum(l.total_points), 0)::bigint,
         coalesce(sum(l.pages_read), 0)::bigint
  from public.points_ledger l
  where l.user_id = any(touched) and l.day = p_day and l.source = 'daily'
  group by l.user_id
  on conflict (user_id, day) do update
    set points = excluded.points, pages = excluded.pages
    where (public.global_points_days.points, public.global_points_days.pages)
      is distinct from (excluded.points, excluded.pages);

  delete from public.global_points_days g
   where g.day = p_day
     and g.user_id = any(touched)
     and not exists (
       select 1 from public.points_ledger l
       where l.user_id = g.user_id and l.day = p_day and l.source = 'daily'
     );

  perform public.enqueue_freeze_available(u.user_id)
  from (select unnest(touched) as user_id) u
  where u.user_id is not null;
end;
$function$;

comment on function public.recompute_day_points(uuid, date) is
  'Rebuilds one group/day from the assignments, completions and bids the server already has: 10 attendance + least(the wird''s own pages, 10) + every mazayada page + the speed bonus.';

revoke all on function public.recompute_day_points(uuid, date) from public, anon;

-- Today is rebuilt now, so a session that landed under the old cap is scored by
-- the rule in force: the day is not over yet.
do $recompute$
declare
  g uuid;
begin
  for g in
    select distinct a.group_id
    from public.daily_assignments a
    where a.assignment_date = (now() at time zone 'Asia/Damascus')::date
  loop
    perform public.recompute_day_points(
      g,
      (now() at time zone 'Asia/Damascus')::date
    );
  end loop;
end;
$recompute$;

-- Days already finished keep the numbers they were scored with, and are not
-- re-scored here: the ledger describes the day that was, and re-running the
-- economy over a closed day would rewrite a record and change the group's
-- history (the standings, the khatmah archive, the certificates). Every day from
-- today on is summed by the rule above.
