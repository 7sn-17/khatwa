-- Feedback round (owner, 2026-12-27):
-- 1. Today's assignment is ensured lazily for an active member/group when the
--    06:00 batch has not created it yet (or after midnight before the batch),
--    so Today shows the member's own backlog range and Finish/Bid never hit a
--    dead silent no-op.
-- 2. Admin totals reduction works for historical pages that predate
--    page_reads: physical credited pages are removed first, and any residual
--    is carried by a durable negative member_adjustments row instead of
--    failing with insufficient_pages. Auto-points follows removed page points.
-- 3. App-admin users list is ordered by account creation time (newest first),
--    not last sign-in.
-- 4. Ranking movement: all-time compares with the earliest snapshot (app
--    start), and monthly/weekly fall back to the earliest snapshot inside the
--    current season when the exact start-day snapshot does not exist yet.

create or replace function public.my_today_assignment(p_group uuid)
returns setof public.daily_assignments
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page,
    due_start_page, due_end_page
  )
  select
    g.id,
    m.user_id,
    today,
    greatest(m.personal_page_pointer + 1, g.khatmah_start_page),
    least(
      greatest(m.personal_page_pointer, g.current_group_page)
        + g.pages_per_day,
      604
    ),
    g.current_group_page + 1,
    least(g.current_group_page + g.pages_per_day, 604)
  from public.groups g
  join public.group_members m
    on m.group_id = g.id and m.user_id = me and not m.is_banned
  where g.id = p_group
    and g.status = 'active'
    and g.current_group_page < 604
    and m.personal_page_pointer < 604
  on conflict (group_id, user_id, assignment_date) do nothing;

  return query
  select a.*
  from public.daily_assignments a
  where a.group_id = p_group
    and a.user_id = me
    and a.assignment_date = today;
end;
$fn$;

revoke all on function public.my_today_assignment(uuid) from public, anon;
grant execute on function public.my_today_assignment(uuid) to authenticated;

comment on function public.my_today_assignment(uuid) is
  'Returns today''s assignment for the caller in one group. If the 06:00 batch has not created it yet (or it is after midnight before the batch), creates the same backlog+due row lazily for an active member and group; never returns another member''s row.';

-- Removes the newest credited pages that exist in page_reads, recomputing
-- touched days. Days whose pages predate page_reads simply yield fewer
-- removed pages; the caller carries any residual as a durable adjustment.
create or replace function public.remove_latest_credited_pages(
  p_user uuid,
  p_remove integer
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  before_pages bigint;
  current_pages bigint;
  removed_pages bigint;
  row_day date;
  row_page integer;
begin
  if p_remove is null or p_remove <= 0 then
    return 0;
  end if;

  select coalesce(sum(g.pages), 0)::bigint
    into before_pages
  from public.global_points_days g
  where g.user_id = p_user;
  current_pages := before_pages;

  while before_pages - current_pages < p_remove loop
    select pr.day, pr.page
      into row_day, row_page
    from public.page_reads pr
    where pr.user_id = p_user
      and exists (
        select 1
        from public.global_points_days g
        where g.user_id = p_user and g.day = pr.day and g.pages > 0
      )
    order by
      pr.day desc,
      coalesce(pr.counted_at, pr.first_shown_at) desc,
      pr.page desc
    limit 1;

    if row_day is null then
      exit;
    end if;

    delete from public.page_reads pr
    where pr.user_id = p_user
      and pr.day = row_day
      and pr.page = row_page;

    perform public.recompute_user_day(p_user, row_day);

    select coalesce(sum(g.pages), 0)::bigint
      into current_pages
    from public.global_points_days g
    where g.user_id = p_user;
  end loop;

  removed_pages := before_pages - current_pages;
  return removed_pages;
end;
$fn$;

revoke all on function public.remove_latest_credited_pages(uuid, integer)
  from public, anon, authenticated;

create or replace function public.admin_adjust_user_totals(
  p_user uuid,
  p_reason text,
  p_pages_target bigint default null,
  p_points_target bigint default null,
  p_auto_points boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  reason text := nullif(btrim(coalesce(p_reason, '')), '');
  today date := (now() at time zone 'Asia/Damascus')::date;
  base_points_before bigint;
  base_pages_before bigint;
  adj_points_before bigint;
  adj_pages_before bigint;
  points_before bigint;
  pages_before bigint;
  base_points_after bigint;
  base_pages_after bigint;
  adj_points_after bigint;
  adj_pages_after bigint;
  points_after bigint;
  pages_after bigint;
  pages_removed bigint := 0;
  pages_added bigint := 0;
  reduce_by bigint;
  residual_pages bigint := 0;
  page_points_remaining bigint := 0;
  points_drop bigint := 0;
  consume bigint;
  delta_points bigint;
  delta_pages bigint;
  settled_points bigint;
  settled_pages bigint;
begin
  if me is null or not public.is_app_admin(me) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_user is null then
    raise exception 'target_required' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;
  if reason is null or length(reason) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;
  if p_pages_target is not null and p_pages_target < 0 then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_points_target is not null and p_points_target < 0 then
    raise exception 'invalid_target' using errcode = '22023';
  end if;
  if p_auto_points and p_points_target is not null then
    raise exception 'invalid_adjustment' using errcode = '22023';
  end if;

  select
    coalesce(sum(g.points), 0)::bigint,
    coalesce(sum(g.pages), 0)::bigint
    into base_points_before, base_pages_before
  from public.global_points_days g
  where g.user_id = p_user;

  select
    coalesce(sum(a.points_delta), 0)::bigint,
    coalesce(sum(a.pages_delta), 0)::bigint
    into adj_points_before, adj_pages_before
  from public.member_adjustments a
  where a.user_id = p_user;

  points_before := base_points_before + adj_points_before;
  pages_before := base_pages_before + adj_pages_before;

  if p_auto_points
     and (p_pages_target is null or p_pages_target >= pages_before) then
    raise exception 'auto_points_requires_page_reduction'
      using errcode = '22023';
  end if;

  if p_pages_target is null and not p_auto_points
     and (p_points_target is null or p_points_target = points_before) then
    raise exception 'nothing_changed' using errcode = '22023';
  end if;
  if p_pages_target is not null
     and p_pages_target = pages_before
     and not p_auto_points
     and (p_points_target is null or p_points_target = points_before) then
    raise exception 'nothing_changed' using errcode = '22023';
  end if;

  -- Pages: reductions remove the newest credited pages and recompute; any
  -- positive pages adjustment is consumed first so the edit stays a real
  -- history reduction. Additions are a durable pages adjustment.
  adj_pages_after := adj_pages_before;
  if p_pages_target is not null and p_pages_target < pages_before then
    reduce_by := pages_before - p_pages_target;
    if adj_pages_after > 0 then
      consume := least(adj_pages_after, reduce_by);
      adj_pages_after := adj_pages_after - consume;
      reduce_by := reduce_by - consume;
    end if;
    if reduce_by > 0 then
      if reduce_by > 2147483647 then
        raise exception 'invalid_target' using errcode = '22023';
      end if;
      pages_removed := public.remove_latest_credited_pages(
        p_user, reduce_by::integer
      );
      residual_pages := greatest(reduce_by - pages_removed, 0);
    end if;
  elsif p_pages_target is not null and p_pages_target > pages_before then
    pages_added := p_pages_target - pages_before;
  end if;

  select
    coalesce(sum(g.points), 0)::bigint,
    coalesce(sum(g.pages), 0)::bigint
    into base_points_after, base_pages_after
  from public.global_points_days g
  where g.user_id = p_user;

  if p_pages_target is not null then
    pages_after := p_pages_target;
    adj_pages_after := pages_after - base_pages_after;
  else
    pages_after := base_pages_after + adj_pages_after;
  end if;

  if p_auto_points then
    adj_points_after := adj_points_before;
    points_after := base_points_after + adj_points_after;
    if residual_pages > 0 then
      select coalesce(sum(g.wird_points + g.extra_points), 0)::bigint
        into page_points_remaining
      from public.global_points_days g
      where g.user_id = p_user;
      if page_points_remaining > 0 and base_pages_after > 0 then
        points_drop := least(
          page_points_remaining,
          ceil(
            residual_pages::numeric * page_points_remaining::numeric
              / base_pages_after::numeric
          )::bigint
        );
        points_after := greatest(points_after - points_drop, 0);
        adj_points_after := points_after - base_points_after;
      end if;
    end if;
  elsif p_points_target is not null then
    points_after := p_points_target;
    adj_points_after := points_after - base_points_after;
  else
    points_after := points_before;
    adj_points_after := points_after - base_points_after;
  end if;

  if points_after < 0 or pages_after < 0 then
    raise exception 'negative_total' using errcode = '22023';
  end if;

  delta_points := adj_points_after - adj_points_before;
  delta_pages := adj_pages_after - adj_pages_before;

  if delta_points <> 0 or delta_pages <> 0 then
    insert into public.member_adjustments (
      user_id, day, points_delta, pages_delta, reason, created_by
    ) values (
      p_user, today, delta_points, delta_pages, reason, me
    );
  end if;

  perform public.refresh_global_total_for(p_user);
  perform public.evaluate_user_badges(p_user);
  perform public.evaluate_leader_badge();

  select t.points, t.pages into settled_points, settled_pages
  from public.member_points_pages(p_user) t;
  if coalesce(settled_points, -1) <> points_after
     or coalesce(settled_pages, -1) <> pages_after then
    raise exception 'adjustment_failed' using errcode = 'P0001';
  end if;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_totals_adjusted', p_user, jsonb_build_object(
    'reason', reason,
    'points_before', points_before,
    'points_after', points_after,
    'pages_before', pages_before,
    'pages_after', pages_after,
    'pages_target', p_pages_target,
    'points_target', p_points_target,
    'auto_points', p_auto_points,
    'pages_removed', pages_removed,
    'pages_added', pages_added,
    'adjustment_points', delta_points,
    'adjustment_pages', delta_pages
  ));

  return jsonb_build_object(
    'points_before', points_before,
    'points_after', points_after,
    'pages_before', pages_before,
    'pages_after', pages_after,
    'pages_removed', pages_removed,
    'pages_added', pages_added,
    'adjustment_points', delta_points,
    'adjustment_pages', delta_pages
  );
end;
$fn$;


revoke all on function public.admin_adjust_user_totals(
  uuid, text, bigint, bigint, boolean
) from public, anon;
grant execute on function public.admin_adjust_user_totals(
  uuid, text, bigint, bigint, boolean
) to authenticated;

comment on function public.admin_adjust_user_totals(
  uuid, text, bigint, bigint, boolean
) is
  'App-admin-only global adjustment of a member''s lifetime points/pages. Pages reductions remove newest credited page_reads first and recompute; any residual historical pages (predating page_reads) are carried by a durable negative member_adjustments row, so every non-negative target works. Auto points follows the recompute and proportionally reduces remaining page-earned points for residual pages; additions and points-only edits are durable member_adjustments rows. Reason required; audited as user_totals_adjusted.';

create or replace function public.admin_users_list(
  p_search text default null,
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  id uuid,
  display_name text,
  email text,
  avatar_url text,
  is_app_admin boolean,
  is_banned boolean,
  groups_count integer,
  pages_read bigint,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  q text := nullif(btrim(coalesce(p_search, '')), '');
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return query
  with page as (
    select pr.id, pr.display_name, u.email::text as email, pr.avatar_url,
           pr.is_app_admin, pr.created_at
    from public.profiles pr
    left join auth.users u on u.id = pr.id
    where (
      q is null
      or pr.display_name ilike '%' || q || '%'
      or coalesce(u.email, '') ilike '%' || q || '%'
    )
    -- Newest account first (first account creation), not last sign-in.
    order by pr.created_at desc, pr.id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0)
  ),
  group_counts as (
    select m.user_id, count(*)::int as n
    from public.group_members m
    where m.user_id in (select pg1.id from page pg1) and not m.is_banned
    group by m.user_id
  ),
  page_pages as (
    select l.user_id, coalesce(sum(l.pages_read), 0)::bigint as n
    from public.points_ledger l
    where l.user_id in (select pg2.id from page pg2) and l.source = 'daily'
    group by l.user_id
  ),
  page_adjustments as (
    select a.user_id, coalesce(sum(a.pages_delta), 0)::bigint as n
    from public.member_adjustments a
    where a.user_id in (select pg3.id from page pg3)
    group by a.user_id
  )
  select pg.id, pg.display_name, pg.email, pg.avatar_url, pg.is_app_admin,
         exists (select 1 from public.blocked_users b where b.user_id = pg.id),
         coalesce(gc.n, 0),
         greatest(
           coalesce(pp.n, 0) + coalesce(pa.n, 0),
           0::bigint
         ),
         pg.created_at
  from page pg
  left join group_counts gc on gc.user_id = pg.id
  left join page_pages pp on pp.user_id = pg.id
  left join page_adjustments pa on pa.user_id = pg.id;
end;
$fn$;


create or replace function public.get_ranking_board(
  p_classification text,
  p_period text default 'weekly',
  p_limit integer default 100,
  p_offset integer default 0,
  p_day date default null
)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  place integer,
  value bigint,
  movement integer,
  active_days integer,
  pages bigint,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  d date := coalesce(p_day, (now() at time zone 'Asia/Damascus')::date);
  per text := case when p_classification = 'streak'
    then 'all_time' else coalesce(p_period, 'all_time') end;
  bounds record;
  baseline_day date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_classification is null or p_classification not in (
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ) then
    raise exception 'invalid_classification' using errcode = '22023';
  end if;
  if per not in ('weekly', 'monthly', 'all_time') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;

  select * into bounds from public.season_bounds(per, d);
  -- Movement is measured from the season baseline. All-time compares with
  -- the earliest recorded place snapshot (app start); weekly/monthly use the
  -- current season's start-day snapshot, or the earliest snapshot inside the
  -- season when that exact start day has no snapshot yet (for example the
  -- first month after ranking launched). Never silently compare with the live
  -- place, which falsely reported «ثابت».
  baseline_day := case
    when per = 'all_time' then coalesce((
      select min(rp.day) from public.ranking_places rp
      where rp.classification = p_classification
        and rp.period = 'all_time'
    ), d - 1)
    else coalesce(
      (
        select rp.day from public.ranking_places rp
        where rp.classification = p_classification
          and rp.period = per
          and rp.day = bounds.start_day
        limit 1
      ),
      (
        select min(rp.day) from public.ranking_places rp
        where rp.classification = p_classification
          and rp.period = per
          and rp.day >= bounds.start_day
          and rp.day < d
      )
    )
  end;

  return query
  with vals as (
    select * from public.ranking_values(d, p_classification, per)
  ),
  ranked as (
    select
      v.user_id, v.value, v.active_days, v.pages,
      rank() over (
        order by v.value desc, v.active_days desc, v.pages desc
      )::int as place
    from vals v
    where v.value > 0
  )
  select
    r.user_id,
    p.display_name,
    p.avatar_url,
    r.place,
    r.value,
    coalesce((
      select rp.place from public.ranking_places rp
      where rp.day = baseline_day
        and rp.classification = p_classification
        and rp.period = per
        and rp.user_id = r.user_id
    ), r.place) - r.place as movement,
    r.active_days,
    r.pages,
    r.user_id = me as is_me
  from ranked r
  join public.profiles p on p.id = r.user_id
  order by r.place, r.value desc, r.active_days desc, r.pages desc, r.user_id
  limit least(greatest(coalesce(p_limit, 100), 1), 200)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$fn$;

comment on function public.get_ranking_board(text, text, integer, integer, date)
  is 'The app-wide ranking board for a classification (pages, points, khatmahs, streak, invitations) and fixed season (weekly Sat-Fri, monthly, all_time). Weekly and monthly movement compares the live place with the start-day snapshot of the current season (never the previous week/month); all-time compares with yesterday.';


comment on function public.get_ranking_board(text, text, integer, integer, date)
  is 'The app-wide ranking board for a classification (pages, points, khatmahs, streak, invitations) and fixed season (weekly Sat-Fri, monthly, all_time). Weekly and monthly movement compares the live place with the current season start-day snapshot (or earliest snapshot inside the season when the start day has none); all-time compares with the earliest recorded snapshot (app start).';
