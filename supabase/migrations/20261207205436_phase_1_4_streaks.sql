-- Phase 1.4 — streaks and the midnight job (PRD §8, §15.1, §15.2, §16.16).

-- One row per group per finalized day: the decided outcome. It is the
-- idempotency guard for the midnight job and the freeze history the UI reads
-- (PRD §8.3, §16.16).
create table public.group_day_results (
  group_id uuid not null references public.groups (id) on delete cascade,
  day date not null,
  member_count integer not null default 0,
  missed_count integer not null default 0,
  succeeded boolean not null default false,
  froze boolean not null default false,
  broken boolean not null default false,
  finalized_at timestamptz not null default now(),
  primary key (group_id, day)
);

create index group_day_results_group_idx
  on public.group_day_results (group_id, day desc);

-- A watermark so a failed run is caught up on the next one, and a whole day is
-- never lost (PRD §16.16). Internal only.
create table public.job_state (
  job text primary key,
  last_day date not null,
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Finalize one group's day: mark any leftover pending as missed, decide the
-- group outcome (PRD §8.2), advance the group pointer exactly once, and record
-- the result. Safe to run again to recompute the outcome (p_advance_pointer
-- false), which is how a late offline finish is folded back in (PRD §7.4).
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
  succeeded boolean := false;
  froze boolean := false;
  broken boolean := false;
  prev_same boolean := false;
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

  -- Participants: members who were expected to read that day (people who left
  -- no longer count — PRD §6.6).
  select
    count(*),
    coalesce(
      array_agg(a.user_id) filter (where a.status = 'missed'),
      '{}'::uuid[]
    )
  into participants, missers
  from public.daily_assignments a
  join public.group_members m
    on m.group_id = a.group_id and m.user_id = a.user_id
  where a.group_id = p_group
    and a.assignment_date = p_day
    and not m.is_banned;

  missed_count := coalesce(array_length(missers, 1), 0);

  if participants > 0 then
    if missed_count = 0 then
      succeeded := true;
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
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Recompute both streaks for a whole group from history, so the counters can
-- never drift: a late finish just changes history and is recomputed. A single
-- miss resets the personal streak (§8.1); the group streak counts the successes
-- after the last break, with a freeze day neither counting nor breaking (§8.2).
-- ---------------------------------------------------------------------------
create or replace function public.recompute_streaks(p_group uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  update public.streaks s
    set group_streak = coalesce((
          select count(*)
          from public.group_day_results r
          where r.group_id = p_group
            and r.succeeded
            and r.day > coalesce((
              select max(r2.day)
              from public.group_day_results r2
              where r2.group_id = p_group and r2.broken
            ), '0001-01-01'::date)
        ), 0),
        last_group_success_date = (
          select max(r.day)
          from public.group_day_results r
          where r.group_id = p_group and r.succeeded
        ),
        updated_at = now()
    where s.group_id = p_group;

  update public.streaks s
    set personal_streak = coalesce((
          select count(*)
          from public.daily_assignments a
          where a.group_id = p_group
            and a.user_id = s.user_id
            and a.status = 'completed'
            and a.assignment_date > coalesce((
              select max(a2.assignment_date)
              from public.daily_assignments a2
              where a2.group_id = p_group
                and a2.user_id = s.user_id
                and a2.status = 'missed'
            ), '0001-01-01'::date)
        ), 0),
        last_personal_completed_date = (
          select max(a.assignment_date)
          from public.daily_assignments a
          where a.group_id = p_group
            and a.user_id = s.user_id
            and a.status = 'completed'
        ),
        updated_at = now()
    where s.group_id = p_group;

  update public.group_members m
    set personal_streak = s.personal_streak
    from public.streaks s
    where m.group_id = p_group
      and s.group_id = p_group
      and m.user_id = s.user_id;
end;
$fn$;

-- One aggregate row per day for internal monitoring (PRD §14.12).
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
    0,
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

-- ---------------------------------------------------------------------------
-- The 00:00 Asia/Damascus job (PRD §15.1): finalize every day since the last
-- run up to yesterday, then recompute the streaks. If a run is missed, the next
-- one catches up day by day (PRD §16.16).
-- ---------------------------------------------------------------------------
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
    perform public.refresh_daily_stats(d);
    processed := processed + 1;
    d := d + 1;
  end loop;

  for g in select id from public.groups where status = 'active' loop
    perform public.recompute_streaks(g);
  end loop;

  insert into public.job_state (job, last_day, updated_at)
  values ('midnight', greatest(coalesce(last, yday), yday), now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  return processed;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- What members see for their group today (PRD §8.3): everyone with their
-- picture, personal streak, and whether they finished, plus the group streak
-- and when it last froze (PRD §8.3).
-- ---------------------------------------------------------------------------
create or replace function public.group_day_view(p_group uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_url text,
  role text,
  personal_streak integer,
  group_streak integer,
  has_assignment boolean,
  status text,
  start_page integer,
  end_page integer,
  group_froze_on date
)
language sql
stable
set search_path = ''
as $fn$
  select
    m.user_id,
    p.display_name,
    p.avatar_url,
    m.role,
    m.personal_streak,
    coalesce(s.group_streak, 0) as group_streak,
    a.id is not null as has_assignment,
    a.status,
    a.start_page,
    a.end_page,
    (
      select max(r.day) from public.group_day_results r
      where r.group_id = p_group and r.froze
    ) as group_froze_on
  from public.group_members m
  join public.profiles p on p.id = m.user_id
  left join public.streaks s
    on s.user_id = m.user_id and s.group_id = m.group_id
  left join public.daily_assignments a
    on a.group_id = m.group_id and a.user_id = m.user_id
   and a.assignment_date = (now() at time zone 'Asia/Damascus')::date
  where m.group_id = p_group and not m.is_banned
  order by (case when m.role = 'admin' then 0 else 1 end), m.joined_at;
$fn$;

-- ---------------------------------------------------------------------------
-- Completion triggers also refresh the streaks so the personal streak reacts at
-- once (the midnight job remains the authority).
-- ---------------------------------------------------------------------------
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

  update public.group_members
    set personal_page_pointer = greatest(personal_page_pointer, a.end_page)
    where group_id = a.group_id and user_id = a.user_id;

  perform public.recompute_streaks(a.group_id);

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

  update public.group_members
    set personal_page_pointer = a.start_page - 1
    where group_id = a.group_id and user_id = a.user_id
      and personal_page_pointer = a.end_page;

  perform public.recompute_streaks(a.group_id);

  return old;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- complete_wird now folds a late offline finish back into an already-finalized
-- day (PRD §7.4, §16.15): the real finish time still decides, and the streak and
-- the day's outcome are recomputed.
-- ---------------------------------------------------------------------------
create or replace function public.complete_wird(
  p_assignment uuid,
  p_idempotency_key text,
  p_client_time timestamptz default null
)
returns public.daily_assignments
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  a public.daily_assignments;
  effective timestamptz;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_idempotency_key is null
     or char_length(p_idempotency_key) not between 8 and 128 then
    raise exception 'invalid_key' using errcode = '22023';
  end if;

  select * into a
  from public.daily_assignments
  where id = p_assignment and user_id = me
  for update;
  if a.id is null then
    raise exception 'not_your_assignment' using errcode = '42501';
  end if;

  -- Replay (double press, or an offline finish that already synced): success.
  if a.status = 'completed' then
    return a;
  end if;

  effective := coalesce(least(p_client_time, now()), now());
  if (effective at time zone 'Asia/Damascus')::date <> a.assignment_date then
    raise exception 'wrong_day' using errcode = 'P0001';
  end if;

  insert into public.completions (
    assignment_id, user_id, idempotency_key, completed_at_server,
    completed_at_client
  )
  values (a.id, me, p_idempotency_key, now(), p_client_time)
  on conflict (assignment_id) do nothing;

  select * into a from public.daily_assignments where id = a.id;

  -- If the day had already been finalized, recompute it (and the next day, whose
  -- outcome depends on it) so streaks match the real finish time.
  if exists (
    select 1 from public.group_day_results r
    where r.group_id = a.group_id and r.day = a.assignment_date
  ) then
    perform public.finalize_group_day(a.group_id, a.assignment_date, false);
    if exists (
      select 1 from public.group_day_results r
      where r.group_id = a.group_id and r.day = a.assignment_date + 1
    ) then
      perform public.finalize_group_day(a.group_id, a.assignment_date + 1, false);
    end if;
    perform public.recompute_streaks(a.group_id);
  end if;

  return a;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Access: day results are readable by members; the job internals stay private.
-- ---------------------------------------------------------------------------
alter table public.group_day_results enable row level security;
alter table public.job_state enable row level security;

create policy group_day_results_select_member on public.group_day_results
  for select to authenticated
  using (public.is_group_member(group_id));

revoke all on public.job_state from anon, authenticated;
revoke insert, update, delete, truncate, references, trigger
  on public.group_day_results from anon, authenticated;
grant select on public.group_day_results to authenticated;

revoke all on function public.finalize_group_day(uuid, date, boolean) from public;
revoke all on function public.recompute_streaks(uuid) from public;
revoke all on function public.refresh_daily_stats(date) from public;
revoke all on function public.run_midnight_job() from public;
revoke all on function public.group_day_view(uuid) from public;

grant execute on function public.group_day_view(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- The 00:00 Asia/Damascus job. Supabase pg_cron has no per-job timezone, so it
-- is scheduled at 21:00 UTC (Syria is permanently UTC+3) and the function
-- derives the Damascus date itself.
-- ---------------------------------------------------------------------------
select cron.schedule(
  'khatwa_midnight_job',
  '0 21 * * *',
  $job$select public.run_midnight_job()$job$
);
