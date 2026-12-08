-- Phase 1.7 — robustness and hardening (PRD §3.2, §6.1, §12.5, §15.5, §16.16).
--
-- Closes the gaps found while auditing Phases 0–1 before Phase 2:
--
--   1. The 06:00 wird distribution had no self-catch-up: if its run failed, the
--      whole day was lost — no assignments, so no wird and nothing for the
--      midnight job to settle (PRD §16.16). The 15-minute dispatcher now re-runs
--      the distribution when it did not happen (and the JD marks its watermark).
--   2. The midnight job advanced the group pointer on a day with no members
--      (a lost distribution), skipping pages. It now advances only on a day
--      that actually had participants.
--   3. The admin/member limits counted `finished` groups, so ending three groups
--      locked a user out of creating another forever (PRD §6.1). Only `active`
--      groups count now; ended groups stay as history until deleted.
--   4. The 90% pause was applied before the day's notifications were queued, so
--      a paused afternoon reminder could still go out (PRD §3.2.9).
--   5. `generate_invite_code` / `set_updated_at` had a mutable search_path
--      (Supabase lint 0011).
--   6. Two foreign keys had no covering index (lint 0001).
--   7. A member could write another member's streak / a group's internals
--      straight through the table API, and a user could set their own
--      `is_app_admin` or `total_points_lifetime` (PRD §15.5). The client write
--      surface is now column-scoped; every group write goes through the RPCs.

-- ===========================================================================
-- 1. Immutable search_path (lint 0011). Both use only pg_catalog builtins.
-- ===========================================================================
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $fn$
begin
  new.updated_at = now();
  return new;
end;
$fn$;

create or replace function public.generate_invite_code()
returns text
language sql
volatile
set search_path = ''
as $fn$
  select lpad((floor(random() * 1000000))::int::text, 6, '0');
$fn$;

-- ===========================================================================
-- 2. Covering indexes for the foreign keys the linter flagged (lint 0001), plus
-- the day column every job filters on.
-- ===========================================================================
create index if not exists groups_admin_id_idx
  on public.groups (admin_id);
create index if not exists notifications_log_group_id_idx
  on public.notifications_log (group_id);
create index if not exists daily_assignments_date_idx
  on public.daily_assignments (assignment_date);

-- ===========================================================================
-- 3. Limits count only ACTIVE groups (PRD §6.1). `finished` groups are history;
-- they must not consume a slot, or ending three groups is a permanent lockout.
-- ===========================================================================
create or replace function public.create_group(p_name text, p_pages_per_day int)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  new_code text;
  created public.groups;
  admin_groups int;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 60 then
    raise exception 'invalid_name' using errcode = '22023';
  end if;
  if p_pages_per_day is null or p_pages_per_day not between 1 and 604 then
    raise exception 'invalid_pages_per_day' using errcode = '22023';
  end if;

  perform public.ensure_profile(me);

  select count(*) into admin_groups
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = me and m.role = 'admin' and g.status = 'active';
  if admin_groups >= 3 then
    raise exception 'too_many_admin_groups' using errcode = 'P0001';
  end if;

  loop
    new_code := public.generate_invite_code();
    exit when not exists (
      select 1 from public.groups g where g.invite_code = new_code
    );
  end loop;

  insert into public.groups (
    name, type, invite_code, pages_per_day, current_group_page, admin_id, status
  )
  values (btrim(p_name), 'private', new_code, p_pages_per_day, 0, me, 'active')
  returning * into created;

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (created.id, me, 'admin', 0, 0);

  insert into public.streaks (user_id, group_id)
  values (me, created.id)
  on conflict do nothing;

  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page
  )
  values (
    created.id, me, (now() at time zone 'Asia/Damascus')::date,
    1, least(created.pages_per_day, 604)
  )
  on conflict (group_id, user_id, assignment_date) do nothing;

  return created;
end;
$fn$;

create or replace function public.join_group_by_code(p_code text)
returns public.groups
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  me uuid := auth.uid();
  grp public.groups;
  member_count int;
  member_of int;
  start_pg int;
  end_pg int;
  syria_today date := (now() at time zone 'Asia/Damascus')::date;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if p_code is null or p_code !~ '^[0-9]{6}$' then
    raise exception 'invalid_code' using errcode = 'P0001';
  end if;

  select * into grp
  from public.groups g
  where g.invite_code = p_code and g.status = 'active';
  if grp.id is null then
    raise exception 'invalid_code' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = me and m.is_banned
  ) then
    raise exception 'banned' using errcode = 'P0001';
  end if;

  if exists (
    select 1 from public.group_members m
    where m.group_id = grp.id and m.user_id = me
  ) then
    return grp;  -- already a member: idempotent
  end if;

  perform public.ensure_profile(me);

  select count(*) into member_count
  from public.group_members m where m.group_id = grp.id;
  if member_count >= 10 then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  select count(*) into member_of
  from public.group_members m
  join public.groups g on g.id = m.group_id
  where m.user_id = me and m.role = 'member' and g.status = 'active';
  if member_of >= 5 then
    raise exception 'too_many_groups' using errcode = 'P0001';
  end if;

  start_pg := grp.current_group_page + 1;
  end_pg := least(start_pg + grp.pages_per_day - 1, 604);

  insert into public.group_members (
    group_id, user_id, role, personal_page_pointer, personal_streak
  )
  values (grp.id, me, 'member', grp.current_group_page, 0);

  insert into public.streaks (user_id, group_id)
  values (me, grp.id)
  on conflict do nothing;

  if start_pg <= 604 then
    insert into public.daily_assignments (
      group_id, user_id, assignment_date, start_page, end_page
    )
    values (grp.id, me, syria_today, start_pg, end_pg)
    on conflict (group_id, user_id, assignment_date) do nothing;
  end if;

  return grp;
end;
$fn$;

-- ===========================================================================
-- 4. The group pointer advances only on a day with participants. A day with no
-- assignments (a lost distribution) is not a real reading day and must not
-- skip pages (PRD §7.1, §16.16).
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
  -- advances exactly once per finalized day that actually had participants.
  if not existed and p_advance_pointer and participants > 0 then
    update public.groups
      set current_group_page = least(current_group_page + pages_per_day, 604)
      where id = p_group and status = 'active';
  end if;
end;
$fn$;

-- ===========================================================================
-- 5. The distribution records its own watermark, so the dispatcher can tell
-- whether today's run happened and catch it up if it did not (PRD §16.16).
-- ===========================================================================
create or replace function public.distribute_daily_wird()
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  created integer;
begin
  insert into public.daily_assignments (
    group_id, user_id, assignment_date, start_page, end_page
  )
  select
    g.id,
    m.user_id,
    (now() at time zone 'Asia/Damascus')::date,
    m.personal_page_pointer + 1,
    least(m.personal_page_pointer + g.pages_per_day, 604)
  from public.groups g
  join public.group_members m
    on m.group_id = g.id and not m.is_banned
  where g.status = 'active'
    and m.personal_page_pointer < 604
  on conflict (group_id, user_id, assignment_date) do nothing;

  get diagnostics created = row_count;

  insert into public.job_state (job, last_day, updated_at)
  values ('distribute', (now() at time zone 'Asia/Damascus')::date, now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  return created;
end;
$fn$;

-- ===========================================================================
-- 6. The dispatcher: catch up a missed distribution, queue what is due, and
-- apply the 90% pause AFTER queueing so a paused type can never slip out.
-- ===========================================================================
create or replace function public.dispatch_notifications(
  p_now timestamptz default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  damascus timestamp := (coalesce(p_now, now()) at time zone 'Asia/Damascus');
  today date := damascus::date;
  hh integer := extract(hour from damascus)::integer;
  paused boolean;
  created integer := 0;
  pending integer;
begin
  perform public.prune_notifications(p_now);

  select coalesce(f.enabled, false) into paused
  from public.feature_flags f where f.key = 'notifications_paused';
  paused := coalesce(paused, false);

  -- Catch up a missed 06:00 distribution (PRD §16.16): without it there are no
  -- assignments, so the day would be lost. `distribute_daily_wird` is idempotent
  -- and records its watermark.
  if hh >= 6 and coalesce(
       (select s.last_day from public.job_state s where s.job = 'distribute'),
       '0001-01-01'::date
     ) < today then
    perform public.distribute_daily_wird();
  end if;

  -- Today's wird: due at 06:00, and still catch-up-able later the same day.
  if hh >= 6 and not exists (
    select 1 from public.notifications_log
    where type = 'wird' and day = today
  ) then
    created := created + public.enqueue_wird_notifications(today, hh >= 7);
  end if;

  if hh >= 16 and hh < 22 then
    created := created + public.enqueue_reminder_notifications(today, 'afternoon');
  end if;

  -- Two hours before the end of the day, and never after midnight.
  if hh >= 22 then
    created := created + public.enqueue_reminder_notifications(today, 'warning');
  end if;

  -- Apply the pause only after queueing, so this run cannot enqueue a reminder
  -- that the pause is meant to stop. Essential types stay (today's wird and the
  -- last warning, PRD §12.5).
  if paused then
    update public.notifications_log
      set status = 'skipped', error = 'paused'
      where status = 'pending' and type in ('afternoon', 'friend_finished');
  end if;

  select count(*) into pending
  from public.notifications_log where status = 'pending';
  if pending > 0 then
    perform public.poke_notifier();
  end if;

  insert into public.job_state (job, last_day, updated_at)
  values ('notifications', today, now())
  on conflict (job) do update
    set last_day = excluded.last_day, updated_at = now();

  return created;
end;
$fn$;

-- ===========================================================================
-- 7. Client write surface (PRD §15.5). The app may only edit its own name and
-- picture on `profiles`; groups and memberships are written exclusively by the
-- SECURITY DEFINER RPCs, and the read-only tables lose their dead write grants.
-- ===========================================================================
revoke insert, update, delete on public.profiles from authenticated;
grant insert (id, display_name, avatar_url) on public.profiles to authenticated;
grant update (display_name, avatar_url) on public.profiles to authenticated;

revoke update on public.groups from authenticated;
revoke update on public.group_members from authenticated;

revoke insert, update, delete on public.daily_assignments from authenticated;
revoke insert, update, delete on public.completions from authenticated;
revoke insert, update, delete on public.streaks from authenticated;
revoke insert, update, delete on public.daily_stats from authenticated;

-- Re-assert the client API grants (unchanged; kept explicit for clarity).
revoke all on function public.distribute_daily_wird() from public;
revoke all on function public.dispatch_notifications(timestamptz) from public;
revoke all on function public.finalize_group_day(uuid, date, boolean) from public;
revoke all on function public.create_group(text, int) from public;
revoke all on function public.join_group_by_code(text) from public;
grant execute on function public.create_group(text, int) to authenticated;
grant execute on function public.join_group_by_code(text) to authenticated;
