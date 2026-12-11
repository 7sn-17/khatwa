-- Stage D.3 — dynamic cost tiers, the balanced points formula, and the global
-- leaderboard.
--
-- Four things, all of them server-side:
--
--   1. **The ceiling.** `groups.max_members` may now reach 300 (it was 50), and
--      every validation that guards the column was widened with it: the app
--      admin's direct override, a group admin's request, and the review that
--      grants it. Self-service (`update_group`) stays 2–10 — the 2–10 band is
--      what a group grants itself; anything above it is a decision.
--
--   2. **The cost tiers.** A big group's noise is load, so what a group's size
--      buys is bounded: «صديقك أنهى» is pushed to the day's first three finishers
--      in tiers 1–2 (1–30) and to nobody in tiers 3–4 (31–300); a bid is pushed
--      to the whole group in tier 1 (1–10), to the day's first three bids in
--      tiers 2–4, and not at all from the fourth bid on. The tier boundaries
--      live in ONE function (`push_tier`) so no rule re-hardcodes a number.
--      Everything a member must not miss — a nudge, a warning, an announcement,
--      a join/report, a khatmah finishing, an app broadcast — is untouched and
--      always pushed: those are not a group's chatter.
--
--   3. **The balanced formula.** Points are now: 10 a page read, +30 for
--      finishing before noon in Damascus, +50 for a bid completed that day, and
--      0 for backlog pages. The old rank-based speed bonus (40/30/20/10) is
--      gone: being first is a fact shown by `finish_rank`, not a tax on
--      everyone else. A khatmah count is an achievement, never points.
--
--   4. **The global leaderboard.** `global_points_days` holds one precomputed
--      row per member per day (written by the same statement that writes the
--      ledger, so it is never stale), and `global_totals` holds the all-time
--      figure, reconciled nightly. `get_global_leaderboard()` reads one of the
--      two — a day/week/month aggregate over a handful of rows per member, or a
--      single indexed read for all-time — and never scans the ledger.
--
-- Also here: `khatmah_members`, so «الختمات المكتملة» is a real count of the
-- archived khatmahs a member was part of, filled by a trigger on the archive
-- itself so every path that closes a round is covered.

-- ===========================================================================
-- 1. The ceiling: 300
-- ===========================================================================
alter table public.groups
  drop constraint if exists groups_max_members_check;
alter table public.groups
  add constraint groups_max_members_check check (max_members between 2 and 300);

comment on column public.groups.max_members is
  'The hard cap join_group_core enforces. 2–10 is a group admin''s own range '
  '(update_group); anything above it is granted by an app admin, either '
  'directly (admin_set_group_limit) or by answering a member-limit request. '
  'The ceiling is 300.';

-- The app admin's direct override: 2–300, never below the people already in
-- the group (that rule is unchanged and is what keeps the cap honest).
create or replace function public.admin_set_group_limit(
  p_group uuid,
  p_limit integer
)
returns table (member_count integer, max_members integer)
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp public.groups;
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_limit is null or p_limit not between 2 and 300 then
    raise exception 'invalid_limit' using errcode = '22023';
  end if;

  select * into grp from public.groups where id = p_group for update;
  if grp.id is null then
    raise exception 'group_not_found' using errcode = 'P0001';
  end if;
  if p_limit < grp.member_count then
    raise exception 'limit_below_members' using errcode = '22023';
  end if;

  update public.groups g
     set max_members = p_limit
   where g.id = p_group;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'group_limit_set', p_group,
          jsonb_build_object('from', grp.max_members, 'to', p_limit));

  return query select grp.member_count, p_limit;
end;
$fn$;

-- A group admin asks for more than the 2–10 they can grant themselves.
create or replace function public.request_member_limit(
  p_group uuid,
  p_limit integer,
  p_reason text
)
returns public.member_limit_requests
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp public.groups;
  reason text := nullif(btrim(coalesce(p_reason, '')), '');
  made public.member_limit_requests;
begin
  if me is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
  select * into grp from public.groups where id = p_group and status = 'active';
  if grp.id is null then raise exception 'group_not_active' using errcode = 'P0001'; end if;
  if p_limit is null or p_limit not between 11 and 300 then
    raise exception 'invalid_limit' using errcode = '22023';
  end if;
  if reason is null or char_length(reason) < 5 then
    raise exception 'reason_required' using errcode = '22023';
  end if;
  if char_length(reason) > 500 then
    raise exception 'reason_too_long' using errcode = '22023';
  end if;
  if exists (select 1 from public.member_limit_requests r
             where r.group_id = p_group and r.status = 'pending') then
    raise exception 'request_pending' using errcode = 'P0001';
  end if;
  insert into public.member_limit_requests (group_id, requested_by, current_limit, requested_limit, reason)
  values (p_group, me, grp.max_members, p_limit, reason)
  returning * into made;
  return made;
end;
$fn$;

-- ===========================================================================
-- 2. The tier boundaries, in one place
-- ===========================================================================
-- 1 → 1–10, 2 → 11–30, 3 → 31–100, 4 → 101–300. The two rules below read the
-- tier, never a literal, so the boundaries cannot drift apart:
--
--   * friend-finished: tier <= 2 pushes the day's first three finishers, and
--     tiers 3–4 push nobody (the row is still delivered in-app);
--   * a bid: tier 1 pushes the whole group, tiers 2–4 push the day's first
--     three bids, and the fourth bid of the day pushes nobody.
create or replace function public.push_tier(p_members integer)
returns integer
language sql
immutable
as $fn$
  select case
    when coalesce(p_members, 0) <= 10 then 1
    when p_members <= 30 then 2
    when p_members <= 100 then 3
    else 4
  end;
$fn$;

-- "A friend finished their wird": the day's first three finishers are pushed in
-- tiers 1–2; in tiers 3–4 the notice is written with push_enabled false, so a
-- hundred-member group reads it in the app instead of on a hundred lock
-- screens. The switch is still asked first, so a member who turned «الأصدقاء»
-- off gets no row at all.
create or replace function public.enqueue_friend_finished(p_assignment uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
  finisher text;
  today date := (now() at time zone 'Asia/Damascus')::date;
  earlier integer;
  members integer;
  created integer;
begin
  select * into a from public.daily_assignments where id = p_assignment;
  if a.id is null or a.assignment_date <> today then
    -- A late offline finish of an earlier day is never announced (PRD §12.5).
    return 0;
  end if;

  select p.display_name into finisher
  from public.profiles p where p.id = a.user_id;

  -- The cached count, so the tier costs nothing to know.
  select g.member_count into members
  from public.groups g where g.id = a.group_id;

  -- Who got here first. A tie counts as "at or before", so two people finishing
  -- in the same second are both early rather than both late.
  select count(distinct a2.user_id) into earlier
  from public.daily_assignments a2
  where a2.group_id = a.group_id
    and a2.assignment_date = a.assignment_date
    and a2.status in ('completed', 'frozen')
    and a2.user_id <> a.user_id
    and a2.completed_at <= coalesce(a.completed_at, now());

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  )
  select
    m.user_id,
    a.group_id,
    'friend_finished',
    'friend:' || a.assignment_date || ':' || a.group_id || ':' || a.user_id
      || ':' || m.user_id,
    a.assignment_date,
    jsonb_build_object(
      'name', coalesce(finisher, ''),
      'start_page', a.start_page,
      'end_page', a.end_page
    ),
    public.push_tier(members) <= 2 and earlier < 3
  from public.group_members m
  where m.group_id = a.group_id
    and not m.is_banned
    and m.user_id <> a.user_id
    and public.notification_allowed(m.user_id, 'friend_finished')
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;

-- The tiers' own record, for a test to read and a person to reason about:
-- how many rows a group's population is allowed to push.
create or replace function public.push_allowed(
  p_group uuid,
  p_type text,
  p_ordinal integer default 0
)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  members integer;
  tier integer;
begin
  select g.member_count into members from public.groups g where g.id = p_group;
  tier := public.push_tier(members);

  -- Kinds nobody may silence are always pushed; the tiers are a group's own
  -- chatter budget and never touch them.
  if p_type not in ('friend_finished', 'friend_bid') then
    return true;
  end if;

  if p_type = 'friend_finished' then
    -- `p_ordinal` is how many members finished before this one (0 = first).
    return tier <= 2 and p_ordinal < 3;
  end if;

  -- A bid. `p_ordinal` is how many bids the group already has today.
  return tier = 1 or p_ordinal < 3;
end;
$fn$;

-- A bid announces itself to the rest of the group (§12.2.6). Who hears it on a
-- lock screen depends on the group's size; who hears it at all does not.
create or replace function public.place_bid(
  p_assignment uuid,
  p_extra_pages integer
)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  remaining integer;
  extra integer;
  bidder text;
  prior_bids integer;
  members integer;
  push boolean;
  b public.bids;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;
  if a.assignment_date <> today then
    raise exception 'not_today' using errcode = 'P0001';
  end if;
  if a.status <> 'pending' then
    -- Bidding is only before finishing (§10.1).
    raise exception 'already_finished' using errcode = 'P0001';
  end if;

  -- Never past the end of the khatmah (§16.20).
  remaining := 604 - a.end_page;
  if remaining < 1 then
    raise exception 'khatmah_complete' using errcode = 'P0001';
  end if;

  extra := least(greatest(coalesce(p_extra_pages, 0), 1), remaining);
  if extra < 1 then
    raise exception 'invalid_extra_pages' using errcode = '22023';
  end if;

  insert into public.bids (
    assignment_id, user_id, group_id, day, extra_pages,
    bid_start_page, bid_end_page, status, completed_at, updated_at
  )
  values (
    a.id, me, a.group_id, a.assignment_date, extra,
    a.end_page + 1, a.end_page + extra, 'active', null, now()
  )
  on conflict (assignment_id) do update
    set extra_pages = excluded.extra_pages,
        bid_start_page = excluded.bid_start_page,
        bid_end_page = excluded.bid_end_page,
        status = 'active',
        completed_at = null,
        updated_at = now()
  returning * into b;

  select display_name into bidder from public.profiles where id = me;

  -- How many other members have already bid today: the bid's ordinal. Reading
  -- it before the notice is written is what makes "the first three today" mean
  -- what it says, and the dedupe key still guarantees one notice per bidder per
  -- day, however many times they change the number.
  select count(*) into prior_bids
  from public.bids o
  where o.group_id = a.group_id
    and o.day = a.assignment_date
    and o.user_id <> me;

  select g.member_count into members from public.groups g where g.id = a.group_id;
  push := public.push_allowed(a.group_id, 'friend_bid', prior_bids);

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, push_enabled
  )
  select
    m.user_id, a.group_id, 'friend_bid',
    'friend_bid:' || a.assignment_date || ':' || a.group_id || ':'
      || a.user_id || ':' || m.user_id,
    a.assignment_date,
    jsonb_build_object('name', bidder, 'extra_pages', b.extra_pages),
    push
  from public.group_members m
  where m.group_id = a.group_id and m.user_id <> me and not m.is_banned
    and public.notification_allowed(m.user_id, 'friend_bid')
  on conflict (dedupe_key) do nothing;

  return b;
end;
$fn$;

-- ===========================================================================
-- 3. The balanced formula
-- ===========================================================================
-- One precomputed row per member per day: their points across every group, so
-- the global board is an aggregate of a handful of rows, never a walk of the
-- ledger.
create table if not exists public.global_points_days (
  user_id uuid not null references public.profiles (id) on delete cascade,
  day date not null,
  points bigint not null default 0,
  pages bigint not null default 0,
  primary key (user_id, day)
);

create index if not exists global_points_days_day_idx
  on public.global_points_days (day, points desc);

alter table public.global_points_days enable row level security;
revoke all on table public.global_points_days from anon, authenticated;

-- The all-time figure: one row per member, reconciled nightly so an all-time
-- read is a single indexed lookup. It lags by at most a day, which on a
-- lifetime number nobody can see.
-- Three things are ranked: all-time points, all-time khatmahs, and a period's
-- points. The first two live here, so each of those two reads is one indexed
-- lookup; the third reads `global_points_days`.
create table if not exists public.global_totals (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  points bigint not null default 0,
  pages bigint not null default 0,
  khatmahs integer not null default 0,
  updated_at timestamptz not null default now()
);

create index if not exists global_totals_khatmahs_idx
  on public.global_totals (khatmahs desc, user_id);

create index if not exists global_totals_points_idx
  on public.global_totals (points desc, user_id);

alter table public.global_totals enable row level security;
revoke all on table public.global_totals from anon, authenticated;

create or replace function public.refresh_global_totals()
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.global_totals (user_id, points, pages, khatmahs, updated_at)
  select p.id,
         coalesce(g.points, 0),
         coalesce(g.pages, 0),
         coalesce(k.n, 0),
         now()
  from public.profiles p
  left join (
    select d.user_id, sum(d.points)::bigint as points, sum(d.pages)::bigint as pages
    from public.global_points_days d group by d.user_id
  ) g on g.user_id = p.id
  left join (
    select mm.user_id, count(*)::int as n
    from public.khatmah_members mm group by mm.user_id
  ) k on k.user_id = p.id
  on conflict (user_id) do update
    set points = excluded.points,
        pages = excluded.pages,
        khatmahs = excluded.khatmahs,
        updated_at = excluded.updated_at;
end;
$fn$;

revoke all on function public.refresh_global_totals()
  from public, anon, authenticated;

-- The recompute, with the formula the owner set. Same shape as before — it
-- still writes only what changed and keeps `leaderboard_days` beside the
-- ledger — and it now also keeps the member's day total for the global board.
create or replace function public.recompute_day_points(p_group uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  touched uuid[];
begin
  with t as (
    select
      r.user_id,
      r.pages,
      -- 10 a page read. A bid's extra pages are pages read too; the backlog
      -- part of an assignment is not, and is already off `billable`.
      (r.billable + r.bid_pages) * 10 as pages_points,
      -- +30 for finishing before noon in Damascus. Nothing for being first:
      -- the order is recorded in `finish_rank` and shown, not scored.
      case when r.before_noon then 30 else 0 end as speed_points,
      -- +50 once for a bid completed that day.
      case when r.bid_pages > 0 then 50 else 0 end as bonus_points,
      (r.billable + r.bid_pages) * 10
        + case when r.before_noon then 30 else 0 end
        + case when r.bid_pages > 0 then 50 else 0 end as total_points,
      r.rank,
      r.finished_at,
      r.bid_pages
    from (
      select
        r0.user_id,
        r0.pages,
        r0.billable,
        r0.bid_pages,
        r0.finished_at,
        r0.before_noon,
        row_number() over (order by r0.finished_at, r0.user_id) as rank
      from (
        select
          a.user_id,
          (a.end_page - a.start_page + 1) + coalesce(b.bid_pages, 0) as pages,
          -- What is billed: the assignment minus the pages owed before today's
          -- portion — i.e. backlog pages earn nothing (§15.4).
          greatest(
            (a.end_page - a.start_page + 1)
              - greatest(
                  0,
                  coalesce(a.due_start_page, a.start_page) - a.start_page
                ),
            0
          ) as billable,
          coalesce(b.bid_pages, 0) as bid_pages,
          greatest(a.completed_at, coalesce(b.completed_at, a.completed_at))
            as finished_at,
          (greatest(a.completed_at, coalesce(b.completed_at, a.completed_at))
            at time zone 'Asia/Damascus')::time < time '12:00' as before_noon
        from public.daily_assignments a
        join public.group_members m
          on m.group_id = a.group_id
         and m.user_id = a.user_id
         and not m.is_banned
        left join (
          select assignment_id, extra_pages as bid_pages, completed_at
          from public.bids
          where status = 'completed' and day = p_day
        ) b on b.assignment_id = a.id
        where a.group_id = p_group
          and a.assignment_date = p_day
          and a.status = 'completed'
          and a.completed_at is not null
      ) r0
    ) r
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
      set pages_read = excluded.pages_read,
          pages_points = excluded.pages_points,
          speed_points = excluded.speed_points,
          bonus_points = excluded.bonus_points,
          total_points = excluded.total_points,
          finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at,
          bid_pages = excluded.bid_pages
      where (public.leaderboard_days.pages_read,
             public.leaderboard_days.pages_points,
             public.leaderboard_days.speed_points,
             public.leaderboard_days.bonus_points,
             public.leaderboard_days.total_points,
             public.leaderboard_days.finish_rank,
             public.leaderboard_days.finished_at,
             public.leaderboard_days.bid_pages)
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
      set pages_read = excluded.pages_read,
          pages_points = excluded.pages_points,
          speed_points = excluded.speed_points,
          bonus_points = excluded.bonus_points,
          total_points = excluded.total_points,
          finish_rank = excluded.finish_rank,
          finished_at = excluded.finished_at
      where (public.points_ledger.pages_read,
             public.points_ledger.pages_points,
             public.points_ledger.speed_points,
             public.points_ledger.bonus_points,
             public.points_ledger.total_points,
             public.points_ledger.finish_rank,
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

  -- The member's day across EVERY group: one row, written from the ledger so it
  -- can never disagree with it. A member whose day emptied (an undone wird) has
  -- the row removed rather than left behind.
  insert into public.global_points_days (user_id, day, points, pages)
  select l.user_id, p_day,
         coalesce(sum(l.total_points), 0)::bigint,
         coalesce(sum(l.pages_read), 0)::bigint
  from public.points_ledger l
  where l.user_id = any(touched)
    and l.day = p_day
    and l.source = 'daily'
  group by l.user_id
  on conflict (user_id, day) do update
    set points = excluded.points,
        pages = excluded.pages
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
$fn$;

-- ===========================================================================
-- 4. The global leaderboard
-- ===========================================================================
-- Three sorts, one signature: `total_points` and `khatmahs` are one indexed
-- read of `global_totals`; `periodic_points` aggregates `global_points_days`
-- over the day, week or month (at most a month of rows per member). The place
-- is the true global place even when only a page was asked for: the window
-- function runs before LIMIT.
--
-- `p_period` is read only for `periodic_points`, and defaults to `day` when it
-- is left out; a period on either of the other two sorts is ignored rather than
-- refused, so a caller can keep one URL shape.
create or replace function public.get_global_leaderboard(
  p_sort_by text default 'total_points',
  p_period text default null,
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  place integer,
  points bigint,
  pages bigint,
  khatmahs integer,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  d date := (now() at time zone 'Asia/Damascus')::date;
  per text := coalesce(nullif(btrim(coalesce(p_period, '')), ''), 'day');
  start_day date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_sort_by is null
     or p_sort_by not in ('total_points', 'khatmahs', 'periodic_points') then
    raise exception 'invalid_sort' using errcode = '22023';
  end if;

  if p_sort_by = 'khatmahs' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.khatmahs desc)::int,
           t.points, t.pages, t.khatmahs, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.khatmahs > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = t.user_id
      )
    order by t.khatmahs desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if p_sort_by = 'total_points' then
    return query
    select t.user_id, pr.display_name, pr.avatar_url,
           rank() over (order by t.points desc)::int,
           t.points, t.pages, t.khatmahs, t.user_id = me
    from public.global_totals t
    join public.profiles pr on pr.id = t.user_id
    where t.points > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = t.user_id
      )
    order by t.points desc, t.user_id
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    offset greatest(coalesce(p_offset, 0), 0);
    return;
  end if;

  if per not in ('day', 'week', 'month') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;
  start_day := case per
    when 'week' then date_trunc('week', d)::date
    when 'month' then date_trunc('month', d)::date
    else d
  end;

  return query
  with totals as (
    select g.user_id,
           sum(g.points)::bigint as points,
           sum(g.pages)::bigint as pages
    from public.global_points_days g
    where g.day between start_day and d
    group by g.user_id
    having sum(g.points) > 0
  )
  select tt.user_id, pr.display_name, pr.avatar_url,
         rank() over (order by tt.points desc)::int,
         tt.points, tt.pages, coalesce(gt.khatmahs, 0)::int, tt.user_id = me
  from totals tt
  join public.profiles pr on pr.id = tt.user_id
  left join public.global_totals gt on gt.user_id = tt.user_id
  where not exists (
    select 1 from public.blocked_users b where b.user_id = tt.user_id
  )
  order by tt.points desc, tt.user_id
  limit least(greatest(coalesce(p_limit, 20), 1), 50)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$fn$;

-- The caller's own line, for the «ترتيبك» card when they are not on the page
-- they are looking at. Same three sorts; one indexed read or one small
-- aggregate, never a walk of the ledger.
create or replace function public.my_global_rank(
  p_sort_by text default 'total_points',
  p_period text default null
)
returns table (
  place integer,
  points bigint,
  pages bigint,
  khatmahs integer,
  participants integer
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  d date := (now() at time zone 'Asia/Damascus')::date;
  per text := coalesce(nullif(btrim(coalesce(p_period, '')), ''), 'day');
  start_day date;
  mine public.global_totals;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_sort_by is null
     or p_sort_by not in ('total_points', 'khatmahs', 'periodic_points') then
    raise exception 'invalid_sort' using errcode = '22023';
  end if;

  if p_sort_by in ('total_points', 'khatmahs') then
    select * into mine from public.global_totals t where t.user_id = me;
    return query
    select (case when p_sort_by = 'khatmahs'
              then (count(*) filter (
                     where t.khatmahs > coalesce(mine.khatmahs, 0)
                        or (t.khatmahs = coalesce(mine.khatmahs, 0)
                            and t.user_id < me)
                   )::int + 1)
              else (count(*) filter (
                     where t.points > coalesce(mine.points, 0)
                        or (t.points = coalesce(mine.points, 0) and t.user_id < me)
                   )::int + 1)
            end),
           coalesce(mine.points, 0),
           coalesce(mine.pages, 0),
           coalesce(mine.khatmahs, 0),
           (count(*) filter (
              where case when p_sort_by = 'khatmahs'
                         then t.khatmahs > 0 else t.points > 0 end
            )::int)
    from public.global_totals t
    where not exists (
      select 1 from public.blocked_users b where b.user_id = t.user_id
    );
    return;
  end if;

  if per not in ('day', 'week', 'month') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;
  start_day := case per
    when 'week' then date_trunc('week', d)::date
    when 'month' then date_trunc('month', d)::date
    else d
  end;

  return query
  with totals as (
    select g.user_id,
           sum(g.points)::bigint as points,
           sum(g.pages)::bigint as pages
    from public.global_points_days g
    where g.day between start_day and d
    group by g.user_id
  ),
  mine_row as (
    select coalesce(t.points, 0) as points, coalesce(t.pages, 0) as pages
    from (select 1) one
    left join totals t on t.user_id = me
  )
  select (
           select count(*)::int + 1
           from totals o, mine_row m
           where o.points > m.points
              or (o.points = m.points and o.user_id < me)
         ),
         m.points,
         m.pages,
         coalesce((
           select gt.khatmahs from public.global_totals gt where gt.user_id = me
         ), 0),
         (select count(*)::int from totals z where z.points > 0)
  from mine_row m;
end;
$fn$;

-- ===========================================================================
-- 5. «الختمات المكتملة»
-- ===========================================================================
-- Who was part of a finished khatmah. Filled by a trigger on the archive row,
-- so it does not matter which path closed the round; `completed` records
-- whether that member personally reached page 604 (an achievement, not points).
create table if not exists public.khatmah_members (
  khatmah_id uuid not null references public.khatmahs (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  completed boolean not null default false,
  primary key (khatmah_id, user_id)
);

create index if not exists khatmah_members_user_idx
  on public.khatmah_members (user_id);

alter table public.khatmah_members enable row level security;
revoke all on table public.khatmah_members from anon, authenticated;

create or replace function public.archive_khatmah_members()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.khatmah_members (khatmah_id, user_id, completed)
  select new.id, m.user_id, m.personal_page_pointer >= 604
  from public.group_members m
  where m.group_id = new.group_id and not m.is_banned
  on conflict (khatmah_id, user_id) do nothing;
  return null;
end;
$fn$;

revoke all on function public.archive_khatmah_members()
  from public, anon, authenticated;

drop trigger if exists khatmahs_archive_members on public.khatmahs;
create trigger khatmahs_archive_members
  after insert on public.khatmahs
  for each row execute function public.archive_khatmah_members();

-- The all-time khatmah count is moved by the archive itself, so the
-- «الختمات» sort never waits for the nightly job.
create or replace function public.bump_khatmah_count()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.global_totals (user_id, khatmahs, updated_at)
  values (new.user_id, 1, now())
  on conflict (user_id) do update
    set khatmahs = public.global_totals.khatmahs + 1, updated_at = now();
  return null;
end;
$fn$;

revoke all on function public.bump_khatmah_count()
  from public, anon, authenticated;

drop trigger if exists khatmah_members_count on public.khatmah_members;
create trigger khatmah_members_count
  after insert on public.khatmah_members
  for each row execute function public.bump_khatmah_count();

-- The count a profile shows, for the member themselves, a member of one of
-- their groups, or the app admin. Nothing about anyone else is readable.
create or replace function public.user_completed_khatmahs(p_user uuid)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_user is null then
    raise exception 'user_required' using errcode = '22023';
  end if;
  if p_user <> me
     and not public.is_app_admin(me)
     and not exists (
       select 1
       from public.group_members a
       join public.group_members b on b.group_id = a.group_id
       where a.user_id = me and b.user_id = p_user
     ) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return (select count(*)::int from public.khatmah_members k
           where k.user_id = p_user);
end;
$fn$;

-- ===========================================================================
-- 6. Backfill, schedule and grants
-- ===========================================================================
-- Nothing to backfill on a fresh project, but the statements are here so a
-- project with history converges on the first run rather than the first
-- completion after it.
insert into public.global_points_days (user_id, day, points, pages)
select l.user_id, l.day,
       coalesce(sum(l.total_points), 0)::bigint,
       coalesce(sum(l.pages_read), 0)::bigint
from public.points_ledger l
where l.source = 'daily'
group by l.user_id, l.day
on conflict (user_id, day) do nothing;

select public.refresh_global_totals();

select cron.schedule(
  'khatwa_global_totals',
  '25 21 * * *',
  $$select public.refresh_global_totals();$$
);

revoke all on function public.push_tier(integer) from public, anon, authenticated;
revoke all on function public.push_allowed(uuid, text, integer)
  from public, anon, authenticated;
revoke all on function public.get_global_leaderboard(text, text, integer, integer)
  from public, anon;
revoke all on function public.my_global_rank(text, text) from public, anon;
revoke all on function public.user_completed_khatmahs(uuid) from public, anon;

grant execute on function public.get_global_leaderboard(text, text, integer, integer)
  to authenticated;
grant execute on function public.my_global_rank(text, text) to authenticated;
grant execute on function public.user_completed_khatmahs(uuid) to authenticated;
