-- Stage D.2 — the app-admin dashboard: the cost guards it needs, and the
-- server surface it reads and writes.
--
-- Part 1 is the free-tier work, and it exists because of the dashboard:
--
--   * `groups.member_count` — a cached count kept by a trigger, so no list (and
--     no other screen) runs a count per row.
--   * `admin_stats` — ONE row of headline numbers. Users/groups/khatmahs are
--     cheap counters maintained by triggers; pages are recomputed nightly. The
--     dashboard reads exactly one row and never scans the reading history.
--   * `recompute_day_points` — writes only the rows that actually changed
--     instead of deleting and re-inserting a whole group-day, and keeps the
--     per-day `leaderboard_days` rollup in the same statement.
--   * `group_leaderboard` — reads that rollup; a ranking is never recomputed
--     from the ledger per request.
--
-- Part 2 is the dashboard's server surface, and every function in it refuses a
-- caller who is not the app admin on its first line (`forbidden`, SQLSTATE
-- 42501). The tables behind it stay revoked from `anon`/`authenticated`, so the
-- RPCs are the only door and these guards are the only guards there are.
--
-- Deliberately absent (spec §16): there is no general reports inbox — a report
-- never leaves its group — and no IP-only or device-only ban.

-- ===========================================================================
-- 1. The cached member count
-- ===========================================================================
alter table public.groups
  add column if not exists member_count integer not null default 0;

-- Backfill from the truth, once.
update public.groups g
   set member_count = (
     select count(*)::int
     from public.group_members m
     where m.group_id = g.id and not m.is_banned
   )
 where g.member_count is distinct from (
     select count(*)::int
     from public.group_members m
     where m.group_id = g.id and not m.is_banned
   );

-- One group's count, recomputed on each membership change. A group is capped at
-- 50 members, so this count is an index range read, not a scan — and it is one
-- row's write, not the table's.
create or replace function public.sync_group_member_count()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if tg_op = 'UPDATE' and old.group_id is distinct from new.group_id then
    update public.groups g
       set member_count = (
         select count(*)::int from public.group_members m
         where m.group_id = old.group_id and not m.is_banned
       )
     where g.id = old.group_id;
  end if;

  if tg_op = 'DELETE' then
    update public.groups g
       set member_count = (
         select count(*)::int from public.group_members m
         where m.group_id = old.group_id and not m.is_banned
       )
     where g.id = old.group_id;
    return null;
  end if;

  update public.groups g
     set member_count = (
       select count(*)::int from public.group_members m
       where m.group_id = new.group_id and not m.is_banned
     )
   where g.id = new.group_id;
  return null;
end;
$fn$;

revoke all on function public.sync_group_member_count()
  from public, anon, authenticated;

drop trigger if exists group_members_count_sync on public.group_members;
create trigger group_members_count_sync
  after insert or delete or update of group_id, is_banned
  on public.group_members
  for each row execute function public.sync_group_member_count();

-- ===========================================================================
-- 2. One row of headline numbers
-- ===========================================================================
create table if not exists public.admin_stats (
  -- Exactly one row, enforced by the key itself.
  id smallint primary key default 1 check (id = 1),
  total_users integer not null default 0,
  total_groups integer not null default 0,
  total_pages bigint not null default 0,
  completed_khatmahs integer not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.admin_stats enable row level security;
revoke all on table public.admin_stats from public, anon, authenticated;

insert into public.admin_stats (id) values (1) on conflict (id) do nothing;

-- The exact recompute: one statement, four aggregates. Run nightly (and once
-- here) so the counters can never drift, however long the app runs.
create or replace function public.refresh_admin_stats()
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  insert into public.admin_stats (
    id, total_users, total_groups, total_pages, completed_khatmahs, updated_at
  )
  select
    1,
    (select count(*)::int from public.profiles),
    (select count(*)::int from public.groups where status <> 'deleted'),
    (select coalesce(sum(l.pages_read), 0)::bigint
       from public.points_ledger l where l.source = 'daily'),
    (select count(*)::int from public.khatmahs),
    now()
  on conflict (id) do update
    set total_users = excluded.total_users,
        total_groups = excluded.total_groups,
        total_pages = excluded.total_pages,
        completed_khatmahs = excluded.completed_khatmahs,
        updated_at = excluded.updated_at;
end;
$fn$;

revoke all on function public.refresh_admin_stats()
  from public, anon, authenticated;

-- The live counters. Each is a single-row arithmetic write on an event that is
-- already writing elsewhere, so the dashboard stays current between nightly
-- recomputes without ever counting anything at read time.
create or replace function public.bump_admin_stats()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if tg_table_name = 'profiles' then
    update public.admin_stats
       set total_users = greatest(0, total_users + case when tg_op = 'INSERT' then 1 else -1 end),
           updated_at = now()
     where id = 1;
  elsif tg_table_name = 'groups' then
    update public.admin_stats
       set total_groups = greatest(0, total_groups + case when tg_op = 'INSERT' then 1 else -1 end),
           updated_at = now()
     where id = 1;
  elsif tg_table_name = 'khatmahs' and tg_op = 'INSERT' then
    -- A completed khatmah is counted once, when its archive row is written.
    -- Restarting a new round does not touch it; finishing the next adds one.
    update public.admin_stats
       set completed_khatmahs = completed_khatmahs + 1, updated_at = now()
     where id = 1;
  end if;
  return null;
end;
$fn$;

revoke all on function public.bump_admin_stats()
  from public, anon, authenticated;

drop trigger if exists profiles_admin_stats on public.profiles;
create trigger profiles_admin_stats
  after insert or delete on public.profiles
  for each row execute function public.bump_admin_stats();

drop trigger if exists groups_admin_stats on public.groups;
create trigger groups_admin_stats
  after insert or delete on public.groups
  for each row execute function public.bump_admin_stats();

drop trigger if exists khatmahs_admin_stats on public.khatmahs;
create trigger khatmahs_admin_stats
  after insert on public.khatmahs
  for each row execute function public.bump_admin_stats();

-- Seed/reconcile now, so the first dashboard open is right.
select public.refresh_admin_stats();

-- The nightly job. 21:15 UTC is 00:15 in Damascus, after the midnight job that
-- decides the day, so the page total includes the day that just closed.
select cron.schedule(
  'khatwa_admin_stats',
  '15 21 * * *',
  $$select public.refresh_admin_stats();$$
);

-- ===========================================================================
-- 3. The precomputed leaderboard, and an incremental points recompute
-- ===========================================================================
-- One row per member per day: exactly what the ranking shows, written once when
-- the day's points are computed. Reading a leaderboard (day, week or month) is
-- then a plain indexed read/aggregate of this table, never a walk of the ledger
-- with a bid subquery per member.
create table if not exists public.leaderboard_days (
  group_id uuid not null references public.groups (id) on delete cascade,
  day date not null,
  user_id uuid not null references public.profiles (id) on delete cascade,
  pages_read integer not null default 0,
  pages_points integer not null default 0,
  speed_points integer not null default 0,
  bonus_points integer not null default 0,
  total_points integer not null default 0,
  finish_rank integer,
  finished_at timestamptz,
  bid_pages integer not null default 0,
  primary key (group_id, day, user_id)
);

alter table public.leaderboard_days enable row level security;
revoke all on table public.leaderboard_days from public, anon, authenticated;

-- Backfill once from what the ledger already holds.
insert into public.leaderboard_days (
  group_id, day, user_id, pages_read, pages_points, speed_points,
  bonus_points, total_points, finish_rank, finished_at, bid_pages
)
select
  l.group_id, l.day, l.user_id, l.pages_read, l.pages_points, l.speed_points,
  l.bonus_points, l.total_points, l.finish_rank, l.finished_at,
  coalesce((
    select sum(b.extra_pages)::int from public.bids b
    where b.group_id = l.group_id and b.user_id = l.user_id
      and b.day = l.day and b.status = 'completed'
  ), 0)
from public.points_ledger l
where l.source = 'daily' and l.group_id is not null
on conflict (group_id, day, user_id) do nothing;

-- The recompute. Same numbers as before, but it writes **only what changed**:
-- normally the finishing member's row, plus the rollup row beside it. A row
-- whose values are identical is not rewritten at all (`is distinct from`), so a
-- member re-syncing an offline completion does not churn the ledger.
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
      (r.billable + r.bid_pages) * 10 as pages_points,
      case r.rank when 1 then 40 when 2 then 30 when 3 then 20 else 10 end
        as speed_points,
      r.bonus,
      (r.billable + r.bid_pages) * 10
        + case r.rank when 1 then 40 when 2 then 30 when 3 then 20 else 10 end
        + r.bonus as total_points,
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
        row_number() over (order by r0.finished_at, r0.user_id) as rank,
        case
          when (r0.finished_at at time zone 'Asia/Damascus')::time < time '12:00'
            then 20
          else 0
        end as bonus
      from (
        select
          a.user_id,
          -- What they actually read (statistics, the certificate).
          (a.end_page - a.start_page + 1) + coalesce(b.bid_pages, 0) as pages,
          -- What is billed: the assignment minus the pages owed before today's
          -- portion. A member who is ahead has nothing owed, so it is their
          -- whole assignment.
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
            as finished_at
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
  -- The day's rollup: upserted for the members it has, pruned for the ones it
  -- no longer has (an undone wird, a member who left).
  lb as (
    insert into public.leaderboard_days (
      group_id, day, user_id, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, bid_pages
    )
    select p_group, p_day, t.user_id, t.pages, t.pages_points, t.speed_points,
           t.bonus, t.total_points, t.rank, t.finished_at, t.bid_pages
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
  -- The ledger, a projection of the same rows. Only a changed row is rewritten.
  pl as (
    insert into public.points_ledger (
      user_id, group_id, day, pages_read, pages_points, speed_points,
      bonus_points, total_points, finish_rank, finished_at, source
    )
    select t.user_id, p_group, p_day, t.pages, t.pages_points, t.speed_points,
           t.bonus, t.total_points, t.rank, t.finished_at, 'daily'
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

  -- Refresh the freeze hint for the members whose balance may have moved.
  perform public.enqueue_freeze_available(u.user_id)
  from (select unnest(touched) as user_id) u
  where u.user_id is not null;
end;
$fn$;

revoke all on function public.recompute_day_points(uuid, date) from public, anon;
-- (the existing grant to `authenticated` is kept: `create or replace` preserves
-- the privileges of the function it replaces)

-- The ranking, now a read of the rollup. Same output as before, so no screen
-- changes shape; only the source does.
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
      m.user_id, p.display_name, p.avatar_url,
      coalesce(sum(ld.pages_read), 0)::int as pages_read,
      coalesce(sum(ld.pages_points), 0)::int as pages_points,
      coalesce(sum(ld.speed_points), 0)::int as speed_points,
      coalesce(sum(ld.bonus_points), 0)::int as bonus_points,
      coalesce(sum(ld.total_points), 0)::int as total_points,
      (array_agg(ld.finish_rank)
        filter (where ld.finish_rank is not null))[1] as finish_rank,
      max(ld.finished_at) as finished_at,
      coalesce(sum(ld.bid_pages), 0)::int as bid_pages
    from public.group_members m
    join public.profiles p on p.id = m.user_id
    left join public.leaderboard_days ld
      on ld.group_id = m.group_id and ld.user_id = m.user_id
     and ld.day between start_day and d
    where m.group_id = p_group and not m.is_banned
    group by m.user_id, p.display_name, p.avatar_url
  )
  select
    t.user_id, t.display_name, t.avatar_url,
    row_number() over (
      order by t.total_points desc, t.finished_at asc nulls last, t.user_id
    )::int,
    t.pages_read, t.pages_points, t.speed_points, t.bonus_points, t.total_points,
    t.finish_rank, t.finished_at, t.bid_pages,
    t.user_id = auth.uid()
  from totals t
  order by t.total_points desc, t.finished_at asc nulls last, t.user_id;
end;
$fn$;

-- ===========================================================================
-- 4. One IP per member, so "ban phone and IP" is one real action
-- ===========================================================================
-- Recorded when the device registers (that is the sign-in path), never shown to
-- a client and never returned by any RPC.
create table if not exists public.user_ip_addresses (
  user_id uuid not null references public.profiles (id) on delete cascade,
  ip text not null check (char_length(ip) between 3 and 45),
  last_seen_at timestamptz not null default now(),
  primary key (user_id, ip)
);

alter table public.user_ip_addresses enable row level security;
revoke all on table public.user_ip_addresses from public, anon, authenticated;

create index if not exists user_ip_addresses_ip_idx
  on public.user_ip_addresses (ip);

-- PostgREST puts the request headers in a GUC, so the database can see the
-- caller's IP without any client sending it.
create or replace function public.request_ip()
returns text
language plpgsql
stable
set search_path = ''
as $fn$
declare
  raw text;
begin
  raw := coalesce(
    nullif(current_setting('request.headers', true), ''),
    '{}'
  )::jsonb ->> 'x-forwarded-for';
  if raw is null then
    return null;
  end if;
  -- The header may be a chain; the first entry is the client.
  raw := btrim(split_part(raw, ',', 1));
  if char_length(raw) not between 3 and 45 then
    return null;
  end if;
  return raw;
exception
  when others then
    return null;
end;
$fn$;

revoke all on function public.request_ip() from public, anon, authenticated;

-- A blocked account, or an address that was banned, may not act. Kept in
-- `register_device` (the sign-in path) so the ban holds where the member
-- arrives, and named so the app can say one sentence about it.
create or replace function public.assert_not_blocked(p_user uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  ip text;
begin
  if exists (select 1 from public.blocked_users b where b.user_id = p_user) then
    raise exception 'account_blocked' using errcode = 'P0001';
  end if;
  ip := public.request_ip();
  if ip is not null and exists (
    select 1 from public.blocked_ips b where b.ip = ip
  ) then
    raise exception 'ip_blocked' using errcode = 'P0001';
  end if;
end;
$fn$;

revoke all on function public.assert_not_blocked(uuid)
  from public, anon, authenticated;

create or replace function public.register_device(
  p_token text,
  p_platform text default 'android'
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  ip text;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_token is null or char_length(p_token) not between 8 and 512 then
    raise exception 'invalid_token' using errcode = '22023';
  end if;

  -- A banned account, or a banned address, cannot even register a device.
  perform public.assert_not_blocked(me);

  perform public.ensure_profile(me);

  insert into public.device_tokens (token, user_id, platform, updated_at)
  values (p_token, me, coalesce(p_platform, 'android'), now())
  on conflict (token) do update
    set user_id = excluded.user_id,
        platform = excluded.platform,
        updated_at = now();

  -- Remember the address so a later ban can cover it, without ever showing it.
  ip := public.request_ip();
  if ip is not null then
    insert into public.user_ip_addresses (user_id, ip, last_seen_at)
    values (me, ip, now())
    on conflict (user_id, ip) do update set last_seen_at = now();
  end if;
end;
$fn$;

-- ===========================================================================
-- 5. The dashboard's reads
-- ===========================================================================
create or replace function public.admin_stats_get()
returns table (
  total_users integer,
  total_groups integer,
  total_pages bigint,
  completed_khatmahs integer,
  updated_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return query
  select s.total_users, s.total_groups, s.total_pages, s.completed_khatmahs,
         s.updated_at
  from public.admin_stats s where s.id = 1;
end;
$fn$;

-- One page of groups, searching only what is already indexed and never
-- counting rows it does not return. `member_count` is the cached column, so
-- this is one read of `groups` plus one join per page — not a count per row.
create or replace function public.admin_groups_list(
  p_search text default null,
  p_limit integer default 20,
  p_offset integer default 0
)
returns table (
  id uuid,
  name text,
  picture_url text,
  icon_name text,
  cover integer,
  admin_name text,
  member_count integer,
  max_members integer,
  pages_per_day integer,
  type text,
  join_policy text,
  current_group_page integer,
  khatmah_number integer,
  status text,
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
  select g.id, g.name, g.picture_url, g.icon_name, g.cover,
         p.display_name, g.member_count, g.max_members, g.pages_per_day,
         g.type, g.join_policy, g.current_group_page, g.khatmah_number,
         g.status, g.created_at
  from public.groups g
  left join public.profiles p on p.id = g.admin_id
  where (q is null or g.name ilike '%' || q || '%')
    and g.status <> 'deleted'
  order by g.created_at desc, g.id
  limit least(greatest(coalesce(p_limit, 20), 1), 50)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$fn$;

-- One group's roster, read when the admin opens the group, bounded by the
-- group's own ceiling. This is the app admin's read-only window into a group:
-- names, roles and today's state — not the group's reports or its history.
create or replace function public.admin_group_members(p_group uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role text,
  personal_streak integer,
  is_banned boolean,
  joined_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return query
  select m.user_id, p.display_name, p.avatar_url, m.role, m.personal_streak,
         m.is_banned, m.joined_at
  from public.group_members m
  join public.profiles p on p.id = m.user_id
  where m.group_id = p_group
  order by
    (case m.role when 'owner' then 0 when 'admin' then 1 else 2 end),
    m.is_banned, m.joined_at;
end;
$fn$;

-- One page of users. Email is administration data (spec §8.1) and is read here
-- and nowhere else; the address and device identifiers never leave this call.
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
  )
  select pg.id, pg.display_name, pg.email, pg.avatar_url, pg.is_app_admin,
         exists (select 1 from public.blocked_users b where b.user_id = pg.id),
         coalesce(gc.n, 0), coalesce(pp.n, 0), pg.created_at
  from page pg
  left join group_counts gc on gc.user_id = pg.id
  left join page_pages pp on pp.user_id = pg.id;
end;
$fn$;

-- ===========================================================================
-- 6. The dashboard's writes
-- ===========================================================================
-- Set a group's ceiling directly. The limit is never removed: it is always a
-- number, never below the people already in the group, and never above the
-- column's own range.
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
  if p_limit is null or p_limit not between 2 and 50 then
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

-- Delete a group. Members are told, and the pages they already read stay in
-- their personal record: the ledger's group reference is detached before the
-- group goes, so the cascade cannot take someone's reading with it.
create or replace function public.admin_delete_group(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp public.groups;
  today date := (now() at time zone 'Asia/Damascus')::date;
  stamp text := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS');
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  select * into grp from public.groups where id = p_group for update;
  if grp.id is null then
    raise exception 'group_not_found' using errcode = 'P0001';
  end if;

  -- One row per member, written before the memberships disappear.
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, status, push_enabled
  )
  select
    m.user_id, null, 'group_deleted',
    'group_deleted:' || p_group || ':' || stamp || ':' || m.user_id,
    today,
    jsonb_build_object('group', grp.name),
    'sent', false
  from public.group_members m
  where m.group_id = p_group and not m.is_banned
  on conflict (dedupe_key) do nothing;

  -- Their reading is theirs: detach it instead of letting the cascade delete it.
  update public.points_ledger l
     set group_id = null
   where l.group_id = p_group;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'group_deleted', p_group,
          jsonb_build_object('name', grp.name, 'members', grp.member_count));

  delete from public.groups where id = p_group;
end;
$fn$;

-- Ban the person and every address they were seen at, in one action. The
-- addresses themselves are never returned or displayed.
create or replace function public.admin_ban_phone_ip(
  p_user uuid,
  p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  today date := (now() at time zone 'Asia/Damascus')::date;
  target_is_admin boolean;
  banned_ips integer := 0;
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_user = me then
    raise exception 'cannot_ban_self' using errcode = 'P0001';
  end if;

  select p.is_app_admin into target_is_admin
  from public.profiles p where p.id = p_user;
  if target_is_admin is null then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;
  if target_is_admin then
    raise exception 'cannot_ban_app_admin' using errcode = 'P0001';
  end if;

  insert into public.blocked_users (user_id, reason, blocked_by)
  values (p_user, nullif(btrim(coalesce(p_reason, '')), ''), me)
  on conflict (user_id) do update
    set reason = excluded.reason,
        blocked_by = excluded.blocked_by,
        blocked_at = now();

  -- Every address this member was seen at, except one that an app admin also
  -- uses (banning that would lock the owner out of their own app).
  insert into public.blocked_ips (ip, reason, blocked_by)
  select distinct a.ip, 'one ban with its account', me
  from public.user_ip_addresses a
  where a.user_id = p_user
    and not exists (
      select 1
      from public.user_ip_addresses o
      join public.profiles op on op.id = o.user_id
      where o.ip = a.ip and op.is_app_admin
    )
  on conflict (ip) do update
    set reason = excluded.reason,
        blocked_by = excluded.blocked_by,
        blocked_at = now();
  get diagnostics banned_ips = row_count;

  update public.group_members
    set is_banned = true
    where user_id = p_user and not is_banned;

  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where user_id = p_user and status = 'active';

  delete from public.daily_assignments
    where user_id = p_user and assignment_date = today and status = 'pending';

  update public.join_requests
    set status = 'cancelled', decided_by = me, decided_at = now()
    where user_id = p_user and status = 'pending';

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_banned', p_user,
          jsonb_build_object('reason', coalesce(p_reason, ''),
                             'ips', banned_ips));
end;
$fn$;

-- Lift the whole ban: the account and the addresses that were banned with it.
create or replace function public.admin_unban_phone_ip(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;

  delete from public.blocked_users where user_id = p_user;

  -- Only the addresses this member's own ban wrote, and never one an app admin
  -- sits behind.
  delete from public.blocked_ips b
   where b.reason = 'one ban with its account'
     and exists (
       select 1 from public.user_ip_addresses a
       where a.user_id = p_user and a.ip = b.ip
     )
     and not exists (
       select 1
       from public.user_ip_addresses o
       join public.profiles op on op.id = o.user_id
       where o.ip = b.ip and op.is_app_admin
     );

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'user_unbanned', p_user, '{}'::jsonb);
end;
$fn$;

-- ===========================================================================
-- 7. One message to everyone
-- ===========================================================================
-- Two channels, chosen per message: an in-app announcement (a popup on the
-- member's next entry) or a phone notification. One statement writes the whole
-- audience — the phone never fans out, and sending never waits on delivery.
create or replace function public.admin_broadcast(
  p_channel text,
  p_title text,
  p_body text
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  clean_title text;
  clean_body text;
  stamp text := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS');
  is_push boolean;
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_channel is null or p_channel not in ('in_app', 'push') then
    raise exception 'invalid_channel' using errcode = '22023';
  end if;
  is_push := p_channel = 'push';

  clean_title := nullif(btrim(regexp_replace(
    regexp_replace(coalesce(p_title, ''), '[[:cntrl:]]+', ' ', 'g'),
    '[[:space:]]+', ' ', 'g'
  )), '');
  clean_body := nullif(btrim(regexp_replace(
    regexp_replace(coalesce(p_body, ''), '[[:cntrl:]]+', ' ', 'g'),
    '[[:space:]]+', ' ', 'g'
  )), '');
  if clean_title is null then
    raise exception 'title_required' using errcode = '22023';
  end if;
  if clean_body is null then
    raise exception 'body_required' using errcode = '22023';
  end if;
  if char_length(clean_title) > 120 then
    raise exception 'title_too_long' using errcode = '22023';
  end if;
  if char_length(clean_body) > 800 then
    raise exception 'body_too_long' using errcode = '22023';
  end if;

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data, status, push_enabled,
    title, body
  )
  select
    p.id,
    null,
    case when is_push then 'app_broadcast_push' else 'app_announcement' end,
    'app_broadcast:' || stamp || ':' || p.id,
    (now() at time zone 'Asia/Damascus')::date,
    jsonb_build_object('title', clean_title, 'body', clean_body),
    -- In-app is readable at once; a push is queued for the dispatcher.
    case when is_push then 'pending' else 'sent' end,
    is_push,
    clean_title,
    clean_body
  from public.profiles p
  on conflict (dedupe_key) do nothing;

  insert into public.app_admin_actions (admin_id, action, target, details)
  values (me, 'broadcast', null,
          jsonb_build_object('channel', p_channel, 'title', clean_title));
end;
$fn$;

-- ===========================================================================
-- 8. What pops up once, on the next app entry
-- ===========================================================================
-- The member-limit decision and the broadcast are **in-app announcements**: one
-- centred popup on the member's next entry, then never again. `read_at` is the
-- "seen" mark, so nothing new is needed to remember it, and this read is small
-- and indexed (it is the same `my_*` shape the inbox already uses).
create or replace function public.my_popup_notifications()
returns table (
  id bigint,
  type text,
  title text,
  body text
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select n.id, n.type, n.title, n.body
  from public.notifications_log n
  where n.user_id = (select auth.uid())
    and n.status = 'sent'
    and n.read_at is null
    and n.title is not null
    and n.type in (
      'member_limit_approved', 'member_limit_request_rejected', 'app_announcement'
    )
  order by coalesce(n.sent_at, n.created_at) asc, n.id asc
  limit 5;
$fn$;

revoke all on function public.my_popup_notifications() from public, anon;
grant execute on function public.my_popup_notifications() to authenticated;

-- The decision copy, written where the row is created so the popup and the
-- inbox have the server's own words immediately — not only after the
-- dispatcher has rendered them for a push.
create or replace function public.fill_decision_copy()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $fn$
begin
  if new.title is not null then
    return new;
  end if;
  if new.type = 'member_limit_approved' then
    new.title := 'تمت زيادة عدد أعضاء مجموعتك';
    new.body := 'أصبح حدّ أعضاء مجموعة «' || coalesce(new.data ->> 'group', '')
      || '» ' || coalesce(new.data ->> 'limit', '') || ' عضواً.';
  elsif new.type = 'member_limit_request_rejected' then
    new.title := 'تم رفض طلب زيادة الأعضاء';
    new.body := 'لم تتم زيادة حدّ أعضاء مجموعة «'
      || coalesce(new.data ->> 'group', '') || '». السبب: '
      || coalesce(new.data ->> 'message', '');
  end if;
  return new;
end;
$fn$;

revoke all on function public.fill_decision_copy()
  from public, anon, authenticated;

drop trigger if exists notifications_log_decision_copy
  on public.notifications_log;
create trigger notifications_log_decision_copy
  before insert on public.notifications_log
  for each row execute function public.fill_decision_copy();

-- ===========================================================================
-- 9. The queue's own lists accept the new kinds
-- ===========================================================================
alter table public.notifications_log
  drop constraint if exists notifications_log_type_check;
alter table public.notifications_log
  add constraint notifications_log_type_check
  check (type in (
    'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
    'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
    'member_joined', 'member_left', 'member_kicked', 'member_banned',
    'report_received', 'join_requested', 'join_approved', 'join_rejected',
    'khatmah_approaching', 'khatmah_finished',
    'member_limit_approved', 'member_limit_request_rejected',
    'member_warning', 'group_announcement',
    'weekly_summary', 'achievement',
    'app_announcement', 'app_broadcast_push', 'group_deleted'
  ));

-- The audit trail keeps its own vocabulary, widened for the new decisions.
alter table public.app_admin_actions
  drop constraint if exists app_admin_actions_action_check;
alter table public.app_admin_actions
  add constraint app_admin_actions_action_check
  check (action in (
    'limit_approved', 'limit_rejected',
    'group_limit_set', 'group_deleted',
    'user_banned', 'user_unbanned',
    'broadcast'
  ));

-- ===========================================================================
-- 10. Privileges: the clients call these RPCs, never the tables
-- ===========================================================================
revoke all on function public.admin_stats_get() from public, anon;
revoke all on function public.admin_groups_list(text, integer, integer)
  from public, anon;
revoke all on function public.admin_group_members(uuid) from public, anon;
revoke all on function public.admin_users_list(text, integer, integer)
  from public, anon;
revoke all on function public.admin_set_group_limit(uuid, integer)
  from public, anon;
revoke all on function public.admin_delete_group(uuid) from public, anon;
revoke all on function public.admin_ban_phone_ip(uuid, text) from public, anon;
revoke all on function public.admin_unban_phone_ip(uuid) from public, anon;
revoke all on function public.admin_broadcast(text, text, text) from public, anon;

grant execute on function public.admin_stats_get() to authenticated;
grant execute on function public.admin_groups_list(text, integer, integer)
  to authenticated;
grant execute on function public.admin_group_members(uuid) to authenticated;
grant execute on function public.admin_users_list(text, integer, integer)
  to authenticated;
grant execute on function public.admin_set_group_limit(uuid, integer)
  to authenticated;
grant execute on function public.admin_delete_group(uuid) to authenticated;
grant execute on function public.admin_ban_phone_ip(uuid, text) to authenticated;
grant execute on function public.admin_unban_phone_ip(uuid) to authenticated;
grant execute on function public.admin_broadcast(text, text, text)
  to authenticated;

-- ===========================================================================
-- 11. The request card needs the group's member count
-- ===========================================================================
-- «الأعضاء N من الحد M» is read from the cached column, so the queue stays
-- one indexed read with no count per row. The return shape changes, so the
-- old form is dropped rather than replaced.
drop function if exists public.admin_member_limit_requests(text, uuid, uuid);

create or replace function public.admin_member_limit_requests(
  p_status text default 'pending',
  p_group uuid default null,
  p_exclude uuid default null
)
returns table (
  id uuid, group_id uuid, group_name text, admin_name text,
  current_limit integer, member_count integer, requested_limit integer,
  reason text, created_at timestamptz, status text, approved_limit integer,
  message text, minutes_ago integer, day_offset integer
)
language plpgsql stable security definer set search_path = ''
as $fn$
begin
  if not public.is_app_admin(auth.uid()) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  return query
  select r.id, r.group_id, g.name, p.display_name,
         r.current_limit, g.member_count, r.requested_limit, r.reason,
         r.created_at, r.status, r.approved_limit, r.message,
         greatest(0, (extract(epoch from (
           (now() at time zone 'Asia/Damascus')
             - (r.created_at at time zone 'Asia/Damascus')
         )) / 60)::int),
         ((now() at time zone 'Asia/Damascus')::date
           - (r.created_at at time zone 'Asia/Damascus')::date)
  from public.member_limit_requests r
  join public.groups g on g.id = r.group_id
  join public.profiles p on p.id = r.requested_by
  where (p_status is null or r.status = p_status)
    and (p_group is null or r.group_id = p_group)
    and (p_exclude is null or r.id <> p_exclude)
  order by r.created_at asc
  limit 100;
end;
$fn$;

revoke all on function public.admin_member_limit_requests(text, uuid, uuid)
  from public, anon;
grant execute on function public.admin_member_limit_requests(text, uuid, uuid)
  to authenticated;
