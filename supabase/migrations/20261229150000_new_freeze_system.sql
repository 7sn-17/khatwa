-- New streak freeze system (owner, 2026-12-29).
--
-- Freezes are earned by actual commitment days, not bought with points:
--   7, 14, 21, 28, then 42, 63, 95, 142, 213, 320... (1.5x after the 4th).
-- A member's current streak cycle tracks commitment days, earned total,
-- cycle earned (difficulty index), available stock and whether the streak is
-- currently frozen. Using a freeze lowers available only; an unprotected
-- absence resets the cycle. A missed/protected day deducts 10 points, never
-- below zero, and a freeze is consumed automatically at midnight.

alter table public.user_progress
  add column if not exists freeze_available integer not null default 0
    check (freeze_available >= 0),
  add column if not exists freeze_earned_total integer not null default 0
    check (freeze_earned_total >= 0),
  add column if not exists freeze_cycle_earned integer not null default 0
    check (freeze_cycle_earned >= 0),
  add column if not exists streak_frozen boolean not null default false;

-- When the personal streak is zero (unprotected break or admin reset), the
-- current freeze cycle's difficulty/progress resets with it. Lifetime earned
-- freezes and available stock are not erased by a difficulty reset.
create or replace function public.user_progress_reset_freeze_cycle()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $fn$
begin
  if new.personal_streak = 0 and new.freeze_cycle_earned is distinct from 0 then
    new.freeze_cycle_earned := 0;
  end if;
  return new;
end;
$fn$;

revoke all on function public.user_progress_reset_freeze_cycle()
  from public, anon, authenticated;

drop trigger if exists user_progress_reset_freeze_cycle_trg on public.user_progress;
create trigger user_progress_reset_freeze_cycle_trg
  before update of personal_streak on public.user_progress
  for each row execute function public.user_progress_reset_freeze_cycle();

-- Required commitment days for freeze number p_number, matching the owner's
-- table through #10 and continuing at 1.5x rounded to the nearest day.
create or replace function public.freeze_requirement_days(p_number integer)
returns integer
language plpgsql
immutable
set search_path = ''
as $fn$
declare
  reqs integer[] := array[7, 14, 21, 28, 42, 63, 95, 142, 213, 320];
  n integer;
  i integer;
begin
  if p_number is null or p_number <= 0 then
    return 0;
  end if;
  if p_number <= array_length(reqs, 1) then
    return reqs[p_number];
  end if;
  n := reqs[array_length(reqs, 1)];
  for i in 11..p_number loop
    n := round((n * 1.5)::numeric)::integer;
  end loop;
  return n;
end;
$fn$;

revoke all on function public.freeze_requirement_days(integer)
  from public, anon, authenticated;

create or replace function public.freeze_cumulative_days(p_number integer)
returns integer
language plpgsql
immutable
set search_path = ''
as $fn$
declare
  total integer := 0;
  i integer;
begin
  if p_number is null or p_number <= 0 then
    return 0;
  end if;
  for i in 1..p_number loop
    total := total + public.freeze_requirement_days(i);
  end loop;
  return total;
end;
$fn$;

revoke all on function public.freeze_cumulative_days(integer)
  from public, anon, authenticated;

-- Existing state is seeded from the current personal streak and old active
-- freezes, so no member loses a purchased freeze and real past commitment
-- days count toward the new schedule.
do $seed$
declare
  r record;
  n integer;
  old_active integer;
  old_all integer;
  latest text;
begin
  for r in select user_id, personal_streak from public.user_progress loop
    n := 0;
    while public.freeze_cumulative_days(n + 1) <= r.personal_streak loop
      n := n + 1;
    end loop;
    select count(*) filter (where f.status = 'active')::int, count(*)::int
      into old_active, old_all
    from public.freezes f where f.user_id = r.user_id;
    select a.status into latest
    from public.daily_assignments a
    where a.user_id = r.user_id
    order by a.assignment_date desc, a.id desc
    limit 1;
    update public.user_progress
    set freeze_cycle_earned = n,
        freeze_available = n + coalesce(old_active, 0),
        freeze_earned_total = n + coalesce(old_all, 0),
        streak_frozen = coalesce(latest = 'frozen', false)
    where user_id = r.user_id;
  end loop;
end;
$seed$;

-- Absence penalty: 10 points per missed/protected day, from the available
-- balance down to zero (never debt), booked as a durable adjustment so every
-- totals/ranking/source read sees it immediately.
create or replace function public.apply_absence_penalty(
  p_user uuid,
  p_day date,
  p_amount integer default 10
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  existing_amount integer := 0;
  bal integer := 0;
  deduct integer := 0;
begin
  if p_user is null or p_day is null then
    return 0;
  end if;
  select coalesce(sum(-a.points_delta), 0)::int into existing_amount
  from public.member_adjustments a
  where a.user_id = p_user and a.day = p_day
    and a.reason = 'absence_penalty' and a.points_delta < 0;
  if existing_amount > 0 then
    return existing_amount;
  end if;

  select greatest(public.user_points_balance(p_user), 0) into bal;
  deduct := least(greatest(coalesce(p_amount, 0), 0), bal);
  if deduct > 0 then
    insert into public.member_adjustments (
      user_id, day, points_delta, pages_delta, reason, created_by
    )
    values (p_user, p_day, -deduct, 0, 'absence_penalty', null);
    perform public.refresh_global_total_for(p_user);
  end if;
  return deduct;
end;
$fn$;

revoke all on function public.apply_absence_penalty(uuid, date, integer)
  from public, anon, authenticated;

create or replace function public.clear_absence_penalty(p_user uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  delete from public.member_adjustments a
  where a.user_id = p_user and a.day = p_day
    and a.reason = 'absence_penalty';
  if found then
    perform public.refresh_global_total_for(p_user);
  end if;
end;
$fn$;

revoke all on function public.clear_absence_penalty(uuid, date)
  from public, anon, authenticated;

-- A late offline finish repairs a missed day: remove its absence penalty.
create or replace function public.on_assignment_absence_cleared()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if new.status = 'completed' and old.status is distinct from 'completed' then
    perform public.clear_absence_penalty(new.user_id, new.assignment_date);
  end if;
  return null;
end;
$fn$;

revoke all on function public.on_assignment_absence_cleared()
  from public, anon, authenticated;

drop trigger if exists daily_assignments_absence_cleared on public.daily_assignments;
create trigger daily_assignments_absence_cleared
  after update of status on public.daily_assignments
  for each row execute function public.on_assignment_absence_cleared();

-- Midnight absence settlement: pending assignments become frozen (one freeze
-- consumed) or missed, with the same 10-point deduction either way.
create or replace function public.settle_pending_absences(
  p_group uuid,
  p_day date
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  rec record;
  up public.user_progress;
  deduct integer;
begin
  for rec in
    select a.id, a.user_id
    from public.daily_assignments a
    join public.group_members m
      on m.group_id = a.group_id and m.user_id = a.user_id
    where a.group_id = p_group
      and a.assignment_date = p_day
      and a.status = 'pending'
      and not m.is_banned
    order by a.user_id
  loop
    select * into up from public.ensure_user_progress(rec.user_id);
    if up.freeze_available > 0 then
      update public.user_progress
      set freeze_available = freeze_available - 1,
          streak_frozen = true,
          updated_at = now()
      where user_id = rec.user_id;
      update public.daily_assignments
      set status = 'frozen'
      where id = rec.id and status = 'pending';
      deduct := public.apply_absence_penalty(rec.user_id, p_day);
      perform public.enqueue_notification(
        rec.user_id,
        null,
        'freeze_used',
        'freeze_used:' || rec.user_id || ':' || p_day,
        jsonb_build_object(
          'penalty', deduct,
          'remaining', greatest(up.freeze_available - 1, 0),
          'day', p_day
        ),
        p_day
      );
    else
      update public.daily_assignments
      set status = 'missed'
      where id = rec.id and status = 'pending';
      update public.user_progress
      set streak_frozen = false,
          freeze_cycle_earned = 0,
          updated_at = now()
      where user_id = rec.user_id;
      deduct := public.apply_absence_penalty(rec.user_id, p_day);
    end if;
  end loop;
end;
$fn$;

revoke all on function public.settle_pending_absences(uuid, date)
  from public, anon, authenticated;

-- A freeze is earned on completed days, never bought with points. The
-- previous points-based enqueue is kept as a no-op for old callers.
create or replace function public.enqueue_freeze_available(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  return;
end;
$fn$;

revoke all on function public.enqueue_freeze_available(uuid)
  from public, anon, authenticated;

-- Notification types for the new freeze lifecycle.
alter table public.notifications_log
  drop constraint if exists notifications_log_type_check;
alter table public.notifications_log
  add constraint notifications_log_type_check
  check (type = any (array[
    'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
    'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
    'member_joined', 'member_left', 'member_kicked', 'member_banned',
    'report_received', 'join_requested', 'join_approved', 'join_rejected',
    'khatmah_approaching', 'khatmah_finished', 'member_limit_approved',
    'member_limit_request_rejected', 'member_warning', 'group_announcement',
    'app_warning', 'weekly_summary', 'achievement', 'app_announcement',
    'app_broadcast_push', 'group_deleted', 'referral_joined',
    'admin_new_suggestion', 'suggestion_like', 'suggestion_admin_reply',
    'penalty', 'streak_broken', 'group_broken', 'verification_badge',
    'admin_transferred', 'group_migrated', 'freeze_earned', 'freeze_used'
  ]));

-- Freeze lifecycle notices follow the existing «السلسلة» switch.
create or replace function public.notification_pref_kind(p_type text)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select case
    when p_type = 'nudge' then 'encouragement'
    when p_type in ('friend_bid', 'winner') then 'bidding'
    when p_type = 'friend_finished' then 'friend_finished'
    when p_type in ('khatmah_approaching', 'khatmah_finished') then 'khatmah'
    when p_type in (
      'group_frozen', 'group_broken', 'freeze_available', 'achievement',
      'weekly_summary', 'streak_broken', 'freeze_earned', 'freeze_used'
    ) then 'streak'
    when p_type in (
      'referral_joined', 'member_joined', 'member_left', 'member_kicked',
      'member_banned', 'join_requested', 'join_approved', 'join_rejected',
      'member_limit_approved', 'member_limit_request_rejected',
      'member_warning', 'group_announcement', 'app_warning',
      'app_announcement', 'app_broadcast_push', 'group_deleted',
      'report_received'
    ) then null
    else null
  end;
$fn$;

revoke all on function public.notification_pref_kind(text)
  from public, anon, authenticated;
grant execute on function public.notification_pref_kind(text)
  to authenticated;

-- The old points-based RPCs stay for older installed builds, but the new
-- client never calls them; my_freeze keeps the old columns and adds the new
-- state columns the app reads.
drop function if exists public.my_freeze();
create function public.my_freeze()
returns table (
  balance integer,
  price integer,
  active_freezes integer,
  used_this_month boolean,
  can_buy boolean,
  freezes_available integer,
  freezes_earned_total integer,
  freezes_cycle_earned integer,
  commitment_days integer,
  streak_frozen boolean,
  next_freeze_number integer,
  next_required_days integer,
  next_remaining_days integer,
  previous_required_days integer
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  month_start date := date_trunc('month', (now() at time zone 'Asia/Damascus')::date)::date;
  price integer := public.freeze_price();
  bal integer;
  up public.user_progress;
  next_no integer;
  target integer;
  previous integer;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  bal := public.user_points_balance(me);
  select * into up from public.user_progress where user_id = me;
  next_no := coalesce(up.freeze_cycle_earned, 0) + 1;
  target := public.freeze_cumulative_days(next_no);
  previous := public.freeze_cumulative_days(next_no - 1);
  return query
  select
    bal,
    price,
    (select count(*) from public.freezes f
      where f.user_id = me and f.status = 'active')::int,
    exists (select 1 from public.freezes f
            where f.user_id = me and f.period = month_start),
    bal >= price
      and not exists (select 1 from public.freezes f
                      where f.user_id = me and f.period = month_start),
    coalesce(up.freeze_available, 0),
    coalesce(up.freeze_earned_total, 0),
    coalesce(up.freeze_cycle_earned, 0),
    coalesce(up.personal_streak, 0),
    coalesce(up.streak_frozen, false),
    next_no,
    target,
    greatest(target - coalesce(up.personal_streak, 0), 0),
    previous;
end;
$fn$;

revoke all on function public.my_freeze() from public, anon;
grant execute on function public.my_freeze() to authenticated;

-- Replace finalize_group_day: 70% group rule + automatic freeze settlement.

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
  group_name text;
  old_group_streak integer := 0;
  participants integer;
  completed_count integer;
  missed_count integer;
  succeeded boolean := false;
  broke boolean := false;
  winner uuid;
  winner_name text;
  winner_points integer;
  winner_pages integer;
  winner_at timestamptz;
begin
  select
    (g.created_at at time zone 'Asia/Damascus')::date,
    g.name,
    coalesce(g.group_streak, 0)
  into created_day, group_name, old_group_streak
  from public.groups g where g.id = p_group;
  if created_day is null or created_day > p_day then
    return;  -- the group did not exist yet that day
  end if;

  select exists (
    select 1 from public.group_day_results r
    where r.group_id = p_group and r.day = p_day
  ) into existed;

  -- No grace period: pending assignments are settled at midnight. A member
  -- with an available freeze consumes one automatically and the day becomes
  -- frozen (protected); otherwise it becomes missed. Both deduct 10 points.
  perform public.settle_pending_absences(p_group, p_day);

  -- An unfinished bid simply goes away, with no punishment (§10.3).
  update public.bids
    set status = 'failed', updated_at = now()
    where group_id = p_group and day = p_day and status = 'active';

  -- Participants: members who were expected to read that day (people who left
  -- no longer count — PRD §6.6).
  select
    count(*),
    count(*) filter (where a.status = 'completed'),
    count(*) filter (where a.status = 'missed')
  into participants, completed_count, missed_count
  from public.daily_assignments a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.group_id = p_group
    and a.assignment_date = p_day
    and not m.is_banned;

  -- Group streak rule (owner, 2026-12-29): a day succeeds when at least
  -- 70% of the expected members completed their wird. It no longer depends
  -- on one member's miss or a personal freeze.
  if participants > 0 then
    if completed_count * 100 >= participants * 70 then
      succeeded := true;
    else
      broke := true;
    end if;
  end if;

  insert into public.group_day_results (
    group_id, day, member_count, missed_count, succeeded, froze, broken,
    finalized_at
  )
  values (
    p_group, p_day, participants, missed_count, succeeded, false, broke,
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
  if not existed and p_advance_pointer and participants > 0 then
    update public.groups g
      set current_group_page = least(
        greatest(
          g.current_group_page,
          coalesce(
            (
              select max(a.due_end_page)
              from public.daily_assignments a
              where a.group_id = g.id and a.assignment_date = p_day
            ),
            g.current_group_page
          )
        ),
        604
      )
      where g.id = p_group and g.status = 'active';
  end if;

  -- Settle the day's points before announcing a winner.
  perform public.recompute_day_points(p_group, p_day);

  -- Re-finalizing (a late offline finish) may change the winner or the streak
  -- outcome, so unsent announcements are rebuilt from the settled facts.
  delete from public.notifications_log
  where group_id = p_group
    and day = p_day
    and type in ('winner', 'group_frozen', 'group_broken')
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
      and public.notification_allowed(m.user_id, 'winner')
    on conflict (dedupe_key) do nothing;
  end if;

  -- A broken group streak is announced only when there was a streak to break;
  -- a group that was already at zero is not scolded every night.
  if broke and old_group_streak > 0 then
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'group_broken',
      'group_broken:' || p_group || ':' || p_day || ':' || m.user_id,
      p_day,
      jsonb_build_object('group', group_name, 'days', old_group_streak)
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
      and public.notification_allowed(m.user_id, 'group_broken')
    on conflict (dedupe_key) do nothing;
  end if;

  -- The night the schedule reaches page 604 the khatmah is closed (§7.1).
  perform public.settle_khatmah(p_group, p_day);
end;
$fn$;

revoke all on function public.finalize_group_day(uuid, date, boolean)
  from public, anon, authenticated;


-- Recompute the personal streak and the new freeze progression together.
create or replace function public.recompute_user_streak(p_user uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  last_missed date;
  last_done date;
  latest_status text;
  streak_value integer := 0;
  up public.user_progress;
  cycle_earned integer;
  available integer;
  earned_total integer;
  next_target integer;
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  if p_user is null then
    return 0;
  end if;
  select max(a.assignment_date) into last_missed
  from public.daily_assignments a
  where a.user_id = p_user and a.status = 'missed';
  select max(a.assignment_date) into last_done
  from public.daily_assignments a
  where a.user_id = p_user and a.status = 'completed';
  select count(distinct a.assignment_date)::int into streak_value
  from public.daily_assignments a
  where a.user_id = p_user
    and a.status = 'completed'
    and a.assignment_date > coalesce(last_missed, '0001-01-01'::date);

  select a.status into latest_status
  from public.daily_assignments a
  where a.user_id = p_user
  order by a.assignment_date desc, a.id desc
  limit 1;

  select * into up from public.ensure_user_progress(p_user);
  cycle_earned := coalesce(up.freeze_cycle_earned, 0);
  available := coalesce(up.freeze_available, 0);
  earned_total := coalesce(up.freeze_earned_total, 0);
  if streak_value = 0 then
    cycle_earned := 0;
  end if;

  while streak_value >= public.freeze_cumulative_days(cycle_earned + 1) loop
    cycle_earned := cycle_earned + 1;
    available := available + 1;
    earned_total := earned_total + 1;
    next_target := public.freeze_cumulative_days(cycle_earned);
    perform public.enqueue_notification(
      p_user,
      null,
      'freeze_earned',
      'freeze_earned:' || p_user || ':' || earned_total,
      jsonb_build_object(
        'number', cycle_earned,
        'days', streak_value,
        'required', next_target,
        'available', available
      ),
      today
    );
  end loop;

  insert into public.user_progress (
    user_id, personal_streak, last_completed_day,
    freeze_cycle_earned, freeze_available, freeze_earned_total,
    streak_frozen, updated_at
  )
  values (
    p_user, streak_value, last_done, cycle_earned, available, earned_total,
    coalesce(latest_status = 'frozen', false), now()
  )
  on conflict (user_id) do update
    set personal_streak = excluded.personal_streak,
        last_completed_day = excluded.last_completed_day,
        freeze_cycle_earned = excluded.freeze_cycle_earned,
        freeze_available = excluded.freeze_available,
        freeze_earned_total = excluded.freeze_earned_total,
        streak_frozen = excluded.streak_frozen,
        updated_at = now();

  update public.group_members
    set personal_streak = streak_value
    where user_id = p_user;
  update public.streaks
    set personal_streak = streak_value,
        last_personal_completed_date = last_done,
        updated_at = now()
    where user_id = p_user;
  return streak_value;
end;
$fn$;

revoke all on function public.recompute_user_streak(uuid)
  from public, anon, authenticated;

-- Roster rows carry the visual frozen-streak flag.
drop function if exists public.group_members_list(uuid);
create or replace function public.group_members_list(p_group uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role text,
  is_banned boolean,
  joined_at timestamp with time zone,
  personal_streak integer,
  streak_frozen boolean,
  is_me boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare admin boolean;
begin
  if not public.is_group_member(p_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  admin := public.is_group_admin(p_group);
  return query
  select m.user_id, p.display_name, p.avatar_url, m.role, m.is_banned,
         m.joined_at, m.personal_streak,
         coalesce(up.streak_frozen, false), m.user_id = auth.uid()
  from public.group_members m
  join public.profiles p on p.id = m.user_id
  left join public.user_progress up on up.user_id = m.user_id
  where m.group_id = p_group and (admin or not m.is_banned)
  order by
    (case m.role when 'owner' then 0 when 'admin' then 1 else 2 end),
    m.is_banned, m.joined_at asc;
end;
$fn$;
revoke all on function public.group_members_list(uuid) from public, anon;
grant execute on function public.group_members_list(uuid) to authenticated;

-- Day view carries the per-member frozen-streak flag.
drop function if exists public.group_day_view(uuid);
create or replace function public.group_day_view(p_group uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role text,
  personal_streak integer,
  streak_frozen boolean,
  group_streak integer,
  has_assignment boolean,
  status text,
  start_page integer,
  end_page integer,
  group_froze_on date,
  finished_at text,
  nudges_today integer,
  can_nudge boolean
)
language sql
stable
security definer
set search_path = ''
as $fn$
  select
    m.user_id,
    p.display_name,
    p.avatar_url,
    m.role,
    m.personal_streak,
    coalesce(up.streak_frozen, false),
    g.group_streak,
    a.id is not null as has_assignment,
    a.status,
    a.start_page,
    a.end_page,
    (
      select max(r.day) from public.group_day_results r
      where r.group_id = p_group and r.froze
    ) as group_froze_on,
    to_char(a.completed_at at time zone 'Asia/Damascus', 'HH24:MI')
      as finished_at,
    (
      select count(*) from public.notifications_log n
      where n.type = 'nudge'
        and n.group_id = p_group
        and n.user_id = m.user_id
        and n.day = (now() at time zone 'Asia/Damascus')::date
        and n.data ->> 'from_user' = auth.uid()::text
    )::int as nudges_today,
    public.notification_allowed(m.user_id, 'nudge') as can_nudge
  from public.group_members m
  join public.profiles p on p.id = m.user_id
  join public.groups g on g.id = m.group_id
  left join public.user_progress up on up.user_id = m.user_id
  left join public.daily_assignments a
    on a.group_id = m.group_id and a.user_id = m.user_id
   and a.assignment_date = (now() at time zone 'Asia/Damascus')::date
  where m.group_id = p_group
    and not m.is_banned
    and public.is_group_member(p_group)
  order by
    (case m.role when 'owner' then 0 when 'admin' then 1 else 2 end),
    m.joined_at;
$fn$;

revoke all on function public.group_day_view(uuid) from public, anon;
grant execute on function public.group_day_view(uuid) to authenticated;

comment on function public.group_day_view(uuid) is
  $c$
What a member's tab shows for one group today (PRD §8.3), plus nudges_today (how
many times the CALLER nudged that member today, Damascus day) and can_nudge (the
recipient's own «التشجيعات» switch, so the button can show before it is tapped
that this member is not taking encouragement). Roster order leads with the
owner, then the admins, then the members. SECURITY DEFINER, because the nudge
rows belong to the recipient and a member cannot read them under RLS; the WHERE
clause then requires public.is_group_member(p_group), so a non-member reads ZERO
rows rather than another group's roster. search_path is pinned to '' so the
definer context cannot be hijacked.
  $c$;

-- ---------------------------------------------------------------------------
-- 3. The wird is only announced to members who still owe it.
-- ---------------------------------------------------------------------------
drop function if exists public.enqueue_wird_notifications(date, boolean);

create or replace function public.enqueue_wird_notifications(
  p_day date,
  p_late boolean default false
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
begin
  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    a.user_id,
    a.group_id,
    'wird',
    'wird:' || p_day || ':' || a.group_id || ':' || a.user_id,
    p_day,
    jsonb_build_object(
      'start_page', a.start_page,
      'end_page', a.end_page,
      'group_name', g.name,
      'late', p_late
    )
  from public.daily_assignments a
  join public.groups g on g.id = a.group_id
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id and not m.is_banned
  where a.assignment_date = p_day
    -- The day being handed out, only to members who still owe it: a member who
    -- already finished (possible when the 06:00 run was missed and this is the
    -- catch-up) must not be told "your wird is ready".
    and a.status = 'pending'
    and g.status = 'active'
  on conflict (dedupe_key) do nothing;
  get diagnostics created = row_count;
  return created;
end;
$fn$;
revoke all on function public.group_day_view(uuid) from public, anon;
grant execute on function public.group_day_view(uuid) to authenticated;

drop function if exists public.admin_group_members(uuid);
create or replace function public.admin_group_members(p_group uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role text,
  personal_streak integer,
  streak_frozen boolean,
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
         coalesce(up.streak_frozen, false), m.is_banned, m.joined_at
  from public.group_members m
  join public.profiles p on p.id = m.user_id
  left join public.user_progress up on up.user_id = m.user_id
  where m.group_id = p_group
  order by
    (case m.role when 'owner' then 0 when 'admin' then 1 else 2 end),
    m.is_banned, m.joined_at;
end;
$fn$;
revoke all on function public.admin_group_members(uuid) from public, anon;
grant execute on function public.admin_group_members(uuid) to authenticated;

create or replace function public.member_profile_summary(
  p_group_id uuid default null,
  p_user_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  target uuid := coalesce(p_user_id, me);
  mine public.group_members;
  theirs public.group_members;
  totals public.global_totals;
  profile public.profiles;
  in_group boolean := false;
  is_self boolean;
  may_see boolean;
  shared jsonb := '[]'::jsonb;
  history jsonb := '[]'::jsonb;
  joined_at timestamptz;
  streak_value integer := 0;
  group_streak_value integer;
  streak_frozen_value boolean := false;
  rank_value integer := 1;
  member_group jsonb := null;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  is_self := target = me;

  if p_group_id is not null then
    select * into mine
    from public.group_members m
    where m.group_id = p_group_id and m.user_id = me;
    if mine.user_id is null then
      raise exception 'forbidden' using errcode = '42501';
    end if;

    select * into theirs
    from public.group_members m
    where m.group_id = p_group_id and m.user_id = target;
    in_group := theirs.user_id is not null;
    group_streak_value := (
      select g.group_streak from public.groups g where g.id = p_group_id
    );
  end if;

  select * into profile from public.profiles p where p.id = target;
  if profile.id is null then
    raise exception 'user_not_found' using errcode = 'P0001';
  end if;

  select * into totals from public.global_totals t where t.user_id = target;

  joined_at := case
    when in_group then theirs.joined_at
    else profile.created_at
  end;
  streak_value := case
    when in_group then coalesce(theirs.personal_streak, 0)
    else coalesce(totals.streak, 0)
  end;
  select coalesce(up.streak_frozen, false) into streak_frozen_value
  from public.user_progress up where up.user_id = target;

  select count(*)::int + 1 into rank_value
  from public.global_totals o
  where not exists (
      select 1 from public.blocked_users b where b.user_id = o.user_id
    )
    and (
      o.points > coalesce(totals.points, 0)
      or (
        o.points = coalesce(totals.points, 0)
        and (
          o.active_days > coalesce(totals.active_days, 0)
          or (
            o.active_days = coalesce(totals.active_days, 0)
            and o.pages > coalesce(totals.pages, 0)
          )
        )
      )
    );

  if not is_self then
    select coalesce(jsonb_agg(row order by row ->> 'name'), '[]'::jsonb)
      into shared
    from (
      select jsonb_build_object(
               'id', g.id,
               'name', g.name,
               'cover', g.cover,
               'icon_name', g.icon_name,
               'picture_url', g.picture_url,
               'member_count', g.member_count
             ) as row
      from public.groups g
      join public.group_members a on a.group_id = g.id and a.user_id = me
      join public.group_members b on b.group_id = g.id and b.user_id = target
      order by g.created_at desc, g.id
      limit 5
    ) s;
  end if;

  -- Kept in the server shape for existing admin/security contracts; the V2
  -- profile screen simply does not draw a sanctions section.
  may_see := is_self
             or public.is_app_admin(me)
             or (p_group_id is not null
                 and in_group
                 and public.is_group_admin(p_group_id));
  if may_see then
    select coalesce(jsonb_agg(row), '[]'::jsonb)
      into history
    from (
      select jsonb_build_object(
               'id', p.id,
               'scope', p.scope,
               'group_id', p.group_id,
               'group_name', g.name,
               'type', p.type,
               'reason', p.reason,
               'params', p.params,
               'starts_at', p.starts_at,
               'ends_at', p.ends_at,
               'active', p.active,
               'expired', (p.ends_at is not null and p.ends_at <= now()),
               'lifted_at', p.lifted_at,
               'lift_reason', p.lift_reason,
               'created_at', p.created_at
             ) as row
      from public.penalties p
      left join public.groups g on g.id = p.group_id
      where p.target_id = target
        and (is_self or p_group_id is null or p.group_id = p_group_id)
      order by p.created_at desc
      limit 50
    ) h;
  end if;

  -- The app-admin profile shows the member's active group. This is an
  -- application-administration fact only; the member's own profile does not
  -- receive it, so the Group row never appears for ordinary members.
  if public.is_app_admin(me) then
    select jsonb_build_object(
             'id', g.id, 'name', g.name, 'cover', g.cover,
             'icon_name', g.icon_name, 'picture_url', g.picture_url,
             'member_count', g.member_count, 'role', m.role,
             'joined_at', m.joined_at)
      into member_group
    from public.group_members m
    join public.groups g on g.id = m.group_id
    where m.user_id = target and not m.is_banned and g.status = 'active'
    order by m.joined_at asc, g.id
    limit 1;
  end if;

  return jsonb_build_object(
    'user_id', target,
    'display_name', profile.display_name,
    'avatar_url', profile.avatar_url,
    'is_self', is_self,
    'group_id', p_group_id,
    'in_group', in_group,
    'role', case when in_group then theirs.role else null end,
    'joined_at', joined_at,
    'personal_streak', streak_value,
    'streak_frozen', coalesce(streak_frozen_value, false),
    'group_streak', group_streak_value,
    'points_total', coalesce(totals.points, 0),
    'pages_total', coalesce(totals.pages, 0),
    'khatmahs_done', coalesce(totals.khatmahs, 0),
    'rank', rank_value,
    'week', public.member_week_strip(target, p_group_id),
    'badges', public.member_earned_badges(target),
    'capabilities', jsonb_build_object(
      'is_self', is_self,
      'can_nudge', (not is_self) and in_group
                   and not mine.is_banned and not theirs.is_banned,
      'can_report', (not is_self) and in_group and not mine.is_banned,
      'can_view_penalties', may_see
    ),
    'penalties', history,
    'shared_groups', shared,
    'member_group', member_group,
    'server_now', now()
  );
end;
$fn$;
revoke all on function public.member_profile_summary(uuid, uuid) from public, anon;
grant execute on function public.member_profile_summary(uuid, uuid) to authenticated;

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
  streak_frozen boolean,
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
      dense_rank() over (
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
    coalesce(up.streak_frozen, false) as streak_frozen,
    r.user_id = me as is_me
  from ranked r
  join public.profiles p on p.id = r.user_id
  left join public.user_progress up on up.user_id = r.user_id
  order by r.place, r.value desc, r.active_days desc, r.pages desc, r.user_id
  limit least(greatest(coalesce(p_limit, 100), 1), 200)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$fn$;
revoke all on function public.get_ranking_board(text, text, integer, integer, date) from public, anon;
grant execute on function public.get_ranking_board(text, text, integer, integer, date) to authenticated;
