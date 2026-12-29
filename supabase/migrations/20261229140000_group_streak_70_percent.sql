-- Group streak threshold (owner, 2026-12-29):
--   A group day succeeds when at least 70% of the expected members completed
--   their wird that day (completed * 100 >= participants * 70). Otherwise the
--   group streak breaks. The old "one miss freezes / same member twice breaks"
--   rule is replaced; personal freezes no longer affect the group streak.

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
