-- Phase 4 — bidding, points, freeze, "keep it up", and ranking
-- (PRD §9, §10, §11, §12.2–§12.4, §14.6–§14.9, §15.1, §16.6, §16.20).
--
-- Points are derived, never trusted from the phone: recompute_day_points()
-- rebuilds one group/day from the assignments, completions and bids that the
-- server already has. A late offline finish, an undo, or a bid that lands after
-- the wird therefore always produce the same numbers. The ledger is the
-- ranking source and the freeze balance; lifetime totals are not used.

-- ===========================================================================
-- 1. Tables (PRD §14.6–§14.9)
-- ===========================================================================

-- One live row per assignment: bidding again updates it. The extra pages are
-- always the pages directly after the member's personal pointer (§10.2).
create table public.bids (
  id uuid primary key default gen_random_uuid(),
  assignment_id uuid not null
    references public.daily_assignments (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  group_id uuid not null references public.groups (id) on delete cascade,
  day date not null,
  extra_pages integer not null check (extra_pages between 1 and 604),
  bid_start_page integer not null check (bid_start_page between 1 and 604),
  bid_end_page integer not null check (bid_end_page between 1 and 604),
  status text not null default 'active'
    check (status in ('active', 'completed', 'failed', 'cancelled')),
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint bids_pages_order check (bid_end_page >= bid_start_page),
  constraint bids_one_per_assignment unique (assignment_id)
);

create index bids_group_day_idx on public.bids (group_id, day);
create index bids_user_day_idx on public.bids (user_id, day);

-- One `daily` row per member per group per day (the ranking source), plus
-- `freeze_purchase` rows that only reduce the balance (§11, §9.2).
create table public.points_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  group_id uuid references public.groups (id) on delete cascade,
  day date not null,
  pages_read integer not null default 0,
  pages_points integer not null default 0,
  speed_points integer not null default 0,
  bonus_points integer not null default 0,
  total_points integer not null,
  finish_rank integer,
  finished_at timestamptz,
  source text not null default 'daily'
    check (source in ('daily', 'freeze_purchase')),
  created_at timestamptz not null default now()
);

create unique index points_ledger_daily_key
  on public.points_ledger (user_id, group_id, day) where source = 'daily';
create index points_ledger_group_period_idx
  on public.points_ledger (group_id, day, source);
create index points_ledger_user_idx on public.points_ledger (user_id, day);

-- Earned with points, one per Damascus month, one stored at a time (§9.2).
create table public.freezes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  -- First day of the Damascus month it was bought in.
  period date not null,
  purchased_on date not null,
  used_on date,
  group_id uuid references public.groups (id) on delete cascade,
  points_spent integer not null default 70 check (points_spent = 70),
  status text not null default 'active' check (status in ('active', 'used')),
  purchased_at timestamptz not null default now(),
  used_at timestamptz,
  constraint freezes_one_per_month unique (user_id, period),
  constraint freezes_used_needs_day check (
    (status = 'active' and used_on is null and group_id is null)
    or (status = 'used' and used_on is not null and group_id is not null)
  )
);

create index freezes_active_idx on public.freezes (user_id) where status = 'active';

alter table public.bids enable row level security;
alter table public.points_ledger enable row level security;
alter table public.freezes enable row level security;

-- Private by default: the client reads them only through the RPCs below.
revoke all on public.bids, public.points_ledger, public.freezes
  from anon, authenticated;

-- ===========================================================================
-- 2. New notification kinds (§12.2–§12.4)
-- ===========================================================================
alter table public.notifications_log
  drop constraint notifications_log_type_check;

alter table public.notifications_log
  add constraint notifications_log_type_check check (
    type in (
      'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
      'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge'
    )
  );

-- ===========================================================================
-- 3. The points engine (PRD §10.4, §11)
-- ===========================================================================

-- "You can afford a freeze now" — once per Damascus month (§12.3.14).
create or replace function public.enqueue_freeze_available(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  month_start date := date_trunc('month', today)::date;
  balance integer;
begin
  select coalesce(sum(total_points), 0) into balance
  from public.points_ledger where user_id = p_user;

  if balance < 70 then
    return;
  end if;
  if exists (
    select 1 from public.freezes f
    where f.user_id = p_user and f.period = month_start
  ) then
    return;
  end if;

  perform public.enqueue_notification(
    p_user, null, 'freeze_available',
    'freeze_available:' || p_user || ':' || month_start,
    jsonb_build_object('balance', balance),
    today
  );
end;
$fn$;

-- Rebuild the points for one group and one day from the facts.
--   pages  = assignment pages + completed bid pages (§10.4 example)
--   finish = the later of the wird and the bid (their reading is done)
--   speed  = 40 / 30 / 20 / 10 by finish order
--   bonus  = +20 before 12:00 Damascus
create or replace function public.recompute_day_points(
  p_group uuid,
  p_day date
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  previous uuid[];
begin
  select coalesce(array_agg(user_id), '{}'::uuid[]) into previous
  from public.points_ledger
  where group_id = p_group and day = p_day and source = 'daily';

  delete from public.points_ledger
  where group_id = p_group and day = p_day and source = 'daily';

  insert into public.points_ledger (
    user_id, group_id, day, pages_read, pages_points, speed_points,
    bonus_points, total_points, finish_rank, finished_at, source
  )
  select
    t.user_id,
    p_group,
    p_day,
    t.pages,
    t.pages * 10,
    case t.rank when 1 then 40 when 2 then 30 when 3 then 20 else 10 end,
    t.bonus,
    t.pages * 10
      + case t.rank when 1 then 40 when 2 then 30 when 3 then 20 else 10 end
      + t.bonus,
    t.rank,
    t.finished_at,
    'daily'
  from (
    select
      r.user_id,
      r.pages,
      r.finished_at,
      row_number() over (order by r.finished_at, r.user_id) as rank,
      case
        when (r.finished_at at time zone 'Asia/Damascus')::time < time '12:00'
          then 20
        else 0
      end as bonus
    from (
      select
        a.user_id,
        (a.end_page - a.start_page + 1)
          + coalesce((
              select b.extra_pages
              from public.bids b
              where b.assignment_id = a.id and b.status = 'completed'
            ), 0) as pages,
        greatest(
          a.completed_at,
          coalesce((
            select b.completed_at
            from public.bids b
            where b.assignment_id = a.id and b.status = 'completed'
          ), a.completed_at)
        ) as finished_at
      from public.daily_assignments a
      join public.group_members m
        on m.group_id = a.group_id
       and m.user_id = a.user_id
       and not m.is_banned
      where a.group_id = p_group
        and a.assignment_date = p_day
        and a.status = 'completed'
        and a.completed_at is not null
    ) r
  ) t;

  -- Refresh the freeze hint for everyone who gained (or lost) points today.
  perform public.enqueue_freeze_available(u.user_id)
  from (
    select distinct user_id
    from public.points_ledger
    where group_id = p_group and day = p_day and source = 'daily'
    union
    select unnest(previous)
  ) u;
end;
$fn$;

-- ===========================================================================
-- 4. Completion triggers: award points, and keep bids and the pointer honest
-- ===========================================================================
create or replace function public.on_completion_inserted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
begin
  select * into a from public.daily_assignments where id = new.assignment_id;
  if a.id is null then
    return new;
  end if;

  update public.daily_assignments
    set status = 'completed',
        completed_at = coalesce(completed_at, new.completed_at_server)
    where id = a.id and status <> 'completed';

  if found then
    update public.group_members
      set personal_page_pointer = greatest(personal_page_pointer, a.end_page)
      where group_id = a.group_id and user_id = a.user_id;

    perform public.recompute_streaks(a.group_id);
    perform public.enqueue_friend_finished(a.id);
    perform public.recompute_day_points(a.group_id, a.assignment_date);
  end if;

  return new;
end;
$fn$;

create or replace function public.on_completion_deleted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  a public.daily_assignments;
begin
  select * into a from public.daily_assignments where id = old.assignment_id;
  if a.id is null then
    return old;
  end if;

  update public.daily_assignments
    set status = 'pending', completed_at = null
    where id = a.id and status = 'completed';

  -- A completed bid has no value without the wird (§10.3): it goes back to
  -- active so it can be finished again, and the pointer comes back with it.
  update public.bids
    set status = 'active', completed_at = null, updated_at = now()
    where assignment_id = a.id and status = 'completed';

  update public.group_members
    set personal_page_pointer = a.start_page - 1
    where group_id = a.group_id and user_id = a.user_id
      and personal_page_pointer >= a.end_page;

  perform public.recompute_streaks(a.group_id);
  perform public.recompute_day_points(a.group_id, a.assignment_date);

  return old;
end;
$fn$;

-- ===========================================================================
-- 5. Bidding (PRD §10)
-- ===========================================================================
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

  -- "A friend bid +N" to the rest of the group (§12.2.6). Queued only.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    m.user_id, a.group_id, 'friend_bid',
    'friend_bid:' || b.id || ':' || b.extra_pages || ':' || m.user_id,
    a.assignment_date,
    jsonb_build_object('name', bidder, 'extra_pages', b.extra_pages)
  from public.group_members m
  where m.group_id = a.group_id and m.user_id <> me and not m.is_banned
  on conflict (dedupe_key) do nothing;

  return b;
end;
$fn$;

-- "I finished the extra pages": advances the pointer to the bid's last page.
create or replace function public.complete_bid(p_bid uuid)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  b public.bids;
  a public.daily_assignments;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into b
  from public.bids
  where id = p_bid and user_id = me
  for update;
  if b.id is null then
    raise exception 'not_your_bid' using errcode = '42501';
  end if;
  if b.status = 'completed' then
    return b;
  end if;
  if b.status <> 'active' then
    raise exception 'bid_not_active' using errcode = 'P0001';
  end if;
  if b.day <> today then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;

  select * into a from public.daily_assignments where id = b.assignment_id;
  if a.status <> 'completed' then
    -- The wird comes first; a bid without it has no value (§10.3).
    raise exception 'finish_wird_first' using errcode = 'P0001';
  end if;

  update public.bids
    set status = 'completed', completed_at = now(), updated_at = now()
    where id = b.id
    returning * into b;

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, b.bid_end_page)
    where group_id = b.group_id and user_id = me;

  perform public.recompute_day_points(b.group_id, b.day);

  return b;
end;
$fn$;

-- Drop the bid (still the same day, and before finishing it).
create or replace function public.cancel_bid(p_bid uuid)
returns public.bids
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  b public.bids;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  select * into b
  from public.bids
  where id = p_bid and user_id = me
  for update;
  if b.id is null then
    raise exception 'not_your_bid' using errcode = '42501';
  end if;
  if b.status = 'completed' then
    raise exception 'undo_wird_first' using errcode = 'P0001';
  end if;
  if b.day <> (now() at time zone 'Asia/Damascus')::date then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where id = b.id
    returning * into b;

  return b;
end;
$fn$;

-- ===========================================================================
-- 6. Freeze (PRD §9)
-- ===========================================================================
create or replace function public.my_points_balance()
returns integer
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce(sum(total_points), 0)::int
  from public.points_ledger
  where user_id = (select auth.uid());
$fn$;

create or replace function public.buy_freeze()
returns public.freezes
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  month_start date := date_trunc('month', today)::date;
  balance integer;
  f public.freezes;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  if exists (
    select 1 from public.freezes fr
    where fr.user_id = me and fr.period = month_start
  ) then
    raise exception 'freeze_already_this_month' using errcode = 'P0001';
  end if;

  select coalesce(sum(total_points), 0) into balance
  from public.points_ledger where user_id = me;
  if balance < 70 then
    raise exception 'not_enough_points' using errcode = 'P0001';
  end if;

  insert into public.freezes (
    user_id, period, purchased_on, points_spent, status
  )
  values (me, month_start, today, 70, 'active')
  returning * into f;

  insert into public.points_ledger (user_id, group_id, day, total_points, source)
  values (me, null, today, -70, 'freeze_purchase');

  return f;
end;
$fn$;

-- Use the stored freeze on today's wird in one group: the streak neither
-- increases nor decreases, and it cannot be used after the day is decided.
create or replace function public.use_freeze(p_group uuid)
returns public.freezes
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  a public.daily_assignments;
  f public.freezes;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  if not exists (
    select 1 from public.group_members
    where group_id = p_group and user_id = me and not is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  select * into a
  from public.daily_assignments
  where group_id = p_group and user_id = me and assignment_date = today
  for update;
  if a.id is null then
    raise exception 'no_assignment_today' using errcode = 'P0001';
  end if;
  if a.status <> 'pending' then
    raise exception 'freeze_too_late' using errcode = 'P0001';
  end if;

  select * into f
  from public.freezes
  where user_id = me and status = 'active'
  for update;
  if f.id is null then
    raise exception 'no_freeze' using errcode = 'P0001';
  end if;

  update public.freezes
    set status = 'used', group_id = p_group, used_on = today, used_at = now()
    where id = f.id
    returning * into f;

  update public.daily_assignments set status = 'frozen' where id = a.id;

  perform public.recompute_streaks(p_group);

  return f;
end;
$fn$;

-- What the freeze card needs in one call.
create or replace function public.my_freeze()
returns table (
  balance integer,
  price integer,
  active_freezes integer,
  used_this_month boolean,
  can_buy boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  month_start date := date_trunc('month', today)::date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  return query
  select
    coalesce((select sum(l.total_points) from public.points_ledger l
              where l.user_id = me), 0)::int,
    70,
    (select count(*) from public.freezes f
      where f.user_id = me and f.status = 'active')::int,
    exists (select 1 from public.freezes f
            where f.user_id = me and f.period = month_start),
    (select coalesce(sum(l.total_points), 0) >= 70
       from public.points_ledger l where l.user_id = me)
      and not exists (select 1 from public.freezes f
                      where f.user_id = me and f.period = month_start);
end;
$fn$;

-- ===========================================================================
-- 7. "Keep it up" (PRD §12.4): twice a day, same sender, same friend
-- ===========================================================================
create or replace function public.nudge_member(p_group uuid, p_user uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  sent integer;
  my_name text;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_user = me then
    raise exception 'cannot_nudge_self' using errcode = 'P0001';
  end if;

  if not exists (
    select 1 from public.group_members
    where group_id = p_group and user_id = me and not is_banned
  ) or not exists (
    select 1 from public.group_members
    where group_id = p_group and user_id = p_user and not is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  if exists (
    select 1 from public.daily_assignments a
    where a.group_id = p_group and a.user_id = p_user
      and a.assignment_date = today
      and a.status in ('completed', 'frozen')
  ) then
    raise exception 'already_finished' using errcode = 'P0001';
  end if;

  select count(*) into sent
  from public.notifications_log n
  where n.type = 'nudge'
    and n.group_id = p_group
    and n.user_id = p_user
    and n.day = today
    and n.data ->> 'from_user' = me::text;

  if sent >= 2 then
    raise exception 'nudge_limit' using errcode = 'P0001';
  end if;

  select display_name into my_name from public.profiles where id = me;

  perform public.enqueue_notification(
    p_user, p_group, 'nudge',
    'nudge:' || p_group || ':' || me || ':' || p_user || ':'
      || today || ':' || (sent + 1),
    jsonb_build_object('name', my_name, 'from_user', me),
    today
  );

  return 2 - (sent + 1);
end;
$fn$;

-- ===========================================================================
-- 8. Ranking (PRD §11.2) — the period's points only, never the lifetime total
-- ===========================================================================
create or replace function public.group_leaderboard(
  p_group uuid,
  p_period text default 'day',
  p_day date default null
)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  place integer,
  pages_read integer,
  pages_points integer,
  speed_points integer,
  bonus_points integer,
  total_points integer,
  finish_rank integer,
  finished_at timestamptz,
  bid_pages integer,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  d date := coalesce(p_day, (now() at time zone 'Asia/Damascus')::date);
  start_day date;
begin
  if p_period not in ('day', 'week', 'month') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.group_members gm
    where gm.group_id = p_group and gm.user_id = auth.uid()
      and not gm.is_banned
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  start_day := case p_period
    when 'week' then date_trunc('week', d)::date
    when 'month' then date_trunc('month', d)::date
    else d
  end;

  return query
  with totals as (
    select
      m.user_id,
      p.display_name,
      p.avatar_url,
      coalesce(sum(l.pages_read), 0)::int as pages_read,
      coalesce(sum(l.pages_points), 0)::int as pages_points,
      coalesce(sum(l.speed_points), 0)::int as speed_points,
      coalesce(sum(l.bonus_points), 0)::int as bonus_points,
      coalesce(sum(l.total_points), 0)::int as total_points,
      (array_agg(l.finish_rank) filter (where l.finish_rank is not null))[1]
        as finish_rank,
      max(l.finished_at) as finished_at,
      coalesce((
        select sum(b.extra_pages) from public.bids b
        where b.group_id = p_group
          and b.user_id = m.user_id
          and b.day between start_day and d
          and b.status = 'completed'
      ), 0)::int as bid_pages
    from public.group_members m
    join public.profiles p on p.id = m.user_id
    left join public.points_ledger l
      on l.user_id = m.user_id
     and l.group_id = p_group
     and l.source = 'daily'
     and l.day between start_day and d
    where m.group_id = p_group and not m.is_banned
    group by m.user_id, p.display_name, p.avatar_url
  )
  select
    t.user_id,
    t.display_name,
    t.avatar_url,
    row_number() over (
      order by t.total_points desc, t.finished_at asc nulls last, t.user_id
    )::int as place,
    t.pages_read,
    t.pages_points,
    t.speed_points,
    t.bonus_points,
    t.total_points,
    t.finish_rank,
    t.finished_at,
    t.bid_pages,
    t.user_id = auth.uid() as is_me
  from totals t
  order by t.total_points desc, t.finished_at asc nulls last, t.user_id;
end;
$fn$;

-- ===========================================================================
-- 9. The midnight job additions: fail bids, settle points, queue the winner
-- ===========================================================================
create or replace function public.finalize_group_day(
  p_group uuid,
  p_day date,
  p_advance_pointer boolean default true
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  existed boolean;
  created_day date;
  participants integer;
  missers uuid[];
  missed_count integer;
  frozen_count integer;
  succeeded boolean := false;
  froze boolean := false;
  broken boolean := false;
  prev_same boolean := false;
  winner uuid;
  winner_name text;
  winner_points integer;
  winner_pages integer;
  winner_at timestamptz;
begin
  select (g.created_at at time zone 'Asia/Damascus')::date into created_day
  from public.groups g where g.id = p_group;
  if created_day is null or created_day > p_day then
    return;  -- the group did not exist yet that day
  end if;

  select exists (
    select 1 from public.group_day_results r
    where r.group_id = p_group and r.day = p_day
  ) into existed;

  -- No grace period: a pending assignment from a finished day is a miss
  -- (PRD §7.3, §16.4).
  update public.daily_assignments a
    set status = 'missed'
    where a.group_id = p_group
      and a.assignment_date = p_day
      and a.status = 'pending'
      and exists (
        select 1 from public.group_members m
        where m.group_id = a.group_id and m.user_id = a.user_id
          and not m.is_banned
      );

  -- An unfinished bid simply goes away, with no punishment (§10.3).
  update public.bids
    set status = 'failed', updated_at = now()
    where group_id = p_group and day = p_day and status = 'active';

  -- Participants: members who were expected to read that day (people who left
  -- no longer count — PRD §6.6).
  select
    count(*),
    coalesce(
      array_agg(a.user_id) filter (where a.status = 'missed'),
      '{}'::uuid[]
    ),
    count(*) filter (where a.status = 'frozen')
  into participants, missers, frozen_count
  from public.daily_assignments a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.group_id = p_group
    and a.assignment_date = p_day
    and not m.is_banned;

  missed_count := coalesce(array_length(missers, 1), 0);

  if participants > 0 then
    if missed_count = 0 then
      if frozen_count > 0 then
        -- Someone was protected by a freeze: the group streak neither grows
        -- nor breaks that day (§9.1, §8.2).
        froze := true;
      else
        succeeded := true;
      end if;
    elsif missed_count = 1 then
      if participants <= 1 then
        -- A lone member: the group streak is their personal streak (§16.10).
        broken := true;
      else
        -- Break only if the same person also missed the previous day (§8.2).
        select exists (
          select 1 from public.daily_assignments a2
          join public.group_members m2
            on m2.group_id = a2.group_id and m2.user_id = a2.user_id
          where a2.group_id = p_group
            and a2.assignment_date = p_day - 1
            and a2.user_id = missers[1]
            and a2.status = 'missed'
            and not m2.is_banned
        ) into prev_same;
        broken := prev_same;
        froze := not prev_same;
      end if;
    else
      broken := true;  -- two or more missed the same day (§8.2)
    end if;
  end if;

  insert into public.group_day_results (
    group_id, day, member_count, missed_count, succeeded, froze, broken,
    finalized_at
  )
  values (
    p_group, p_day, participants, missed_count, succeeded, froze, broken,
    now()
  )
  on conflict (group_id, day) do update
    set member_count = excluded.member_count,
        missed_count = excluded.missed_count,
        succeeded = excluded.succeeded,
        froze = excluded.froze,
        broken = excluded.broken,
        finalized_at = now();

  -- The group pointer is independent of what members read (§10.2, §15.1) and
  -- advances exactly once per finalized day.
  if not existed and p_advance_pointer then
    update public.groups
      set current_group_page = least(current_group_page + pages_per_day, 604)
      where id = p_group and status = 'active';
  end if;

  -- Settle the day's points before announcing a winner.
  perform public.recompute_day_points(p_group, p_day);

  -- Re-finalizing (a late offline finish) may change the winner or the freeze
  -- outcome, so unsent announcements are rebuilt from the settled facts.
  delete from public.notifications_log
  where group_id = p_group
    and day = p_day
    and type in ('winner', 'group_frozen')
    and status = 'pending';

  select l.user_id, pr.display_name, l.total_points, l.pages_read, l.finished_at
  into winner, winner_name, winner_points, winner_pages, winner_at
  from public.points_ledger l
  join public.profiles pr on pr.id = l.user_id
  where l.group_id = p_group and l.day = p_day and l.source = 'daily'
  order by l.total_points desc, l.finished_at asc, l.user_id
  limit 1;

  if winner is not null then
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'winner',
      'winner:' || p_group || ':' || p_day || ':' || m.user_id,
      p_day,
      jsonb_build_object(
        'name', winner_name,
        'points', winner_points,
        'pages', winner_pages,
        'time', to_char(
          winner_at at time zone 'Asia/Damascus', 'HH24:MI'
        )
      )
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
    on conflict (dedupe_key) do nothing;
  end if;

  if froze then
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'group_frozen',
      'group_frozen:' || p_group || ':' || p_day || ':' || m.user_id,
      p_day,
      '{}'::jsonb
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
    on conflict (dedupe_key) do nothing;
  end if;
end;
$fn$;

-- Bids are part of the daily statistics now (PRD §14.12).
create or replace function public.refresh_daily_stats(p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.daily_stats (
    stat_date, total_users, total_groups, total_completions, total_bids,
    total_streaks_broken, computed_at
  )
  values (
    p_day,
    (select count(*) from auth.users),
    (select count(*) from public.groups where status = 'active'),
    (select count(*) from public.daily_assignments
      where assignment_date = p_day and status = 'completed'),
    (select count(*) from public.bids where day = p_day),
    (select count(*) from public.daily_assignments
      where assignment_date = p_day and status = 'missed'),
    now()
  )
  on conflict (stat_date) do update
    set total_users = excluded.total_users,
        total_groups = excluded.total_groups,
        total_completions = excluded.total_completions,
        total_bids = excluded.total_bids,
        total_streaks_broken = excluded.total_streaks_broken,
        computed_at = now();
end;
$fn$;

-- Leaving a group cancels an unfinished bid and never affects the group
-- (PRD §16.6).
create or replace function public.on_group_member_left()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where group_id = old.group_id
      and user_id = old.user_id
      and status = 'active';
  return old;
end;
$fn$;

create trigger group_members_cancel_bids
  after delete on public.group_members
  for each row execute function public.on_group_member_left();

-- ===========================================================================
-- 10. Function privileges: RPCs for the app, everything else server-only
-- ===========================================================================
revoke all on function public.recompute_day_points(uuid, date) from public;
revoke all on function public.enqueue_freeze_available(uuid) from public;
revoke all on function public.on_group_member_left() from public;

revoke all on function public.place_bid(uuid, integer) from public;
revoke all on function public.complete_bid(uuid) from public;
revoke all on function public.cancel_bid(uuid) from public;
revoke all on function public.buy_freeze() from public;
revoke all on function public.use_freeze(uuid) from public;
revoke all on function public.my_points_balance() from public;
revoke all on function public.my_freeze() from public;
revoke all on function public.nudge_member(uuid, uuid) from public;
revoke all on function public.group_leaderboard(uuid, text, date) from public;

grant execute on function public.place_bid(uuid, integer) to authenticated;
grant execute on function public.complete_bid(uuid) to authenticated;
grant execute on function public.cancel_bid(uuid) to authenticated;
grant execute on function public.buy_freeze() to authenticated;
grant execute on function public.use_freeze(uuid) to authenticated;
grant execute on function public.my_points_balance() to authenticated;
grant execute on function public.my_freeze() to authenticated;
grant execute on function public.nudge_member(uuid, uuid) to authenticated;
grant execute on function public.group_leaderboard(uuid, text, date)
  to authenticated;