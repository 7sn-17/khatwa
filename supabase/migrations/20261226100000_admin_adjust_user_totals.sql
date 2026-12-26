-- Admin totals adjustment (owner, 2026-12-26): a global, app-admin-only
-- companion to «تصفير النقاط والصفحات».
--
-- The app admin can adjust a member's lifetime points and/or pages in either
-- direction. Pages reductions follow the owner's chosen rule: remove the newest
-- credited pages from `page_reads` and recompute the affected days. Points can
-- then follow the recompute (auto) or be set/preserved explicitly. Additions
-- and points-only changes are stored as durable `member_adjustments` rows so a
-- later recompute cannot erase them; `adjusted_global_points_days` folds those
-- rows into the ranking reads, and `global_totals` / `my_totals` /
-- `user_points_balance` / `admin_users_list` all include them.
--
-- Every call carries a required reason and is appended to
-- `app_admin_actions` as `user_totals_adjusted` with before/after totals.

create table if not exists public.member_adjustments (
  id bigserial primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  day date not null,
  points_delta bigint not null default 0,
  pages_delta bigint not null default 0,
  reason text not null,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint member_adjustments_nonzero
    check (points_delta <> 0 or pages_delta <> 0)
);

create index if not exists member_adjustments_user_idx
  on public.member_adjustments (user_id, day);

alter table public.member_adjustments enable row level security;
revoke all on table public.member_adjustments from public, anon, authenticated;

alter table public.app_admin_actions
  drop constraint if exists app_admin_actions_action_check;
alter table public.app_admin_actions
  add constraint app_admin_actions_action_check
  check (action = any (array[
    'limit_approved', 'limit_rejected', 'group_limit_set', 'group_deleted',
    'user_banned', 'user_unbanned', 'broadcast', 'warning_sent',
    'user_deleted', 'suggestion_deleted', 'suggestion_restored',
    'suggestion_replied', 'suggestion_reply_cleared',
    'user_points_reset', 'user_pages_reset', 'user_totals_adjusted',
    'report_resolved', 'penalty_applied', 'penalty_lifted',
    'global_report_resolved'
  ]));

-- The daily rollup with admin adjustments folded in. Days without a real row
-- get one synthetic row so period boards and historical snapshots see the
-- adjustment too; clients never read this view directly.
create or replace view public.adjusted_global_points_days as
with adjustments as (
  select
    a.user_id,
    a.day,
    sum(a.points_delta)::bigint as points_delta,
    sum(a.pages_delta)::bigint as pages_delta
  from public.member_adjustments a
  group by a.user_id, a.day
),
base as (
  select
    g.user_id, g.day, g.points, g.pages,
    g.wird_pages, g.wird_points, g.extra_pages, g.extra_points,
    g.adhkar_points, g.streak_points, g.reward_points, g.referral_points
  from public.global_points_days g
  union all
  select
    a.user_id, a.day, 0::bigint, 0::bigint,
    0, 0, 0, 0, 0, 0, 0, 0
  from adjustments a
  where not exists (
    select 1
    from public.global_points_days g
    where g.user_id = a.user_id and g.day = a.day
  )
)
select
  b.user_id,
  b.day,
  b.points + coalesce(a.points_delta, 0) as points,
  b.pages + coalesce(a.pages_delta, 0) as pages,
  b.wird_pages,
  b.wird_points,
  b.extra_pages,
  b.extra_points,
  b.adhkar_points,
  b.streak_points,
  b.reward_points,
  b.referral_points
from base b
left join adjustments a
  on a.user_id = b.user_id and a.day = b.day;

revoke all on public.adjusted_global_points_days
  from public, anon, authenticated;

-- The member's lifetime totals with adjustments (never negative).
create or replace function public.member_points_pages(p_user uuid)
returns table (points bigint, pages bigint)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    greatest(
      coalesce((
        select sum(g.points) from public.global_points_days g
        where g.user_id = p_user
      ), 0)::bigint
      + coalesce((
        select sum(a.points_delta) from public.member_adjustments a
        where a.user_id = p_user
      ), 0)::bigint,
      0::bigint
    ),
    greatest(
      coalesce((
        select sum(g.pages) from public.global_points_days g
        where g.user_id = p_user
      ), 0)::bigint
      + coalesce((
        select sum(a.pages_delta) from public.member_adjustments a
        where a.user_id = p_user
      ), 0)::bigint,
      0::bigint
    );
$fn$;

revoke all on function public.member_points_pages(uuid)
  from public, anon, authenticated;

-- Removes the newest credited pages for one member until the underlying
-- `global_points_days.pages` sum falls by `p_remove`, recomputing every touched
-- day. Raises `insufficient_pages` (rolling the whole RPC back) if there are
-- fewer credited pages than were requested.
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
    order by
      pr.day desc,
      coalesce(pr.counted_at, pr.first_shown_at) desc,
      pr.page desc
    limit 1;

    if row_day is null then
      raise exception 'insufficient_pages' using errcode = 'P0001';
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
  if removed_pages < p_remove then
    raise exception 'insufficient_pages' using errcode = 'P0001';
  end if;
  return removed_pages;
end;
$fn$;

revoke all on function public.remove_latest_credited_pages(uuid, integer)
  from public, anon, authenticated;

-- Lifetime totals include admin adjustments; the existing global_points_days
-- trigger keeps calling this after every daily rebuild.
create or replace function public.refresh_global_total_for(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  new_points bigint;
  new_pages bigint;
begin
  if p_user is null
     or not exists (select 1 from public.profiles p where p.id = p_user) then
    return;
  end if;

  select t.points, t.pages into new_points, new_pages
  from public.member_points_pages(p_user) t;

  insert into public.global_totals (
    user_id, points, pages, khatmahs, active_days, best_streak, updated_at
  )
  select
    p_user,
    coalesce(new_points, 0),
    coalesce(new_pages, 0),
    coalesce((
      select count(*) from public.khatmah_members k
      where k.user_id = p_user
    ), 0)::int,
    coalesce((
      select count(*) from public.global_points_days d
      where d.user_id = p_user and (d.points > 0 or d.pages > 0)
    ), 0)::int,
    greatest(
      coalesce((
        select gt.best_streak from public.global_totals gt
        where gt.user_id = p_user
      ), 0),
      coalesce((
        select max(m.personal_streak) from public.group_members m
        where m.user_id = p_user and not m.is_banned
      ), 0)
    ),
    now()
  on conflict (user_id) do update
    set points = excluded.points,
        pages = excluded.pages,
        khatmahs = excluded.khatmahs,
        active_days = excluded.active_days,
        best_streak = greatest(
          public.global_totals.best_streak, excluded.best_streak
        ),
        updated_at = excluded.updated_at;
end;
$fn$;

revoke all on function public.refresh_global_total_for(uuid)
  from public, anon, authenticated;

create or replace function public.refresh_global_totals()
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.global_totals (
    user_id, points, pages, khatmahs, streak, best_streak, invitations,
    active_days, updated_at
  )
  select
    p.id,
    greatest(coalesce(g.points, 0), 0),
    greatest(coalesce(g.pages, 0), 0),
    coalesce(k.n, 0),
    coalesce(st.s, 0),
    greatest(coalesce(gt.best_streak, 0), coalesce(st.s, 0)),
    coalesce(rf.n, 0),
    coalesce(g.days, 0),
    now()
  from public.profiles p
  left join public.global_totals gt on gt.user_id = p.id
  left join (
    select
      d.user_id,
      sum(d.points)::bigint as points,
      sum(d.pages)::bigint as pages,
      count(*) filter (where d.points > 0 or d.pages > 0)::int as days
    from public.adjusted_global_points_days d
    group by d.user_id
  ) g on g.user_id = p.id
  left join (
    select m.user_id, count(*)::int as n
    from public.khatmah_members m group by m.user_id
  ) k on k.user_id = p.id
  left join (
    select m.user_id, max(m.personal_streak)::int as s
    from public.group_members m
    where not m.is_banned
    group by m.user_id
  ) st on st.user_id = p.id
  left join (
    select r.inviter_id as user_id, count(*)::int as n
    from public.referrals r
    where r.status = 'confirmed' and r.inviter_id is not null
    group by r.inviter_id
  ) rf on rf.user_id = p.id
  on conflict (user_id) do update
    set points = excluded.points,
        pages = excluded.pages,
        khatmahs = excluded.khatmahs,
        streak = excluded.streak,
        best_streak = excluded.best_streak,
        invitations = excluded.invitations,
        active_days = excluded.active_days,
        updated_at = excluded.updated_at;
end;
$fn$;

revoke all on function public.refresh_global_totals()
  from public, anon, authenticated;

-- The app-admin users list shows the member's pages; include adjustments.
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
    order by coalesce(u.last_sign_in_at, pr.created_at) desc,
             pr.created_at desc, pr.id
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

-- Lifetime totals read by the profile/statistics screens.
create or replace function public.my_totals()
returns table (points integer, pages_read integer)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    (
      coalesce(sum(l.total_points), 0)::bigint
      + coalesce((
        select sum(a.points_delta) from public.member_adjustments a
        where a.user_id = auth.uid()
      ), 0)::bigint
    )::int,
    (
      coalesce(sum(l.pages_read), 0)::bigint
      + coalesce((
        select sum(a.pages_delta) from public.member_adjustments a
        where a.user_id = auth.uid()
      ), 0)::bigint
    )::int
  from public.points_ledger l
  where l.user_id = auth.uid();
$fn$;

revoke all on function public.my_totals() from public, anon;
grant execute on function public.my_totals() to authenticated;

-- The freeze balance follows manual point adjustments as well.
create or replace function public.user_points_balance(p_user uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $fn$
  select (
    coalesce(sum(l.total_points), 0)::bigint
    + coalesce((
      select sum(a.points_delta) from public.member_adjustments a
      where a.user_id = p_user
    ), 0)::bigint
  )::int
  from public.points_ledger l
  where l.user_id = p_user;
$fn$;

revoke all on function public.user_points_balance(uuid)
  from public, anon, authenticated;

-- «مصدر النقاط» stays a truthful sum: manual adjustments sit in the rewards
-- slice so the five rows always add up to the total.
create or replace function public.my_points_sources()
returns table (
  wird integer,
  extra integer,
  adhkar integer,
  streak integer,
  rewards integer,
  total integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with adj as (
    select coalesce(sum(a.points_delta), 0)::int as points_delta
    from public.member_adjustments a
    where a.user_id = auth.uid()
  )
  select
    coalesce(sum(g.wird_points), 0)::int,
    coalesce(sum(g.extra_points), 0)::int,
    coalesce(sum(g.adhkar_points), 0)::int,
    coalesce(sum(g.streak_points), 0)::int,
    (coalesce(sum(g.reward_points + g.referral_points), 0)::int
      + (select points_delta from adj)),
    (coalesce(sum(g.points), 0)::int + (select points_delta from adj))
  from public.global_points_days g
  where g.user_id = auth.uid();
$fn$;

revoke all on function public.my_points_sources() from public, anon;
grant execute on function public.my_points_sources() to authenticated;

-- A global reset clears the manual adjustments too; a global pages reset
-- cancels the pages portion only (points adjustments survive it).
create or replace function public.member_resets_clear_adjustments()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  pages_cancelled bigint;
begin
  if new.group_id is not null then
    return null;
  end if;
  if new.kind = 'points' then
    delete from public.member_adjustments a where a.user_id = new.user_id;
    perform public.refresh_global_total_for(new.user_id);
  elsif new.kind = 'pages' then
    select coalesce(sum(a.pages_delta), 0)::bigint
      into pages_cancelled
    from public.member_adjustments a
    where a.user_id = new.user_id;
    if pages_cancelled <> 0 then
      insert into public.member_adjustments (
        user_id, day, points_delta, pages_delta, reason, created_by
      ) values (
        new.user_id, new.reset_day, 0, -pages_cancelled,
        new.reason, new.reset_by
      );
      perform public.refresh_global_total_for(new.user_id);
    end if;
  end if;
  return null;
end;
$fn$;

revoke all on function public.member_resets_clear_adjustments()
  from public, anon, authenticated;

drop trigger if exists member_resets_clear_adjustments
  on public.member_resets;
create trigger member_resets_clear_adjustments
  after insert on public.member_resets
  for each row execute function public.member_resets_clear_adjustments();

-- The one admin totals adjustment RPC. App admin only, global only.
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
      if pages_removed <> reduce_by then
        raise exception 'insufficient_pages' using errcode = 'P0001';
      end if;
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
  'App-admin-only global adjustment of a member''s lifetime points/pages. Pages reductions remove newest credited pages and recompute; auto_points makes points follow that recompute; additions and points-only edits are durable member_adjustments rows. Reason required; audited as user_totals_adjusted.';

create or replace function public.ranking_values(
  p_day date,
  p_classification text,
  p_period text
)
returns table (
  user_id uuid,
  value bigint,
  active_days integer,
  pages bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  per text := case when p_classification = 'streak'
    then 'all_time' else coalesce(p_period, 'all_time') end;
  bounds record;
begin
  if p_classification is null or p_classification not in (
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ) then
    raise exception 'invalid_classification' using errcode = '22023';
  end if;
  if per not in ('weekly', 'monthly', 'all_time') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;

  -- Past all-time snapshots must describe that day, not today: compute the
  -- lifetime board as of p_day from dated facts when p_day is before today.
  if p_day < (now() at time zone 'Asia/Damascus')::date then
    if p_classification = 'pages' then
      return query
      with totals as (
        select g.user_id, sum(g.pages)::bigint as pages,
               count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
        from public.adjusted_global_points_days g
        where g.day <= p_day
        group by g.user_id
      )
      select t.user_id, t.pages, t.active_days, t.pages
      from totals t
      join public.profiles p on p.id = t.user_id
      where t.pages > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = t.user_id
      );
    elsif p_classification = 'points' then
      return query
      with totals as (
        select g.user_id, sum(g.points)::bigint as points,
               sum(g.pages)::bigint as pages,
               count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
        from public.adjusted_global_points_days g
        where g.day <= p_day
        group by g.user_id
      )
      select t.user_id, t.points, t.active_days, t.pages
      from totals t
      join public.profiles p on p.id = t.user_id
      where t.points > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = t.user_id
      );
    elsif p_classification = 'khatmahs' then
      return query
      with totals as (
        select g.user_id, sum(g.pages)::bigint as pages,
               count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
        from public.adjusted_global_points_days g
        where g.day <= p_day
        group by g.user_id
      ),
      khat as (
        select km.user_id, count(*)::bigint as value
        from public.khatmah_members km
        join public.khatmahs k on k.id = km.khatmah_id
        where k.finished_day <= p_day
        group by km.user_id
      )
      select k.user_id, k.value, coalesce(t.active_days, 0), coalesce(t.pages, 0)
      from khat k
      left join totals t on t.user_id = k.user_id
      join public.profiles p on p.id = k.user_id
      where k.value > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = k.user_id
      );
    elsif p_classification = 'invitations' then
      return query
      with totals as (
        select g.user_id, sum(g.pages)::bigint as pages,
               count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
        from public.adjusted_global_points_days g
        where g.day <= p_day
        group by g.user_id
      ),
      invites as (
        select r.inviter_id as user_id, count(*)::bigint as value
        from public.referrals r
        where r.status = 'confirmed'
          and r.inviter_id is not null
          and (r.confirmed_at at time zone 'Asia/Damascus')::date <= p_day
        group by r.inviter_id
      )
      select i.user_id, i.value, coalesce(t.active_days, 0), coalesce(t.pages, 0)
      from invites i
      left join totals t on t.user_id = i.user_id
      join public.profiles p on p.id = i.user_id
      where i.value > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = i.user_id
      );
    else
      -- Historical streak is not stored per day; keep the live counter.
      return query
      select gt.user_id, gt.streak::bigint, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.streak > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    end if;
    return;
  end if;

  if per = 'all_time' then
    if p_classification = 'pages' then
      return query
      select gt.user_id, gt.pages, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.pages > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    elsif p_classification = 'points' then
      return query
      select gt.user_id, gt.points, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.points > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    elsif p_classification = 'khatmahs' then
      return query
      select gt.user_id, gt.khatmahs::bigint, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.khatmahs > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    elsif p_classification = 'streak' then
      return query
      select gt.user_id, gt.streak::bigint, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.streak > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    else
      return query
      select gt.user_id, gt.invitations::bigint, gt.active_days, gt.pages
      from public.global_totals gt
      join public.profiles p on p.id = gt.user_id
      where gt.invitations > 0 and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      );
    end if;
    return;
  end if;

  select * into bounds from public.season_bounds(per, p_day);

  if p_classification = 'pages' then
    return query
    with totals as (
      select
        g.user_id,
        sum(g.pages)::bigint as pages,
        count(*) filter (where g.points > 0 or g.pages > 0)::int
          as active_days
      from public.adjusted_global_points_days g
      where g.day between bounds.start_day and bounds.end_day
      group by g.user_id
    )
    select t.user_id, t.pages, t.active_days, t.pages
    from totals t
    join public.profiles p on p.id = t.user_id
    where t.pages > 0 and not exists (
      select 1 from public.blocked_users b where b.user_id = t.user_id
    );
  elsif p_classification = 'points' then
    return query
    with totals as (
      select
        g.user_id,
        sum(g.points)::bigint as points,
        sum(g.pages)::bigint as pages,
        count(*) filter (where g.points > 0 or g.pages > 0)::int
          as active_days
      from public.adjusted_global_points_days g
      where g.day between bounds.start_day and bounds.end_day
      group by g.user_id
    )
    select t.user_id, t.points, t.active_days, t.pages
    from totals t
    join public.profiles p on p.id = t.user_id
    where t.points > 0 and not exists (
      select 1 from public.blocked_users b where b.user_id = t.user_id
    );
  elsif p_classification = 'khatmahs' then
    return query
    with totals as (
      select
        g.user_id,
        sum(g.pages)::bigint as pages,
        count(*) filter (where g.points > 0 or g.pages > 0)::int
          as active_days
      from public.adjusted_global_points_days g
      where g.day between bounds.start_day and bounds.end_day
      group by g.user_id
    ),
    khat as (
      select km.user_id, count(*)::bigint as value
      from public.khatmah_members km
      join public.khatmahs k on k.id = km.khatmah_id
      where k.finished_day between bounds.start_day and bounds.end_day
      group by km.user_id
    )
    select k.user_id, k.value, coalesce(t.active_days, 0),
           coalesce(t.pages, 0)
    from khat k
    left join totals t on t.user_id = k.user_id
    join public.profiles p on p.id = k.user_id
    where k.value > 0 and not exists (
      select 1 from public.blocked_users b where b.user_id = k.user_id
    );
  else
    return query
    with totals as (
      select
        g.user_id,
        sum(g.pages)::bigint as pages,
        count(*) filter (where g.points > 0 or g.pages > 0)::int
          as active_days
      from public.adjusted_global_points_days g
      where g.day between bounds.start_day and bounds.end_day
      group by g.user_id
    ),
    invites as (
      select r.inviter_id as user_id, count(*)::bigint as value
      from public.referrals r
      where r.status = 'confirmed'
        and r.inviter_id is not null
        and (r.confirmed_at at time zone 'Asia/Damascus')::date
            between bounds.start_day and bounds.end_day
      group by r.inviter_id
    )
    select i.user_id, i.value, coalesce(t.active_days, 0),
           coalesce(t.pages, 0)
    from invites i
    left join totals t on t.user_id = i.user_id
    join public.profiles p on p.id = i.user_id
    where i.value > 0 and not exists (
      select 1 from public.blocked_users b where b.user_id = i.user_id
    );
  end if;
end;
$fn$;


revoke all on function public.ranking_values(date, text, text)
  from public, anon, authenticated;
