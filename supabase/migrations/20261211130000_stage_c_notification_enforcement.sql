-- Stage C — the switches are enforced on the bulk enqueue paths too.
--
-- The previous migration taught \`enqueue_notification\` to ask
-- \`notification_allowed\` before writing a row. That covers every single-row
-- enqueue, but five kinds are queued with one \`insert ... select\` over
-- \`group_members\` instead — a friend finishing, the khatmah heads-up and
-- finish, the day's leaderboard winner, the group freeze, and a friend's bid —
-- and a switch the server honours on one path and ignores on another is not a
-- switch at all.
--
-- So each of those recipient selects gains the same predicate, on the recipient
-- row it is already looping over: the member who turned the kind off is simply
-- not in the select, and no row is written for them. Nothing else about the
-- functions changes — they are the same bodies, re-issued with one \`and\` added,
-- so the diff is the predicate and nothing else.
--
-- What is deliberately NOT here: the kinds that belong to no switch. The 06:00
-- wird, a warning, an announcement, a join/leave/kick/ban, a report and an app
-- admin decision are inserted without a check, which is exactly what
-- \`notification_pref_kind\` returning null means.

-- ---------------------------------------------------------------------------
-- 1. A friend finished their wird.
-- ---------------------------------------------------------------------------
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
  created integer;
begin
  select * into a from public.daily_assignments where id = p_assignment;
  if a.id is null or a.assignment_date <> today then
    -- A late offline finish of an earlier day is never announced (PRD §12.5).
    return 0;
  end if;

  select p.display_name into finisher
  from public.profiles p where p.id = a.user_id;

  insert into public.notifications_log (
    user_id, group_id, type, dedupe_key, day, data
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
    )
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

-- ---------------------------------------------------------------------------
-- 2. The khatmah heads-up and the khatmah finish.
-- ---------------------------------------------------------------------------
create or replace function public.settle_khatmah(p_group uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  g public.groups;
  remaining int;
  started date;
  participants int;
  members jsonb;
  payload jsonb;
begin
  select * into g from public.groups where id = p_group;
  if g.id is null or g.status <> 'active' then
    return;
  end if;

  remaining := 604 - g.current_group_page;
  if remaining < 0 or remaining > 10 then
    return;
  end if;

  if remaining = 0 then
    started := (g.khatmah_started_at at time zone 'Asia/Damascus')::date;

    -- Everyone who had a wird at any point during this khatmah, with the pages
    -- they read in it. Someone who left mid-khatmah keeps the credit.
    select coalesce(jsonb_agg(x order by x ->> 'name'), '[]'::jsonb),
           count(*)
      into members, participants
    from (
      select jsonb_build_object(
        'name', pr.display_name,
        'pages_read', coalesce((
          select sum(l.pages_read)
          from public.points_ledger l
          where l.user_id = d.user_id
            and l.group_id = p_group
            and l.source = 'daily'
            and l.day between started and p_day
        ), 0),
        'completed', coalesce(mem.personal_page_pointer, 0) >= 604
      ) as x
      from (
        select distinct a.user_id
        from public.daily_assignments a
        where a.group_id = p_group
          and a.assignment_date between started and p_day
      ) d
      join public.profiles pr on pr.id = d.user_id
      left join public.group_members mem
        on mem.group_id = p_group and mem.user_id = d.user_id
    ) t;

    payload := jsonb_build_object(
      'group', g.name,
      'khatmah', g.khatmah_number,
      'pages', 604,
      'pages_per_day', g.pages_per_day,
      'started_day', started,
      'finished_day', p_day,
      'finished_at', now(),
      'member_count', participants,
      'members', members
    );

    insert into public.khatmahs (
      group_id, number, group_name, pages, member_count, finished_day,
      finished_at, certificate
    )
    values (
      p_group, g.khatmah_number, g.name, 604, participants, p_day,
      now(), payload
    )
    on conflict (group_id, number) do nothing;

    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'khatmah_finished',
      'khatmah_finished:' || p_group || ':' || g.khatmah_number || ':'
        || m.user_id,
      p_day,
      jsonb_build_object(
        'group', g.name,
        'khatmah', g.khatmah_number,
        'members', participants
      )
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
      and public.notification_allowed(m.user_id, 'khatmah_finished')
    on conflict (dedupe_key) do nothing;
  else
    insert into public.notifications_log (
      user_id, group_id, type, dedupe_key, day, data
    )
    select
      m.user_id, p_group, 'khatmah_approaching',
      'khatmah_approaching:' || p_group || ':' || g.khatmah_number || ':'
        || m.user_id,
      p_day,
      jsonb_build_object(
        'group', g.name,
        'khatmah', g.khatmah_number,
        'remaining', remaining
      )
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
      and public.notification_allowed(m.user_id, 'khatmah_approaching')
    on conflict (dedupe_key) do nothing;
  end if;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 3. The day's winner and the group freeze.
-- ---------------------------------------------------------------------------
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
  -- ...and only for a day that was actually distributed (PRD §16.16).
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

  -- The night the schedule reaches page 604 the khatmah is closed (§7.1).
  perform public.settle_khatmah(p_group, p_day);
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 4. A friend placed a bid.
-- ---------------------------------------------------------------------------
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
    and public.notification_allowed(m.user_id, 'friend_bid')
  on conflict (dedupe_key) do nothing;

  return b;
end;
$fn$;
