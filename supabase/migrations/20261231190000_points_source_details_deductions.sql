-- Points-source redesign: reward/deduction detail reads, exact itemized totals
-- (including any legacy remainder), and immediate, deduped deduction notices.
--
-- Rewards detail: every full-week (encouragement) and khatmah (achievement)
-- reward once, plus any historical pre-ranking speed reward folded into
-- `reward_points` so the detail rows always sum to the displayed rewards row.
-- Deductions detail: every negative `member_adjustments` row with its true
-- cause (absence, freeze, or an admin adjustment) and date; applies to daily
-- and all-time periods.
--
-- Deduction notifications are written once per member_adjustments row with a
-- unique dedupe key; absence/freeze deductions ride the existing «السلسلة»
-- switch, while administrative deductions (no member switch owns them) are
-- always delivered as administrative notices. Both use the same outbox/FCM
-- path and inbox as every other notification; clearing a deduction (late
-- offline repair) removes its notice so it cannot outlive the charge.

drop function if exists public.my_points_sources_today();
create function public.my_points_sources_today()
returns table (
  wird integer, extra integer, adhkar integer, streak integer,
  rewards integer, total integer,
  morning integer, evening integer, sleep integer, after_prayer integer,
  waking integer, adhkar_other integer, weekly integer, invitations integer,
  adjustments integer, losses integer, backlog integer, legacy integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with me as (select auth.uid() as uid),
  today as (select (now() at time zone 'Asia/Damascus')::date as day),
  g as (
    select * from public.global_points_days x
    where x.user_id = (select uid from me)
      and x.day = (select day from today)
  ),
  adj as (
    select
      coalesce(sum(a.points_delta) filter (where a.points_delta > 0), 0)::int as pos,
      coalesce(sum(a.points_delta) filter (where a.points_delta < 0), 0)::int as neg
    from public.member_adjustments a
    where a.user_id = (select uid from me)
      and a.day = (select day from today)
  )
  select
    coalesce((select wird_points from g), 0),
    coalesce((select extra_points from g), 0),
    coalesce((select adhkar_points from g), 0),
    coalesce((select streak_points from g), 0),
    (coalesce((select reward_points + referral_points + backlog_points from g), 0)
      + (select pos + neg from adj)),
    (coalesce((select points from g), 0) + (select pos + neg from adj)),
    coalesce((select morning_points from g), 0),
    coalesce((select evening_points from g), 0),
    coalesce((select sleep_points from g), 0),
    coalesce((select after_prayer_points from g), 0),
    coalesce((select waking_points from g), 0),
    greatest(
      coalesce((select adhkar_points from g), 0)
      - (coalesce((select morning_points + evening_points + sleep_points
                         + after_prayer_points + waking_points from g), 0)),
      0
    ),
    coalesce((select reward_points from g), 0),
    coalesce((select referral_points from g), 0),
    (select pos from adj),
    (select neg from adj),
    coalesce((select backlog_points from g), 0),
    coalesce((select points from g), 0)
      - coalesce((
          select wird_points + backlog_points + extra_points + adhkar_points
                 + streak_points + reward_points + referral_points
          from g
        ), 0)
  where exists (select 1 from me);
$fn$;

comment on function public.my_points_sources_today() is
  'Every source of today''s points by name (wird, backlog, extra, adhkar groups, streak, rewards, invitations, adjustments, losses, legacy); total equals the ranking day row and the itemized sum.';

revoke all on function public.my_points_sources_today() from public, anon;
grant execute on function public.my_points_sources_today() to authenticated;

drop function if exists public.my_points_sources();
create function public.my_points_sources()
returns table (
  wird integer, extra integer, adhkar integer, streak integer,
  rewards integer, total integer,
  morning integer, evening integer, sleep integer, after_prayer integer,
  waking integer, adhkar_other integer, weekly integer, invitations integer,
  adjustments integer, losses integer, backlog integer, legacy integer
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with me as (select auth.uid() as uid),
  g as (
    select
      coalesce(sum(wird_points), 0)::int as wird,
      coalesce(sum(extra_points), 0)::int as extra,
      coalesce(sum(adhkar_points), 0)::int as adhkar,
      coalesce(sum(streak_points), 0)::int as streak,
      coalesce(sum(reward_points), 0)::int as weekly,
      coalesce(sum(referral_points), 0)::int as invitations,
      coalesce(sum(points), 0)::int as points_sum,
      coalesce(sum(morning_points), 0)::int as morning,
      coalesce(sum(evening_points), 0)::int as evening,
      coalesce(sum(sleep_points), 0)::int as sleep,
      coalesce(sum(after_prayer_points), 0)::int as after_prayer,
      coalesce(sum(waking_points), 0)::int as waking,
      coalesce(sum(backlog_points), 0)::int as backlog
    from public.global_points_days x
    where x.user_id = (select uid from me)
  ),
  adj as (
    select
      coalesce(sum(a.points_delta) filter (where a.points_delta > 0), 0)::int as pos,
      coalesce(sum(a.points_delta) filter (where a.points_delta < 0), 0)::int as neg
    from public.member_adjustments a
    where a.user_id = (select uid from me)
  )
  select
    g.wird,
    g.extra,
    g.adhkar,
    g.streak,
    (g.weekly + g.invitations + adj.pos + adj.neg + g.backlog),
    (g.points_sum + adj.pos + adj.neg),
    g.morning,
    g.evening,
    g.sleep,
    g.after_prayer,
    g.waking,
    greatest(g.adhkar - (g.morning + g.evening + g.sleep + g.after_prayer + g.waking), 0),
    g.weekly,
    g.invitations,
    adj.pos,
    adj.neg,
    g.backlog,
    g.points_sum - (g.wird + g.backlog + g.extra + g.adhkar + g.streak
      + g.weekly + g.invitations)
  from g, adj, me
  where me.uid is not null;
$fn$;

comment on function public.my_points_sources() is
  'Every lifetime source of points by name; total equals the ranking total (global days plus adjustments) and the itemized sum.';

revoke all on function public.my_points_sources() from public, anon;
grant execute on function public.my_points_sources() to authenticated;

-- ---------------------------------------------------------------------------
-- Reward details: achievement rewards (khatmah, legacy speed) and
-- encouragement rewards (full week), one row per real reward.
-- ---------------------------------------------------------------------------
drop function if exists public.my_points_reward_details(text);
create function public.my_points_reward_details(p_period text default 'all')
returns table (
  id text,
  kind text,
  reason text,
  points integer,
  earned_on date
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with params as (
    select auth.uid() as uid,
      case when lower(coalesce(p_period, 'all')) = 'today'
        then (now() at time zone 'Asia/Damascus')::date
        else null
      end as today
  ),
  weekly as (
    select
      'weekly:' || w.week_start::text as id,
      'encouragement'::text as kind,
      'full_week'::text as reason,
      w.points::int as points,
      (w.week_start + 6) as earned_on
    from public.weekly_bonuses w, params p
    where w.user_id = p.uid
      and (p.today is null or w.week_start + 6 = p.today)
  ),
  khatmah as (
    select
      'khatmah:' || k.khatmah_id::text as id,
      'achievement'::text as kind,
      'khatmah'::text as reason,
      k.points::int as points,
      k.day as earned_on
    from public.khatmah_bonuses k, params p
    where k.user_id = p.uid
      and (p.today is null or k.day = p.today)
  ),
  legacy_speed as (
    select
      'legacy:' || g.day::text as id,
      'achievement'::text as kind,
      'legacy_speed'::text as reason,
      (g.reward_points
        - coalesce((
            select sum(w.points)::int from public.weekly_bonuses w
            where w.user_id = g.user_id and w.week_start + 6 = g.day
          ), 0)
        - coalesce((
            select sum(k.points)::int from public.khatmah_bonuses k
            where k.user_id = g.user_id and k.day = g.day
          ), 0))::int as points,
      g.day as earned_on
    from public.global_points_days g, params p
    where g.user_id = p.uid
      and (p.today is null or g.day = p.today)
      and g.reward_points > coalesce((
          select sum(w.points)::int from public.weekly_bonuses w
          where w.user_id = g.user_id and w.week_start + 6 = g.day
        ), 0) + coalesce((
          select sum(k.points)::int from public.khatmah_bonuses k
          where k.user_id = g.user_id and k.day = g.day
        ), 0)
  )
  select id, kind, reason, points, earned_on
  from (
    select * from weekly
    union all
    select * from khatmah
    union all
    select * from legacy_speed
  ) rows
  where rows.points > 0
  order by rows.earned_on desc, rows.id;
$fn$;

comment on function public.my_points_reward_details(text) is
  'Every reward by type (achievement/encouragement), reason, points and date for the current Damascus day (today) or all time; sums exactly to the rewards source row.';

revoke all on function public.my_points_reward_details(text) from public, anon;
grant execute on function public.my_points_reward_details(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Deduction details: every negative adjustment with its real cause and date.
-- ---------------------------------------------------------------------------
drop function if exists public.my_points_deduction_details(text);
create function public.my_points_deduction_details(p_period text default 'all')
returns table (
  id bigint,
  kind text,
  reason text,
  points integer,
  day date,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $fn$
  with params as (
    select auth.uid() as uid,
      case when lower(coalesce(p_period, 'all')) = 'today'
        then (now() at time zone 'Asia/Damascus')::date
        else null
      end as today
  )
  select
    a.id,
    case
      when a.reason = 'absence_penalty' then
        case when exists (
          select 1 from public.daily_assignments d
          where d.user_id = a.user_id and d.assignment_date = a.day
            and d.status = 'frozen'
        ) then 'freeze' else 'absence' end
      else 'adjustment'
    end as kind,
    a.reason,
    a.points_delta::int as points,
    a.day,
    a.created_at
  from public.member_adjustments a, params p
  where a.user_id = p.uid
    and a.points_delta < 0
    and (p.today is null or a.day = p.today)
  order by a.day desc, a.created_at desc, a.id desc;
$fn$;

comment on function public.my_points_deduction_details(text) is
  'Every points deduction with its cause (absence, freeze, or an administrative adjustment), reason, negative value and date for today or all time; sums exactly to the losses row.';

revoke all on function public.my_points_deduction_details(text) from public, anon;
grant execute on function public.my_points_deduction_details(text) to authenticated;

-- ---------------------------------------------------------------------------
-- Notification kinds: immediate, deduped points-deduction notices.
-- ---------------------------------------------------------------------------
alter table public.notifications_log
  drop constraint if exists notifications_log_type_check;
alter table public.notifications_log
  add constraint notifications_log_type_check
  check (type = any (array[
    'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
    'friend_bid', 'group_frozen', 'freeze_available', 'nudge',
    'member_joined', 'member_left', 'member_kicked', 'member_banned',
    'report_received', 'join_requested', 'join_approved', 'join_rejected',
    'khatmah_approaching', 'khatmah_finished', 'member_limit_approved',
    'member_limit_request_rejected', 'member_warning', 'group_announcement',
    'app_warning', 'achievement', 'app_announcement',
    'app_broadcast_push', 'group_deleted', 'referral_joined',
    'admin_new_suggestion', 'suggestion_like', 'suggestion_admin_reply',
    'penalty', 'streak_broken', 'group_broken', 'verification_badge',
    'admin_transferred', 'group_migrated', 'freeze_earned', 'freeze_used',
    'season_announcement', 'points_deduction', 'points_deduction_admin'
  ]));

create or replace function public.notification_pref_kind(p_type text)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select case
    when p_type = 'nudge' then 'encouragement'
    when p_type = 'friend_bid' then 'bidding'
    when p_type = 'friend_finished' then 'friend_finished'
    when p_type in ('khatmah_approaching', 'khatmah_finished') then 'khatmah'
    when p_type in (
      'group_frozen', 'group_broken', 'freeze_available', 'achievement',
      'streak_broken', 'freeze_earned', 'freeze_used', 'points_deduction'
    ) then 'streak'
    when p_type in (
      'referral_joined', 'member_joined', 'member_left', 'member_kicked',
      'member_banned', 'join_requested', 'join_approved', 'join_rejected',
      'member_limit_approved', 'member_limit_request_rejected',
      'member_warning', 'group_announcement', 'app_warning',
      'app_announcement', 'app_broadcast_push', 'group_deleted',
      'report_received', 'season_announcement'
    ) then null
    else null
  end;
$fn$;

revoke all on function public.notification_pref_kind(text)
  from public, anon, authenticated;
grant execute on function public.notification_pref_kind(text)
  to authenticated;

create or replace function public.notify_points_deduction()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_kind text;
  v_type text;
  v_day date;
begin
  if new.points_delta >= 0 then
    return null;
  end if;

  if new.reason = 'absence_penalty' then
    if exists (
      select 1 from public.daily_assignments d
      where d.user_id = new.user_id
        and d.assignment_date = new.day
        and d.status = 'frozen'
    ) then
      v_kind := 'freeze';
    else
      v_kind := 'absence';
    end if;
    v_type := 'points_deduction';
  else
    v_kind := 'adjustment';
    v_type := 'points_deduction_admin';
  end if;

  -- The notification belongs to the day it is sent, even when an admin
  -- adjustment is booked against an earlier day, so the drain never treats it
  -- as stale and the inbox shows it now.
  v_day := (now() at time zone 'Asia/Damascus')::date;

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
  )
  select
    new.user_id,
    null,
    v_type,
    'points_deduction:' || new.id::text,
    v_day,
    jsonb_build_object(
      'amount', (-new.points_delta)::int,
      'kind', v_kind,
      'reason', new.reason,
      'day', new.day,
      'adjustment_id', new.id
    )
  where public.notification_allowed(new.user_id, v_type)
  on conflict (dedupe_key) do nothing;

  return null;
end;
$fn$;

revoke all on function public.notify_points_deduction()
  from public, anon, authenticated;

drop trigger if exists member_adjustments_notify_deduction
  on public.member_adjustments;
create trigger member_adjustments_notify_deduction
  after insert on public.member_adjustments
  for each row
  when (new.points_delta < 0)
  execute function public.notify_points_deduction();

-- A cleared deduction (a late offline finish repairing an absence) must not
-- leave a stale "points were deducted" notice behind.
create or replace function public.clear_points_deduction_notice()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  delete from public.notifications_log n
  where n.dedupe_key = 'points_deduction:' || old.id::text;
  return null;
end;
$fn$;

revoke all on function public.clear_points_deduction_notice()
  from public, anon, authenticated;

drop trigger if exists member_adjustments_clear_deduction_notice
  on public.member_adjustments;
create trigger member_adjustments_clear_deduction_notice
  after delete on public.member_adjustments
  for each row
  when (old.points_delta < 0)
  execute function public.clear_points_deduction_notice();
