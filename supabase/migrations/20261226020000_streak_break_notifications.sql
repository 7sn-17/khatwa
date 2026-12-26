-- Streak break notifications — personal and group.
--
-- The owner asked for alerts when a streak breaks, alongside the existing
-- pre-break day-end reminder and group-freeze notice:
--   * `streak_broken` — one personal notification per member per group whose
--     personal streak broke at the midnight settlement, carrying the group name
--     and the length of the streak that just ended;
--   * `group_broken` — one group notification per member when the group's own
--     streak breaks (2+ misses, the same person missing two days running, or a
--     lone member missing), carrying the group name and the old streak length.
--
-- Both ride the member's existing «السلسلة» switch (`notification_pref_kind`)
-- and the existing `notifications_log` outbox, so they are delivered by the
-- same `send-notifications` drain and appear in the same inbox. A late offline
-- finish that repairs a day rebuilds pending group notifications (the delete
-- below covers `group_broken` too), so a repaired day never keeps a pending
-- break notice.

-- ===========================================================================
-- 1. New kinds in the outbox constraint and the «السلسلة» switch
-- ===========================================================================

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
    'penalty', 'streak_broken', 'group_broken'
  ]));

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
      'weekly_summary', 'streak_broken'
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

-- ===========================================================================
-- 2. Group streak breaks are announced beside freezes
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
  group_name text;
  old_group_streak integer := 0;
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
      and public.notification_allowed(m.user_id, 'group_frozen')
    on conflict (dedupe_key) do nothing;
  end if;

  -- A broken group streak is announced only when there was a streak to break;
  -- a group that was already at zero is not scolded every night.
  if broken and old_group_streak > 0 then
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

-- ===========================================================================
-- 3. Personal streak breaks, one notice per member per group per day
-- ===========================================================================

create or replace function public.notify_streak_breaks(p_day date)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer := 0;
  r record;
begin
  for r in
    with missed as (
      select a.group_id, a.user_id
      from public.daily_assignments a
      join public.group_members m
        on m.group_id = a.group_id and m.user_id = a.user_id
       and not m.is_banned
      join public.groups g on g.id = a.group_id and g.status = 'active'
      where a.assignment_date = p_day
        and a.status = 'missed'
    ),
    prior as (
      select
        ms.group_id,
        ms.user_id,
        (
          select count(*)::int
          from public.daily_assignments a2
          where a2.group_id = ms.group_id
            and a2.user_id = ms.user_id
            and a2.status = 'completed'
            and a2.assignment_date < p_day
            and a2.assignment_date > coalesce((
              select max(a3.assignment_date)
              from public.daily_assignments a3
              where a3.group_id = ms.group_id
                and a3.user_id = ms.user_id
                and a3.status = 'missed'
                and a3.assignment_date < p_day
            ), '0001-01-01'::date)
        ) as days
      from missed ms
    )
    select p.group_id, p.user_id, p.days, g.name as group_name
    from prior p
    join public.groups g on g.id = p.group_id
    where p.days > 0
  loop
    created := created + public.enqueue_notification(
      r.user_id,
      r.group_id,
      'streak_broken',
      'streak_broken:' || r.group_id || ':' || p_day || ':' || r.user_id,
      jsonb_build_object('group', r.group_name, 'days', r.days),
      p_day
    );
  end loop;
  return created;
end;
$fn$;

revoke all on function public.notify_streak_breaks(date)
  from public, anon, authenticated;

-- ===========================================================================
-- 4. The midnight job queues the personal break notices too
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
  perform public.notify_streak_breaks(yday);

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

revoke all on function public.run_midnight_job()
  from public, anon, authenticated;
