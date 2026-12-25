-- Ranking V2 — the 16 badges, fixed seasons, season closing, movement
-- snapshots, and the new ranking board RPCs.

-- ===========================================================================
-- 1. Badge storage, celebrations, current leader and season closures
-- ===========================================================================

create table if not exists public.badge_awards (
  user_id uuid not null references public.profiles (id) on delete cascade,
  badge_id text not null,
  count integer not null default 1 check (count >= 1),
  first_earned_at timestamptz not null default now(),
  last_earned_at timestamptz not null default now(),
  primary key (user_id, badge_id)
);

create table if not exists public.badge_celebrations (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  badge_id text not null,
  event_key text not null,
  reason text not null,
  earned_at timestamptz not null default now(),
  shown_at timestamptz,
  unique (user_id, event_key)
);

create index if not exists badge_celebrations_pending_idx
  on public.badge_celebrations (user_id, shown_at, id);

create table if not exists public.badge_leaders (
  badge_id text not null,
  user_id uuid not null references public.profiles (id) on delete cascade,
  updated_at timestamptz not null default now(),
  primary key (badge_id, user_id)
);

create table if not exists public.season_closures (
  kind text not null check (kind in ('week', 'month')),
  season_key text not null,
  start_day date not null,
  end_day date not null,
  closed_at timestamptz not null default now(),
  primary key (kind, season_key)
);

create table if not exists public.ranking_places (
  day date not null,
  classification text not null check (classification in (
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  )),
  period text not null check (period in ('weekly', 'monthly', 'all_time')),
  user_id uuid not null references public.profiles (id) on delete cascade,
  place integer not null check (place >= 1),
  primary key (day, classification, period, user_id)
);

create index if not exists ranking_places_lookup_idx
  on public.ranking_places (classification, period, day, place);

alter table public.badge_awards enable row level security;
alter table public.badge_celebrations enable row level security;
alter table public.badge_leaders enable row level security;
alter table public.season_closures enable row level security;
alter table public.ranking_places enable row level security;

revoke all on table public.badge_awards, public.badge_celebrations,
  public.badge_leaders, public.season_closures, public.ranking_places
  from public, anon, authenticated;

-- ===========================================================================
-- 2. Badge definitions and awarding
-- ===========================================================================

create or replace function public.badge_valid(p_badge text)
returns boolean
language sql
immutable
as $fn$
  select p_badge in (
    'champion_week', 'champion_month', 'top_three', 'top_ten', 'perfect_week',
    'khatwa_leader', 'first_khatmah', 'five_khatmahs', 'thousand_pages',
    'bidder', 'dhakir', 'inviter', 'streak_30', 'streak_60', 'streak_90',
    'streak_100'
  );
$fn$;

revoke all on function public.badge_valid(text) from public, anon, authenticated;

create or replace function public.badge_repeatable(p_badge text)
returns boolean
language sql
immutable
as $fn$
  select p_badge in (
    'champion_week', 'champion_month', 'top_three', 'top_ten',
    'perfect_week', 'khatwa_leader'
  );
$fn$;

revoke all on function public.badge_repeatable(text)
  from public, anon, authenticated;

create or replace function public.badge_reason(p_badge text)
returns text
language sql
immutable
as $fn$
  select case p_badge
    when 'champion_week' then 'أنهيت الأسبوع في المركز الأول'
    when 'champion_month' then 'أنهيت الشهر في المركز الأول'
    when 'top_three' then 'أنهيت الموسم ضمن الثلاثة الأوائل'
    when 'top_ten' then 'أنهيت الموسم ضمن العشرة الأوائل'
    when 'perfect_week' then 'أتممت وردك سبعة أيام من سبعة'
    when 'khatwa_leader' then 'أنت الأول في نقاط خطوة كل الأوقات'
    when 'first_khatmah' then 'أتممت أول ختمة لك'
    when 'five_khatmahs' then 'أتممت خمس ختمات'
    when 'thousand_pages' then 'قرأت ألف صفحة'
    when 'bidder' then 'قرأت مئة صفحة زيادةً على وردك'
    when 'dhakir' then 'حافظت على الأذكار ثلاثين يوماً'
    when 'inviter' then 'أتممت عشر دعوات'
    when 'streak_30' then 'ثلاثون يوماً من الورد المتواصل'
    when 'streak_60' then 'ستون يوماً من الورد المتواصل'
    when 'streak_90' then 'تسعون يوماً من الورد المتواصل'
    when 'streak_100' then 'مئة يوم من الورد المتواصل'
    else 'شارة جديدة'
  end;
$fn$;

revoke all on function public.badge_reason(text)
  from public, anon, authenticated;

create or replace function public.award_badge(
  p_user uuid,
  p_badge text,
  p_reason text default null,
  p_event_key text default null,
  p_count integer default 1
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  reason text;
  added integer := greatest(coalesce(p_count, 1), 1);
  new_count integer;
  inserted integer := 0;
begin
  if p_user is null or not exists (
    select 1 from public.profiles p where p.id = p_user
  ) then
    return false;
  end if;
  if p_badge is null or not public.badge_valid(p_badge) then
    raise exception 'invalid_badge' using errcode = '22023';
  end if;
  reason := coalesce(nullif(btrim(coalesce(p_reason, '')), ''),
                     public.badge_reason(p_badge));

  if public.badge_repeatable(p_badge) then
    insert into public.badge_awards (
      user_id, badge_id, count, first_earned_at, last_earned_at
    )
    values (p_user, p_badge, added, now(), now())
    on conflict (user_id, badge_id) do update
      set count = public.badge_awards.count + added,
          last_earned_at = now()
    returning count into new_count;

    insert into public.badge_celebrations (
      user_id, badge_id, event_key, reason
    )
    values (
      p_user, p_badge,
      coalesce(
        p_event_key,
        'repeat:' || p_badge || ':' || p_user || ':' || new_count
      ),
      reason
    )
    on conflict (user_id, event_key) do nothing;
    return true;
  end if;

  insert into public.badge_awards (
    user_id, badge_id, count, first_earned_at, last_earned_at
  )
  values (p_user, p_badge, 1, now(), now())
  on conflict (user_id, badge_id) do nothing;
  get diagnostics inserted = row_count;
  if inserted = 0 then
    return false;
  end if;

  insert into public.badge_celebrations (
    user_id, badge_id, event_key, reason
  )
  values (
    p_user, p_badge,
    coalesce(p_event_key, 'earn:' || p_badge || ':' || p_user),
    reason
  )
  on conflict (user_id, event_key) do nothing;
  return true;
end;
$fn$;

revoke all on function public.award_badge(uuid, text, text, text, integer)
  from public, anon, authenticated;

-- Achievement badges, evaluated from real lifetime facts. Season badges are
-- awarded by the closing job; the leader badge is maintained by
-- `evaluate_leader_badge`.
create or replace function public.evaluate_user_badges(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  totals public.global_totals;
  completed_khatmahs integer;
  extra_pages bigint;
  adhkar_days integer;
begin
  if p_user is null or not exists (
    select 1 from public.profiles p where p.id = p_user
  ) then
    return;
  end if;

  insert into public.global_totals (user_id) values (p_user)
  on conflict (user_id) do nothing;
  select * into totals from public.global_totals where user_id = p_user;

  select count(*)::int into completed_khatmahs
  from public.khatmah_members km
  where km.user_id = p_user and km.completed;

  select coalesce(sum(g.extra_pages), 0)::bigint into extra_pages
  from public.global_points_days g where g.user_id = p_user;

  select count(*)::int into adhkar_days
  from public.global_points_days g
  where g.user_id = p_user and g.adhkar_points > 0;

  if completed_khatmahs >= 1 then
    perform public.award_badge(p_user, 'first_khatmah');
  end if;
  if completed_khatmahs >= 5 then
    perform public.award_badge(p_user, 'five_khatmahs');
  end if;
  if totals.pages >= 1000 then
    perform public.award_badge(p_user, 'thousand_pages');
  end if;
  if extra_pages >= 100 then
    perform public.award_badge(p_user, 'bidder');
  end if;
  if adhkar_days >= 30 then
    perform public.award_badge(p_user, 'dhakir');
  end if;
  if totals.invitations >= 10 then
    perform public.award_badge(p_user, 'inviter');
  end if;
  if totals.best_streak >= 30 then
    perform public.award_badge(p_user, 'streak_30');
  end if;
  if totals.best_streak >= 60 then
    perform public.award_badge(p_user, 'streak_60');
  end if;
  if totals.best_streak >= 90 then
    perform public.award_badge(p_user, 'streak_90');
  end if;
  if totals.best_streak >= 100 then
    perform public.award_badge(p_user, 'streak_100');
  end if;
end;
$fn$;

revoke all on function public.evaluate_user_badges(uuid)
  from public, anon, authenticated;

-- The all-time leader badge transfers: whoever is #1 now holds it; a previous
-- holder loses the current badge and the new holder gets the celebration.
create or replace function public.evaluate_leader_badge()
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  top_points bigint;
  top_days integer;
  top_pages bigint;
  new_ids uuid[] := '{}'::uuid[];
  old_ids uuid[] := '{}'::uuid[];
  u uuid;
begin
  select gt.points, gt.active_days, gt.pages
  into top_points, top_days, top_pages
  from public.global_totals gt
  join public.profiles p on p.id = gt.user_id
  where gt.points > 0
    and not exists (
      select 1 from public.blocked_users b where b.user_id = gt.user_id
    )
  order by gt.points desc, gt.active_days desc, gt.pages desc, gt.user_id
  limit 1;

  select coalesce(array_agg(x.user_id), '{}'::uuid[]) into new_ids
  from (
    select gt.user_id
    from public.global_totals gt
    join public.profiles p on p.id = gt.user_id
    where gt.points = coalesce(top_points, -1)
      and gt.active_days = coalesce(top_days, -1)
      and gt.pages = coalesce(top_pages, -1)
      and gt.points > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = gt.user_id
      )
  ) x;

  select coalesce(array_agg(bl.user_id), '{}'::uuid[]) into old_ids
  from public.badge_leaders bl
  where bl.badge_id = 'khatwa_leader';

  foreach u in array new_ids loop
    if not (u = any(old_ids)) then
      insert into public.badge_leaders (badge_id, user_id, updated_at)
      values ('khatwa_leader', u, now())
      on conflict (badge_id, user_id) do update set updated_at = now();
      perform public.award_badge(u, 'khatwa_leader');
    end if;
  end loop;

  delete from public.badge_leaders bl
  where bl.badge_id = 'khatwa_leader'
    and not (bl.user_id = any(new_ids));
end;
$fn$;

revoke all on function public.evaluate_leader_badge()
  from public, anon, authenticated;

-- ===========================================================================
-- 3. Fixed seasons and the closing job
-- ===========================================================================

create or replace function public.week_start_of(p_day date)
returns date
language sql
immutable
as $fn$
  select (p_day - ((extract(dow from p_day)::int + 1) % 7))::date;
$fn$;

revoke all on function public.week_start_of(date)
  from public, anon, authenticated;

create or replace function public.season_bounds(p_period text, p_day date)
returns table (start_day date, end_day date, season_key text)
language plpgsql
immutable
as $fn$
declare
  s date;
begin
  if p_period = 'weekly' then
    s := public.week_start_of(p_day);
    return query select s, (s + 6)::date, 'w:' || s::text;
  elsif p_period = 'monthly' then
    s := date_trunc('month', p_day)::date;
    return query select
      s,
      (date_trunc('month', p_day) + interval '1 month - 1 day')::date,
      'm:' || to_char(p_day, 'YYYY-MM');
  elsif p_period = 'all_time' then
    return query select null::date, null::date, 'all'::text;
  else
    raise exception 'invalid_period' using errcode = '22023';
  end if;
end;
$fn$;

revoke all on function public.season_bounds(text, date)
  from public, anon, authenticated;

create or replace function public.season_standings(
  p_start date,
  p_end date
)
returns table (
  user_id uuid,
  points bigint,
  active_days integer,
  pages bigint,
  place integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with totals as (
    select
      g.user_id,
      sum(g.points)::bigint as points,
      sum(g.pages)::bigint as pages,
      count(*) filter (where g.points > 0 or g.pages > 0)::int as active_days
    from public.global_points_days g
    where g.day between p_start and p_end
    group by g.user_id
  ),
  ranked as (
    select
      t.user_id, t.points, t.active_days, t.pages,
      rank() over (
        order by t.points desc, t.active_days desc, t.pages desc
      )::int as place
    from totals t
    where t.points > 0
      and not exists (
        select 1 from public.blocked_users b where b.user_id = t.user_id
      )
  )
  select r.user_id, r.points, r.active_days, r.pages, r.place
  from ranked r
  order by r.place, r.user_id;
$fn$;

revoke all on function public.season_standings(date, date)
  from public, anon, authenticated;

create or replace function public.close_season(
  p_kind text,
  p_day date
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  period text := case p_kind when 'week' then 'weekly' else 'monthly' end;
  bounds record;
  r record;
  inserted integer;
begin
  if p_kind = 'week' then
    if extract(dow from p_day)::int <> 5 then
      raise exception 'not_week_end' using errcode = '22023';
    end if;
  elsif p_kind = 'month' then
    if p_day <> (
      date_trunc('month', p_day) + interval '1 month - 1 day'
    )::date then
      raise exception 'not_month_end' using errcode = '22023';
    end if;
  else
    raise exception 'invalid_kind' using errcode = '22023';
  end if;

  select * into bounds from public.season_bounds(period, p_day);
  if exists (
    select 1 from public.season_closures sc
    where sc.kind = p_kind and sc.season_key = bounds.season_key
  ) then
    return;
  end if;

  if p_kind = 'week' then
    for r in
      select x.user_id
      from (
        select a.user_id
        from public.daily_assignments a
        join public.group_members m
          on m.group_id = a.group_id and m.user_id = a.user_id
         and not m.is_banned
        where a.assignment_date between bounds.start_day and bounds.end_day
          and a.status = 'completed'
        group by a.user_id
        having count(distinct a.assignment_date) = 7
      ) x
    loop
      insert into public.weekly_bonuses (user_id, week_start, points)
      values (r.user_id, bounds.start_day, 30)
      on conflict (user_id, week_start) do nothing;
      get diagnostics inserted = row_count;
      if inserted > 0 then
        perform public.recompute_user_day(r.user_id, p_day);
        perform public.award_badge(
          r.user_id, 'perfect_week',
          public.badge_reason('perfect_week'),
          'season:perfect_week:' || bounds.season_key || ':' || r.user_id,
          1
        );
      end if;
    end loop;
  end if;

  for r in
    select * from public.season_standings(bounds.start_day, bounds.end_day)
    where place <= 10
  loop
    if r.place = 1 then
      perform public.award_badge(
        r.user_id,
        case when p_kind = 'week' then 'champion_week' else 'champion_month' end,
        public.badge_reason(case when p_kind = 'week'
          then 'champion_week' else 'champion_month' end),
        'season:' || p_kind || ':champion:' || bounds.season_key
          || ':' || r.user_id,
        1
      );
    end if;
    if r.place <= 3 then
      perform public.award_badge(
        r.user_id, 'top_three', public.badge_reason('top_three'),
        'season:' || p_kind || ':top_three:' || bounds.season_key
          || ':' || r.user_id,
        1
      );
    end if;
    perform public.award_badge(
      r.user_id, 'top_ten', public.badge_reason('top_ten'),
      'season:' || p_kind || ':top_ten:' || bounds.season_key
        || ':' || r.user_id,
      1
    );
  end loop;

  insert into public.season_closures (kind, season_key, start_day, end_day)
  values (p_kind, bounds.season_key, bounds.start_day, bounds.end_day)
  on conflict (kind, season_key) do nothing;
end;
$fn$;

revoke all on function public.close_season(text, date)
  from public, anon, authenticated;

create or replace function public.close_seasons_for_day(p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if extract(dow from p_day)::int = 5 then
    perform public.close_season('week', p_day);
  end if;
  if p_day = (
    date_trunc('month', p_day) + interval '1 month - 1 day'
  )::date then
    perform public.close_season('month', p_day);
  end if;
end;
$fn$;

revoke all on function public.close_seasons_for_day(date)
  from public, anon, authenticated;

-- ===========================================================================
-- 4. Ranking values, board, own position, season clock and snapshots
-- ===========================================================================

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
      from public.global_points_days g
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
      from public.global_points_days g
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
      from public.global_points_days g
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
      from public.global_points_days g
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

drop function if exists public.get_ranking_board(text, text, integer, integer, date);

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
  prev_day date := d - 1;
  use_prev boolean;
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
  use_prev := case
    when per = 'all_time' then true
    else prev_day >= bounds.start_day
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
    case
      when use_prev then
        coalesce((
          select rp.place from public.ranking_places rp
          where rp.day = prev_day
            and rp.classification = p_classification
            and rp.period = per
            and rp.user_id = r.user_id
        ), r.place) - r.place
      else 0
    end::int as movement,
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
  is 'The app-wide ranking board for a classification (pages, points, khatmahs, streak, invitations) and fixed season (weekly Sat-Fri, monthly, all_time), with movement since yesterday from ranking_places.';

revoke all on function public.get_ranking_board(text, text, integer, integer, date)
  from public, anon;
grant execute on function public.get_ranking_board(text, text, integer, integer, date)
  to authenticated;

create or replace function public.my_ranking_position(
  p_classification text,
  p_period text default 'weekly',
  p_day date default null
)
returns table (
  place integer,
  value bigint,
  participants integer,
  active_days integer,
  pages bigint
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

  return query
  with vals as (
    select * from public.ranking_values(d, p_classification, per)
  ),
  ranked as (
    select
      v.*,
      rank() over (
        order by v.value desc, v.active_days desc, v.pages desc
      )::int as place
    from vals v
    where v.value > 0
  ),
  total as (
    select count(*)::int as participants from ranked
  ),
  mine as (
    select r.* from ranked r where r.user_id = me
  )
  select
    coalesce((select m.place from mine m), (select t.participants from total t) + 1),
    coalesce((select m.value from mine m), 0::bigint),
    (select t.participants from total t),
    coalesce((select m.active_days from mine m), 0),
    coalesce((select m.pages from mine m), 0::bigint);
end;
$fn$;

revoke all on function public.my_ranking_position(text, text, date)
  from public, anon;
grant execute on function public.my_ranking_position(text, text, date)
  to authenticated;

create or replace function public.ranking_season_clock(
  p_period text default 'weekly',
  p_day date default null
)
returns table (
  server_now timestamptz,
  season_start date,
  season_end date,
  season_end_at timestamptz,
  days_left integer
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  d date := coalesce(p_day, (now() at time zone 'Asia/Damascus')::date);
  bounds record;
  end_at timestamptz;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_period not in ('weekly', 'monthly', 'all_time') then
    raise exception 'invalid_period' using errcode = '22023';
  end if;
  if p_period = 'all_time' then
    return query select now(), null::date, null::date, null::timestamptz, 0;
    return;
  end if;
  select * into bounds from public.season_bounds(p_period, d);
  end_at := ((bounds.end_day + 1)::timestamp) at time zone 'Asia/Damascus';
  return query
  select now(), bounds.start_day, bounds.end_day, end_at,
         (bounds.end_day - d)::int;
end;
$fn$;

revoke all on function public.ranking_season_clock(text, date)
  from public, anon;
grant execute on function public.ranking_season_clock(text, date)
  to authenticated;

-- End-of-day place snapshot for the movement arrows. Called by the midnight
-- job after that day is finalized.
create or replace function public.snapshot_ranking_places(p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  c text;
  per text;
begin
  foreach c in array array[
    'pages', 'points', 'khatmahs', 'streak', 'invitations'
  ] loop
    foreach per in array array['weekly', 'monthly', 'all_time'] loop
      if c = 'streak' and per <> 'all_time' then
        continue;
      end if;
      delete from public.ranking_places rp
      where rp.day = p_day and rp.classification = c and rp.period = per;
      insert into public.ranking_places (
        day, classification, period, user_id, place
      )
      select p_day, c, per, x.user_id, x.place
      from (
        select
          v.user_id,
          rank() over (
            order by v.value desc, v.active_days desc, v.pages desc
          )::int as place
        from public.ranking_values(p_day, c, per) v
        where v.value > 0
      ) x
      on conflict (day, classification, period, user_id) do nothing;
    end loop;
  end loop;
end;
$fn$;

revoke all on function public.snapshot_ranking_places(date)
  from public, anon, authenticated;

-- ===========================================================================
-- 5. Real-history backfill for badges and past seasons (points untouched)
-- ===========================================================================

-- Extra pages from completed bids for old days, where the new column is empty.
with old_bids as (
  select b.user_id, b.day, sum(b.extra_pages)::int as extra_pages
  from public.bids b
  where b.status = 'completed'
  group by b.user_id, b.day
)
update public.global_points_days g
set extra_pages = old_bids.extra_pages
from old_bids
where g.user_id = old_bids.user_id and g.day = old_bids.day
  and g.extra_pages = 0;

-- Best (longest) historical run of consecutive completed days per member.
with completed_days as (
  select distinct
    a.user_id,
    a.assignment_date as d
  from public.daily_assignments a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
  where a.status = 'completed'
),
runs as (
  select
    cd.user_id,
    cd.d,
    (cd.d - row_number() over (
      partition by cd.user_id order by cd.d
    )::int) as grp
  from completed_days cd
),
lengths as (
  select user_id, max(cnt)::int as best
  from (
    select user_id, grp, count(*)::int as cnt
    from runs
    group by user_id, grp
  ) x
  group by user_id
)
update public.global_totals gt
set best_streak = greatest(gt.best_streak, l.best)
from lengths l
where gt.user_id = l.user_id;

-- Past seasons: reconstruct standings only where real daily rows exist. No
-- weekly bonus is booked for past weeks (past days are never rescored); only
-- the badges and counters are backfilled, with one collapsed celebration.
do $past$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  r record;
  bounds record;
  row_c record;
  u record;
  w_start date;
begin
  -- Perfect weeks (7/7 completed days) from assignment history.
  for w_start in
    select distinct public.week_start_of(a.assignment_date)
    from public.daily_assignments a
    where a.status = 'completed'
      and public.week_start_of(a.assignment_date) + 6 < today
  loop
    for u in
      select a.user_id
      from public.daily_assignments a
      join public.group_members m
        on m.group_id = a.group_id and m.user_id = a.user_id
       and not m.is_banned
      where a.assignment_date between w_start and w_start + 6
        and a.status = 'completed'
      group by a.user_id
      having count(distinct a.assignment_date) = 7
    loop
      perform public.award_badge(
        u.user_id, 'perfect_week',
        public.badge_reason('perfect_week'),
        'backfill:perfect_week:' || u.user_id, 1
      );
    end loop;
    insert into public.season_closures (kind, season_key, start_day, end_day)
    values ('week', 'w:' || w_start::text, w_start, w_start + 6)
    on conflict (kind, season_key) do nothing;
  end loop;

  -- Weekly standings from stored daily totals.
  for bounds in
    select distinct
      public.week_start_of(g.day) as start_day,
      (public.week_start_of(g.day) + 6)::date as end_day,
      'w:' || public.week_start_of(g.day)::text as season_key
    from public.global_points_days g
    where g.points > 0
      and public.week_start_of(g.day) + 6 < today
  loop
    for row_c in
      select * from public.season_standings(bounds.start_day, bounds.end_day)
      where place <= 10
    loop
      if row_c.place = 1 then
        perform public.award_badge(
          row_c.user_id, 'champion_week',
          public.badge_reason('champion_week'),
          'backfill:champion_week:' || row_c.user_id, 1
        );
      end if;
      if row_c.place <= 3 then
        perform public.award_badge(
          row_c.user_id, 'top_three',
          public.badge_reason('top_three'),
          'backfill:top_three:' || row_c.user_id, 1
        );
      end if;
      perform public.award_badge(
        row_c.user_id, 'top_ten',
        public.badge_reason('top_ten'),
        'backfill:top_ten:' || row_c.user_id, 1
      );
    end loop;
    insert into public.season_closures (kind, season_key, start_day, end_day)
    values ('week', bounds.season_key, bounds.start_day, bounds.end_day)
    on conflict (kind, season_key) do nothing;
  end loop;

  -- Monthly standings from stored daily totals.
  for bounds in
    select distinct
      date_trunc('month', g.day)::date as start_day,
      (date_trunc('month', g.day) + interval '1 month - 1 day')::date
        as end_day,
      'm:' || to_char(g.day, 'YYYY-MM') as season_key
    from public.global_points_days g
    where g.points > 0
      and (date_trunc('month', g.day) + interval '1 month - 1 day')::date
          < today
  loop
    for row_c in
      select * from public.season_standings(bounds.start_day, bounds.end_day)
      where place <= 10
    loop
      if row_c.place = 1 then
        perform public.award_badge(
          row_c.user_id, 'champion_month',
          public.badge_reason('champion_month'),
          'backfill:champion_month:' || row_c.user_id, 1
        );
      end if;
      if row_c.place <= 3 then
        perform public.award_badge(
          row_c.user_id, 'top_three',
          public.badge_reason('top_three'),
          'backfill:top_three:' || row_c.user_id, 1
        );
      end if;
      perform public.award_badge(
        row_c.user_id, 'top_ten',
        public.badge_reason('top_ten'),
        'backfill:top_ten:' || row_c.user_id, 1
      );
    end loop;
    insert into public.season_closures (kind, season_key, start_day, end_day)
    values ('month', bounds.season_key, bounds.start_day, bounds.end_day)
    on conflict (kind, season_key) do nothing;
  end loop;
end;
$past$;

-- One-time achievements and the current all-time leader for everyone.
do $evaluate$
declare
  p record;
begin
  for p in select id from public.profiles loop
    perform public.evaluate_user_badges(p.id);
  end loop;
end;
$evaluate$;

select public.evaluate_leader_badge();

-- ===========================================================================
-- 6. The midnight job closes seasons and snapshots places
-- ===========================================================================

create or replace function public.run_midnight_job()
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (now() at time zone 'Asia/Damascus')::date;
  yday date := today - 1;
  last date;
  d date;
  g uuid;
  u uuid;
  processed integer := 0;
begin
  select last_day into last from public.job_state where job = 'midnight';
  d := coalesce(last + 1, yday);

  while d <= yday loop
    for g in
      select id from public.groups
      where status = 'active'
        and (created_at at time zone 'Asia/Damascus')::date <= d
    loop
      perform public.finalize_group_day(g, d);
    end loop;
    perform public.close_seasons_for_day(d);
    perform public.snapshot_ranking_places(d);
    perform public.refresh_daily_stats(d);
    perform public.record_daily_usage(d);
    perform public.check_usage_thresholds(d);
    processed := processed + 1;
    d := d + 1;
  end loop;

  for g in select id from public.groups where status = 'active' loop
    perform public.recompute_streaks(g);
  end loop;

  for u in
    select distinct m.user_id from public.group_members m
    where not m.is_banned
  loop
    perform public.sync_global_totals_counters(u);
    perform public.evaluate_user_badges(u);
  end loop;
  perform public.evaluate_leader_badge();

  perform public.notify_streak_milestones(yday);

  if extract(dow from today) = 0 then
    perform public.notify_weekly_summaries(yday);
  end if;

  insert into public.job_state (job, last_day, updated_at)
  values ('midnight', greatest(coalesce(last, yday), yday), now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  if exists (
    select 1 from public.notifications_log where status = 'pending'
  ) then
    perform public.poke_notifier();
  end if;

  return processed;
end;
$fn$;

revoke all on function public.run_midnight_job() from public;
