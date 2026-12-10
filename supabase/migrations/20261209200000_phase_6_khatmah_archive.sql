-- Phase 6 — the khatmah finishes, is archived, and can be restarted.
--
-- Rules (PRD §6.5, §7.1, §7.2, §12.3.9):
--   * A group's khatmah is the schedule: `current_group_page` walks to 604 and
--     stops there. The night it reaches 604 the khatmah is closed.
--   * Closing archives it (group, khatmah number, the day, who was in it) and
--     queues one celebration notice to every member.
--   * Ten pages before the end, one "nearly there" notice goes out (once per
--     khatmah, not once per day).
--   * The admin can then restart: everyone's page pointer goes back to 0 and
--     the khatmah number increments, so the next 06:00 distribution starts from
--     page 1 again. Restarting is only possible once the khatmah has finished.
--   * The certificate's wording is the product owner's call, so the archive
--     keeps a raw, complete payload and the app renders it; changing the design
--     later needs no migration.

-- ===========================================================================
-- 1. The khatmah number on the group
-- ===========================================================================
alter table public.groups
  add column khatmah_number integer not null default 1
    check (khatmah_number >= 1);

-- ===========================================================================
-- 2. The archive
-- ===========================================================================
create table public.khatmahs (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  number integer not null check (number >= 1),
  -- The group's name at the time: a finished khatmah keeps the name it was
  -- read under, even if the group is renamed later.
  group_name text not null,
  pages integer not null default 604,
  member_count integer not null,
  finished_day date not null,
  finished_at timestamptz not null default now(),
  -- Everything the certificate needs, so the wording and design can change
  -- without touching the schema.
  certificate jsonb not null default '{}'::jsonb,
  constraint khatmahs_group_number_key unique (group_id, number)
);

create index khatmahs_group_idx on public.khatmahs (group_id, number desc);

alter table public.khatmahs enable row level security;
revoke all on public.khatmahs from anon, authenticated;

-- ===========================================================================
-- 3. Notification kinds
-- ===========================================================================
alter table public.notifications_log
  drop constraint notifications_log_type_check;

alter table public.notifications_log
  add constraint notifications_log_type_check check (
    type in (
      'wird', 'afternoon', 'warning', 'friend_finished', 'usage_alert',
      'friend_bid', 'winner', 'group_frozen', 'freeze_available', 'nudge',
      'member_joined', 'member_left', 'member_kicked', 'member_banned',
      'report_received', 'join_requested', 'join_approved', 'join_rejected',
      'khatmah_approaching', 'khatmah_finished', 'member_limit_approved',
      'member_limit_request_rejected'
    )
  );

-- ===========================================================================
-- 4. Closing the khatmah, and the "nearly there" notice
-- ===========================================================================
create or replace function public.settle_khatmah(p_group uuid, p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  g public.groups;
  remaining int;
  member_count int;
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

  select count(*) into member_count
  from public.group_members m
  where m.group_id = p_group and not m.is_banned;

  if remaining = 0 then
    -- The schedule reached the last page: archive the khatmah with everything
    -- a certificate could need.
    select jsonb_build_object(
      'group', g.name,
      'khatmah', g.khatmah_number,
      'pages', 604,
      'finished_day', p_day,
      'finished_at', now(),
      'member_count', member_count,
      'members', coalesce((
        select jsonb_agg(
          jsonb_build_object(
            'name', p.display_name,
            'completed', m.personal_page_pointer >= 604
          )
          order by p.display_name
        )
        from public.group_members m
        join public.profiles p on p.id = m.user_id
        where m.group_id = p_group and not m.is_banned
      ), '[]'::jsonb)
    ) into payload;

    insert into public.khatmahs (
      group_id, number, group_name, pages, member_count, finished_day,
      finished_at, certificate
    )
    values (
      p_group, g.khatmah_number, g.name, 604, member_count, p_day,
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
        'members', member_count
      )
    from public.group_members m
    where m.group_id = p_group and not m.is_banned
    on conflict (dedupe_key) do nothing;
  else
    -- Ten pages or fewer: one heads-up per khatmah, whatever the daily pace.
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
    on conflict (dedupe_key) do nothing;
  end if;
end;
$fn$;

-- ===========================================================================
-- 5. Restarting a new khatmah from page 1 (§6.5, §7.1)
-- ===========================================================================
create or replace function public.restart_khatmah(p_group uuid)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  g public.groups;
  today date := (now() at time zone 'Asia/Damascus')::date;
begin
  if not public.is_group_admin(p_group) then
    raise exception 'not_admin' using errcode = '42501';
  end if;

  select * into g
  from public.groups
  where id = p_group and status = 'active'
  for update;
  if g.id is null then
    raise exception 'group_not_active' using errcode = 'P0001';
  end if;
  if g.current_group_page < 604 then
    raise exception 'khatmah_not_finished' using errcode = 'P0001';
  end if;

  -- A fresh page 1 for everyone: the group pointer and every member's own
  -- reading position.
  update public.group_members
    set personal_page_pointer = 0
    where group_id = p_group and not is_banned;

  update public.groups
    set current_group_page = 0,
        khatmah_number = khatmah_number + 1
    where id = p_group
    returning * into g;

  -- Anything still open belongs to the khatmah that just ended.
  update public.bids
    set status = 'cancelled', completed_at = null, updated_at = now()
    where group_id = p_group and status = 'active';

  -- Today's pending wird is from the old khatmah; the next 06:00 run builds
  -- the new one from page 1. A finished assignment stays as history.
  delete from public.daily_assignments
    where group_id = p_group and assignment_date = today
      and status = 'pending';

  return g;
end;
$fn$;

-- ===========================================================================
-- 6. Reading the archive (any member, banned members excluded)
-- ===========================================================================
create or replace function public.group_khatmahs(p_group uuid)
returns table (
  id uuid,
  number int,
  group_name text,
  pages int,
  member_count int,
  finished_day date,
  finished_at timestamptz,
  certificate jsonb
)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if not public.is_group_member(p_group) then
    raise exception 'not_member' using errcode = '42501';
  end if;

  return query
  select k.id, k.number, k.group_name, k.pages, k.member_count,
         k.finished_day, k.finished_at, k.certificate
  from public.khatmahs k
  where k.group_id = p_group
  order by k.number desc;
end;
$fn$;

-- ===========================================================================
-- 7. Privileges
-- ===========================================================================
revoke all on function public.settle_khatmah(uuid, date) from public;
revoke all on function public.restart_khatmah(uuid) from public;
revoke all on function public.group_khatmahs(uuid) from public;

grant execute on function public.restart_khatmah(uuid) to authenticated;
grant execute on function public.group_khatmahs(uuid) to authenticated;
-- ===========================================================================
-- 8. The midnight job closes the khatmah when the schedule reaches page 604
-- ===========================================================================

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

  -- The night the schedule reaches page 604 the khatmah is closed (§7.1).
  perform public.settle_khatmah(p_group, p_day);
end;
$fn$;

-- ===========================================================================
-- 9. Retention: the one table that grows without bound
--
-- `prune_notifications` only marks rows skipped, so the log keeps every
-- notification ever queued (~2–4 per member per day forever). A 60-day window
-- is plenty for the "what's new" card, and it is the single
-- most useful guard the free plan has. Once a day is enough; a marker keeps it
-- out of the fifteen-minute dispatcher.
-- ===========================================================================
create index if not exists notifications_log_day_idx
  on public.notifications_log (day);

create or replace function public.prune_notifications(
  p_now timestamptz default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  today date := (coalesce(p_now, now()) at time zone 'Asia/Damascus')::date;
  pruned integer;
begin
  update public.notifications_log n
    set status = 'skipped',
        error = case
          when n.day < today then 'stale_day'
          else 'already_completed'
        end
    where n.status = 'pending'
      and (
        n.day < today
        or (
          n.type in ('wird', 'afternoon', 'warning')
          and n.group_id is not null
          and exists (
            select 1
            from public.daily_assignments a
            where a.group_id = n.group_id
              and a.user_id = n.user_id
              and a.assignment_date = n.day
              and a.status = 'completed'
          )
        )
      );
  get diagnostics pruned = row_count;

  -- Keep two months of history, once a day.
  if coalesce(
       (select s.last_day from public.job_state s where s.job = 'retention'),
       '0001-01-01'::date
     ) < today then
    delete from public.notifications_log where day < today - 60;
    insert into public.job_state (job, last_day, updated_at)
    values ('retention', today, now())
    on conflict (job) do update
      set last_day = excluded.last_day, updated_at = now();
  end if;

  return pruned;
end;
$fn$;
