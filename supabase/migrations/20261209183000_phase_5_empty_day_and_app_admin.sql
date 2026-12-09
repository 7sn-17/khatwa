-- Phase 5 follow-up — two corrections that came out of running the suites.
--
-- 1. The empty-day rule (PRD §16.16). Phase 4's finalize advanced the group
--    pointer for every finalized day, including one that was never distributed
--    (the 06:00 job had failed). That silently skipped a day of the khatmah.
--    The pointer now moves only when the day actually had assignments.
-- 2. app_admins is dropped again: Phase 5 reuses profiles.is_app_admin, which
--    Phase 1.5 already added for the usage alerts, so there stays a single
--    source of truth for who the app admin is.

drop table if exists public.app_admins;

create or replace function public.is_app_admin(p_user uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce(
    (select p.is_app_admin from public.profiles p where p.id = p_user),
    false
  );
$fn$;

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
  -- ...and only for a day that was actually distributed (PRD §16.16):
  -- if the 06:00 job never ran there are no assignments for that day, and
  -- advancing here would skip a day of the khatmah nobody could read.
  if not existed and p_advance_pointer and participants > 0 then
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
